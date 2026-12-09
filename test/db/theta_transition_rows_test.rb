# frozen_string_literal: true

require_relative "../test_helper"

# THE FROZEN 88-ROW TABLE (I57 `build-yields-to-owed`; Spec §S1, BRIEF §4
# "What ends a quest", §6 L3/L4/L5/L6/L15; AC6). `config/db/seeds/transitions.tsv`
# is the law — the loader is a delete+insert, so the FILE is what the runner
# reads. This file proves the table row by row against the iteration base
# `280d3df` (I56's tip):
#
#   74 KEPT rows byte-identical (all six cells untouched);
#    3 RE-GUARDED rows (the three decompose θ hand-offs gain
#      `AND v_<band>_queue > 0` — target and exit unchanged; the landed
#      evidence stays as a byte prefix);
#   11 NEW rows (each band's build-return directly below its churn divert —
#      survey: below its last hand-off — above `staged-wait`; the three
#      θ-free owed-band rows and churn's map-promote in the decompose block;
#      the three decompose termini in I56's §S1.2 form);
#    0 DELETED rows (nothing is deleted — the two loop rows move below the
#      hand-offs, byte-identical);
#
# = 88 rows: specifics 1..80, wildcards 81..88. Rows 52–80 and the wildcards
# (the decompose budget checkpoint, the shadowed decompose block, the retired
# kinds, synthesis/verification/remediate, the any-* block) are byte-identical
# and the walker proves the shadowed block unreachable (§S3.6). Every new or
# re-guarded row cites the law it serves — `BRIEF §6 L3`, the finding by its
# file, and `I57 build-yields-to-owed` — and NO changed row carries a zeros
# clause.
class ThetaTransitionRowsTest < Minitest::Test
  BASE_SHA = "280d3df"

  # base ordinal → live ordinal, for the 74 byte-identical rows. The shift:
  # +1 below base ordinal 7 (settle's build-return), +2 below 15, +3 below
  # 23, +4 below 31 (one new row per closed band block), then the decompose
  # hand-offs sit ABOVE the loop rows (base 36–37 → live 47–48) and +11 from
  # base ordinal 41 up (four build-returns + three re-guarded in place +
  # three θ-free + one map-promote + three termini below the loop rows).
  # I64 section-review re-aim: the seven accept-loop rows join at live
  # ordinals 72–78 (immediately above the landed synthesis row), so base
  # ordinals ≥ 61 (the landed synthesis/verification block and upward) move
  # from +11 to +18. I65 ladder-assembly §G6 re-aim: the seven ladder rows
  # join at live ordinals 79–85 (the §S3 seven), so base ordinals ≥ 61 move
  # from +18 to +25.
  KEPT = (1..7).to_a.zip(1..7).to_h
          .merge((8..15).to_a.zip(9..16).to_h)
          .merge((16..23).to_a.zip(18..25).to_h)
          .merge((24..31).to_a.zip(27..34).to_h)
          .merge((32..35).to_a.zip(36..39).to_h)
          .merge((36..37).to_a.zip(47..48).to_h)
          .merge((41..60).to_a.zip(52..71).to_h)
          .merge((61..77).to_a.zip(86..102).to_h)
          .freeze

  # live ordinal → [from, event, guard, to, exit] for the 3 re-guarded rows
  # (base ordinals 38, 39, 40 — the three decompose θ hand-offs).
  REGUARDED = {
    40 => ["decompose", "phase_complete",
           "quest_theta = balanced AND v_settle_queue > 0",
           "settle", "autonomy-handoff"],
    41 => ["decompose", "phase_complete",
           "quest_theta = depth AND v_corroborate_queue > 0",
           "corroborate", "autonomy-handoff"],
    42 => ["decompose", "phase_complete",
           "quest_theta = breadth AND v_explore_queue > 0",
           "explore", "autonomy-handoff"]
  }.freeze

  # live ordinal → [from, event, guard, to, exit] for the 11 new rows: each
  # band's build-return directly below its churn divert (survey: below its
  # last θ hand-off — it carries no divert), above `staged-wait`; the three
  # θ-free owed-band rows and churn's map-promote in the decompose block;
  # the three termini in I56's form, closing the fall-through.
  NEW = {
    8  => ["settle", "phase_complete",
           "v_settle_queue = 0 AND v_unbuilt_chapters > 0 OR v_decompose_remaining > 0",
           "decompose", "counter-exit"],
    17 => ["corroborate", "phase_complete",
           "v_corroborate_queue = 0 AND v_unbuilt_chapters > 0 OR v_decompose_remaining > 0",
           "decompose", "counter-exit"],
    26 => ["explore", "phase_complete",
           "v_explore_queue = 0 AND v_unbuilt_chapters > 0 OR v_decompose_remaining > 0",
           "decompose", "counter-exit"],
    35 => ["survey", "phase_complete",
           "v_survey_queue = 0 AND v_unbuilt_chapters > 0 OR v_decompose_remaining > 0",
           "decompose", "counter-exit"],
    43 => ["decompose", "phase_complete", "v_settle_queue > 0",
           "settle", "autonomy-handoff"],
    44 => ["decompose", "phase_complete", "v_corroborate_queue > 0",
           "corroborate", "autonomy-handoff"],
    45 => ["decompose", "phase_complete", "v_explore_queue > 0",
           "explore", "autonomy-handoff"],
    46 => ["decompose", "phase_complete", "quest_stop = churn AND v_survey_queue > 0",
           "survey", "map-promote"],
    49 => ["decompose", "phase_complete",
           "v_decompose_remaining = 0 AND v_unbuilt_chapters = 0 AND v_staged_proposals > 0",
           "paused", "staged-wait"],
    50 => ["decompose", "phase_complete",
           "v_decompose_remaining = 0 AND v_unbuilt_chapters = 0 AND quest_stop = scope-complete",
           "synthesis", "queue-drained-exit"],
    51 => ["decompose", "phase_complete",
           "v_decompose_remaining = 0 AND v_unbuilt_chapters = 0 AND quest_stop = churn AND v_survey_queue = 0",
           "synthesis", "map-empty-exit"]
  }.freeze

  # Every base row survives (0 deleted): the 74 KEPT byte-identical, the 3
  # re-guarded with from/event/to/exit unchanged (only the guard cell and the
  # evidence cell move). This pin holds the law over the TUPLES so a dropped
  # row is loud even if the KEPT map above were mis-derived.
  RETAINED_TUPLES = (1..77).to_a - [38, 39, 40].freeze

  BANDS = {"settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
           "explore" => "v_explore_queue", "survey" => "v_survey_queue"}.freeze
  # The evidence citations §S1.4 pins on every changed row.
  LOOP_FINDING = "finding-20261208T0745Z-build-loop-never-yields-to-owed-questions.md".freeze
  RADIUS_ADDENDUM = "finding-20261207T0845Z-theta-radius-is-unauditable-at-root-filings.md".freeze
  THETA_NOTE = "note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md".freeze
  PLAN = "plan-20261208T0522Z-v3-arc-3-stop-dial-pen-turn-rivals.md".freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def repo_root = File.expand_path("../..", __dir__)

  def base_rows
    @base_rows ||= `git -C #{repo_root} show #{BASE_SHA}:config/db/seeds/transitions.tsv`
                   .lines.map(&:chomp).reject(&:empty?).drop(1).map { |l| l.split("\t", -1) }
  end

  def file_rows
    @file_rows ||= File.readlines(File.join(repo_root, "config/db/seeds/transitions.tsv"), chomp: true)
                       .drop(1).reject(&:empty?).map { |l| l.split("\t", -1) }
  end

  def live_rows
    @live_rows ||= conn[:phase_transitions].order(:ordinal).to_a.map do |r|
      [r[:from_phase], r[:event], r[:guard], r[:to_phase], r[:phase_kind_exit], r[:evidence]]
    end
  end

  def tuple(row) = row[0, 5]

  # ── the count, the orders, and the file/database identity ─────────────

  def test_the_table_is_88_rows_in_file_order_in_the_file_and_in_the_database
    # I64 section-review re-aims: 88 → 95 — the seven loop rows join. I65
    # ladder-assembly §G6 re-aim: 95 → 102 — the seven ladder rows join (74
    # kept + 3 re-guarded + 11 new + 7 loop + 7 ladder = 102; the specific
    # block 87 → 94).
    assert_equal 102, file_rows.size, "config/db/seeds/transitions.tsv"
    assert_equal 102, live_rows.size, "the seeded table"
    assert_equal file_rows, live_rows, "the loader is a delete+insert — the FILE is the law"
    assert_equal (1..102).to_a, conn[:phase_transitions].order(:ordinal).select_map(:ordinal)
    assert_equal 74, KEPT.size
    assert_equal 3, REGUARDED.size
    assert_equal 11, NEW.size
    assert_equal 102, KEPT.size + REGUARDED.size + NEW.size + 7 + 7,
                 "nothing deleted — 74 kept + 3 re-guarded + 11 new + the seven loop rows + the seven ladder rows"
    assert_equal 94, live_rows.reject { |r| r[0].start_with?("any-") }.size, "the specific block" # I64: 80 → 87; I65 §G6: 87 → 94
  end

  # ── the 74 kept rows, byte-identical to the iteration base ────────────

  def test_the_74_kept_rows_are_byte_identical_to_the_base
    KEPT.each do |base_ordinal, live_ordinal|
      assert_equal base_rows[base_ordinal - 1], live_rows[live_ordinal - 1],
                   "base ordinal #{base_ordinal} → live #{live_ordinal}: all six cells untouched"
    end
  end

  # Rows 53–80 (the shadowed decompose block, the retired kinds,
  # synthesis/verification/remediate) are the Retire entry's and stay
  # byte-identical (I56 §G7 D7, re-pinned one iteration down); the walker
  # proves the shadowed block unreachable instead of re-cutting it.
  def test_the_shadowed_and_retired_blocks_are_untouched
    # I64 section-review re-aim: base 61..69 → live 79..87 (the accept-loop
    # block sits at live 72–78, immediately above the landed synthesis row).
    # I65 ladder-assembly §G6 re-aim: base 61..69 → live 86..94 (the ladder
    # block sits at live 79–85, the §S3 seven, immediately below).
    {42 => 53, 43 => 54, 44 => 55, 45 => 56,          # the shadowed decompose block
     46 => 57, 47 => 58, 48 => 59, 49 => 60, 50 => 61, 51 => 62, 52 => 63,
     53 => 64, 54 => 65, 55 => 66, 56 => 67, 57 => 68, 58 => 69, 59 => 70,
     60 => 71,                                        # the retired kinds
     61 => 86, 62 => 87, 63 => 88,                    # synthesis / verification
     64 => 89, 65 => 90, 66 => 91, 67 => 92, 68 => 93, 69 => 94}.each do |base_ordinal, live_ordinal| # the remediate returns
      assert_equal base_rows[base_ordinal - 1], live_rows[live_ordinal - 1],
                   "base ordinal #{base_ordinal} → live #{live_ordinal}: byte-identical (the Retire entry owns it)"
    end
  end

  # NOTHING is deleted (§S1.1): every base row survives — the 74 byte-
  # identical, the three re-guarded with from/event/to/exit unchanged (only
  # the guard cell and the evidence cell move).
  def test_nothing_is_deleted_every_base_row_survives
    RETAINED_TUPLES.each do |base_ordinal|
      assert_includes live_rows.map { |r| tuple(r) }, tuple(base_rows[base_ordinal - 1]),
                      "base ordinal #{base_ordinal} survives (its tuple is in the live table)"
    end
    {40 => 38, 41 => 39, 42 => 40}.each do |live_ordinal, base_ordinal|
      from, event, _guard, to, exit_kind = REGUARDED.fetch(live_ordinal)
      assert_equal [from, event, to, exit_kind], base_rows[base_ordinal - 1].values_at(0, 1, 3, 4),
                   "base ordinal #{base_ordinal}: only the guard cell moves"
      assert_equal [from, event, to, exit_kind], live_rows[live_ordinal - 1].values_at(0, 1, 3, 4),
                   "live ordinal #{live_ordinal}: target and exit unchanged"
    end
  end

  # ── the 3 re-guarded and the 12 new rows, exactly ─────────────────────

  def test_the_three_reguarded_rows_carry_exactly_their_guards
    REGUARDED.each do |ordinal, expected|
      assert_equal expected, tuple(live_rows[ordinal - 1]), "ordinal #{ordinal}"
    end
  end

  def test_the_eleven_new_rows_carry_exactly_their_guards
    NEW.each do |ordinal, expected|
      assert_equal expected, tuple(live_rows[ordinal - 1]), "ordinal #{ordinal}"
    end
  end
  # ── the ordering law §S1.2 encodes: repeat → θ hand-offs → churn divert
  #    → staged-wait → scope-complete drained → churn map-empty ──────────

  def test_every_band_block_is_repeat_handoffs_churn_divert_build_return_staged_wait_then_the_termini
    BANDS.each do |kind, queue|
      block = live_rows.each_with_index.select { |r, _| r[0] == kind && r[1] == "phase_complete" }
      first = block.first.first
      assert_equal "#{queue} > 0", first[2], "#{kind}: the repeat row leads the band"
      assert_equal "#{kind}-repeat", first[4]
      handoffs = block.select { |r, _| r[4] == "theta-band-handoff" }
      divert = block.find { |r, _| r[4] == "map-promote" }
      build_return = block.find { |r, _| r[4] == "counter-exit" }
      staged = block.find { |r, _| r[4] == "staged-wait" }
      drained = block.find { |r, _| r[4] == "queue-drained-exit" }
      map_empty = block.find { |r, _| r[4] == "map-empty-exit" }
      refute_nil build_return, "#{kind}: the build-return row"
      assert_equal ["decompose", "counter-exit"], [build_return.first[3], build_return.first[4]],
                   "#{kind}: the build-return returns to the build"
      assert_equal "#{queue} = 0 AND v_unbuilt_chapters > 0 OR v_decompose_remaining > 0",
                   build_return.first[2], "#{kind}: the build-return's guard reads Q = 0 ∧ (unbuilt ∨ unmined)"
      refute_nil staged, "#{kind}: the staged-wait"
      refute_nil drained, "#{kind}: the scope-complete drained row"
      refute_nil map_empty, "#{kind}: the churn map-empty terminus"
      if divert
        handoffs.each { |_r, i| assert_operator i, :<, divert.last, "#{kind}: a hand-off precedes the divert" }
        assert_operator divert.last, :<, build_return.last, "#{kind}: the divert precedes the build-return"
      else
        assert_empty kind == "survey" ? [] : block.select { |r, _| r[4] == "map-promote" },
                     "#{kind}: only survey — the map band itself — carries no divert"
        handoffs.each { |_r, i| assert_operator i, :<, build_return.last,
                         "#{kind}: a hand-off precedes the build-return (survey: below its last hand-off)" }
      end
      assert_operator build_return.last, :<, staged.last,
                     "#{kind}: the build-return precedes the staged-wait (a staged row blocks a terminus, never work)"
      assert_operator staged.last, :<, drained.last, "#{kind}: the staged-wait precedes the drained row"
      assert_operator drained.last, :<, map_empty.last, "#{kind}: the drained row precedes the map-empty row"
      assert_equal ["paused", "synthesis", "synthesis"],
                   [staged.first[3], drained.first[3], map_empty.first[3]]
    end
  end

  def test_the_survey_bands_map_empty_row_drops_the_tautology
    row = live_rows[37] # live ordinal 38
    assert_equal ["survey", "phase_complete", "v_survey_queue = 0 AND quest_stop = churn",
                  "synthesis", "map-empty-exit"], row[0, 5],
                 "the survey band IS the map — the second conjunct would be a tautology"
  end

  def test_each_entry_row_sits_directly_above_its_band_and_no_survey_entry_row_survives
    {"balanced" => "settle", "depth" => "corroborate", "breadth" => "explore"}.each do |theta, band|
      entry = live_rows.index do |r|
        r[0] == "briefing-init" && r[1] == "phase_complete" && r[2] == "agenda_staged AND quest_theta = #{theta}"
      end
      refute_nil entry, "#{theta}: the entry row"
      assert_equal band, live_rows[entry][3]
      assert_equal "#{band}-repeat", live_rows[entry + 1][4], "#{theta}: its band's block starts directly below"
    end
    refute live_rows.any? { |r| r[0] == "briefing-init" && r[3] == "survey" },
           "no entry row feeds the map band — survey is reached by `map-promote` (churn) alone"
  end

  def test_every_specific_row_sits_above_every_wildcard_row
    specifics, wildcards = live_rows.partition { |r| !r[0].start_with?("any-") }
    assert_equal 94, specifics.size # I64 re-aim: 80 → 87; I65 §G6 re-aim: 87 → 94 (the ladder's seven are specific rows)
    assert_equal 8, wildcards.size
    assert_equal live_rows, specifics + wildcards, "the wildcard block closes the table (95..102)"
  end

  # BRIEF §6 L3/L4 (I57's re-read of L3 — the loop is the LAST resort): every
  # row that targets a band from decompose — the three re-guarded θ hand-offs
  # and the three θ-free owed-band rows — precedes both loop rows, churn's
  # map-promote precedes them, and the loop rows precede the termini (a
  # terminus above the loop rows would end a quest over unbuilt work).
  def test_every_band_targeting_decompose_row_precedes_the_loop_rows
    decompose = live_rows.each_with_index.select { |r, _| r[0] == "decompose" && r[1] == "phase_complete" }
    handoffs = decompose.select { |r, _| r[4] == "autonomy-handoff" }
    promote = decompose.select { |r, _| r[4] == "map-promote" }
    loop_idxs = decompose.select do |r, _|
      r[4] == "counter-exit" &&
        %w[v_decompose_remaining\ >\ 0 v_unbuilt_chapters\ >\ 0].include?(r[2])
    end
    termini = decompose.select { |r, _| %w[staged-wait queue-drained-exit map-empty-exit].include?(r[4]) }
    assert_equal 6, handoffs.size, "three θ hand-offs + three θ-free owed-band rows"
    assert_equal 1, promote.size, "churn's map-promote"
    assert_equal 2, loop_idxs.size, "DR-29's unmined row + DR-31's coverage row"
    assert_equal 3, termini.size, "staged-wait → queue-drained-exit → map-empty-exit"
    handoffs.each do |_row, i|
      loop_idxs.each { |_l, j| assert_operator i, :<, j, "an owed band precedes the loop rows" }
    end
    promote.each { |_row, i| loop_idxs.each { |_l, j| assert_operator i, :<, j, "the map-promote precedes the loop rows" } }
    loop_idxs.each do |_row, i|
      termini.each { |_t, j| assert_operator i, :<, j, "the loop rows precede the termini" }
    end
    shadowed = decompose.select { |_r, i| (53..56).cover?(i + 1) }
    assert_equal 4, shadowed.size, "the shadowed block closes the phase_complete rows (53..56)"
    termini.each do |_row, i|
      shadowed.each { |_s, j| assert_operator i, :<, j, "the termini precede the shadowed block" }
    end
  end

  # ── the terminus axis and the single remaining route to quest-done ────

  def test_quest_done_is_reached_only_through_a_clean_verification
    done = live_rows.select { |r| r[3] == "quest-done" }
    assert_equal 1, done.size
    assert_equal %w[verification phase_complete verification-terminal], [done[0][0], done[0][1], done[0][4]]
    assert_empty live_rows.select { |r| r[1] == "budget_exhausted" && r[3] == "quest-done" },
                 "no budget crossing completes a quest (BRIEF §6 L14)"
  end

  def test_the_terminus_rows_read_the_stop_axis_and_no_terminus_row_names_theta
    live_rows.select { |r| r[4] == "map-promote" }.each do |row|
      assert_match(/quest_stop = churn/, row[2])
      assert_equal "survey", row[3]
    end
    live_rows.select { |r| %w[queue-drained-exit map-empty-exit].include?(r[4]) }.each do |row|
      assert_match(/quest_stop = scope-complete|quest_stop = churn/, row[2],
                   "#{row[4]}: the drained rows read the terminus axis")
      refute_match(/quest_theta/, row[2], "no terminus row names θ (BRIEF §6 L5/L6 — θ orders, stop terminates)")
    end
    live_rows.select { |r| r[4] == "staged-wait" }.each do |row|
      refute_match(/quest_stop|quest_theta/, row[2],
                   "the staged-wait blocks a TERMINUS for either stop — it reads the count, not the dial")
    end
    live_rows.select { |r| %w[synthesis quest-done paused stopped].include?(r[3]) }.each do |row|
      refute_match(/quest_theta/, row[2], "no terminus row names θ")
    end
  end

  # ── the evidence law §S1.4: every changed row declares its authority ──

  def test_every_changed_row_carries_the_three_citations
    changed = live_rows.reject { |r| base_rows.include?(r) }
    # I64 section-review re-aim: 14 → 21 — the seven loop rows join (each
    # carrying ITS entry's evidence law, the I64 §S3 prefix). I65
    # ladder-assembly §G6 re-aim: 21 → 28 — the seven ladder rows join (each
    # carrying the I65 §S3 prefix).
    assert_equal 28, changed.size, "3 re-guarded + 11 new + the seven loop rows + the seven ladder rows"
    loop_rows = changed.select { |r| r[4].start_with?("section-") }
    ladder_rows = changed.select { |r| r[5].include?("I65 ladder-assembly §S3") }
    i57_rows = changed - loop_rows - ladder_rows
    assert_equal 7, loop_rows.size, "the accept loop's rows"
    assert_equal 7, ladder_rows.size, "the accept ladder's rows"
    ladder_rows.each do |r|
      assert_includes r[5], "I65 ladder-assembly §S3 (θ note §2.7 — the accept ladder's chapter and report levels; §G4 R2)",
                      "#{r[0]} / #{r[4]}: this entry's evidence law"
      refute_match(/bare_claims|unreferenced|dual_arm_claims/, r[2],
                   "no changed row carries a zeros clause")
    end
    loop_rows.each do |r|
      assert_includes r[5], "I64 section-review §S3 (θ note §2.7 — the accept loop; §G4 R2/R3)",
                      "#{r[0]} / #{r[4]}: this entry's evidence law"
      refute_match(/bare_claims|unreferenced|dual_arm_claims/, r[2],
                   "no changed row carries a zeros clause")
    end
    i57_rows.each do |r|
      assert_includes r[5], "BRIEF §6 L3", "#{r[0]} / #{r[4]}: the law it serves"
      assert_includes r[5], LOOP_FINDING, "#{r[0]} / #{r[4]}: the finding by its file"
      assert_includes r[5], "I57 build-yields-to-owed", "#{r[0]} / #{r[4]}: this iteration"
      refute_match(/bare_claims|unreferenced|dual_arm_claims/, r[2],
                   "no changed row carries a zeros clause")
    end
  end

  # The termini (the three decompose rows included) cite the form they take;
  # the map-empty rows name the blind-spot ruling (θ note §2.2 + the plan).
  def test_the_terminus_rows_cite_the_blind_spot_ruling
    live_rows.select { |r| r[4] == "map-empty-exit" }.each do |r|
      assert_includes r[5], "BRIEF §4", "the terminus cites BRIEF §4"
      assert_includes r[5], "#{THETA_NOTE} §2.2", "the θ note's blind-spot metric"
      assert_includes r[5], PLAN, "the architect's 2026-12-08 empty-map ruling"
    end
    live_rows.select { |r| %w[staged-wait queue-drained-exit].include?(r[4]) && r[0] == "decompose" }.each do |r|
      assert_includes r[5], "BRIEF §4", "the decompose terminus cites BRIEF §4"
      assert_includes r[5], "I56 stop-dial-conformance", "the terminus cites the form's iteration"
    end
  end

  def test_the_staged_wait_rows_cite_the_addendum_and_the_disposal_law
    live_rows.select { |r| r[4] == "staged-wait" }.each do |r|
      assert_includes r[5], RADIUS_ADDENDUM, "the θ-radius finding's addendum (non-disposal)"
      assert_includes r[5], "BRIEF §6 L15", "the agent proposes, the operator disposes"
    end
  end

  def test_the_map_promote_rows_cite_the_stop_law
    live_rows.select { |r| r[4] == "map-promote" }.each do |r|
      assert_includes r[5], "BRIEF §6 L6", "the divert cites the stop law"
    end
  end

  # The three I57 re-guarded hand-offs APPEND to their landed evidence cell:
  # the landed text stays as a byte prefix and the amendment sentence names
  # L3/L4, the finding, this iteration, and the I47 band hand-offs' conjunct.
  def test_the_reguarded_handoffs_append_their_amendment_to_the_landed_evidence
    {40 => 38, 41 => 39, 42 => 40}.each do |live_ordinal, base_ordinal|
      landed = base_rows[base_ordinal - 1][5]
      live = live_rows[live_ordinal - 1][5]
      assert live.start_with?(landed),
             "ordinal #{live_ordinal}: the landed evidence stays as a byte prefix"
      amendment = live.delete_prefix(landed)
      assert_includes amendment, "BRIEF §6 L3"
      assert_includes amendment, "BRIEF §6 L4"
      assert_includes amendment, LOOP_FINDING
      assert_includes amendment, "I57 build-yields-to-owed"
      assert_match(/I47 band hand-offs' conjunct \(v_[a-z_]+_queue > 0\)/, amendment,
                   "the amendment names the I47 band hand-offs' conjunct")
    end
  end

  # ── the mode vocabulary is gone from the file ──────────────────────────

  def test_no_guard_names_a_mode
    refute File.read(File.join(repo_root, "config/db/seeds/transitions.tsv")).include?("quest_mode"),
           "the seeds carry no `quest_mode` (AC1)"
  end
end
