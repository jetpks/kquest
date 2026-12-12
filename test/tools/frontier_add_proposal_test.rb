# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/proposal_fixtures"

# `frontier_add`'s ONE new clause (I50 `proposal-unit`; AC7, BRIEF §6 L20;
# §S4.1's door table).
#
# The table this iteration freezes, expressed as the anchor the pose names:
#
#   a new chapter (a ROOT)                    → `propose` → staged
#   a ROOT-LEVEL question beside a chapter    → `propose chapter_position=` → staged
#   a DESCENT under an open question (owed)   → `frontier_add parent=` → immediate
#   a map question (unowed)                   → `frontier_add claim=` → immediate
#
# So the SAME call must behave differently in two sessions: refused for the
# agent, legal for the operator. That is the property, and it is why the refusal
# is the AGENT's constraint and not a property of the argument.
#
# The landed refusal ORDER is unchanged (§S4.2): the new class fires last, on a
# call that is otherwise well-formed.
class FrontierAddProposalTest < Minitest::Test
  include ToolRig

  def setup
    mint
    conn[:sessions].where(id: @session[:id]).update(started_at: Sequel.lit("now()"))
    @operator = ProposalFixtures.operator_session(conn, {user_id: @user_id, quest_id: @quest_id,
                                                         phase_id: @session.fetch(:phase_id)})
  end

  def agent_tool = build_tool("frontier_add")

  def operator_tool
    Kquest::Tools.build("frontier_add", conn: conn, session: @operator, ledger: nil,
                                        config: default_config)
  end

  def accepted_chapter(position: 1, title: "an accepted chapter")
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id, position: position,
                                   title: title, intent: "its question", state: "active")
  end

  def entries = conn[:frontier_entries].where(quest_id: @quest_id).order(:opened_at, :id).to_a

  def call_for(chapter)
    'propose question="…" chapter_position=' + chapter.to_s +
      ' expansion=aspect|refinement|rival reason="…" operator_asked=false'
  end

  # ── the agent is refused, the operator is not ──────────────────────────

  def test_an_agent_session_refuses_a_root_level_filing_and_writes_nothing
    accepted_chapter(position: 1)
    before = entries.size
    assert_refusal("frontier_add", "addition-is-a-proposal",
                   slots: {chapter: 1, call: call_for(1)},
                   planted: ["propose question="]) do
      execute_tool(agent_tool, need: "a new root-level question", uncertainty: 4, relevance: 4,
                               chapter_position: 1)
    end
    assert_equal before, entries.size, "no frontier_entries row"
    assert_equal 1, conn[:chapters].where(quest_id: @quest_id).count, "and no chapters row"
  end

  def test_an_operator_session_may_still_file_at_the_root_landing_open_and_filed
    accepted_chapter(position: 1)
    out = execute_tool(operator_tool, need: "the operator's own question", uncertainty: 4,
                                      relevance: 4, chapter_position: 1, reason: "the operator's hand")
    assert_includes out, "root"
    row = entries.first
    assert_equal "open", row[:state]
    refute_nil row[:chapter_id], "filed beside the chapter"
    assert_equal "model", row[:chapter_set_by], "this door is the operator's, the SHAPE is the model's"
    assert_includes out, "ch.1"
  end

  # ── the descent is still the work ──────────────────────────────────────

  def test_the_descent_lands_immediately_with_its_alias_depth_and_stance
    accepted_chapter(position: 1)
    execute_tool(operator_tool, need: "the parent question", uncertainty: 4, relevance: 4,
                                chapter_position: 1)
    out = execute_tool(agent_tool, need: "the narrower sub-question", uncertainty: 4, relevance: 4,
                                   parent: "Q1", expansion: "refinement",
                                   reason: "the parent's answer changes if this is separate")
    assert_includes out, "Q2"
    child = conn[:frontier_entries].where(quest_id: @quest_id,
                                          need: "the narrower sub-question").first
    assert_equal "open", child[:state], "a descent is immediate — it is the work"
    refute_nil child[:parent_id]
    assert_equal "refinement", child[:expansion_kind]
    assert_equal "model", child[:expansion_set_by]
    position = Kquest::Queries::QuestionTree.new(conn: conn).position(entry_id: child[:id])
    assert_equal 2, position[:depth], "the chapter is depth 0, its question 1, the descent 2"
    assert_equal 1, position[:root_position]
  end

  def test_the_map_pose_lands_open_and_unfiled
    execute_tool(agent_tool, need: "a map question", uncertainty: 3, relevance: 3, claim: nil) rescue nil
    # A pose with no anchor at all is the landed `no-anchor` class; the MAP
    # pose is a claim-anchored one, so mint a claim first.
    assert_equal 0, entries.size, "no-anchor refused the anchorless pose"
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                       seq: 1, text: "a claim on the map")
    out = execute_tool(agent_tool, claim: "K1", need: "a map question", uncertainty: 3, relevance: 3)
    assert_includes out, "unfiled"
    row = entries.first
    assert_equal "open", row[:state]
    assert_nil row[:chapter_id], "the map is the unfiled frontier"
    refute_nil claim
  end

  # ── the landed order is unchanged ──────────────────────────────────────

  def test_the_landed_classes_still_report_first
    accepted_chapter(position: 1)
    # an unknown claim is unknown-node
    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(agent_tool, claim: "K9", need: "x", uncertainty: 4, relevance: 4,
                               chapter_position: 1)
    end
    assert_equal "UNKNOWN-NODE", err.error_class
    # no anchor at all is no-anchor
    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(agent_tool, need: "x", uncertainty: 4, relevance: 4)
    end
    assert_equal "NO-ANCHOR", err.error_class
    # an AGENT's chapter filing with a stance is ADDITION-IS-A-PROPOSAL
    # (§S7.2b: the stance is no longer the first fault — the agent's fix is
    # `propose`; the map-root pose stays expansion-without-parent)
    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(agent_tool, need: "x", uncertainty: 4, relevance: 4, expansion: "aspect",
                               chapter_position: 1)
    end
    assert_equal "ADDITION-IS-A-PROPOSAL", err.error_class
    # ... and so is the agent's chapter filing with NO reason (§S7.2b: the
    # agent gate precedes the filing's reason law, whatever the completeness)
    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(agent_tool, need: "y", uncertainty: 4, relevance: 4, chapter_position: 1)
    end
    assert_equal "ADDITION-IS-A-PROPOSAL", err.error_class
    # the map-root pose (neither parent= nor chapter_position=) stays
    # expansion-without-parent — claim-anchored, the map root the first arm
    # of the widened CHECK gives no triple
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 30,
                                text: "the map-root pose's claim")
    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(agent_tool, claim: "K30", need: "the map-root pose z", uncertainty: 4,
                               relevance: 4, expansion: "aspect")
    end
    assert_equal "EXPANSION-WITHOUT-PARENT", err.error_class
    # and the NEW class fires only on a call that is otherwise well-formed
    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(agent_tool, need: "x", uncertainty: 4, relevance: 4, chapter_position: 1)
    end
    assert_equal "ADDITION-IS-A-PROPOSAL", err.error_class
    assert_empty entries, "none of the four attempts wrote anything"
  end

  def test_a_non_active_chapter_is_still_chapter_retired_in_both_sessions
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id, position: 2,
                                   title: "a staged root", state: "proposed")
    [["agent", agent_tool], ["operator", operator_tool]].each do |who, tool|
      err = assert_raises(Kquest::Engine::Error) do
        execute_tool(tool, need: "beside a staged chapter", uncertainty: 4, relevance: 4,
                            chapter_position: 2)
      end
      assert_equal "CHAPTER-RETIRED", err.error_class, "#{who}: the landed class, unchanged"
      assert_includes err.message, "is proposed"
    end
    assert_empty entries
  end
end

Minitest.after_run { puts "FRONTIER_ADD_PROPOSAL_OK" }
