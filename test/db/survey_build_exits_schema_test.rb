# frozen_string_literal: true

require_relative "../test_helper"

# THE MAP-PROMOTE LAW (I01 DR-34's build-order rows, re-earned at I47
# `theta-replaces-mode`; BRIEF §6 L6, §4 "What ends a quest"). The I21-era
# law said a drained band with the budget standing was the WORK INSTRUCTION:
# `explore / survey` minted another round of themselves (`explore-build` /
# `survey-build`) and the budget was the terminus. Both of those are retired
# with the mode. What survives — and is strictly stronger — is the CHURN
# terminus: with the running band's queue drained, `stop = churn` PROMOTES
# FROM THE MAP (exit `map-promote` → `survey`) while the map is non-empty, and
# an empty map is churn's honest terminus (`synthesis`); `stop =
# scope-complete` ends the work at the report. No row carries a `*-build`
# exit any more, and the two exit labels are STILL ADMITTED by the widened
# CHECK (a CHECK is widened, never narrowed under live history — the
# migration's own law). The historical DR-34 `down` cannot be re-run over
# θ-band rows (the same loud refusal every rollback across a widening gets);
# the rollback proof for THIS lane's migration is test/db/theta_schema_test.rb.
# The remediate_schema_test chassis (direct inserts, no ToolRig): the
# transition rows are config data.
class SurveyBuildExitsSchemaTest < Minitest::Test
  DR34_MIGRATION = "20261206090000_add_survey_build_and_explore_build_exits.rb"
  TRANSITION_EVIDENCE = "I47 survey_build_exits_schema_test-minted config data"
  # The base's 26 exit labels (the widened CHECK's head, byte-identically).
  BASE_LABELS = %w[autonomy-handoff counter-exit mass-floor-gate mass-decay-armed
                   mass-decay-primary plateau-cut-backstop drained-exit descent-repeat
                   citation-coverage-exit verification-terminal rework-pause
                   route-to-synthesis pause-and-present stop-loud drain-entry
                   drain-repeat settle-repeat queue-drained-exit corroborate-repeat
                   explore-repeat survey-repeat budget-done graph-remediate
                   remediated-return survey-build explore-build].freeze
  RETIRED_LABELS = %w[survey-build explore-build].freeze
  NEW_LABELS = %w[theta-band-handoff map-promote].freeze
  # I56 `stop-dial-conformance`'s two appended labels (§S1.5) — last, after
  # I47's two, in that order.
  LANE_LABELS = %w[map-empty-exit staged-wait].freeze
  BANDS = {"settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
           "explore" => "v_explore_queue", "survey" => "v_survey_queue"}.freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).delete
  end

  def migration_sql(block, migration = DR34_MIGRATION)
    text = File.read(File.join(__dir__, "..", "..", "config", "db", "migrate", migration))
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

  def rows = @rows ||= conn[:phase_transitions].order(:ordinal).to_a

  def insert_transition(from:, event:, guard:, to:, exit_kind:, ordinal: 9401)
    conn[:phase_transitions].insert(
      ordinal: ordinal, from_phase: from, event: event, guard: guard, to_phase: to,
      phase_kind_exit: exit_kind, evidence: TRANSITION_EVIDENCE
    )
  end

  # ── the widened enum: the base's 26 labels + this iteration's two ──────

  def test_the_exit_enum_carries_the_base_labels_then_the_two_theta_labels
    labels = exit_labels
    # I64 section-review re-aim: 30 → 37 — the accept loop's seven labels append.
    # I65 ladder-assembly §G6 re-aim: 37 → 44 — the accept ladder's seven append
    # after the loop's. I66 continuous-acceptance §G6 re-aim: 44 → 45 — the ONE
    # new label `section-loop` appends last (R2; migration 49 widens the CHECK).
    assert_equal 45, labels.size,
                 "the base's 26 labels plus theta-band-handoff and map-promote plus map-empty-exit " \
                 "and staged-wait plus the seven accept-loop labels plus the seven ladder labels plus section-loop"
    assert_equal BASE_LABELS, labels.first(26), "every earlier discipline survives, in its landed order"
    assert_equal NEW_LABELS, labels[26, 2], "I47's two, in their landed order"
    assert_equal LANE_LABELS, labels[28, 2], "I56's two, in their landed place"
    assert_equal %w[section-review-rearm section-escalate section-revise section-review-return
                    section-review-recheck section-revise-reenter section-review-enter],
                 labels[30, 7], "I64's seven, in their landed place"
    assert_equal %w[chapter-assemble report-assemble chapter-next level-reopen
                    level-escalate level-redraft report-bind],
                 labels[37, 7], "I65's seven stay in their landed place (I66's label joins after)"
    assert_equal %w[section-loop], labels.last(1), "I66's ONE label appends last — a CHECK is widened, never narrowed"
    RETIRED_LABELS.each { |label| assert_includes labels, label, "#{label}: still ADMITTED (history is not pruned)" }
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

  # ── the promoted terminus: churn promotes from the map, never a build ──

  def test_every_band_has_a_map_promote_row_and_no_band_has_a_build_row
    BANDS.each do |kind, queue|
      block = rows.select { |r| r[:from_phase] == kind && r[:event] == "phase_complete" }
      promote = block.select { |r| r[:phase_kind_exit] == "map-promote" }
      if kind == "survey"
        assert_empty promote,
                     "survey: churn is already the map band — a promote to itself would loop; " \
                     "its drained row is the terminus"
        assert_empty block.select { |r| RETIRED_LABELS.include?(r[:phase_kind_exit]) },
                     "survey: no build row survives"
        next
      end
      assert_equal 1, promote.size, "#{kind}: exactly one promote row"
      promote = promote.first
      assert_equal "survey", promote[:to_phase], "#{kind}: churn promotes INTO the map band"
      assert_match(/#{queue} = 0/, promote[:guard], "#{kind}: only once the running band is drained")
      assert_match(/quest_stop = churn/, promote[:guard], "#{kind}: the terminus axis decides")
      assert_match(/v_survey_queue > 0/, promote[:guard], "#{kind}: and only while the map is non-empty")
      assert_empty block.select { |r| RETIRED_LABELS.include?(r[:phase_kind_exit]) },
                   "#{kind}: no build row survives"
    end
  end

  def test_the_drained_band_row_ends_the_work_and_sits_below_every_promote_row
    BANDS.each do |kind, queue|
      # I56 §S1.2: the drained row reads the terminus axis, and the staged-wait
      # (a staged row blocks a terminus, never work) sits directly above it.
      drained = rows.find do |r|
        r[:from_phase] == kind && r[:event] == "phase_complete" &&
          r[:guard] == "#{queue} = 0 AND quest_stop = scope-complete"
      end
      refute_nil drained, "#{kind}: the drained row"
      assert_equal ["synthesis", "queue-drained-exit"], [drained[:to_phase], drained[:phase_kind_exit]]
      promote = rows.find { |r| r[:from_phase] == kind && r[:phase_kind_exit] == "map-promote" }
      if promote
        assert_operator rows.index(promote), :<, rows.index(drained),
                        "#{kind}: the churn promote row is evaluated BEFORE the drained row"
      end
      staged = rows.find { |r| r[:from_phase] == kind && r[:phase_kind_exit] == "staged-wait" }
      refute_nil staged, "#{kind}: the staged-wait row"
      assert_operator rows.index(staged), :<, rows.index(drained),
                      "#{kind}: the staged-wait is evaluated BEFORE the drained row"
    end
  end

  def test_no_row_carries_a_retired_build_exit
    RETIRED_LABELS.each do |label|
      assert_empty rows.select { |r| r[:phase_kind_exit] == label }, "#{label}: no row carries it"
    end
  end

  # ── the migration is recorded; the dump's last row is THIS lane's ──────

  def test_the_dr34_migration_is_recorded_and_the_dump_carries_the_widened_check
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", DR34_MIGRATION).first.fetch(:n)
    assert_equal 1, n, "the DR-34 migration stays in history"
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('#{DR34_MIGRATION}'),", "no longer the dump's last row"
    assert_includes dump, "'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text, " \
                          "'survey-build'::text, 'explore-build'::text, 'theta-band-handoff'::text, " \
                          "'map-promote'::text, 'map-empty-exit'::text, 'staged-wait'::text",
                    "the widened CHECK's tail: the base's labels, I47's two, then this iteration's two"
    assert_includes dump, "('20261207120000_theta_replaces_mode.rb'),",
                    "the iteration's own migration row is in the dump (a later one follows it now)"
  end

  # ── a rollback past the widening refuses loudly ───────────────────────

  def test_a_rollback_past_the_i47_widening_refuses_loudly
    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/ck_phase_transitions_phase_kind_exit/, err.message,
                   "the narrowed 24-label CHECK cannot be re-added over θ-band rows")
      raise Sequel::Rollback
    end
    assert_equal 108, conn[:phase_transitions].count, "no row deleted — the refusal is atomic" # I64: 88 → 95; I65 §G6: 95 → 102; I66 §G6: 102 → 108
    assert_equal 45, exit_labels.size, "no DDL landed" # I64: 30 → 37; I65 §G6: 37 → 44; I66 §G6: 44 → 45
  end
end
