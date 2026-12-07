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
    design = File.read(File.expand_path("../../design/I01-core-model/artifacts/schema.sql", __dir__))
    assert_includes design, "'explore', 'survey', 'remediate')),", "the design DDL moves WITH the migration"
  end

  def test_the_seeded_rows_are_seven_and_carry_the_dr_citation
    seeded = conn[:phase_transitions].where(Sequel.like(:evidence, SEEDED_EVIDENCE)).to_a
    assert_equal 7, seeded.size, "six return rows + the route row"
    assert_equal %w[decompose descent descent-drain frontier-build synthesis verification],
                 seeded.select { |r| r[:from_phase] == "remediate" }.map { |r| r[:guard].delete_prefix("resumes_kind = ") }.sort
    route = seeded.find { |r| r[:event] == "graph_invalid" }
    assert_equal %w[any-phase graph_invalid remediate graph-remediate],
                 [route[:from_phase], route[:event], route[:to_phase], route[:phase_kind_exit]]
    assert_equal 55, route[:ordinal], "the route row leads the wildcard block, directly above the stop-loud row"
    stop = conn[:phase_transitions].where(ordinal: 56).first
    assert_equal %w[any-phase graph_invalid stopped stop-loud],
                 [stop[:from_phase], stop[:event], stop[:to_phase], stop[:phase_kind_exit]], "row 45 byte-unchanged, now ordinal 56"
  end

  def test_the_down_refuses_to_delete_a_remediate_phase
    phase("remediate")

    conn.transaction do
      conn.run(migration_sql(:down, MIGRATION_DR34)) # the rollback order: DR-34's down first
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/remediate down: 1 phase row\(s\) of kind remediate exist/, err.message)
      raise Sequel::Rollback
    end

    assert_equal 1, conn[:phases].where(quest_id: @quest_id, kind: "remediate").count, "never pruned"
    assert_equal 11, kinds.size, "no DDL ran — the refusal is atomic"
    assert_equal 62, conn[:phase_transitions].count, "no row deleted — the rollback is whole"
  end

  def test_the_down_removes_exactly_the_seven_seeded_rows_and_keeps_the_rest
    assert_equal 62, conn[:phase_transitions].count

    conn.transaction do
      conn.run(migration_sql(:down, MIGRATION_DR34)) # 62 − 4 = 58, the I30-era table
      conn.run(migration_sql(:down))
      remaining = conn[:phase_transitions].to_a
      # 62 − 4 (I01 DR-34's four map-building rows) − 7 = 51: the table as the
      # I27–I29 tree seeded it, PLUS ENTRY 4b's build budget-pause row (not
      # I30's — it survives this down)
      assert_equal 51, remaining.size, "the seven seeded I30 rows removed; every other row remains"
      assert remaining.none? { |r| r[:from_phase] == "remediate" || r[:to_phase] == "remediate" }
      # ordinals are NOT renumbered by a down (a prepare re-seeds them): the
      # stop-loud row stays at 56, byte-identical — the rows the down removed
      # are exactly ordinals 48..53 and 55, and DR-34's 11, 13, 16, 18
      assert_equal %w[any-phase graph_invalid stopped stop-loud],
                   conn[:phase_transitions].where(ordinal: 56).first.values_at(:from_phase, :event, :to_phase, :phase_kind_exit),
                   "the base wildcard block is byte-unchanged"
      expected_ordinals = (1..62).to_a - [11, 13, 16, 18] - (48..53).to_a - [55]
      assert_equal expected_ordinals, remaining.map { |r| r[:ordinal] }.sort, "ordinals 44..49 and 51 removed, none renumbered"
      raise Sequel::Rollback
    end
    assert_equal 62, conn[:phase_transitions].count, "rolled back — the table is whole"
  end

  def test_the_down_refuses_to_delete_an_operator_authored_row_on_the_new_legs
    insert_transition(from: "remediate", event: "phase_complete", guard: "resumes_kind = decompose", to: "decompose",
                      exit_kind: "remediated-return")

    conn.transaction do
      conn.run(migration_sql(:down, MIGRATION_DR34)) # the rollback order: DR-34's down first
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/not the seeded I30 rows/, err.message)
      raise Sequel::Rollback
    end
    assert_equal 1, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count
    assert_equal 7, conn[:phase_transitions].where(Sequel.like(:evidence, SEEDED_EVIDENCE)).count,
                 "rolled back — the seven seeded rows the DELETE had removed are whole again"
    assert_equal 11, kinds.size, "the narrowed CHECKs never landed"
  end

  def test_the_down_restores_the_prior_law_when_nothing_would_be_pruned_and_the_up_re_derives
    conn.transaction do
      conn.run(migration_sql(:down, MIGRATION_DR34)) # the rollback order: DR-34's down first
      conn.run(migration_sql(:down))
      assert_equal 10, kinds.size
      refute_includes kinds, "remediate"
      refute_includes constraint_def("ck_phase_transitions_phase_kind_exit", "phase_transitions"), "graph-remediate"
      refute_includes constraint_def("ck_phase_transitions_from_phase", "phase_transitions"), "'remediate'::text"
      refute_includes constraint_def("ck_phase_transitions_to_phase", "phase_transitions"), "'remediate'::text"
      # the up, re-run inside the same rolled-back transaction, re-derives the I30 law
      conn.run(migration_sql(:up))
      assert_equal 11, kinds.size
      assert_includes constraint_def("ck_phase_transitions_phase_kind_exit", "phase_transitions"), "remediated-return"
      raise Sequel::Rollback
    end
    assert_equal 11, kinds.size
    assert_equal 62, conn[:phase_transitions].count
  end
end
