# frozen_string_literal: true

require_relative "../test_helper"

# THE LADDER'S TABLE PROOF (I65 `ladder-assembly`, AC9; §S3): SEVEN rows join
# at ordinals 79–85, between the landed `section-review-enter` (78) and the
# landed `citation-coverage-exit` (86); every landed row is byte-identical
# once the seven are removed (the I64 R2 law — the identity by cmp on the
# ordinal-stripped tables against the frozen base `8bf8908`); the ONE
# migration widened ONLY `ck_phase_transitions_phase_kind_exit` (37 → 44, the
# seven appended after the landed 37) and its `down` is honest — it REFUSES
# while a ladder-labelled row stands, and restores the 37-label CHECK
# byte-exactly when none stands. The single-step law over the 102-row table
# is the walker's (`stop_dial_walker_test.rb`); this file pins the table that
# law walks: the LIVE table equals the seed file's rows, ordinals contiguous.
# I66 continuous-acceptance §G6 re-aim: the seven section-loop rows join
# (R0/R2/R9) and R7 deletes I64's θ-free explore hand-off — the ladder block
# moves 79–85 → 84–90 (the sequence unmoved), the table reads 108 rows, the
# CHECK 44 → 45 (`section-loop` appended last), and the ladder migration's
# down needs the section-loop rows gone too before the 37-label CHECK
# restores.
class LadderRowsTest < Minitest::Test
  BASE_SHA = "8bf8908"

  # I65-R20 (the driver's ruling on the judge hold's F3): the CAP row
  # PRECEDES the reopen row — first-match order makes the cap REACHABLE
  # while a verdict names a section (the landed section-escalate →
  # section-revise precedent's order). The frozen §S3 fenced block's order
  # is superseded; the successor judge rules by R20. The five route columns
  # are byte-unchanged; only the rows' places (and so the LIVE ordinals)
  # trade.
  LADDER = %w[
    chapter-assemble report-assemble chapter-next level-escalate
    level-reopen level-redraft report-bind
  ].freeze

  # The seven rows' table bytes (§S3): [from, event, guard, to, exit].
  SEVEN_ROWS = {
    "chapter-assemble" => ["synthesis", "phase_complete", "v_chapters_to_assemble > 0",
                           "verification"],
    "report-assemble" => ["synthesis", "phase_complete", "v_report_to_assemble > 0",
                          "verification"],
    "chapter-next" => ["verification", "phase_complete",
                       "section_review_level = chapter AND section_review_verdict = accept",
                       "verification"],
    "level-reopen" => ["verification", "phase_complete",
                       "section_review_level AND section_review_verdict = defects AND v_sections_to_revise > 0",
                       "synthesis"],
    "level-escalate" => ["verification", "phase_complete",
                         "section_review_level AND section_review_verdict = defects AND v_level_defect_rounds >= quest.section_review_max_rounds",
                         "paused"],
    "level-redraft" => ["verification", "phase_complete",
                        "section_review_level AND section_review_verdict = defects",
                        "synthesis"],
    "report-bind" => ["verification", "phase_complete",
                      "section_review_level = report AND section_review_verdict = accept AND v_stale_standing > 0",
                      "synthesis"]
  }.freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # The migration's constants (loaded the schema tests' way — Sequel loads
  # the file per run; the ||= constants are idempotent).
  require_relative "../../config/db/migrate/20261217090000_ladder_assembly"

  def repo_root = File.expand_path("../..", __dir__)

  def rows = @rows ||= conn[:phase_transitions].order(:ordinal).to_a

  def row_at(ordinal) = rows.find { |r| r[:ordinal] == ordinal }

  def file_rows
    @file_rows ||= File.readlines(File.join(repo_root, "config/db/seeds/transitions.tsv"),
                                  chomp: true).reject(&:empty?).drop(1).map { |l| l.split("\t", -1) }
  end

  def base_rows
    @base_rows ||= `git -C #{repo_root} show #{BASE_SHA}:config/db/seeds/transitions.tsv`
                   .lines.map(&:chomp).reject(&:empty?).drop(1).map { |l| l.split("\t", -1) }
  end

  def tuple(row) = row.values_at(:from_phase, :event, :guard, :to_phase, :phase_kind_exit)

  # ── the seven rows, their place in the table ────────────────────────

  def test_the_seven_rows_join_at_ordinals_84_to_90_between_the_landed_rows
    # I66 continuous-acceptance §G6 re-aim: was …_at_ordinals_79_to_85 — the
    # seven section-loop rows join (five band entries + the return row at 80)
    # and R7's deletion absorbs one: the ladder block moves 79–85 → 84–90,
    # I65-R20's sequence unmoved.
    assert_equal ["synthesis", "section-review-enter"], row_at(83).values_at(:from_phase, :phase_kind_exit),
                 "the landed section-review-enter row stands immediately above (I66 §G6: 78 → 83)"
    assert_equal LADDER, (84..90).map { |o| row_at(o)[:phase_kind_exit] },
                 "the ladder's seven, one per label, in R20's order (the cap row precedes the reopen row)"
    assert_equal ["synthesis", "citation-coverage-exit"], row_at(91).values_at(:from_phase, :phase_kind_exit),
                 "the landed citation-coverage-exit row stands immediately below (I66 §G6: 86 → 91)"
    assert_equal 108, rows.size, "95 → 102 (the seven join; the loop rows 72–78 unchanged); I66 §G6: 102 → 108"
    assert_equal (1..108).to_a, rows.map { |r| r[:ordinal] },
                 "the ordinals stay contiguous — the single-step law's table"
  end

  def test_the_seven_rows_bytes
    LADDER.each_with_index do |label, i|
      row = row_at(84 + i) # I66 §G6 re-aim: 79 + i → 84 + i
      assert_equal SEVEN_ROWS.fetch(label)[0, 3] + [SEVEN_ROWS.fetch(label)[3], label],
                   tuple(row), "the #{label} row's bytes (§S3)"
      assert_includes row[:evidence], "I65 ladder-assembly §S3",
                      "the #{label} row cites its provenance"
    end
  end

  # ── the identity: every landed row byte-identical once the seven go ──

  def test_every_landed_row_is_byte_identical_once_the_seven_are_removed
    # I66 continuous-acceptance §G6 re-aim (AC9's identity, one step on):
    # every landed row is byte-identical IN ORDER once the seven ladder rows
    # AND the seven section-loop rows are removed AND R7's deletion is made —
    # the base's θ-free explore hand-off (guard v_explore_queue > 0) is the
    # one deleted row (95 − 1 = 94 = 108 − 7 − 7).
    kept = file_rows.reject { |r| LADDER.include?(r[4]) || r[5].include?("I66 continuous-acceptance §S3") }
    expected = base_rows.reject { |r| r[0] == "decompose" && r[2] == "v_explore_queue > 0" && r[4] == "autonomy-handoff" }
    assert_equal expected.size, kept.size,
                 "the tip's kept rows are the base's rows minus R7's deletion, one for one (94 = 94)"
    assert_equal expected, kept,
                 "byte-identical (all six columns, in order) once the fourteen are removed and the one deletion is made — the I64 R2 law, I66 §G6"
  end

  def test_the_live_table_is_the_seed_the_walker_single_steps
    assert_equal file_rows, rows.map { |r| r.values_at(:from_phase, :event, :guard, :to_phase,
                                                       :phase_kind_exit, :evidence) },
                 "the live table is the seed file, row for row — what the walker single-steps"
  end

  # ── the label CHECK: 44, the seven appended after the landed 37 ─────

  def structure_sql
    @structure_sql ||= File.read(File.join(repo_root, "config/db/structure.sql"))
  end

  def check_labels
    @check_labels ||= structure_sql[/CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK[^\n]*/]
                      .scan(/'([a-z-]+)'::text/).flatten
  end

  def test_the_label_check_admits_exactly_45_labels_with_the_eight_appended
    # I66 continuous-acceptance §G6 re-aim: was …_44_labels_with_the_seven_appended —
    # the ONE new label `section-loop` appends after the ladder's seven (R2;
    # migration 49): 37 → 44 → 45.
    assert_equal 45, check_labels.size, "37 → 44 (I65's ONE CHECK-widening migration, R2); I66 §G6: 44 → 45"
    assert_equal KquestLadderAssembly::PRE_LADDER_EXIT_LABELS, check_labels.first(37),
                 "the landed 37 in their landed order"
    # I65-R20 re-aim: the CHECK is a WHITELIST — its label byte order is the
    # migration's own frozen list (the §S3 order at freeze time), NOT the
    # route order; R20 re-orders the ROUTES (the live ordinals), never the
    # CHECK's bytes (no migration byte moves, the structure.sql fixed point
    # holds). The whitelist still admits exactly the ladder's seven labels.
    check_ladder = KquestLadderAssembly::LADDER_EXIT_LABELS
    assert_equal check_ladder, check_labels[37, 7],
                 "the ladder labels appended LAST in the migration's own byte order (I64's proofs read last(7); I66's label joins after)"
    assert_equal LADDER.sort, check_ladder.sort,
                 "the whitelist admits exactly the ladder's seven labels — the route order (LADDER, R20) " \
                 "and the CHECK's byte order are two laws"
    assert_equal %w[section-loop], check_labels.last(1),
                 "I66's ONE label appends last (R2; the whitelist byte order is the migration's own)"
    assert_equal KquestLadderAssembly::PRE_LADDER_EXIT_LABELS + check_ladder + %w[section-loop], check_labels,
                 "the CHECK is the migrations' own list, byte-for-byte (I65's then I66's append)"
  end

  # ── the migration's honest down ─────────────────────────────────────

  def test_the_migration_down_refuses_while_a_ladder_labelled_row_stands
    labelled = rows.count { |r| LADDER.include?(r[:phase_kind_exit]) }
    assert_equal 7, labelled, "the live table carries the seven ladder-labelled rows"

    err = assert_raises(Sequel::DatabaseError) { conn.run(KquestLadderAssembly::EXIT_CHECK_DOWN_REFUSAL) }
    assert_includes err.message.to_s, "LADDER-ASSEMBLY-DOWN-REFUSED",
                    "the refusal names itself and the count"
    assert_includes err.message.to_s, "7 transition row(s)",
                    "the refusal carries the labelled count"
  end

  def test_the_migration_down_restores_the_37_label_check_when_no_ladder_row_stands
    conn.transaction(savepoint: true) do
      # I66 continuous-acceptance §G6 re-aim: the section-loop rows also stand
      # on the live table and the 37-label CHECK does not admit their label —
      # the restore deletes the ladder's seven AND the section-loop seven.
      conn[:phase_transitions].where(phase_kind_exit: LADDER + %w[section-loop]).delete
      conn.run(KquestLadderAssembly::EXIT_CHECK_DOWN_REFUSAL) # passes: none labelled
      conn.run(KquestLadderAssembly::EXIT_CHECK_DOWN)
      # the restored CHECK refuses a ladder label (savepointed: the failed
      # statement must not poison the surrounding transaction) …
      err = assert_raises(Sequel::DatabaseError) do
        conn.transaction(savepoint: true) do
          conn.run("INSERT INTO phase_transitions (from_phase, event, guard, to_phase, phase_kind_exit, evidence, ordinal)
                    VALUES ('synthesis', 'phase_complete', 'x', 'verification', 'chapter-assemble', 'probe', 999)")
        end
      end
      assert_includes err.message.to_s, "ck_phase_transitions_phase_kind_exit",
                      "the restored CHECK rejects the ladder label"
      # … and admits a landed label (the CHECK is narrowed, not broken)
      conn.transaction(savepoint: true) do
        conn.run("INSERT INTO phase_transitions (from_phase, event, guard, to_phase, phase_kind_exit, evidence, ordinal)
                  VALUES ('synthesis', 'phase_complete', 'x', 'verification', 'pause-and-present', 'probe', 999)")
        conn[:phase_transitions].where(ordinal: 999).delete
      end
      raise Sequel::Rollback
    end
    assert_equal 108, conn[:phase_transitions].count,
                 "the probe leaves the table as it found it (I66 §G6: 102 → 108)"
  end
end
