# frozen_string_literal: true

require_relative "../test_helper"

# THE TABLE'S ORDERING LAWS (I21's reorder census, re-earned at I47
# `theta-replaces-mode`; BRIEF §6 L3/L5/L6, §4.2). The base-SHA row-by-row
# comparison this file used to carry died with the mode vocabulary — its
# subject was the v2 table (eight mode-guarded rows, two `budget-done` rows,
# two `*-build` rows), and the retired guards no longer exist to compare. What
# SURVIVES is the law the census existed for, and it is re-earned here against
# the 77-row table `config/db/seeds/transitions.tsv` seeds:
#
#   * evaluate_transition fires the FIRST applicable row in ordinal order, so
#     every specific row sits ABOVE every `any-*` row and no specific row can
#     be pre-empted by the wildcard it competes with;
#   * the build's loop rows precede every θ hand-off (the loop is θ-free —
#     BRIEF §6 L3), so no θ can hand off from a build that still owes work;
#   * each θ entry row sits DIRECTLY above its own band's block, whose first
#     row is that band's `> 0` repeat (the base's shape);
#   * every re-guarded or new row declares the authority it serves — the
#     amended BRIEF § and this iteration — and carries no zeros clause (the
#     boundary's sweep owns the zeros for `decompose`);
#   * the retired labels are GONE from the rows and still ADMITTED by the
#     widened exit CHECK: a CHECK is widened, never narrowed while rows may
#     still carry a retired label (the migration's own comment).
class TransitionReorderCensusTest < Minitest::Test
  # The iteration base — the file every "byte-identical to the base" claim in
  # this lane reads (never this worktree's own edits).
  BASE_SHA = "d2a71d7"
  BASE_KINDS = %w[briefing-init decompose frontier-build descent descent-drain settle corroborate
                  synthesis verification].freeze
  EVENTS = %w[phase_complete graph_invalid transcript_ceiling slow_stall_unattended
              retry_cap_exhausted budget_exhausted phase_cap verification_failed].freeze
  # The base's alive-and-dead labels this iteration retires from the ROWS.
  RETIRED_LABELS = %w[budget-done explore-build survey-build].freeze
  NEW_LABELS = %w[theta-band-handoff map-promote].freeze
  # I56's two appended labels (§S1.5) — admitted after I47's two, in order.
  LANE_LABELS = %w[map-empty-exit staged-wait].freeze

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

  def wildcards = Kquest::Orchestrator::PhaseRunner::WILDCARDS

  def wildcard?(row) = row[0].start_with?("any-")

  # The ordered sequence of applicable rows for (kind, event): the row applies
  # when its from_phase is the kind or a wildcard whose expansion carries the
  # kind, and its event is the event.
  def applicable(rows, kind, event)
    rows.select do |row|
      from, ev = row
      ev == event && (from == kind || (wildcards.key?(from) && wildcards.fetch(from).include?(kind)))
    end
  end

  def test_the_table_is_77_rows_and_the_base_is_the_69_row_file
    assert_equal 69, base_rows.size, "the base commit's table (#{BASE_SHA})"
    assert_equal 77, live_rows.size, "the frozen 77-row table (I56 §S1)"
    assert_equal 8, base_rows.count { |r| wildcard?(r) }
    assert_equal 8, live_rows.count { |r| wildcard?(r) }
  end

  def test_every_wildcard_row_sits_below_every_specific_row_in_its_base_order
    wild = live_rows.each_with_index.select { |row, _| wildcard?(row) }
    assert_equal (69..76).to_a, wild.map(&:last), "ordinals 70..77 are the wildcard block"
    assert_equal base_rows.select { |r| wildcard?(r) }, wild.map(&:first),
                 "the eight base wildcard rows, byte-identical and in their base relative order"
    specifics = live_rows.reject { |r| wildcard?(r) }
    assert_equal 69, specifics.size, "ordinals 1..69 are all specific rows"
  end

  # THE STRUCTURAL LAW the reorder exists for: at base no (kind, event) pair
  # had a wildcard AND a specific row applicable, so moving the wildcards to
  # the bottom changed no first-firing row. It still holds — and it holds by
  # construction, because every wildcard sits below every specific row.
  def test_no_kind_event_pair_has_a_wildcard_competing_above_a_specific_row
    pairs = 0
    BASE_KINDS.each do |kind|
      EVENTS.each do |event|
        rows = applicable(live_rows, kind, event)
        next if rows.empty?

        pairs += 1
        first_wildcard = rows.index { |r| wildcard?(r) }
        next unless first_wildcard

        refute rows[first_wildcard..].any? { |r| !wildcard?(r) },
               "#{kind} / #{event}: a specific row sits BELOW a wildcard — the wildcard would pre-empt it"
      end
    end
    assert_operator pairs, :>=, 60, "the census compared real matches"
  end

  # BRIEF §6 L3: the build's loop is θ-free, so its rows precede every θ
  # hand-off — no θ hands off from a build that still owes work.
  def test_the_builds_loop_rows_sit_above_every_theta_hand_off
    loop_rows = live_rows.each_with_index.select do |r, _|
      r[0] == "decompose" && r[1] == "phase_complete" && r[4] == "counter-exit" &&
        (r[2] == "v_decompose_remaining > 0" || r[2] == "v_unbuilt_chapters > 0")
    end
    refute_empty loop_rows, "the two θ-free loop rows"
    handoffs = live_rows.each_with_index.select do |r, _|
      r[0] == "decompose" && r[1] == "phase_complete" && r[4] == "autonomy-handoff"
    end
    assert_equal 3, handoffs.size, "one hand-off per admitted θ"
    loop_rows.each do |_row, i|
      handoffs.each do |_handoff, j|
        assert_operator i, :<, j, "a loop row sits above every θ hand-off"
      end
    end
  end

  # Each θ entry row sits DIRECTLY above its own band's block, whose first row
  # is that band's `> 0` repeat (the base's shape, kept).
  def test_each_entry_row_sits_directly_above_its_bands_repeat_row
    { "balanced" => "settle", "depth" => "corroborate", "breadth" => "explore" }.each do |theta, band|
      entry = live_rows.index do |r|
        r[0] == "briefing-init" && r[1] == "phase_complete" && r[2] == "agenda_staged AND quest_theta = #{theta}"
      end
      refute_nil entry, "#{theta}: the entry row"
      assert_equal ["settle", "corroborate", "explore"][%w[balanced depth breadth].index(theta)], live_rows[entry][3]
      assert_equal "autonomy-handoff", live_rows[entry][4]
      repeat = live_rows[entry + 1]
      assert_equal band, repeat[0], "#{theta}: the band's block starts directly below its entry row"
      assert_equal "#{band}-repeat", repeat[4]
    end
  end

  # Every re-guarded or new row declares its authority: the amended BRIEF § it
  # serves AND this iteration. The kept rows' cells are the base's, untouched.
  def test_every_new_or_re_guarded_row_declares_its_authority
    changed = live_rows.reject { |r| base_rows.include?(r) }
    assert_equal 15, changed.size, "3 re-guarded + 4 drained rows replaced by 12 (I56 §S1.1/§S1.2/§S1.3)"
    changed.each do |r|
      refute_match(/bare_claims/, r[2], "no changed row carries a zeros clause")
      assert_match(/BRIEF §6 L(3|5|6|14)/, r[5],
                   "#{r[0]} / #{r[1]} → #{r[3]}: the row cites the amended BRIEF law it serves")
      assert_includes r[5], "I56 stop-dial-conformance",
                      "#{r[0]} / #{r[1]} → #{r[3]}: the row names this iteration"
      refute_match(/read exactly once at entry/, r[5],
                   "no evidence cell repeats the retired entry-once claim (AC5)")
    end
  end

  # The retirement: no row routes a budget crossing to `quest-done`, and no row
  # carries a retired exit label — while the CHECK still ADMITS them, because a
  # CHECK is widened, never narrowed under live history (the migration's law).
  def test_the_retired_rows_are_gone_and_the_widened_check_still_admits_their_labels
    assert_empty live_rows.select { |r| r[3] == "quest-done" && r[1] == "budget_exhausted" },
                 "no budget crossing completes a quest (BRIEF §6 L14)"
    RETIRED_LABELS.each do |label|
      assert_empty live_rows.select { |r| r[4] == label }, "#{label}: no row carries the retired exit"
      assert_empty live_rows.select { |r| r[2].include?(label) }, "#{label}: no guard names it"
    end
    defn = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                      "WHERE conname = 'ck_phase_transitions_phase_kind_exit' " \
                      "AND conrelid = 'phase_transitions'::regclass").first.fetch(:def)
    labels = defn.scan(/'([a-z0-9-]+)'::text/).flatten
    (RETIRED_LABELS + NEW_LABELS + LANE_LABELS).each do |label|
      assert_includes labels, label, "#{label}: the widened CHECK admits it"
    end
    assert_equal 30, labels.size,
                 "the base's 26 labels + theta-band-handoff + map-promote + map-empty-exit + staged-wait"
    assert_equal LANE_LABELS, labels.last(2), "I56's two labels are appended last"
  end

  def test_quest_done_keeps_its_single_remaining_route
    done = live_rows.select { |r| r[3] == "quest-done" }
    assert_equal 1, done.size, "one row reaches quest-done"
    assert_equal ["verification", "phase_complete", "verification-terminal"], [done[0][0], done[0][1], done[0][4]],
                 "only a clean verification completes a quest"
  end
end
