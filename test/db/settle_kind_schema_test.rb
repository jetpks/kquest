# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../../lib/kquest/queries/settle_queue"

# The I19 `settle` schema proofs (quest restructure stage 2, AC2), re-pointed
# at the I68 cutover: the retired transition table, its three CHECKs
# and `ck_phases_kind` are GONE — the kind vocabulary and the settle rows'
# legs live in CODE (`Kquest::Routing::Vocabulary` / `RULES`), while the LIVE
# database still stores the phase kind on every `phases` row. The θ/`stop`
# trio that replaced `quests.mode` stays exactly as I47 landed it (`theta`
# default 'balanced' admitting the three postures, `stop` default
# 'scope-complete' admitting the two termini, `theta_set_by` default
# 'operator' — everything outside a CHECK, and NULL, refused) — plus the
# derived queue's ONE reader: SettleQueue
# counts open needs FILED BESIDE a chapter and claims under ACTIVE chapters
# that neither terminate nor close by derivation (a claim owed by two
# chapters counts once, lists twice; a retired chapter owes nothing). The
# chapters_schema_test chassis: OrchestratorFixtures tenancy, direct inserts,
# NO ToolRig.
class SettleKindSchemaTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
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

  # ── the kind vocabulary (the retired `ck_phases_kind` CHECK, as code) ─

  def test_the_kind_vocabulary_is_code_and_admits_settle
    assert_equal(11, Kquest::Routing::Vocabulary::PHASE_KINDS.size,
                 "no new phase kind — the scoped rounds are the existing kinds")
    assert(Kquest::Routing::Vocabulary::PHASE_KINDS.include?("settle"),
           "the settle kind is admitted (AC2)")
    refute(Kquest::Routing::Vocabulary::PHASE_KINDS.include?("mining"),
           "the retired kind stays refused")
    id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                              round_no: 1, state: "pending")
    assert_equal("settle", conn[:phases].where(id: id).first[:kind],
                 "the LIVE database still stores the kind")
  end

  # ── the settle rows' legs (the retired transition CHECKs, as code) ────

  def test_the_settle_legs_are_vocabulary
    settle_rules = Kquest::Routing::RULES.select { |r| r.from == "settle" }
    assert_equal(9, settle_rules.size,
                 "the settle band's own rows are LIVE rules of the code law")
    assert(Kquest::Routing::Vocabulary::FROM_PHASES.include?("settle"),
           "settle is a legal from-leg")
    settle_rules.each do |rule|
      assert Kquest::Routing::Vocabulary::TARGETS.include?(rule.to),
             "#{rule.name}: the target is a known leg"
      assert(Kquest::Routing::Vocabulary::EXIT_LABELS.include?(rule.exit),
             "#{rule.name}: the exit label is a known leg")
    end
    assert(Kquest::Routing::Vocabulary::EXIT_LABELS.include?("queue-drained-exit"),
           "the settle band's drained leg (settle-repeat rides repeat@settle above)")
  end

  # ── the quest's dial and terminus axis (I47; BRIEF §6 L5/L6) ─────────

  def test_the_quest_carries_the_column_defaults
    row = conn[:quests].where(id: @quest_id).first
    assert_equal "balanced", row[:theta], "the dial's default (§S3: balanced)"
    assert_equal "scope-complete", row[:stop], "the terminus axis's default"
    assert_equal "operator", row[:theta_set_by], "who set it — the default is the operator"
    assert_nil row[:theta_reason], "a default carries no why"
  end

  def test_quests_theta_admits_the_three_postures
    Kquest::Queries::Theta::THETAS.each do |theta|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      assert_equal theta, conn[:quests].where(id: @quest_id).first[:theta]
    end
  end

  def test_quests_stop_admits_the_two_termini
    Kquest::Queries::Theta::STOPS.each do |stop|
      conn[:quests].where(id: @quest_id).update(stop: stop)
      assert_equal stop, conn[:quests].where(id: @quest_id).first[:stop]
    end
  end

  def test_the_theta_checks_are_the_named_constraints
    %w[ck_quests_theta ck_quests_stop ck_quests_theta_set_by].each do |name|
      n = conn.fetch("SELECT count(*) AS n FROM pg_constraint WHERE conrelid = 'quests'::regclass " \
                     "AND conname = ?", name).first.fetch(:n)
      assert_equal 1, n, "#{name}: the column's CHECK is a NAMED constraint"
    end
    names = conn.fetch("SELECT conname FROM pg_constraint WHERE conrelid = 'quests'::regclass " \
                       "AND contype = 'c' ORDER BY conname").select_map(:conname)
    # I52 `report-identity` adds `ck_quests_handle` (§AC6): the quest's handle is
    # NOT NULL, CHECKed to `^quest-<b58:10>$` and uniquely indexed on lower().
    # The list is otherwise untouched — exactly one element is new.
    assert_equal %w[ck_quests_handle ck_quests_provenance ck_quests_provenance_pair ck_quests_spend_budget ck_quests_state
                    ck_quests_stop ck_quests_theta ck_quests_theta_set_by ck_quests_token_budget
                    ck_quests_topic_nonempty ck_quests_web_budget], names,
                 "the quests CHECK set — the retired column's CHECK is not among them (AC1)"
  end

  def test_the_theta_checks_refuse_an_unknown_word_and_null
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:quests].where(id: @quest_id).update(theta: "fast") }
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:quests].where(id: @quest_id).update(stop: "whenever") }
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:quests].where(id: @quest_id).update(theta_set_by: "nobody") }
    end
    assert_raises(Sequel::NotNullConstraintViolation) do
      conn.transaction { conn[:quests].where(id: @quest_id).update(theta: nil) }
    end
    row = conn[:quests].where(id: @quest_id).first
    assert_equal %w[balanced scope-complete operator], [row[:theta], row[:stop], row[:theta_set_by]]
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
