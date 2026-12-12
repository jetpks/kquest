# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../../lib/kquest/queries/question_tree"

# EVERY VERB ADDRESSES A QUESTION (I48 `question-tree`; BRIEF §3, §5, §6 L20;
# AC5). `frontier_close` and `frontier_file` take `claim=` (byte-identical
# behaviour, the L6 closure contract included) OR `question=Q<n>` — the only
# address a question WITHOUT a subject claim has. Exactly one is required and
# the refusal teaches; a question with a parent is refused by the filing door
# with the branch-filing line, never a DB CHECK 500.
class FrontierQuestionAddressTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @tree = Kquest::Queries::QuestionTree.new(conn: conn)
    @close = build_tool("frontier_close")
    @file = build_tool("frontier_file")
  end

  def chapter(position: 1, title: "the hinge chapter")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def question(need:, at: -100, claim_id: nil, chapter_id: nil, parent_id: nil, state: "open")
    row = {user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: 3, relevance: 3,
           state: state, spawned_by_phase_id: @session.fetch(:phase_id), opened_at: Time.now + at,
           claim_id: claim_id, parent_id: parent_id}
    if chapter_id
      row[:chapter_id] = chapter_id
      row[:chapter_set_by] = "model"
    end
    if parent_id
      row[:expansion_kind] = "aspect"
      row[:expansion_set_by] = "model"
      row[:expansion_reason] = "why"
    end
    if state == "closed"
      row[:closed_at] = Time.now
      row[:closure_type] = "internal"
    end
    conn[:frontier_entries].insert(row)
  end

  def alias_of(id) = "Q#{@tree.position(entry_id: id)[:question_seq]}"

  # ── closing ────────────────────────────────────────────────────────────

  def test_a_claim_less_question_closes_by_its_own_alias
    id = question(need: "a claim-less question")
    answer = execute_tool(@close, question: alias_of(id), closure_type: "internal")

    row = conn[:frontier_entries].where(id: id).first
    assert_equal "closed", row[:state]
    assert_equal "internal", row[:closure_type]
    refute_nil row[:closed_at]
    assert_includes answer, alias_of(id)
    assert_includes answer, "closed (internal)"
  end

  def test_the_verdict_note_law_still_bites_on_a_claim_less_question
    id = question(need: "a claim-less question")
    assert_refusal("frontier_close", "closure-note-required",
                   slots: {alias: alias_of(id), type: "undetermined"},
                   planted: [alias_of(id), "undetermined"]) do
      execute_tool(@close, question: alias_of(id), closure_type: "undetermined")
    end
    assert_equal "open", conn[:frontier_entries].where(id: id).first[:state], "nothing is written"

    execute_tool(@close, question: alias_of(id), closure_type: "undetermined",
                  closure_note: "possible — a named effect with no reported size")
    row = conn[:frontier_entries].where(id: id).first
    assert_equal "undetermined", row[:closure_type]
    assert_equal "possible — a named effect with no reported size", row[:closure_note]
  end

  def test_closing_a_claim_bearing_question_by_claim_is_unchanged
    claim_id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                           text: "a queued claim")
    id = question(need: "a claim-bearing question", claim_id: claim_id)
    # terminal-less and derivation-less: the closure contract bites exactly as before.
    assert_refusal("frontier_close", "closure-violation", slots: {alias: "K1"}, planted: ["K1"]) do
      execute_tool(@close, claim: "K1")
    end
    conn[:claims].where(id: claim_id).update(terminal_type: "primary-empirical",
                                             terminal_basis: "b")
    answer = execute_tool(@close, claim: "K1")
    assert_equal "closed", conn[:frontier_entries].where(id: id).first[:state]
    assert_includes answer, "K1"
  end

  def test_the_same_contract_bites_when_a_claim_bearing_question_is_named_by_its_alias
    claim_id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                           text: "a queued claim")
    id = question(need: "a claim-bearing question", claim_id: claim_id)
    assert_refusal("frontier_close", "closure-violation", slots: {alias: "K1"}, planted: ["K1"]) do
      execute_tool(@close, question: alias_of(id))
    end
  end

  def test_exactly_one_address_is_required
    id = question(need: "a question")
    assert_refusal("frontier_close", "anchor-required",
                   slots: {got: "(neither claim nor question)"},
                   planted: ["(neither claim nor question)"]) do
      execute_tool(@close)
    end
    assert_refusal("frontier_close", "anchor-required",
                   slots: {got: "claim+question"}, planted: ["claim+question"]) do
      execute_tool(@close, claim: "K1", question: alias_of(id))
    end
  end

  def test_an_unknown_question_alias_is_taught
    assert_refusal("frontier_close", "unknown-question", slots: {id: "Q42"}, planted: ["Q42"]) do
      execute_tool(@close, question: "Q42")
    end
  end

  def test_a_closed_question_has_no_open_question
    id = question(need: "already closed", state: "closed")
    assert_refusal("frontier_close", "no-open-question",
                   slots: {alias: alias_of(id), state: "closed"},
                   planted: [alias_of(id), "closed"]) do
      execute_tool(@close, question: alias_of(id))
    end
  end

  # ── filing ─────────────────────────────────────────────────────────────

  def test_a_claim_less_root_question_files_by_its_own_alias
    chapter
    id = question(need: "a claim-less root question")
    answer = execute_tool(@file, question: alias_of(id), chapter_position: 1,
                           reason: "the chapter's verdict hinges on it")
    row = conn[:frontier_entries].where(id: id).first
    refute_nil row[:chapter_id]
    assert_equal "model", row[:chapter_set_by]
    assert_equal "the chapter's verdict hinges on it", row[:chapter_reason]
    assert_includes answer, "filed beside chapter 1"
  end

  def test_a_descent_is_refused_by_the_filing_door
    chapter
    root = question(need: "the root question", at: -300)
    kid = question(need: "the descent", at: -200, parent_id: root)
    assert_refusal("frontier_file", "descent-not-filable",
                   slots: {alias: alias_of(kid), root: alias_of(root)},
                   planted: [alias_of(kid), alias_of(root)]) do
      execute_tool(@file, question: alias_of(kid), chapter_position: 1,
                    reason: "the descent's own chapter")
    end
    assert_nil conn[:frontier_entries].where(id: kid).first[:chapter_id],
               "a branch is filed by its root — nothing is written"
  end

  def test_filing_names_exactly_one_address
    chapter
    id = question(need: "a question")
    assert_refusal("frontier_file", "anchor-required", slots: {got: "claim+question"},
                   planted: ["claim+question"]) do
      execute_tool(@file, claim: "K1", question: alias_of(id), chapter_position: 1, reason: "r")
    end
  end
end

Minitest.after_run { puts "QUESTION_ADDRESS_OK" }
