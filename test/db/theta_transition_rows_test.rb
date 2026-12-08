# frozen_string_literal: true

require_relative "../test_helper"

# THE FROZEN 77-ROW TABLE (I56 `stop-dial-conformance`; Spec §S1, BRIEF §4
# "What ends a quest", §6 L5/L6/L15; AC2). `config/db/seeds/transitions.tsv`
# is the law — the loader is a delete+insert, so the FILE is what the runner
# reads. This file proves the table row by row against the iteration base
# `d2a71d7`:
#
#   62 KEPT rows byte-identical (all six cells untouched);
#    3 RE-GUARDED rows (the explore/survey phase-cap checkpoints and the
#      decompose budget checkpoint gain the leading conjunct
#      `quest_stop = scope-complete AND` — target and exit unchanged);
#   12 NEW rows (each band's drained row becomes three: `staged-wait` →
#      scope-complete drained → churn map-empty, directly below the churn
#      divert — Spec §S1.2);
#    4 REPLACED base rows (the four unguarded drained rows — nothing is
#      deleted, each is replaced by three);
#
# = 77 rows: specifics 1..69, wildcards 70..77. Rows 35–53 and the remediate
# returns 60–62 (base file lines — the shadowed decompose block, the retired
# kinds, synthesis/verification/remediate) are byte-identical and the walker
# proves the shadowed block unreachable (§S3.6). Every new or re-guarded row
# cites the law it serves — `BRIEF §6 L6`, the operator's ruling by its
# finding file, and `I56 stop-dial-conformance` — and NO changed row carries
# a zeros clause.
class ThetaTransitionRowsTest < Minitest::Test
  BASE_SHA = "d2a71d7"

  # base ordinal → live ordinal, for the 62 byte-identical rows. The shift:
  # +0 below base ordinal 8 (the first drained row), +2 below 14, +4 below
  # 20, +6 below 26, +8 from base ordinal 27 up (two new rows per band
  # block, each block closed before the next begins).
  KEPT = (1..7).to_a.zip(1..7).to_h
          .merge((9..13).to_a.zip(11..15).to_h)
          .merge((15..19).to_a.zip(19..23).to_h)
          .merge((22..25).to_a.zip(28..31).to_h)
          .merge((28..32).to_a.zip(36..40).to_h)
          .merge((34..61).to_a.zip(42..69).to_h)
          .merge((62..69).to_a.zip(70..77).to_h)
          .freeze

  # live ordinal → [from, event, guard, to, exit] for the 3 re-guarded rows
  # (base file lines 22, 28, 34 — base ordinals 21, 27, 33).
  REGUARDED = {
    27 => ["explore", "phase_cap",
           "quest_stop = scope-complete AND phases_launched >= quest.max_phases",
           "paused", "pause-and-present"],
    35 => ["survey", "phase_cap",
           "quest_stop = scope-complete AND phases_launched >= quest.max_phases",
           "paused", "pause-and-present"],
    41 => ["decompose", "budget_exhausted",
           "quest_stop = scope-complete AND web_calls_used > quest.web_call_budget OR " \
           "tokens_used > quest.token_budget OR spend_used_usd > quest.spend_budget_usd",
           "paused", "pause-and-present"]
  }.freeze

  # live ordinal → [from, event, guard, to, exit] for the 12 new rows: each
  # band's drained row (base ordinals 8, 14, 20, 26) becomes three, in
  # §S1.2's order directly below the churn divert.
  NEW = {
    8  => ["settle", "phase_complete", "v_settle_queue = 0 AND v_staged_proposals > 0",
           "paused", "staged-wait"],
    9  => ["settle", "phase_complete", "v_settle_queue = 0 AND quest_stop = scope-complete",
           "synthesis", "queue-drained-exit"],
    10 => ["settle", "phase_complete",
           "v_settle_queue = 0 AND quest_stop = churn AND v_survey_queue = 0",
           "synthesis", "map-empty-exit"],
    16 => ["corroborate", "phase_complete", "v_corroborate_queue = 0 AND v_staged_proposals > 0",
           "paused", "staged-wait"],
    17 => ["corroborate", "phase_complete", "v_corroborate_queue = 0 AND quest_stop = scope-complete",
           "synthesis", "queue-drained-exit"],
    18 => ["corroborate", "phase_complete",
           "v_corroborate_queue = 0 AND quest_stop = churn AND v_survey_queue = 0",
           "synthesis", "map-empty-exit"],
    24 => ["explore", "phase_complete", "v_explore_queue = 0 AND v_staged_proposals > 0",
           "paused", "staged-wait"],
    25 => ["explore", "phase_complete", "v_explore_queue = 0 AND quest_stop = scope-complete",
           "synthesis", "queue-drained-exit"],
    26 => ["explore", "phase_complete",
           "v_explore_queue = 0 AND quest_stop = churn AND v_survey_queue = 0",
           "synthesis", "map-empty-exit"],
    32 => ["survey", "phase_complete", "v_survey_queue = 0 AND v_staged_proposals > 0",
           "paused", "staged-wait"],
    33 => ["survey", "phase_complete", "v_survey_queue = 0 AND quest_stop = scope-complete",
           "synthesis", "queue-drained-exit"],
    34 => ["survey", "phase_complete", "v_survey_queue = 0 AND quest_stop = churn",
           "synthesis", "map-empty-exit"]
  }.freeze

  # base ordinal → the replaced drained row's [from, guard, to, exit].
  REPLACED = {
    8  => ["settle", "v_settle_queue = 0", "synthesis", "queue-drained-exit"],
    14 => ["corroborate", "v_corroborate_queue = 0", "synthesis", "queue-drained-exit"],
    20 => ["explore", "v_explore_queue = 0", "synthesis", "queue-drained-exit"],
    26 => ["survey", "v_survey_queue = 0", "synthesis", "queue-drained-exit"]
  }.freeze

  BANDS = {"settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
           "explore" => "v_explore_queue", "survey" => "v_survey_queue"}.freeze
  # The evidence citations §S1.4 pins on every changed row.
  CHURN_FINDING = "finding-20261207T0605Z-churn-at-balanced-theta.md".freeze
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

  def test_the_table_is_77_rows_in_file_order_in_the_file_and_in_the_database
    assert_equal 77, file_rows.size, "config/db/seeds/transitions.tsv"
    assert_equal 77, live_rows.size, "the seeded table"
    assert_equal file_rows, live_rows, "the loader is a delete+insert — the FILE is the law"
    assert_equal (1..77).to_a, conn[:phase_transitions].order(:ordinal).select_map(:ordinal)
    assert_equal 62, KEPT.size
    assert_equal 3, REGUARDED.size
    assert_equal 12, NEW.size
    assert_equal 4, REPLACED.size
    assert_equal 77, KEPT.size + REGUARDED.size + NEW.size
    assert_equal 69, live_rows.reject { |r| r[0].start_with?("any-") }.size, "the specific block"
  end

  # ── the 62 kept rows, byte-identical to the iteration base ────────────

  def test_the_62_kept_rows_are_byte_identical_to_the_base
    KEPT.each do |base_ordinal, live_ordinal|
      assert_equal base_rows[base_ordinal - 1], live_rows[live_ordinal - 1],
                   "base ordinal #{base_ordinal} → live #{live_ordinal}: all six cells untouched"
    end
  end

  # Rows 35–53 and the remediate returns 60–62 are the Retire entry's and
  # stay byte-identical (§G7 D7); the walker proves the shadowed block
  # unreachable instead of re-cutting it.
  def test_the_shadowed_and_retired_blocks_are_untouched
    {34 => 42, 35 => 43, 36 => 44, 37 => 45,          # the shadowed decompose block
     38 => 46, 39 => 47, 40 => 48, 41 => 49, 42 => 50, 43 => 51, 44 => 52,
     45 => 53, 46 => 54, 47 => 55, 48 => 56, 49 => 57, 50 => 58, 51 => 59,
     52 => 60, 53 => 61,                              # the retired kinds
     58 => 66, 59 => 67, 60 => 68}.each do |base_ordinal, live_ordinal| # the remediate returns
      assert_equal base_rows[base_ordinal - 1], live_rows[live_ordinal - 1],
                   "base ordinal #{base_ordinal} → live #{live_ordinal}: byte-identical (the Retire entry owns it)"
    end
  end

  def test_the_four_replaced_drained_rows_are_gone_and_nothing_is_deleted
    REPLACED.each do |base_ordinal, (from, guard, to, exit_kind)|
      gone = base_rows[base_ordinal - 1]
      assert_equal [from, guard, to, exit_kind], gone.values_at(0, 2, 3, 4),
                   "base ordinal #{base_ordinal} is the drained row this lane replaces"
      gone = tuple(gone)
      refute_includes live_rows.map { |r| tuple(r) }, gone,
                      "the unguarded drained row is gone — every band's drain is the three rows of §S1.2"
    end
    refute_includes live_rows.map { |r| r[4] }, "budget-done", "the done (budget) terminus is retired"
    %w[explore-build survey-build].each do |label|
      refute_includes live_rows.map { |r| r[4] }, label, "#{label}: the build order is churn's now"
    end
  end

  # ── the 3 re-guarded and the 12 new rows, exactly ─────────────────────

  def test_the_three_reguarded_rows_carry_exactly_their_guards
    REGUARDED.each do |ordinal, expected|
      assert_equal expected, tuple(live_rows[ordinal - 1]), "ordinal #{ordinal}"
    end
  end

  def test_the_twelve_new_rows_carry_exactly_their_guards
    NEW.each do |ordinal, expected|
      assert_equal expected, tuple(live_rows[ordinal - 1]), "ordinal #{ordinal}"
    end
  end

  # ── the ordering law §S1.2 encodes: repeat → θ hand-offs → churn divert
  #    → staged-wait → scope-complete drained → churn map-empty ──────────

  def test_every_band_block_is_repeat_reroutes_churn_divert_staged_wait_then_the_termini
    BANDS.each do |kind, queue|
      block = live_rows.each_with_index.select { |r, _| r[0] == kind && r[1] == "phase_complete" }
      first = block.first.first
      assert_equal "#{queue} > 0", first[2], "#{kind}: the repeat row leads the band"
      assert_equal "#{kind}-repeat", first[4]
      handoffs = block.select { |r, _| r[4] == "theta-band-handoff" }
      divert = block.find { |r, _| r[4] == "map-promote" }
      staged = block.find { |r, _| r[4] == "staged-wait" }
      drained = block.find { |r, _| r[4] == "queue-drained-exit" }
      map_empty = block.find { |r, _| r[4] == "map-empty-exit" }
      refute_nil staged, "#{kind}: the staged-wait"
      refute_nil drained, "#{kind}: the scope-complete drained row"
      refute_nil map_empty, "#{kind}: the churn map-empty terminus"
      if divert
        handoffs.each { |_r, i| assert_operator i, :<, divert.last, "#{kind}: a hand-off precedes the divert" }
        assert_operator divert.last, :<, staged.last, "#{kind}: the divert precedes the staged-wait"
      else
        assert_empty kind == "survey" ? [] : block.select { |r, _| r[4] == "map-promote" },
                     "#{kind}: only survey — the map band itself — carries no divert"
        handoffs.each { |_r, i| assert_operator i, :<, staged.last, "#{kind}: a hand-off precedes the staged-wait" }
      end
      assert_operator staged.last, :<, drained.last, "#{kind}: the staged-wait precedes the drained row"
      assert_operator drained.last, :<, map_empty.last, "#{kind}: the drained row precedes the map-empty row"
      assert_equal ["paused", "synthesis", "synthesis"],
                   [staged.first[3], drained.first[3], map_empty.first[3]]
    end
  end

  def test_the_survey_bands_map_empty_row_drops_the_tautology
    row = live_rows[33] # live ordinal 34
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
    assert_equal 69, specifics.size
    assert_equal 8, wildcards.size
    assert_equal live_rows, specifics + wildcards, "the wildcard block closes the table (70..77)"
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
    assert_equal 15, changed.size, "3 re-guarded + 12 new"
    changed.each do |r|
      assert_includes r[5], "BRIEF §6 L6", "#{r[0]} / #{r[4]}: the law it serves"
      assert_includes r[5], CHURN_FINDING, "#{r[0]} / #{r[4]}: the operator's ruling by its finding file"
      assert_includes r[5], "I56 stop-dial-conformance", "#{r[0]} / #{r[4]}: this iteration"
      refute_match(/bare_claims|unreferenced|dual_arm_claims/, r[2],
                   "no changed row carries a zeros clause")
    end
  end

  def test_the_terminus_rows_cite_the_blind_spot_ruling
    live_rows.select { |r| r[4] == "map-empty-exit" }.each do |r|
      assert_includes r[5], "BRIEF §4", "the terminus cites BRIEF §4"
      assert_includes r[5], "#{THETA_NOTE} §2.2", "the θ note's blind-spot metric"
      assert_includes r[5], PLAN, "the architect's 2026-12-08 empty-map ruling"
    end
  end

  def test_the_staged_wait_rows_cite_the_addendum_and_the_disposal_law
    live_rows.select { |r| r[4] == "staged-wait" }.each do |r|
      assert_includes r[5], RADIUS_ADDENDUM, "the θ-radius finding's addendum (non-disposal)"
      assert_includes r[5], "BRIEF §6 L15", "the agent proposes, the operator disposes"
    end
  end

  def test_the_reguarded_checkpoints_name_the_ruling_and_the_unchanged_pause
    live_rows.select { |r| REGUARDED.key?(live_rows.index(r) + 1) }.each do |r|
      assert_includes r[5], "the phase cap counts as budget for churn",
                      "#{r[0]}: the 2026-12-07 ruling, named"
      assert_includes r[5], "the scope-complete checkpoint pause is unchanged (BACKLOG V3-lead)"
      assert r[5].end_with?(REGUARD_AMENDMENT_TAIL), "the amendment is APPENDED — the landed text stays"
    end
  end

  REGUARD_AMENDMENT_TAIL =
    "the scope-complete checkpoint pause is unchanged (BACKLOG V3-lead)".freeze

  # ── the mode vocabulary is gone from the file ──────────────────────────

  def test_no_guard_names_a_mode
    refute File.read(File.join(repo_root, "config/db/seeds/transitions.tsv")).include?("quest_mode"),
           "the seeds carry no `quest_mode` (AC1)"
  end
end
