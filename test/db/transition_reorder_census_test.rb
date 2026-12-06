# frozen_string_literal: true

require_relative "../test_helper"

# THE REORDER CENSUS (quest restructure stage 2, I21 `explore-survey`; AC6):
# the transition table's `any-*` rows moved from the TOP of
# config/db/seeds/transitions.tsv to the BOTTOM so a kind-specific budget
# row (`explore / survey budget_exhausted → quest-done`) is evaluated
# before the wildcard it competes with — evaluate_transition fires the
# FIRST applicable row in ordinal order. The move must be BEHAVIOR-
# PRESERVING for every kind and mode that existed at base: for every base
# kind and every event, the ordered sequence of APPLICABLE rows (from_phase
# matching the kind literally or through the live wildcard expansions, event
# matching) after the move, with the eight NEW rows removed, IS the base
# sequence — same rows, same order — and every inserted row is a new row
# whose guard names a mode that had NO applicable row at base (breadth,
# library) or a map-building kind's own build/cap row (I01 DR-34; explore and
# survey are not base kinds, so those four never enter a base sequence). So for every report / depth state the first guard-true row is
# identical before and after; for breadth and library the base fall-through
# at briefing-init and the legacy decompose rows become the new hand-off —
# the one declared behavior change. The table BEFORE is read from the base
# commit (`git show <base>:…` — the lane worktree's HEAD is the base; the
# judge's integrated tree still carries the object), the table AFTER from
# the seeded database.
class TransitionReorderCensusTest < Minitest::Test
  BASE_SHA = "6eb7ef4f"
  BASE_KINDS = %w[briefing-init decompose frontier-build descent descent-drain settle corroborate
                  synthesis verification].freeze
  EVENTS = %w[phase_complete graph_invalid transcript_ceiling slow_stall_unattended
              retry_cap_exhausted budget_exhausted phase_cap verification_failed].freeze
  BUDGET_GUARD = "web_calls_used > quest.web_call_budget OR tokens_used > quest.token_budget OR " \
                 "spend_used_usd > quest.spend_budget_usd"
  # I01 DR-32 (I30 `remediate`): the zeros-refusal route row's guard.
  ROUTE_GUARD = "v_remediate_streak < quest.remediate_max_rounds".freeze
  # ENTRY 4b `budget-enforcement` (R-13, 2026-12-06): the build's budget
  # crossing PAUSES for the operator — the one row this census must admit for
  # a base mode on the budget_exhausted event (the wildcard routed it to
  # synthesis before).
  BUILD_BUDGET_GUARD = BUDGET_GUARD
  # The declared new rows, as (from, event, guard, to, exit) tuples.
  NEW_ROWS = [
    ["briefing-init", "phase_complete", "agenda_staged AND quest_mode = breadth", "explore", "autonomy-handoff"],
    ["explore", "phase_complete", "v_explore_queue > 0", "explore", "explore-repeat"],
    ["explore", "budget_exhausted", BUDGET_GUARD, "quest-done", "budget-done"],
    ["briefing-init", "phase_complete", "agenda_staged AND quest_mode = library", "survey", "autonomy-handoff"],
    ["survey", "phase_complete", "v_survey_queue > 0", "survey", "survey-repeat"],
    ["survey", "budget_exhausted", BUDGET_GUARD, "quest-done", "budget-done"],
    ["decompose", "phase_complete", "quest_mode = breadth", "explore", "autonomy-handoff"],
    ["decompose", "phase_complete", "quest_mode = library", "survey", "autonomy-handoff"],
    # DR-29 (2026-12-04, the second fresh quest's premature synthesis —
    # note-20261204T0855Z §9(d)): the report-mode build LOOPS while staged
    # sources remain unmined, above the report hand-off. The one new row
    # that can fire for a base mode; the census admits exactly its guard.
    ["decompose", "phase_complete", "quest_mode = report AND v_decompose_remaining > 0",
     "decompose", "counter-exit"],
    # I01 DR-31 (2026-12-05, I26 coverage-gate — the plan's ENTRY 3; operator
    # rulings (2) and (3), 2026-12-04): the build LOOPS while an ACTIVE
    # chapter is unbuilt (none of the four coverage signals stands) — one
    # row per mode that gets the coverage loop (report, depth), each
    # directly above its hand-off. The TENTH and ELEVENTH new rows — both
    # CAN fire for a base mode and the census admits exactly their guards.
    ["decompose", "phase_complete", "quest_mode = report AND v_unbuilt_chapters > 0",
     "decompose", "counter-exit"],
    ["decompose", "phase_complete", "quest_mode = depth AND v_unbuilt_chapters > 0",
     "decompose", "counter-exit"],
    # I01 DR-32 (2026-12-05, I30 `remediate`): the six return rows (from_phase
    # remediate — never applicable to a base kind) and the zeros-refusal ROUTE
    # row (any-phase graph_invalid, directly above the stop-loud row). The
    # route row IS applicable to every base kind on the graph_invalid event —
    # the one event where the base's first applicable row was the wildcard
    # stop row; the census admits exactly its guard, and the stop row survives
    # right behind it, byte-identical.
    ["remediate", "phase_complete", "resumes_kind = decompose", "decompose", "remediated-return"],
    ["remediate", "phase_complete", "resumes_kind = synthesis", "synthesis", "remediated-return"],
    ["remediate", "phase_complete", "resumes_kind = verification", "verification", "remediated-return"],
    ["remediate", "phase_complete", "resumes_kind = frontier-build", "frontier-build", "remediated-return"],
    ["remediate", "phase_complete", "resumes_kind = descent", "descent", "remediated-return"],
    ["remediate", "phase_complete", "resumes_kind = descent-drain", "descent-drain", "remediated-return"],
    ["any-phase", "graph_invalid", ROUTE_GUARD, "remediate", "graph-remediate"],
    # ENTRY 4b `budget-enforcement` (R-13, 2026-12-06): the build's budget
    # crossing pauses for the operator, above the any-work-phase wildcard by
    # the reorder law. The NINETEENTH new row — it CAN fire for a base mode
    # (decompose) and the census admits exactly its destination.
    ["decompose", "budget_exhausted", BUILD_BUDGET_GUARD, "paused", "pause-and-present"],
    # I01 DR-34 (2026-12-06, ENTRY `library-builds-the-queue`): the two
    # map-building kinds' BUILD exits (the drained queue is the next round's
    # work instruction) and their own cap rows (the cap pauses; a work phase
    # out of phases is not dragged into a report). Each build row sits
    # directly BELOW its `> 0` repeat row; every one sits above every
    # any-* row. They never apply to a base kind (explore/survey are not in
    # BASE_KINDS).
    ["explore", "phase_complete", "v_explore_queue = 0", "explore", "explore-build"],
    ["explore", "phase_cap", "phases_launched >= quest.max_phases", "paused", "pause-and-present"],
    ["survey", "phase_complete", "v_survey_queue = 0", "survey", "survey-build"],
    ["survey", "phase_cap", "phases_launched >= quest.max_phases", "paused", "pause-and-present"]
  ].freeze
  DR29_REPEAT_GUARD = "quest_mode = report AND v_decompose_remaining > 0".freeze
  COVERAGE_REPEAT_GUARDS = ["quest_mode = report AND v_unbuilt_chapters > 0",
                            "quest_mode = depth AND v_unbuilt_chapters > 0"].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def repo_root = File.expand_path("../..", __dir__)

  def base_rows
    @base_rows ||= `git -C #{repo_root} show #{BASE_SHA}:config/db/seeds/transitions.tsv`
                   .lines.map(&:chomp).reject(&:empty?).drop(1).map { |l| l.split("\t", -1) }
  end

  def live_rows
    @live_rows ||= conn[:phase_transitions].order(:ordinal).to_a.map do |r|
      [r[:from_phase], r[:event], r[:guard], r[:to_phase], r[:phase_kind_exit], r[:evidence]]
    end
  end

  def wildcards
    Kquest::Orchestrator::PhaseRunner::WILDCARDS
  end

  # The ordered sequence of applicable rows for (kind, event): the row
  # applies when its from_phase is the kind or a wildcard whose expansion
  # carries the kind, and its event is the event.
  def applicable(rows, kind, event)
    rows.select do |row|
      from, ev = row
      ev == event && (from == kind || (wildcards.key?(from) && wildcards.fetch(from).include?(kind)))
    end
  end

  def identity(row)
    row[2..4]
  end

  def test_the_base_table_is_the_39_row_file_this_census_compares_against
    assert_equal 39, base_rows.size, "the base commit's table (#{BASE_SHA}) — the census's BEFORE"
    assert_equal 7, base_rows.count { |r| r[0].start_with?("any-") }
  end

  def test_the_live_table_is_62_rows_and_every_base_row_is_byte_identical
    assert_equal 62, live_rows.size
    base_rows.each do |row|
      assert live_rows.include?(row), "a base row is missing or changed: #{row[0]} #{row[1]} → #{row[3]}"
    end
  end

  def test_every_wildcard_row_sits_below_every_specific_row_in_its_base_order
    wild = live_rows.each_with_index.select { |row, _| row[0].start_with?("any-") }
    assert_equal [54, 55, 56, 57, 58, 59, 60, 61], wild.map(&:last), "ordinals 55..62"
    # I30 (I01 DR-32): the route row leads the block; the seven base wildcard
    # rows follow it byte-identical, in their base relative order.
    assert_equal ["any-phase", "graph_invalid", ROUTE_GUARD, "remediate", "graph-remediate"], wild.first.first[0, 5],
                 "the zeros-refusal route row leads the wildcard block"
    assert_equal "any-phase", wild[1].first[0]
    assert_equal "stopped", wild[1].first[3], "the stop-loud row sits directly behind the route row"
    assert_equal base_rows.select { |r| r[0].start_with?("any-") }, wild.drop(1).map(&:first),
                 "the seven base wildcard rows, byte-identical, in their base relative order"
    specifics = live_rows.reject { |r| r[0].start_with?("any-") }
    assert_equal 54, specifics.size, "ordinals 1..54 are all specific rows"
    base_specifics = base_rows.reject { |r| r[0].start_with?("any-") }
    assert_equal base_specifics, specifics.select { |r| base_specifics.include?(r) },
                 "the 32 base specific rows keep their relative order among the new rows"
  end

  # THE CENSUS. For every base kind and every event: the AFTER sequence
  # with the eight new rows removed IS the BEFORE sequence (same rows, same
  # order — relative order preserved, nothing else changed); every row the
  # AFTER sequence inserts is one of the declared new rows, and each
  # inserted row's guard names `quest_mode = breadth` or `quest_mode =
  # library` — a mode that had NO applicable row at base for that pair. So
  # for every state whose mode is report or depth the first guard-true row
  # is identical before and after (the new rows are guard-false for those
  # modes and everything else is the same sequence); for breadth and
  # library the base fall-through at briefing-init / the legacy decompose
  # rows become the new hand-off — the one declared behavior change.
  def test_for_every_base_kind_and_event_the_base_sequence_survives_in_order
    pairs_with_match = 0
    pairs_where_a_wildcard_leads = 0
    inserted_pairs = []
    BASE_KINDS.each do |kind|
      EVENTS.each do |event|
        before = applicable(base_rows, kind, event)
        after = applicable(live_rows, kind, event)
        after_without_new = after.reject { |r| NEW_ROWS.include?(r[0, 5]) }
        assert_equal before, after_without_new,
                     "#{kind} / #{event}: the base applicable sequence did not survive in order"
        inserted = after - before
        inserted.each do |row|
          assert NEW_ROWS.include?(row[0, 5]), "#{kind} / #{event}: an undeclared row inserted"
          declared = row[2] =~ /quest_mode = (breadth|library)/ || row[2] == DR29_REPEAT_GUARD ||
                     COVERAGE_REPEAT_GUARDS.include?(row[2]) || row[2] == ROUTE_GUARD ||
                     (kind == "decompose" && event == "budget_exhausted" && row[2] == BUILD_BUDGET_GUARD) ||
                     row[2].start_with?("resumes_kind = ")
          assert declared, "#{kind} / #{event}: an inserted row that could fire for a base mode"
        end
        inserted_pairs << [kind, event] unless inserted.empty?
        next if before.empty?

        pairs_with_match += 1
        pairs_where_a_wildcard_leads += 1 if before.first[0].start_with?("any-")
      end
    end
    # Non-vacuity: the census compared real matches — every kind × event pair
    # with at least one applicable row at base, and the pairs whose FIRST
    # applicable row is a wildcard (the pairs the move could have changed).
    assert_equal 62, pairs_with_match, "(kind, event) pairs with an applicable row at base"
    assert_equal 50, pairs_where_a_wildcard_leads, "pairs whose first applicable row is a wildcard"
    # The pairs where a row was inserted into a base sequence: the two
    # phase_complete pairs (the entry edge and the hand-off) and — since I01
    # DR-32 (I30) — the graph_invalid pair of EVERY base kind (the route row
    # sits above the stop-loud row the base reached first); every other pair's
    # sequence is byte-identical (the wildcards moved past rows that never
    # applied to the same pair). The six return rows never apply to a base kind.
    graph_invalid_pairs = BASE_KINDS.map { |kind| [kind, "graph_invalid"] }
    assert_equal [["briefing-init", "phase_complete"], graph_invalid_pairs[0],
                 ["decompose", "phase_complete"], graph_invalid_pairs[1],
                 ["decompose", "budget_exhausted"], *graph_invalid_pairs[2..]],
                 inserted_pairs
  end

  def test_no_base_kind_event_pair_had_both_a_wildcard_and_a_specific_row_competing
    # The structural reason the move is safe: at base, no (kind, event) pair
    # had a wildcard AND a specific row applicable — the reorder changes no
    # first-firing row because no wildcard ever competed.
    BASE_KINDS.each do |kind|
      EVENTS.each do |event|
        rows = applicable(base_rows, kind, event)
        next unless rows.size > 1

        refute rows.any? { |r| r[0].start_with?("any-") } && rows.any? { |r| !r[0].start_with?("any-") },
               "#{kind} / #{event}: a wildcard and a specific row compete at base"
      end
    end
  end

  def test_the_two_budget_done_rows_win_their_event_before_the_wildcard
    %w[explore survey].each do |kind|
      seq = applicable(live_rows, kind, "budget_exhausted")
      assert_equal ["#{kind}", "any-work-phase"], seq.map(&:first),
                   "#{kind}: the specific budget row first, the wildcard second"
      specific, wildcard = seq
      assert_equal ["quest-done", "budget-done"], specific[3..4]
      assert_equal BUDGET_GUARD, specific[2], "the same guard the wildcard carries"
      assert_equal ["synthesis", "route-to-synthesis"], wildcard[3..4]
      assert live_rows.index(specific) < live_rows.index(wildcard)
    end
  end

  def test_the_twenty_three_new_rows_are_exactly_the_declared_set
    new_rows = live_rows - base_rows
    assert_equal NEW_ROWS.sort, new_rows.map { |r| r[0, 5] }.sort
    new_rows.each do |r|
      refute_match(/bare_claims/, r[2], "no new row carries a zeros clause")
      # ENTRY 4b's build-budget row is warranted by BRIEF §6 L14 / R-13 (a
      # BRIEF law, not an I01 DR) — the census admits exactly that form; every
      # other new row cites its I01 DR.
      assert_match(/design-law \((I01\/DR-(26|29|31|32|34))|(BRIEF §6 L14)\)/, r[5], "every new row cites its authority")
    end
  end

  def test_every_decompose_mode_now_hands_off_above_the_legacy_rows
    %w[report depth breadth library].each do |mode|
      row = live_rows.find { |r| r[0] == "decompose" && r[1] == "phase_complete" && r[2] == "quest_mode = #{mode}" }
      refute_nil row, "the #{mode} hand-off row"
      legacy = live_rows.find { |r| r[0] == "decompose" && r[2].include?("v_decompose_remaining > 0") && r[2] != DR29_REPEAT_GUARD }
      assert live_rows.index(row) < live_rows.index(legacy), "#{mode}: the hand-off precedes the legacy rows"
    end
  end

  # I01 DR-29: the report-mode build LOOPS before the hand-off — while any
  # staged source is unmined the decompose round repeats; the hand-off to
  # `settle` is the row reached only at v_decompose_remaining = 0. The repeat
  # row sits above the report hand-off (since I01 DR-31, 2026-12-05, the
  # report coverage repeat sits between them — the two repeat rows are one
  # family: both fire → decompose, counter-exit), names report ONLY (every
  # other mode's hand-off is untouched), and carries no zeros clause (the
  # boundary's sweep owns the zeros for `decompose`).
  def test_the_report_build_loops_above_the_report_hand_off
    repeat = live_rows.find { |r| r[2] == DR29_REPEAT_GUARD }
    refute_nil repeat, "the DR-29 decompose repeat row"
    assert_equal ["decompose", "phase_complete", "decompose", "counter-exit"],
                 [repeat[0], repeat[1], repeat[3], repeat[4]]
    handoff = live_rows.find { |r| r[0] == "decompose" && r[1] == "phase_complete" && r[2] == "quest_mode = report" }
    refute_nil handoff, "the report hand-off row"
    assert_equal 2, live_rows.index(handoff) - live_rows.index(repeat),
                 "the repeat row sits above the report hand-off, the DR-31 coverage repeat between"
    between = live_rows[live_rows.index(repeat) + 1]
    assert_equal ["decompose", "phase_complete", "decompose", "counter-exit"], [between[0], between[1], between[3], between[4]]
    assert_equal COVERAGE_REPEAT_GUARDS.first, between[2], "the row between is the report coverage repeat"
    assert_match(/design-law \(I01\/DR-29\)/, repeat[5])
  end
end
