# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../../lib/kquest/queries/question_tree"

# THE AGENT'S DESCENT (I48 `question-tree`; BRIEF §3, §5, §6 L20; AC2/AC5).
# `frontier_add parent=<Q-alias> expansion= aspect|refinement|rival reason=<one
# line>` poses a question UNDER another question and records the stance on the
# CHILD in the same audited write — `expansion_set_by=model`, the one-line why,
# and the parent's `parent_id`. The stance is legal at EVERY θ (note §2.5's ∀θ
# ruling): nothing reads θ to permit it, which this file proves by posing a
# `rival` descent at all three values. Each refusal is exercised with NOTHING
# written — the never-raw law's own accounting.
class FrontierAddParentTest < Minitest::Test
  include ToolRig

  def setup
    mint
    # I50 `proposal-unit` (§S4.1's door table): a ROOT-LEVEL filing beside a
    # chapter is the OPERATOR's own hand now — the agent proposes
    # (`propose chapter_position=`) and the operator disposes. This file tests
    # the FILING's shape, so it drives the door whose session that shape is
    # legal in; the agent-side refusal is `frontier_add_proposal_test.rb`'s.
    @session[:driver] = "operator"
    @tool = build_tool("frontier_add")
    @tree = Kquest::Queries::QuestionTree.new(conn: conn)
  end

  def chapter(position: 1, title: "the hinge chapter")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # A question of our own, posed directly with a pinned opened_at (the suite's
  # transactional default stamps every row with the transaction's start, so an
  # alias would otherwise tie and sort by uuid).
  def plant(need:, opened_at: Time.now - 300, state: "open", chapter_id: nil, parent_id: nil,
            expansion_kind: nil, expansion_reason: nil)
    row = {user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: 3, relevance: 3,
           state: state, spawned_by_phase_id: @session.fetch(:phase_id), opened_at: opened_at,
           parent_id: parent_id}
    if chapter_id
      row[:chapter_id] = chapter_id
      row[:chapter_set_by] = "model"
    end
    if parent_id
      row[:expansion_kind] = expansion_kind
      row[:expansion_set_by] = "model"
      row[:expansion_reason] = expansion_reason
    end
    row[:closed_at] = Time.now if state == "closed"
    row[:closure_type] = "internal" if state == "closed"
    id = conn[:frontier_entries].insert(row)
    @tree.position(entry_id: id)
  end

  def rows = conn[:frontier_entries].where(quest_id: @quest_id).count

  def test_a_descent_is_recorded_on_the_child_with_its_stance_and_its_why
    chapter_id = chapter
    root = plant(need: "the root question", chapter_id: chapter_id)

    answer = execute_tool(@tool, parent: "Q#{root[:question_seq]}", expansion: "refinement",
                          reason: "the parent's answer turns on whether the study separates the two",
                          need: "whether the study separates policy from allocation",
                          uncertainty: 4, relevance: 5)

    kid = conn[:frontier_entries].where(quest_id: @quest_id, need: "whether the study separates policy from allocation").first
    refute_nil kid
    assert_equal root[:id], kid[:parent_id], "the child hangs off the parent question"
    assert_equal "refinement", kid[:expansion_kind]
    # I56 §S7.2c: the stance's setter is the SESSION'S DRIVER on both edge
    # shapes — this rig drives the operator's door, so the operator's own
    # promotion records `operator` (an agent session records `model`).
    assert_equal "operator", kid[:expansion_set_by]
    assert_equal "the parent's answer turns on whether the study separates the two", kid[:expansion_reason]
    assert_nil kid[:chapter_id], "a descent stores NO chapter — it inherits by the walk"

    position = @tree.position(entry_id: kid[:id])
    assert_equal 2, position[:depth]
    assert_equal root[:root_chapter_id], position[:root_chapter_id], "the branch's chapter, inherited"
    assert_includes answer, "Q#{position[:question_seq]}", "the reply names the new question"
    assert_includes answer, "refinement of Q#{root[:question_seq]}"
    assert_includes answer, "depth 2"
    assert_includes answer, "inherited"
  end

  def test_a_rival_descent_is_legal_at_every_theta
    chapter_id = chapter
    %w[depth balanced breadth].each_with_index do |theta, i|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      root = plant(need: "a #{theta} root", opened_at: Time.now - 500 + i, chapter_id: chapter_id)
      execute_tool(@tool, parent: "Q#{root[:question_seq]}", expansion: "rival",
                    reason: "a rival line is owed wherever the premise is contested",
                    need: "the study that reports the opposite result at #{theta}",
                    uncertainty: 5, relevance: 4)
      kid = conn[:frontier_entries].where(quest_id: @quest_id,
                                          need: "the study that reports the opposite result at #{theta}").first
      refute_nil kid, "a rival descent lands at theta=#{theta} (no code path reads theta to permit it)"
      assert_equal "rival", kid[:expansion_kind]
    end
  end

  def test_a_claim_less_root_question_needs_only_an_anchor_and_renders_q
    chapter(position: 1, title: "the chapter it stands beside")
    answer = execute_tool(@tool, chapter_position: 1, need: "the chapter's own scope question",
                          uncertainty: 3, relevance: 3)

    entry = conn[:frontier_entries].where(quest_id: @quest_id,
                                          need: "the chapter's own scope question").first
    assert_nil entry[:claim_id], "no claim is required (the DDL's nullable claim_id)"
    position = @tree.position(entry_id: entry[:id])
    assert_includes answer, "Q#{position[:question_seq]}", "the reply names the alias, not a K"
    refute_match(/K\d/, answer, "a claim-less question renders no K at all")
    assert_includes answer, "root"
    assert_includes answer, "beside ch.1 \"the chapter it stands beside\""
  end

  def test_no_anchor_refuses_and_writes_nothing
    before = rows
    assert_refusal("frontier_add", "no-anchor",
                   slots: {aliases: "claim=<K-alias>, parent=<Q-alias>, chapter_position=<N>"},
                   planted: ["claim=<K-alias>", "parent=<Q-alias>", "chapter_position=<N>"]) do
      execute_tool(@tool, need: "a question anchored to nothing", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows, "nothing is written"
  end

  def test_an_unknown_parent_alias_refuses_and_writes_nothing
    before = rows
    assert_refusal("frontier_add", "unknown-question", slots: {id: "Q42"}, planted: ["Q42"]) do
      execute_tool(@tool, parent: "Q42", expansion: "aspect", reason: "why",
                    need: "a child of nothing", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows
  end

  def test_a_closed_parent_refuses_and_writes_nothing
    root = plant(need: "a closed root", state: "closed")
    before = rows
    assert_refusal("frontier_add", "parent-closed",
                   slots: {alias: "Q#{root[:question_seq]}", state: "closed"},
                   planted: ["Q#{root[:question_seq]}", "closed"]) do
      execute_tool(@tool, parent: "Q#{root[:question_seq]}", expansion: "aspect", reason: "why",
                    need: "a child of a closed question", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows
  end

  def test_an_unknown_stance_refuses_and_writes_nothing
    root = plant(need: "a root")
    before = rows
    assert_refusal("frontier_add", "expansion-unknown",
                   slots: {got: "variation", takes: "aspect | refinement | rival"},
                   planted: ["variation", "aspect | refinement | rival"]) do
      execute_tool(@tool, parent: "Q#{root[:question_seq]}", expansion: "variation", reason: "why",
                    need: "an unknown stance", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows
  end

  def test_a_descent_with_no_reason_refuses_and_writes_nothing
    root = plant(need: "a root")
    before = rows
    assert_refusal("frontier_add", "expansion-reason-required",
                   slots: {alias: "Q#{root[:question_seq]}"},
                   planted: ["Q#{root[:question_seq]}"]) do
      execute_tool(@tool, parent: "Q#{root[:question_seq]}", expansion: "aspect",
                    need: "a descent with no why", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows
  end

  def test_a_blank_reason_refuses_and_writes_nothing
    root = plant(need: "a root")
    before = rows
    assert_refusal("frontier_add", "expansion-reason-required",
                   slots: {alias: "Q#{root[:question_seq]}"},
                   planted: ["Q#{root[:question_seq]}"]) do
      execute_tool(@tool, parent: "Q#{root[:question_seq]}", expansion: "aspect", reason: "   ",
                    need: "a descent with a blank why", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows
  end

  def test_a_parent_and_a_chapter_together_refuse
    chapter
    root = plant(need: "a root")
    before = rows
    assert_refusal("frontier_add", "parent-and-chapter",
                   slots: {alias: "Q#{root[:question_seq]}", chapter: "1"},
                   planted: ["Q#{root[:question_seq]}", "1"]) do
      execute_tool(@tool, parent: "Q#{root[:question_seq]}", expansion: "aspect", reason: "why",
                    chapter_position: 1, need: "both parents", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows, "a question has exactly one tree position"
  end
end

Minitest.after_run { puts "QUESTION_POSE_OK" }
