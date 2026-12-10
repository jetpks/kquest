# frozen_string_literal: true

require_relative "../test_helper"

# THE ROUTE'S ROW RECORD (I64 `section-review`, AC6/AC7): the seven loop rows
# are ONE block at `phase_transitions.ordinal` 72–78 (§S3's cells, byte-equal),
# immediately ABOVE the landed finisher rows (the landed 73–75 → ordinals
# 79–81, byte-identical to the base), 95 rows total; the phase-kind CHECK
# still names exactly 11 kinds (no new phase kind); the cap row is seeded at
# 3 BESIDE remediate's (R3/D6). The MECHANICAL base identity — the live table
# with the seven loop rows removed equals the frozen base's table
# BYTE-FOR-BYTE — is the `loop-rows` gate's cmp (the first differing base
# line and cell named there); this file pins the cells themselves.
class SectionReviewRowsTest < Minitest::Test
  TSV = File.expand_path("../../config/db/seeds/transitions.tsv", __dir__).freeze

  # The seven loop rows' five cells, in §S3 order (the frozen text).
  # I66 continuous-acceptance §G6 re-aim: the rows' CELLS are byte-identical;
  # their LIVE ordinals move 72–78 → 76,77,78,79,81,82,83 (the return row at
  # 80 interleaves above the recheck row, R9/§S3).
  LOOP_ORDINALS = [76, 77, 78, 79, 81, 82, 83].freeze

  LOOP_ROWS = [
    %w[verification phase_complete section_review_scope\ AND\ section_review_stale
       verification section-review-rearm],
    ["verification", "phase_complete",
     "section_review_scope AND section_review_verdict = defects AND " \
     "v_section_defect_rounds >= quest.section_review_max_rounds",
     "paused", "section-escalate"],
    ["verification", "phase_complete",
     "section_review_scope AND section_review_verdict = defects",
     "synthesis", "section-revise"],
    ["verification", "phase_complete",
     "section_review_scope AND section_review_verdict = accept",
     "verification", "section-review-return"],
    %w[synthesis phase_complete section_review_scope verification section-review-recheck],
    %w[synthesis phase_complete v_sections_to_revise\ >\ 0 synthesis section-revise-reenter],
    %w[synthesis phase_complete v_sections_to_review\ >\ 0 verification section-review-enter]
  ].freeze

  # The landed finisher rows' five cells (the base's 73rd–75th FILE lines —
  # byte-identical to the frozen base; the ordinals moved 72–74 → 79–81).
  LANDED_ROWS = [
    ["synthesis", "phase_complete",
     "bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND citation_coverage",
     "verification", "citation-coverage-exit"],
    ["verification", "phase_complete",
     "bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND verification_clean",
     "quest-done", "verification-terminal"],
    ["verification", "verification_failed", "verification_clean = false",
     "paused", "rework-pause"]
  ].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def file_rows
    lines = File.readlines(TSV, chomp: true)
    header = lines.shift&.split("\t", -1)
    assert_equal %w[from_phase event guard to_phase phase_kind_exit evidence], header,
                 "the TSV header is the landed one"
    lines.reject(&:empty?).map { |l| l.split("\t", -1).first(5) }
  end

  # The landed tests read `phase_transitions.ordinal` from 1 with the FIRST
  # data row at 1 — the seven loop rows are `ordinal` 72–78 (§G4 (d); they
  # are the table's 73rd–79th FILE lines). The first differing cell names
  # itself (E34).
  def test_the_seven_rows_carry_their_cells_at_ordinals_77_to_83
    # I66 continuous-acceptance §G6 re-aim: was …_at_ordinals_73_to_79 — the
    # seven section-loop rows join (five band entries + the return row at 80)
    # and R7's deletion absorbs one: the loop block moves 72–78 → 77–83; the
    # rows' cells are byte-identical.
    live = conn[:phase_transitions].order(:ordinal).to_a
    assert_equal 108, live.size, "88 landed rows + the seven loop rows + the seven ladder rows + the seven section-loop rows − R7's deletion (I65 §G6: 95 → 102; I66 §G6: 102 → 108)"
    assert_equal "descent-repeat", live[74][:phase_kind_exit],
                 "the row ABOVE the block is the landed descent-repeat (I66 §G6: ordinal 71 → 75)"
    assert_equal "chapter-assemble", live[83][:phase_kind_exit],
                 "the row BELOW the loop block is now the ladder block's first row (I65 §G6: the seven ladder rows sit at 79–85; I66 §G6: 84–90)"
    assert_equal "citation-coverage-exit", live[90][:phase_kind_exit],
                 "the row BELOW the ladder block is the landed citation-coverage-exit (I65 §G6: ordinal 86; I66 §G6: 91)"
    # I66 continuous-acceptance §G6 (R9/§S3): the return row joins at ordinal
    # 80 — INSIDE the landed loop block, immediately above the landed
    # section-review-recheck row — so the seven loop rows are no longer one
    # contiguous ordinal run: 76–79 then 81–83.
    assert_equal "section-review-return", live[78][:phase_kind_exit], "the landed return row stands at 79"
    assert_equal "section-loop", live[79][:phase_kind_exit], "I66's return row stands at 80, above the recheck row"
    assert_equal "section-review-recheck", live[80][:phase_kind_exit], "the landed recheck row follows at 81"
    LOOP_ORDINALS.each_with_index do |ordinal, i|
      row = live[ordinal - 1]
      refute_nil row, "the loop block's row #{i + 1} stands at ordinal #{ordinal}"
      got = [row[:from_phase], row[:event], row[:guard], row[:to_phase],
             row[:phase_kind_exit]]
      assert_equal LOOP_ROWS[i], got,
                   "the loop block's row #{i + 1} (ordinal #{ordinal}): the first differing " \
                   "cell names itself — #{LOOP_ROWS[i].zip(got).reject { |a, b| a == b }.inspect}"
    end
  end

  def test_the_landed_synthesis_and_verification_rows_are_byte_identical
    live = conn[:phase_transitions].order(:ordinal).to_a
    LANDED_ROWS.each_with_index do |cells, i|
      # I66 §G6 re-aim: ordinals 86..88 → 91..93 — the landed 72–74 shifted
      # +19 (I64's +7, I65 §G6's +7, I66 §G6's +5)
      row = live[90 + i]
      got = [row[:from_phase], row[:event], row[:guard], row[:to_phase],
             row[:phase_kind_exit]]
      assert_equal cells, got,
                   "the landed row #{i + 1} (ordinal #{91 + i}) is byte-identical: " \
                   "#{cells.zip(got).reject { |a, b| a == b }.inspect}"
    end
    assert_equal 108, live.last[:ordinal], "the last ordinal is 108 (I65 §G6: 95 → 102; I66 §G6: 102 → 108)"
    assert_equal 1, live[0][:ordinal], "the first ordinal is 1"
  end

  def test_the_file_rows_agree_with_the_seeded_table_ordinal_for_ordinal
    file = file_rows
    live = conn[:phase_transitions].order(:ordinal).to_a
    assert_equal 108, file.size # I65 §G6: 95 → 102; I66 §G6: 102 → 108
    file.each_with_index do |cells, i|
      row = live[i]
      got = [row[:from_phase], row[:event], row[:guard], row[:to_phase],
             row[:phase_kind_exit]]
      assert_equal cells, got,
                   "file line #{i + 2} vs ordinal #{i + 1}: the first differing cell — " \
                   "#{cells.zip(got).reject { |a, b| a == b }.inspect}"
    end
  end

  def test_the_phase_kind_check_still_names_eleven
    defn = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                      "WHERE conname = 'ck_phases_kind'").first.fetch(:def)
    kinds = defn.scan(/'([a-z-]+)'::text/).map(&:first)
    assert_equal 11, kinds.size, "no new phase kind — the scoped rounds are the existing kinds"
    assert_includes kinds, "synthesis"
    assert_includes kinds, "verification"
    refute_includes kinds, "section-review"
  end

  def test_the_cap_row_is_seeded_at_three_beside_the_remediate_cap
    cap = conn[:tool_config].where(key: "quest.section_review_max_rounds").first
    refute_nil cap, "the cap row exists"
    assert_equal 3, cap[:num_value]
    assert_includes cap[:provenance], "I64 section-review",
                    "the provenance names the entry (R3)"
    assert_includes cap[:provenance], "at most 3 consecutive defect rounds"
    remediate = conn[:tool_config].where(key: "quest.remediate_max_rounds").first
    refute_nil remediate, "the remediate cap row stands beside it"
    assert_equal 4, remediate[:num_value], "a different loop's number, never reused"
  end
end

Minitest.after_run { puts "SECTION_REVIEW_ROWS_OK" }
