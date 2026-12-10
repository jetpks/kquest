# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# The I30 `remediate` schema proofs (I01 DR-32): the LIVE database carries the
# eleventh kind (`remediate` — `mining` still refused) and its two transition
# legs (the return rows' `remediate` from-leg and to-leg, the route row's
# `remediate` to-leg, the labels `graph-remediate` / `remediated-return`
# admitted; unknown legs/labels refused). The migration's honest down is
# proven against the migration FILE's own SQL, executed inside a rolled-back
# transaction — never a copy — on the SEEDED database: it removes exactly its
# own seven seed rows (62 → 58 → 51, newest-first), REFUSES a `remediate` phase row (atomic),
# REFUSES an operator-authored row on the new legs, and restores the I21-era
# law when nothing would be pruned (the up re-derives the new law inside the
# same transaction). The explore_survey_schema_test chassis:
# OrchestratorFixtures tenancy, direct inserts, NO ToolRig. All keyless (the
# inserted transition rows are config data — deleted in teardown).
class RemediateSchemaTest < Minitest::Test
  TRANSITION_EVIDENCE = "I30 remediate_schema_test-minted config data"
  MIGRATION = "20261205140000_add_remediate_phase_kind.rb"
  # I01 DR-34's migration is NEWER than I30's, so the real rollback order runs
  # its down FIRST in every down case that completes: it removes its own four
  # seeded rows (62 → 58) and restores the 24-label exit list, so I30's down
  # can re-add ITS narrowed list on a SEEDED database.
  MIGRATION_DR34 = "20261206090000_add_survey_build_and_explore_build_exits.rb"
  SEEDED_EVIDENCE = "%design-law (I01/DR-32)%"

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

  def insert_transition(from:, event:, guard:, to:, exit_kind:)
    @ordinal ||= 9301
    conn[:phase_transitions].insert(
      ordinal: (@ordinal += 1),
      from_phase: from, event: event, guard: guard, to_phase: to,
      phase_kind_exit: exit_kind, evidence: TRANSITION_EVIDENCE
    )
  end

  def migration_sql(block, migration = MIGRATION)
    text = File.read(File.join(__dir__, "..", "..", "config", "db", "migrate", migration))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def constraint_def(name, table)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ? AND conrelid = ?::regclass",
               name, table).first.fetch(:def)
  end

  def kinds = constraint_def("ck_phases_kind", "phases").scan(/'([a-z0-9-]+)'::text/).flatten

  def phase(kind)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: 1)
  end

  # ── the phase kind and the transition legs ───────────────────────────

  def test_the_kind_is_admitted_and_the_catalog_has_eleven_kinds
    refute_nil phase("remediate")
    assert_raises(Sequel::CheckConstraintViolation) { conn.transaction { phase("mining") } }
    assert_equal %w[decompose frontier-build descent synthesis verification descent-drain settle corroborate
                    explore survey remediate], kinds, "remediate last — the I21 shape"
  end

  def test_the_transition_checks_admit_the_new_legs_and_refuse_unknown_ones
    insert_transition(from: "remediate", event: "phase_complete", guard: "resumes_kind = decompose", to: "decompose",
                      exit_kind: "remediated-return")
    insert_transition(from: "any-phase", event: "graph_invalid",
                      guard: "v_remediate_streak < quest.remediate_max_rounds", to: "remediate",
                      exit_kind: "graph-remediate")
    insert_transition(from: "remediate", event: "phase_complete", guard: "resumes_kind = descent-drain",
                      to: "descent-drain", exit_kind: "remediated-return")
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "remediate", event: "phase_complete", guard: "none", to: "repair",
                          exit_kind: "remediated-return")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "remediate", event: "phase_complete", guard: "none", to: "decompose",
                          exit_kind: "remediated")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "repair", event: "graph_invalid", guard: "none", to: "remediate",
                          exit_kind: "graph-remediate")
      end
    end
    assert_equal 3, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count
  end

  # ── the migration is recorded, its down is honest on a SEEDED database ──

  def test_the_migration_is_recorded_and_the_committed_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('#{MIGRATION}'),", "no longer the dump's last row since I01 DR-34's migration (20261206090000)"
    assert_includes dump, "'explore'::text, 'survey'::text, 'remediate'::text]))"
    assert_includes dump, "'graph-remediate'::text, 'remediated-return'::text"
  end

  def test_the_seeded_rows_are_seven_and_carry_the_dr_citation
    seeded = conn[:phase_transitions].where(Sequel.like(:evidence, SEEDED_EVIDENCE)).to_a
    assert_equal 7, seeded.size, "six return rows + the route row"
    assert_equal %w[decompose descent descent-drain frontier-build synthesis verification],
                 seeded.select { |r| r[:from_phase] == "remediate" }.map { |r| r[:guard].delete_prefix("resumes_kind = ") }.sort
    route = seeded.find { |r| r[:event] == "graph_invalid" }
    assert_equal %w[any-phase graph_invalid remediate graph-remediate],
                 [route[:from_phase], route[:event], route[:to_phase], route[:phase_kind_exit]]
    # I66 continuous-acceptance §G6 re-aim: 95 → 100 — the seven section-loop
    # rows join (five band entries + the return row at 80) and R7's deletion
    # absorbs one; the wildcard block starts at 100.
    assert_equal 100, route[:ordinal], "the route row leads the wildcard block, directly above the stop-loud row" # I64: 81 → 88; I65 §G6: 88 → 95; I66 §G6: 95 → 100
    stop = conn[:phase_transitions].where(ordinal: 101).first # I64: 82 → 89; I65 §G6: 89 → 96; I66 §G6: 96 → 101
    assert_equal %w[any-phase graph_invalid stopped stop-loud],
                 [stop[:from_phase], stop[:event], stop[:to_phase], stop[:phase_kind_exit]],
                 "the stop-loud row, byte-unchanged, re-numbered by I47's 69-row table, I56's 77-row table, I57's 88-row table, I64's 95-row table, I65's 102-row table and I66's 108-row table"
  end

  # I47 `theta-replaces-mode` widened ck_phase_transitions_phase_kind_exit (28
  # labels) and seeds θ-band rows carrying the two new labels. A rollback PAST
  # that widening therefore refuses LOUDLY — the same law these down tests have
  # always asserted, one widening later: history is never pruned by a rollback,
  # so a rollback across a widening is a data decision the operator must take
  # first. The rollback proof for the migration THIS lane adds (its honest
  # `down`, restored byte-exactly and refusing on θ-band rows) lives in
  # test/db/theta_schema_test.rb.
  def test_a_rollback_past_the_i47_widening_refuses_loudly
    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down, MIGRATION_DR34)) }
      assert_match(/ck_phase_transitions_phase_kind_exit/, err.message,
                   "the narrowed CHECK cannot be re-added over θ-band rows")
      raise Sequel::Rollback
    end
    assert_equal 108, conn[:phase_transitions].count, "no row deleted — the refusal is atomic" # I64: 88 → 95; I65 §G6: 95 → 102; I66 §G6: 102 → 108
    assert_equal 11, kinds.size, "no DDL landed"
  end

end
