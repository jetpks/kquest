# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../../lib/kquest/queries/settle_queue"

# The I19 `settle` schema proofs (quest restructure stage 2, AC2): the LIVE
# database carries the widened vocabularies — `ck_phases_kind` (seven kinds,
# 'settle' last, 'mining' still refused), the three `phase_transitions` CHECKs
# (the settle rows' legs admitted, unknown legs/labels refused), and
# `quests.mode` (default 'report', the four questions admitted, everything
# else and NULL refused) — plus the derived queue's ONE reader: SettleQueue
# counts open needs FILED BESIDE a chapter and claims under ACTIVE chapters
# that neither terminate nor close by derivation (a claim owed by two
# chapters counts once, lists twice; a retired chapter owes nothing). The
# chapters_schema_test chassis: OrchestratorFixtures tenancy, direct inserts,
# NO ToolRig. All keyless (the inserted transition rows are config data —
# deleted in teardown, the seeds re-heal).
class SettleKindSchemaTest < Minitest::Test
  TRANSITION_EVIDENCE = "I19 settle_kind_schema_test-minted config data"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).delete
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── fixtures ──────────────────────────────────────────────────────────

  def other_quest
    @other_quest ||= OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                                     topic: "the second question")
  end

  def chapter(quest_id: @quest_id, position: 1, title: "the chapter", state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: quest_id, position: position).first[:id]
  end

  def claim(quest_id: @quest_id, seq:, text: nil)
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: quest_id,
                                seq: seq, text: text || "a fixture claim #{seq}")
  end

  def settle_phase(state: "pending")
    @spawn_phase ||= conn[:phases].insert(user_id: @user_id, quest_id: @quest_id,
                                          kind: "settle", round_no: 1, state: state)
  end

  def frontier(claim_id, chapter_id: nil, state: "open", need: "an owed question")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                   claim_id: claim_id, need: need,
                                   uncertainty: 3, relevance: 3, state: state,
                                   spawned_by_phase_id: settle_phase,
                                   chapter_id: chapter_id,
                                   chapter_set_by: chapter_id ? "operator" : nil)
  end

  def link(claim_id, chapter_id, quest_id: @quest_id, role: "supporting")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: quest_id,
                                 chapter_id: chapter_id, claim_id: claim_id, role: role)
  end

  def queue
    Kquest::Queries::SettleQueue.new(conn: conn)
  end

  def insert_transition(from:, event:, guard:, to:, exit_kind:)
    @ordinal ||= 9001
    conn[:phase_transitions].insert(
      ordinal: (@ordinal += 1),
      from_phase: from, event: event, guard: guard, to_phase: to,
      phase_kind_exit: exit_kind, evidence: TRANSITION_EVIDENCE
    )
  end

  # ── the kind vocabulary ───────────────────────────────────────────────

  def test_ck_phases_kind_admits_settle_and_still_refuses_mining
    id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                              round_no: 1, state: "pending")
    assert_equal "settle", conn[:phases].where(id: id).first[:kind]
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "mining",
                             round_no: 2, state: "pending")
      end
    end
  end

  # ── the three transition CHECKs ───────────────────────────────────────

  def test_the_transition_checks_admit_the_settle_rows
    insert_transition(from: "briefing-init", event: "phase_complete",
                      guard: "agenda_staged AND quest_mode = report", to: "settle",
                      exit_kind: "autonomy-handoff")
    insert_transition(from: "settle", event: "phase_complete",
                      guard: "v_settle_queue > 0", to: "settle",
                      exit_kind: "settle-repeat")
    insert_transition(from: "settle", event: "phase_complete",
                      guard: "v_settle_queue = 0", to: "synthesis",
                      exit_kind: "queue-drained-exit")
    assert_equal 3, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count
  end

  def test_the_transition_checks_refuse_unknown_legs_and_labels
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "no-such-phase", event: "phase_complete", guard: "none",
                          to: "settle", exit_kind: "settle-repeat")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "settle", event: "phase_complete", guard: "none",
                          to: "no-such-phase", exit_kind: "queue-drained-exit")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "settle", event: "phase_complete", guard: "v_settle_queue = 0",
                          to: "synthesis", exit_kind: "settle-repeat-x")
      end
    end
    assert_empty conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).to_a
  end

  # ── the quest's question ──────────────────────────────────────────────

  def test_quests_mode_defaults_to_report
    assert_equal "report", conn[:quests].where(id: @quest_id).first[:mode]
  end

  def test_quests_mode_admits_the_four_questions
    %w[depth breadth library report].each do |mode|
      conn[:quests].where(id: @quest_id).update(mode: mode)
      assert_equal mode, conn[:quests].where(id: @quest_id).first[:mode]
    end
  end

  def test_the_mode_constraint_is_named_ck_quests_mode
    name = conn.fetch("SELECT conname FROM pg_constraint WHERE conrelid = 'quests'::regclass " \
                      "AND pg_get_constraintdef(oid) LIKE '%mode = ANY%'").first&.fetch(:conname)
    assert_equal "ck_quests_mode", name, "the column's CHECK is the named constraint (I01 DR-24)"
  end

  def test_quests_mode_refuses_an_unknown_word_and_null
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:quests].where(id: @quest_id).update(mode: "fast") }
    end
    assert_raises(Sequel::NotNullConstraintViolation) do
      conn.transaction { conn[:quests].where(id: @quest_id).update(mode: nil) }
    end
    assert_equal "report", conn[:quests].where(id: @quest_id).first[:mode]
  end

  # ── the derived queue's needs side ────────────────────────────────────

  def test_an_open_need_counts_only_when_filed_beside_a_chapter
    c = claim(seq: 1)
    assert_equal 0, queue.count(quest_id: @quest_id), "unfiled = the map, not the queue"
    frontier(c, chapter_id: chapter)
    assert_equal 1, queue.count(quest_id: @quest_id)
  end

  def test_a_closed_need_beside_a_chapter_owes_nothing
    c = claim(seq: 1)
    frontier(c, chapter_id: chapter)
    conn[:frontier_entries].where(quest_id: @quest_id).update(state: "closed",
                                                              closed_at: Time.now,
                                                              closure_type: "fetch")
    assert_equal 0, queue.count(quest_id: @quest_id)
  end

  # ── the derived queue's claims side ───────────────────────────────────

  def test_a_claim_owed_by_two_chapters_counts_once_and_lists_twice
    c = claim(seq: 2, text: "one claim, two questions")
    link(c, chapter(position: 1), role: "intended")
    link(c, chapter(position: 2))
    assert_equal 1, queue.count(quest_id: @quest_id), "the count is the DISTINCT claims"
    listed = queue.list(quest_id: @quest_id, cap: 10).fetch(:claims)
    assert_equal 2, listed.size, "the listing is question-relative — one row per chapter"
  end

  def test_a_terminated_claim_owes_nothing
    c = claim(seq: 3)
    link(c, chapter(position: 1))
    conn[:claims].where(id: c).update(terminal_type: "residual-uncertainty",
                                      terminal_basis: "the primary refused retrieval")
    assert_equal 0, queue.count(quest_id: @quest_id)
  end

  def test_a_claim_under_a_retired_chapter_owes_nothing
    c = claim(seq: 4)
    link(c, chapter(position: 1, state: "retired", title: "the retired chapter"))
    assert_equal 0, queue.count(quest_id: @quest_id),
                 "a retired chapter's question is not being asked — the map shows it, nobody owes it"
  end

  def test_a_foreign_quest_owes_this_quest_nothing
    foreign_claim = claim(quest_id: other_quest, seq: 1)
    foreign_chapter = chapter(quest_id: other_quest, position: 1, title: "not yours")
    link(foreign_claim, foreign_chapter, quest_id: other_quest)
    assert_equal 0, queue.count(quest_id: @quest_id),
                 "the queue is quest-scoped — another quest's corpus is never owed here"
    assert_equal 1, queue.count(quest_id: other_quest)
  end

  # ── the listing ───────────────────────────────────────────────────────

  def test_list_caps_each_side_with_the_honest_overflow
    frontier(claim(seq: 10, text: "the first need's claim"),
             chapter_id: chapter(position: 1, title: "first"), need: "the first need")
    frontier(claim(seq: 11, text: "the second need's claim"),
             chapter_id: chapter(position: 2, title: "second"), need: "the second need")
    listing = queue.list(quest_id: @quest_id, cap: 1)
    assert_equal 2, listing.fetch(:count)
    assert_equal 1, listing.fetch(:needs).size
    assert_equal 1, listing.fetch(:needs_more), "the honest (+N more), never silent truncation"
    assert_equal [], listing.fetch(:claims)
    assert_equal 0, listing.fetch(:claims_more)
  end
end
