# frozen_string_literal: true

require_relative "../test_helper"

# THE FROZEN 69-ROW TABLE (I47 `theta-replaces-mode`; §S1.3, BRIEF §6 L3/L5/
# L6/L14; AC3/AC5/AC6/AC7). `config/db/seeds/transitions.tsv` is the law — the
# loader is a delete+insert, so the FILE is what the runner reads. This file
# proves the table row by row against the iteration base `739b10f`:
#
#   47 KEPT rows byte-identical (guard, to_phase and exit untouched);
#    8 RE-GUARDED rows (the mode conjunct becomes `quest_theta = <θ>`, or the
#      conjunct is dropped where the law is θ-free — BRIEF §6 L3);
#   14 NEW rows (the θ re-routes, the churn promote, and the drained rows that
#      replace the retired `*-build` exits);
#    7 DELETED rows (the library entry, the library hand-off, the depth
#      coverage twin, the two `*-build` rows and the two `budget-done` rows).
#
# and the ORDERING laws §S1.3 encodes. Every new or re-guarded row cites the
# amended BRIEF § it serves, and NO evidence cell repeats the retired claim
# that the mode is read once at entry (AC5).
class ThetaTransitionRowsTest < Minitest::Test
  BASE_SHA = "739b10f"

  # base ordinal → live ordinal, for the 47 byte-identical rows.
  KEPT = {
    1 => 1, 2 => 2, 4 => 4, 5 => 8, 7 => 10, 8 => 14,
    10 => 16, 13 => 21, 15 => 22, 18 => 27, 54 => 33
  }.merge((26..53).to_a.each_with_index.to_h { |base, i| [base, 34 + i] })
   .merge((55..62).to_a.each_with_index.to_h { |base, i| [base, 62 + i] })
   .freeze

  # live ordinal → [from, event, guard, to, exit] for the 8 re-guarded rows.
  REGUARDED = {
    3 => ["briefing-init", "phase_complete", "agenda_staged AND quest_theta = balanced", "settle", "autonomy-handoff"],
    9 => ["briefing-init", "phase_complete", "agenda_staged AND quest_theta = depth", "corroborate", "autonomy-handoff"],
    15 => ["briefing-init", "phase_complete", "agenda_staged AND quest_theta = breadth", "explore", "autonomy-handoff"],
    28 => ["decompose", "phase_complete", "v_decompose_remaining > 0", "decompose", "counter-exit"],
    29 => ["decompose", "phase_complete", "v_unbuilt_chapters > 0", "decompose", "counter-exit"],
    30 => ["decompose", "phase_complete", "quest_theta = balanced", "settle", "autonomy-handoff"],
    31 => ["decompose", "phase_complete", "quest_theta = depth", "corroborate", "autonomy-handoff"],
    32 => ["decompose", "phase_complete", "quest_theta = breadth", "explore", "autonomy-handoff"]
  }.freeze

  # live ordinal → [from, event, guard, to, exit] for the 14 new rows.
  NEW = {
    5 => ["settle", "phase_complete",
          "v_settle_queue = 0 AND quest_theta = depth AND v_corroborate_queue > 0",
          "corroborate", "theta-band-handoff"],
    6 => ["settle", "phase_complete",
          "v_settle_queue = 0 AND quest_theta = breadth AND v_explore_queue > 0",
          "explore", "theta-band-handoff"],
    7 => ["settle", "phase_complete",
          "v_settle_queue = 0 AND quest_stop = churn AND v_survey_queue > 0",
          "survey", "map-promote"],
    11 => ["corroborate", "phase_complete",
           "v_corroborate_queue = 0 AND quest_theta = balanced AND v_settle_queue > 0",
           "settle", "theta-band-handoff"],
    12 => ["corroborate", "phase_complete",
           "v_corroborate_queue = 0 AND quest_theta = breadth AND v_explore_queue > 0",
           "explore", "theta-band-handoff"],
    13 => ["corroborate", "phase_complete",
           "v_corroborate_queue = 0 AND quest_stop = churn AND v_survey_queue > 0",
           "survey", "map-promote"],
    17 => ["explore", "phase_complete",
           "v_explore_queue = 0 AND quest_theta = balanced AND v_settle_queue > 0",
           "settle", "theta-band-handoff"],
    18 => ["explore", "phase_complete",
           "v_explore_queue = 0 AND quest_theta = depth AND v_corroborate_queue > 0",
           "corroborate", "theta-band-handoff"],
    19 => ["explore", "phase_complete",
           "v_explore_queue = 0 AND quest_stop = churn AND v_survey_queue > 0",
           "survey", "map-promote"],
    20 => ["explore", "phase_complete", "v_explore_queue = 0", "synthesis", "queue-drained-exit"],
    23 => ["survey", "phase_complete",
           "v_survey_queue = 0 AND quest_theta = balanced AND v_settle_queue > 0",
           "settle", "theta-band-handoff"],
    24 => ["survey", "phase_complete",
           "v_survey_queue = 0 AND quest_theta = depth AND v_corroborate_queue > 0",
           "corroborate", "theta-band-handoff"],
    25 => ["survey", "phase_complete",
           "v_survey_queue = 0 AND quest_theta = breadth AND v_explore_queue > 0",
           "explore", "theta-band-handoff"],
    26 => ["survey", "phase_complete", "v_survey_queue = 0", "synthesis", "queue-drained-exit"]
  }.freeze

  DELETED_BASE_ORDINALS = [11, 12, 14, 16, 17, 22, 25].freeze
  BANDS = {"settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
           "explore" => "v_explore_queue", "survey" => "v_survey_queue"}.freeze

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

  def test_the_table_is_69_rows_in_file_order_in_the_file_and_in_the_database
    assert_equal 69, file_rows.size, "config/db/seeds/transitions.tsv"
    assert_equal 69, live_rows.size, "the seeded table"
    assert_equal file_rows, live_rows, "the loader is a delete+insert — the FILE is the law"
    assert_equal (1..69).to_a, conn[:phase_transitions].order(:ordinal).select_map(:ordinal)
    assert_equal 47, KEPT.size
    assert_equal 8, REGUARDED.size
    assert_equal 14, NEW.size
    assert_equal 7, DELETED_BASE_ORDINALS.size
    assert_equal 69, KEPT.size + REGUARDED.size + NEW.size
  end

  # ── the 47 kept rows, byte-identical to the iteration base ────────────

  def test_the_47_kept_rows_are_byte_identical_to_the_base
    KEPT.each do |base_ordinal, live_ordinal|
      assert_equal base_rows[base_ordinal - 1], live_rows[live_ordinal - 1],
                   "base ordinal #{base_ordinal} → live #{live_ordinal}: guard, to_phase, exit and evidence untouched"
    end
  end

  def test_the_seven_deleted_base_rows_are_gone
    DELETED_BASE_ORDINALS.each do |base_ordinal|
      gone = tuple(base_rows[base_ordinal - 1])
      refute_includes live_rows.map { |r| tuple(r) }, gone,
                      "base ordinal #{base_ordinal} (#{gone[0]} / #{gone[2]} → #{gone[3]}) is deleted"
    end
    refute_includes live_rows.map { |r| r[4] }, "budget-done", "the done (budget) terminus is retired"
    %w[explore-build survey-build].each do |label|
      refute_includes live_rows.map { |r| r[4] }, label, "#{label}: the build order is churn's now"
    end
  end

  # ── the 8 re-guarded and the 14 new rows, exactly ─────────────────────

  def test_the_eight_reguarded_rows_carry_exactly_their_guards
    REGUARDED.each do |ordinal, expected|
      assert_equal expected, tuple(live_rows[ordinal - 1]), "ordinal #{ordinal}"
    end
  end

  def test_the_fourteen_new_rows_carry_exactly_their_guards
    NEW.each do |ordinal, expected|
      assert_equal expected, tuple(live_rows[ordinal - 1]), "ordinal #{ordinal}"
    end
  end

  # ── the ordering laws §S1.3 encodes ───────────────────────────────────

  def test_every_band_block_is_repeat_reroutes_churn_then_drained
    BANDS.each do |kind, queue|
      block = live_rows.each_with_index.select { |r, _| r[0] == kind && r[1] == "phase_complete" }
      first = block.first.first
      assert_equal "#{queue} > 0", first[2], "#{kind}: the repeat row leads the band"
      assert_equal "#{kind}-repeat", first[4]
      reroutes = block.select { |r, _| r[4] == "theta-band-handoff" }
      promotes = block.select { |r, _| r[4] == "map-promote" }
      drained = block.select { |r, _| r[2] == "#{queue} = 0" }
      assert_equal 1, drained.size, "#{kind}: exactly one drained row"
      reroutes.each { |_r, i| assert_operator i, :<, drained.first.last, "#{kind}: a re-route precedes the drained row" }
      promotes.each { |_r, i| assert_operator i, :<, drained.first.last, "#{kind}: the churn promote precedes it" }
      assert_equal ["synthesis", "queue-drained-exit"], [drained.first.first[3], drained.first.first[4]]
    end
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
    assert_equal 61, specifics.size
    assert_equal 8, wildcards.size
    assert_equal live_rows, specifics + wildcards, "the wildcard block closes the table"
  end

  def test_the_loop_rows_sit_above_every_theta_hand_off
    loop_idxs = live_rows.each_index.select do |i|
      r = live_rows[i]
      r[0] == "decompose" && r[4] == "counter-exit" &&
        %w[v_decompose_remaining\ >\ 0 v_unbuilt_chapters\ >\ 0].include?(r[2])
    end
    handoff_idxs = live_rows.each_index.select do |i|
      live_rows[i][0] == "decompose" && live_rows[i][4] == "autonomy-handoff"
    end
    assert_equal 2, loop_idxs.size, "DR-29's unmined row + DR-31's coverage row (the depth twin merged away)"
    assert_equal 3, handoff_idxs.size, "one hand-off per admitted θ"
    loop_idxs.each { |i| handoff_idxs.each { |j| assert_operator i, :<, j, "the build loops BEFORE the hand-off" } }
  end

  # ── the terminus axis and the single remaining route to quest-done ────

  def test_quest_done_is_reached_only_through_a_clean_verification
    done = live_rows.select { |r| r[3] == "quest-done" }
    assert_equal 1, done.size
    assert_equal %w[verification phase_complete verification-terminal], [done[0][0], done[0][1], done[0][4]]
    assert_empty live_rows.select { |r| r[1] == "budget_exhausted" && r[3] == "quest-done" },
                 "no budget crossing completes a quest (BRIEF §6 L14)"
  end

  def test_every_churn_and_scope_row_guards_on_quest_stop
    promote = live_rows.select { |r| r[4] == "map-promote" }
    assert_equal 3, promote.size, "settle, corroborate and explore bands promote; survey IS the map band"
    promote.each do |row|
      assert_match(/quest_stop = churn/, row[2])
      assert_equal "survey", row[3]
    end
    live_rows.select { |r| r[4] == "queue-drained-exit" }.each do |row|
      refute_match(/quest_stop = churn/, row[2], "the drained row is the scope-complete route")
    end
  end

  # ── the mode vocabulary is gone from the file, and every new cell teaches ──

  def test_no_guard_names_a_mode
    refute File.read(File.join(repo_root, "config/db/seeds/transitions.tsv")).include?("quest_mode"),
           "the seeds carry no `quest_mode` (AC1)"
  end

  def test_every_new_or_reguarded_row_cites_the_amended_brief_and_this_iteration
    (REGUARDED.keys + NEW.keys).each do |ordinal|
      evidence = live_rows[ordinal - 1][5]
      assert_match(/BRIEF §6 L(3|5|6|14)/, evidence, "ordinal #{ordinal}: the law it serves")
      assert_includes evidence, "I47 theta-replaces-mode", "ordinal #{ordinal}: its provenance"
      refute_match(/read exactly once at entry/, evidence, "ordinal #{ordinal}: the retired claim is dead")
    end
  end
end

Minitest.after_run { puts "THETA_ROWS_OK" }
