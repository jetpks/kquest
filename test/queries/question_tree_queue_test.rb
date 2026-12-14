# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/queries/settle_queue"
require_relative "../../lib/kquest/queries/survey_queue"
require_relative "../../lib/kquest/queries/explore_queue"
require_relative "../../lib/kquest/queries/chapter_map"
require_relative "../../lib/kquest/queries/chapter_coverage"

# THE QUEUE LAWS AGAINST A TREE (I48 `question-tree`; BRIEF §3, §5, §6
# L3/L4/L17; AC4). "Filed" is the BRANCH's chapter — DERIVED by the walk, never
# copied into the descent's row — so the tree and the queue cannot disagree:
#
#   filed ∪ unfiled = the whole open set, never overlapping;
#   a descent of a FILED question is owed; a descent of a MAP question is not;
#   explore ≤ survey; an untouched claim-less question is owed and a worked one
#   is not (its own Q alias counts as work on it).
#
# Every landed law is asserted unchanged; the tree only moves WHERE the
# chapter comes from.
class QuestionTreeQueueTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle")
    @settle = Kquest::Queries::SettleQueue.new(conn: conn)
    @survey = Kquest::Queries::SurveyQueue.new(conn: conn)
    @explore = Kquest::Queries::ExploreQueue.new(conn: conn)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def chapter(position:)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "chapter #{position}", state: "active")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def question(need:, u: 3, r: 3, at: 0, chapter_id: nil, parent_id: nil, claim_id: nil,
               state: "open", phase_id: @phase_id)
    row = {user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: u, relevance: r,
           state: state, spawned_by_phase_id: phase_id, opened_at: Time.now + at,
           parent_id: parent_id, claim_id: claim_id}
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

  # A harness audit row (the one source of truth the untouched predicate
  # reads): `seq` is the session's ordinal, `args` the call's arguments.
  def tool_call(session_id, tool, args, ok: true, at: Time.now)
    @seq = (@seq || 0) + 1
    conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                             seq: @seq, tool: tool, args: Sequel.pg_jsonb_wrap(args),
                             result: Sequel.pg_jsonb_wrap({}), ok: ok, created_at: at,
                             error_class: ok ? nil : "ENGINE-REFUSAL")
  end

  def claim(seq:)
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq,
                                text: "claim #{seq}")
  end

  def test_filed_union_unfiled_is_the_whole_open_tree_and_the_two_never_overlap
    ch = chapter(position: 1)
    root = question(need: "a filed root", u: 4, r: 5, at: -500, chapter_id: ch)
    question(need: "its descent", u: 5, r: 5, at: -400, parent_id: root)
    map_root = question(need: "a map root", u: 3, r: 4, at: -300)
    question(need: "its map descent", u: 2, r: 2, at: -200, parent_id: map_root)

    filed = @settle.list(quest_id: @quest_id, cap: 50).fetch(:needs)
    unfiled = @settle.unfiled(quest_id: @quest_id, cap: 50).fetch(:entries)

    assert_equal %w[a\ filed\ root its\ descent], filed.map { |r| r[:need] }.sort,
                 "a descent of a filed question is OWED"
    assert_equal %w[a\ map\ root its\ map\ descent], unfiled.map { |r| r[:need] }.sort,
                 "a descent of a map question is on the map"
    assert_empty filed.map { |r| r[:id] } & unfiled.map { |r| r[:id] }, "never overlapping"
    assert_equal 4, filed.size + unfiled.size, "the whole open set"
    # the derives side: the descent carries NO chapter of its own; the branch does.
    descent = filed.find { |r| r[:need] == "its descent" }
    assert_equal 2, descent[:depth]
    assert_equal ch, descent[:root_chapter_id]
  end

  def test_count_never_reads_the_unfiled_side
    ch = chapter(position: 1)
    question(need: "a filed one", u: 4, r: 5, at: -300, chapter_id: ch)
    question(need: "an unfiled one", u: 5, r: 5, at: -200)
    assert_equal 1, @settle.count(quest_id: @quest_id),
                 "the map's descent or root is never owed"
  end

  def test_needs_are_in_mass_order_inside_the_tree
    ch = chapter(position: 1)
    light = question(need: "the light root", u: 2, r: 2, at: -300, chapter_id: ch)
    question(need: "the heavy descent", u: 5, r: 5, at: -200, parent_id: light)
    assert_equal [25, 4], @settle.list(quest_id: @quest_id, cap: 50).fetch(:needs).map { |r| r[:mass] }
  end

  def test_explore_is_bounded_by_the_tree_and_never_exceeds_survey
    ch = chapter(position: 1)
    question(need: "filed untouched", at: -400, chapter_id: ch)
    question(need: "map untouched", at: -300)
    assert_equal 2, @survey.count(quest_id: @quest_id)
    assert_equal 1, @explore.count(quest_id: @quest_id), "explore ≤ survey, bounded by the branch"
  end

  def test_an_untouched_claim_less_question_is_owed_and_a_worked_one_is_not
    q = question(need: "a claim-less question", at: -400)
    assert_equal [q], @survey.entries(quest_id: @quest_id).map { |r| r[:id] },
                 "an untouched question with no claim is owed (the LEFT JOIN keeps it)"

    # A WRITE call in a LATER phase naming the question by its OWN Q alias.
    later = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                 round_no: 2)
    session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                            phase_id: later)
    alias_ref = "Q#{conn[:v_question].where(id: q).first[:question_seq]}"
    tool_call(session, "frontier_close", {"question" => alias_ref}, ok: true)
    assert_equal 0, @survey.count(quest_id: @quest_id),
                 "the question's OWN alias in a write call counts as work on it"
  end

  def test_a_read_and_a_filing_are_not_work
    q = question(need: "a claim-less question", at: -400)
    later = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "survey",
                                 round_no: 2)
    session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                            phase_id: later)
    alias_ref = "Q#{conn[:v_question].where(id: q).first[:question_seq]}"
    tool_call(session, "node_get", {"question" => alias_ref}, ok: true)
    tool_call(session, "frontier_file", {"question" => alias_ref}, ok: true)
    assert_equal 1, @survey.count(quest_id: @quest_id),
                 "a read is not work and a filing is not work (the landed carve-outs)"
  end

  def test_the_posing_rounds_own_call_is_not_work
    q = question(need: "posed and touched in its own phase", at: -400)
    session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                            phase_id: @phase_id)
    tool_call(session, "frontier_close",
              {"question" => "Q#{conn[:v_question].where(id: q).first[:question_seq]}"}, ok: false)
    assert_equal 1, @survey.count(quest_id: @quest_id),
                 "the posing phase's own calls are the pose's by-product, not work"
  end

  def test_a_chapters_map_lists_its_whole_tree
    ch = chapter(position: 2)
    root = question(need: "the root", u: 5, r: 5, at: -300, chapter_id: ch)
    question(need: "the descent", u: 4, r: 4, at: -200, parent_id: root)

    needs = Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)[:chapters].first[:on_path_needs]
    assert_equal ["the root", "the descent"], needs.map { |n| n[:need] },
                 "mass order; a descent appears under its branch's chapter"
    descent = needs.last
    assert_equal 2, descent[:depth]
    assert_equal 1, descent[:parent_seq]
    assert_equal "aspect", descent[:expansion_kind]
  end

  def test_a_chapter_worked_only_by_descent_reads_as_built
    ch = chapter(position: 1)
    root = question(need: "the root", at: -300, chapter_id: ch, state: "closed")
    question(need: "a live descent", u: 5, r: 5, at: -200, parent_id: root)

    signals = Kquest::Queries::ChapterCoverage.new(conn: conn).signals(quest_id: @quest_id)
    assert_equal 2, signals.fetch(ch)[:filed],
                 "the filed signal counts the chapter's WHOLE tree (any state: the closed root AND its live descent)"
    assert_equal 0, Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: @quest_id),
                 "so a chapter worked only by descent is not unbuilt"
  end
end

Minitest.after_run { puts "QUESTION_QUEUE_OK" }
