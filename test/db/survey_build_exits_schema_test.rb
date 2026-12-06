# frozen_string_literal: true

require_relative "../test_helper"

# The I01 DR-34 schema proofs (ENTRY `library-builds-the-queue`): the LIVE
# database admits the two map-building exit labels — `survey-build` and
# `explore-build`, appended LAST after every earlier discipline — and still
# refuses an unknown one; the four seeded rows are the declared set in the
# reorder-correct order (each `= 0` build row directly below its `> 0` repeat
# row, all four above every any-* row); the migration is recorded and the
# committed dump carries the widened CHECK as its last migration row. The
# migration's honest down is proven against the migration FILE's own SQL,
# executed inside a rolled-back transaction — never a copy — on the SEEDED
# database: it removes exactly its own four rows (62 → 58), restores the
# 24-label list and never renumbers an ordinal; it REFUSES an operator-
# authored row carrying either new label (atomic); and the up re-derives the
# widened list inside the same transaction. The remediate_schema_test chassis
# (direct inserts, no ToolRig): the transition rows are config data.
class SurveyBuildExitsSchemaTest < Minitest::Test
  MIGRATION = "20261206090000_add_survey_build_and_explore_build_exits.rb"
  TRANSITION_EVIDENCE = "I01 DR-34 survey_build_exits_schema_test-minted config data"
  SEEDED_EVIDENCE = "%design-law (I01/DR-34)%"
  # The I30-era exit list (24 labels) — the widened list is exactly this,
  # byte for byte, with the two new labels appended after `remediated-return`.
  PRIOR_LABELS = %w[autonomy-handoff counter-exit mass-floor-gate mass-decay-armed
                    mass-decay-primary plateau-cut-backstop drained-exit descent-repeat
                    citation-coverage-exit verification-terminal rework-pause
                    route-to-synthesis pause-and-present stop-loud drain-entry
                    drain-repeat settle-repeat queue-drained-exit corroborate-repeat
                    explore-repeat survey-repeat budget-done graph-remediate
                    remediated-return].freeze
  NEW_LABELS = %w[survey-build explore-build].freeze
  # The four seeded rows, as (from, event, guard, to, exit) in reorder order.
  SEEDED_ROWS = [
    ["explore", "phase_complete", "v_explore_queue > 0", "explore", "explore-repeat"],
    ["explore", "phase_complete", "v_explore_queue = 0", "explore", "explore-build"],
    ["explore", "phase_cap", "phases_launched >= quest.max_phases", "paused", "pause-and-present"],
    ["survey", "phase_complete", "v_survey_queue > 0", "survey", "survey-repeat"],
    ["survey", "phase_complete", "v_survey_queue = 0", "survey", "survey-build"],
    ["survey", "phase_cap", "phases_launched >= quest.max_phases", "paused", "pause-and-present"]
  ].freeze
  SEEDED_ORDINALS = [11, 13, 16, 18].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).delete
  end

  def migration_sql(block)
    text = File.read(File.join(__dir__, "..", "..", "config", "db", "migrate", MIGRATION))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def constraint_def(name, table)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ? AND conrelid = ?::regclass",
               name, table).first.fetch(:def)
  end

  def exit_labels
    constraint_def("ck_phase_transitions_phase_kind_exit", "phase_transitions").scan(/'([a-z0-9-]+)'::text/).flatten
  end

  def seeded_rows
    conn[:phase_transitions].where(Sequel.like(:evidence, SEEDED_EVIDENCE)).order(:ordinal).to_a
  end

  def insert_transition(from:, event:, guard:, to:, exit_kind:, ordinal: 9401)
    conn[:phase_transitions].insert(
      ordinal: ordinal, from_phase: from, event: event, guard: guard, to_phase: to,
      phase_kind_exit: exit_kind, evidence: TRANSITION_EVIDENCE
    )
  end

  # ── the widened enum, and the unknown label still refused ─────────────

  def test_the_exit_enum_admits_both_new_labels_beside_every_earlier_one
    labels = exit_labels
    assert_equal 26, labels.size, "the I30-era 24 labels plus the two map-building exits"
    assert_equal PRIOR_LABELS, labels.first(24), "every earlier discipline survives, in its landed order"
    assert_equal NEW_LABELS, labels.last(2), "survey-build and explore-build appended after remediated-return"
  end

  def test_an_unknown_exit_label_is_still_refused
    err = assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "survey", event: "phase_complete", guard: "none", to: "survey",
                          exit_kind: "survey-dug")
      end
    end
    assert_match(/ck_phase_transitions_phase_kind_exit/, err.message)
    assert_equal 0, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count
  end

  # ── the four seeded rows: the declared set, in the reorder-correct order ──

  def test_the_four_seeded_rows_are_the_declared_set_in_the_reorder_correct_order
    rows = seeded_rows
    assert_equal 4, rows.size, "the two build rows and the two cap rows"
    assert_equal SEEDED_ORDINALS, rows.map { |r| r[:ordinal] }
    assert_equal SEEDED_ROWS.values_at(1, 2, 4, 5),
                 rows.map { |r| [r[:from_phase], r[:event], r[:guard], r[:to_phase], r[:phase_kind_exit]] }
    all = conn[:phase_transitions].order(:ordinal).to_a
    first_wildcard = all.index { |r| r[:from_phase].start_with?("any-") }
    refute_nil first_wildcard
    { "explore" => "v_explore_queue", "survey" => "v_survey_queue" }.each do |kind, queue|
      repeat = all.index { |r| r[:from_phase] == kind && r[:event] == "phase_complete" && r[:guard] == "#{queue} > 0" }
      build = all.index { |r| r[:from_phase] == kind && r[:event] == "phase_complete" && r[:guard] == "#{queue} = 0" }
      assert_equal repeat + 1, build, "#{kind}: the build row sits directly BELOW its repeat row"
      assert_operator build, :<, first_wildcard, "#{kind}: the build row sits ABOVE every any-* row"
    end
  end

  # ── the migration is recorded, the committed dump carries it ──────────

  def test_the_migration_is_recorded_and_the_committed_dump_carries_the_widened_check
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('#{MIGRATION}');", "the dump's last migration row"
    assert_includes dump, "'remediated-return'::text, 'survey-build'::text, 'explore-build'::text",
                    "the widened CHECK's tail, in the migration's own order"
  end

  # ── the down: 62 → 58, the 24-label list, ordinals un-renumbered ──────

  def test_the_down_removes_exactly_its_own_four_rows_and_restores_the_prior_list
    assert_equal 62, conn[:phase_transitions].count

    conn.transaction do
      conn.run(migration_sql(:down))
      remaining = conn[:phase_transitions].to_a
      assert_equal 58, remaining.size, "the four seeded map-building rows removed; every other row remains"
      assert_empty seeded_rows
      assert_equal PRIOR_LABELS, exit_labels, "the pre-migration 24-label list, byte-identically"
      expected_ordinals = (1..62).to_a - SEEDED_ORDINALS
      assert_equal expected_ordinals, remaining.map { |r| r[:ordinal] }.sort,
                   "ordinals 11, 13, 16 and 18 removed — none renumbered"
      raise Sequel::Rollback
    end
    assert_equal 62, conn[:phase_transitions].count, "rolled back — the table is whole"
  end

  # ── the down refuses an operator-authored row carrying a new label ────

  def test_the_down_refuses_to_delete_an_operator_authored_row_on_a_new_label
    insert_transition(from: "survey", event: "phase_cap", guard: "none", to: "paused",
                      exit_kind: "survey-build")

    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/survey-build\/explore-build down: transition rows carrying a map-building exit remain/,
                   err.message)
      raise Sequel::Rollback
    end

    assert_equal 1, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count, "never deleted"
    assert_equal 4, seeded_rows.size, "rolled back — the four seeded rows the DELETE had removed are whole again"
    assert_equal 26, exit_labels.size, "the narrowed CHECK never landed"
  end

  # ── the up re-derives the widened list inside the same transaction ────

  def test_the_up_re_derives_the_widened_list_inside_the_same_transaction
    conn.transaction do
      conn.run(migration_sql(:down))
      assert_equal PRIOR_LABELS, exit_labels
      assert_equal 58, conn[:phase_transitions].count
      conn.run(migration_sql(:up))
      assert_equal PRIOR_LABELS + NEW_LABELS, exit_labels, "the up re-derives the widened list"
      assert_equal 58, conn[:phase_transitions].count, "the up is DDL only — the seeds re-heal the rows"
      raise Sequel::Rollback
    end
    assert_equal 62, conn[:phase_transitions].count
    assert_equal 26, exit_labels.size
  end
end
