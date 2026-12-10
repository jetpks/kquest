# frozen_string_literal: true

require_relative "../test_helper"

# THE TABLE'S ORDERING LAWS (I21's reorder census, re-earned at I47
# `theta-replaces-mode` and again at I57 `build-yields-to-owed`; BRIEF §6
# L3/L4/L5/L6, §4.2). The base-SHA row-by-row comparison this file used to
# carry died with the mode vocabulary — its subject was the v2 table (eight
# mode-guarded rows, two `budget-done` rows, two `*-build` rows), and the
# retired guards no longer exist to compare. What SURVIVES is the law the
# census existed for, and it is re-earned here against the 88-row table
# `config/db/seeds/transitions.tsv` seeds:
#
#   * evaluate_transition fires the FIRST applicable row in ordinal order, so
#     every specific row sits ABOVE every `any-*` row and no specific row can
#     be pre-empted by the wildcard it competes with;
#   * every row that targets a band from `decompose` — the three re-guarded θ
#     hand-offs and the three θ-free owed-band rows — precedes both loop rows
#     (the loop is the LAST resort — BRIEF §6 L3, I57's re-read), churn's
#     map-promote precedes them, and the loop rows precede the termini and
#     the shadowed block (BRIEF §6 L4 — a drained band returns to the build
#     before it ends);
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
  BASE_SHA = "280d3df"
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

  def test_the_table_is_88_rows_and_the_base_is_the_77_row_file
    assert_equal 77, base_rows.size, "the base commit's table (#{BASE_SHA})"
    # I64 section-review re-aim: 88 → 95 — the seven accept-loop rows join.
    # I65 ladder-assembly §G6 re-aim: 95 → 102 — the seven ladder rows join.
    # I66 continuous-acceptance §G6 re-aim: 102 → 108 — the seven section-loop
    # rows join and I64's θ-free explore hand-off leaves (R0/R2/R7/R9); the
    # wildcard rows count 8 → 9 (the crossing split is any-finisher-phase).
    assert_equal 108, live_rows.size,
                 "the frozen 88-row table + the seven loop rows + the seven ladder rows + the seven section-loop rows − R7's deletion (I57 §S1; I64 §S3; I65 §S3; I66 §S3)"
    assert_equal 8, base_rows.count { |r| wildcard?(r) }
    assert_equal 9, live_rows.count { |r| wildcard?(r) }
  end

  def test_every_wildcard_row_sits_below_every_specific_row_in_its_base_order
    wild = live_rows.each_with_index.select { |row, _| wildcard?(row) }
    # I66 continuous-acceptance §G6 re-aim: (94..101) → (99..107) — the
    # wildcard block moves to ordinals 100..108 (+5, then +6) and GAINS the
    # crossing split at 106 (any-finisher-phase, R4); the assertion reads
    # live_rows indices (ordinal = index + 1), as landed.
    assert_equal (99..107).to_a, wild.map(&:last), "ordinals 100..108 are the wildcard block (I64: +7; I65 §G6: +7; I66 §G6: +5/+6 with the crossing row)"
    # I66 continuous-acceptance §G6 re-aim: the base's eight wildcard rows
    # stay byte-identical in their base relative order; the crossing split
    # (its evidence opens I66 continuous-acceptance §S3) sits between them at
    # ordinal 106 (R4) — removed explicitly before the comparison.
    crossing = wild.map(&:first).select { |r| r[5].include?("I66 continuous-acceptance §S3") }
    assert_equal 1, crossing.size, "the crossing split is the one new wildcard row"
    assert_equal base_rows.select { |r| wildcard?(r) }, wild.map(&:first) - crossing,
                 "the eight base wildcard rows, byte-identical and in their base relative order"
    specifics = live_rows.reject { |r| wildcard?(r) }
    assert_equal 99, specifics.size, "ordinals 1..99 are all specific rows (I64: 80 → 87; I65 §G6: 87 → 94; I66 §G6: 94 → 99)"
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

  # BRIEF §6 L3/L4, I57's re-read: the loop is the LAST resort. Every row
  # that targets a band from decompose — the three re-guarded θ hand-offs and
  # the three θ-free owed-band rows — precedes both loop rows (an owed band
  # is entered before the build loops), churn's map-promote precedes them
  # (I56's rule 3 holds at the decompose boundary too), and the loop rows
  # precede the termini and the shadowed block (a terminus above the loop
  # rows would end a quest over unbuilt or unmined work).
  def test_every_band_targeting_decompose_row_precedes_the_loop_rows
    decompose = live_rows.each_with_index.select do |r, _|
      r[0] == "decompose" && r[1] == "phase_complete"
    end
    handoffs = decompose.select { |r, _| r[4] == "autonomy-handoff" }
    loop_rows = decompose.select do |r, _|
      r[4] == "counter-exit" &&
        (r[2] == "v_decompose_remaining > 0" || r[2] == "v_unbuilt_chapters > 0")
    end
    promote = decompose.select { |r, _| r[4] == "map-promote" }
    termini = decompose.select { |r, _| %w[staged-wait queue-drained-exit map-empty-exit].include?(r[4]) }
    refute_empty loop_rows, "the two θ-free loop rows"
    # I66 continuous-acceptance §G6 re-aim (R7): six → five — the θ-free
    # explore hand-off is deleted; three θ hand-offs + two θ-free owed rows.
    assert_equal 5, handoffs.size, "the three θ hand-offs + the two θ-free owed-band rows"
    assert_equal 1, promote.size, "churn's map-promote"
    assert_equal 3, termini.size, "the three termini"
    handoffs.each do |_row, i|
      loop_rows.each { |_loop, j| assert_operator i, :<, j, "an owed band precedes the loop rows" }
    end
    promote.each do |_row, i|
      loop_rows.each { |_loop, j| assert_operator i, :<, j, "the map-promote precedes the loop rows" }
    end
    loop_rows.each do |_row, i|
      # I66 continuous-acceptance §G6 re-aim: the shadowed block 53..56 → 57..60
      (termini + decompose.select { |_r, j| (57..60).cover?(j + 1) }).each do |_after, j|
        assert_operator i, :<, j, "the loop rows precede the termini and the shadowed block"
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
      # I66 continuous-acceptance §G6 re-aim (R0): the band's §S3 entry row
      # sits between the briefing entry and the repeat — the repeat is
      # entry + 2, not entry + 1.
      entry_row = live_rows[entry + 1]
      assert_equal "section-loop", entry_row[4], "#{theta}: the §S3 entry row sits directly below the briefing entry"
      repeat = live_rows[entry + 2]
      assert_equal band, repeat[0], "#{theta}: the band's block starts directly below its entry row"
      assert_equal "#{band}-repeat", repeat[4]
    end
  end

  # Every re-guarded or new row declares its authority: the amended BRIEF § it
  # serves AND this iteration. The kept rows' cells are the base's, untouched.
  def test_every_new_or_re_guarded_row_declares_its_authority
    changed = live_rows.reject { |r| base_rows.include?(r) }
    # I64 section-review re-aim: 14 → 21 — the seven loop rows join, each
    # carrying the I64 §S3 evidence prefix (its own entry's law). I65
    # ladder-assembly §G6 re-aim: 21 → 28 — the seven ladder rows join, each
    # carrying the I65 §S3 evidence prefix. I66 continuous-acceptance §G6
    # re-aim: 28 → 34 — the seven section-loop rows join (the I66 §S3
    # prefix) and R7's deleted explore hand-off leaves; the loop rows are
    # picked by EVIDENCE (the I66 rows also exit `section-`).
    assert_equal 34, changed.size,
                 "3 re-guarded + 10 new (I57 §S1.1; R7 deleted the explore θ-free hand-off) + the seven loop rows (I64 §S3) + the seven ladder rows (I65 §S3) + the seven section-loop rows (I66 §S3)"
    loop_rows = changed.select { |r| r[5].include?("I64 section-review §S3") }
    ladder_rows = changed.select { |r| r[5].include?("I65 ladder-assembly §S3") }
    i66_rows = changed.select { |r| r[5].include?("I66 continuous-acceptance §S3") }
    i57_rows = changed - loop_rows - ladder_rows - i66_rows
    assert_equal 7, loop_rows.size, "the accept loop's rows"
    assert_equal 7, ladder_rows.size, "the accept ladder's rows"
    assert_equal 7, i66_rows.size, "the section-loop rows"
    ladder_rows.each do |r|
      refute_match(/bare_claims/, r[2], "no changed row carries a zeros clause")
      assert_includes r[5], "I65 ladder-assembly §S3",
                      "#{r[0]} / #{r[1]} → #{r[3]}: the row names this entry"
    end
    loop_rows.each do |r|
      refute_match(/bare_claims/, r[2], "no changed row carries a zeros clause")
      assert_includes r[5], "I64 section-review §S3",
                      "#{r[0]} / #{r[1]} → #{r[3]}: the row names this entry"
    end
    i57_rows.each do |r|
      refute_match(/bare_claims/, r[2], "no changed row carries a zeros clause")
      assert_match(/BRIEF §6 L(3|4|5|6|14)/, r[5],
                   "#{r[0]} / #{r[1]} → #{r[3]}: the row cites the amended BRIEF law it serves")
      assert_includes r[5], "I57 build-yields-to-owed",
                      "#{r[0]} / #{r[1]} → #{r[3]}: the row names this iteration"
      refute_match(/read exactly once at entry/, r[5],
                   "no evidence cell repeats the retired entry-once claim (AC5)")
    end
    # I66 continuous-acceptance §G6: the section-loop rows' law — each names
    # I66 continuous-acceptance §S3 and its §G4 ruling; no new row names θ or
    # stop; the five band entries carry R6's zeros clause VERBATIM (the only
    # changed rows allowed to).
    i66_rows.each do |r|
      assert_match(/I66 continuous-acceptance §S3 .*§G4/, r[5],
                   "#{r[0]} / #{r[1]} → #{r[3]}: the row names this entry and its ruling")
      refute_match(/quest_theta|quest_stop/, r[2], "no new row names θ or stop (§S3)")
      unless r[2].start_with?("v_sections_to_draft > 0")
        refute_match(/bare_claims/, r[2], "no changed row carries a zeros clause")
      end
    end
    assert_equal 5, i66_rows.count { |r| r[2].start_with?("v_sections_to_draft > 0") },
                 "the five band entries carry R6's zeros clause verbatim"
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
    # I64 section-review re-aim: the accept loop's seven exit labels APPEND
    # (D18 — the labels are table vocabulary; the migration widens the CHECK).
    # I65 ladder-assembly §G6 re-aim: the accept ladder's seven APPEND last.
    # I66 continuous-acceptance §G6 re-aim: 44 → 45 — the ONE new label
    # `section-loop` appends last (R2; the migration's CHECK 45).
    assert_equal 45, labels.size,
                 "the base's 30 labels + the seven accept-loop labels + the seven ladder labels + section-loop"
    assert_equal LANE_LABELS, labels[28, 2], "I56's two labels stay appended in their landed place"
    assert_equal %w[section-review-rearm section-escalate section-revise section-review-return
                    section-review-recheck section-revise-reenter section-review-enter],
                 labels[30, 7], "I64's seven labels, in their landed place"
    assert_equal %w[chapter-assemble report-assemble chapter-next level-reopen
                    level-escalate level-redraft report-bind],
                 labels[37, 7], "I65's seven labels stay appended in their landed place (I66's label joins after)"
    assert_equal %w[section-loop], labels.last(1), "I66's ONE label appends last (R2)"
  end

  def test_quest_done_keeps_its_single_remaining_route
    done = live_rows.select { |r| r[3] == "quest-done" }
    assert_equal 1, done.size, "one row reaches quest-done"
    assert_equal ["verification", "phase_complete", "verification-terminal"], [done[0][0], done[0][1], done[0][4]],
                 "only a clean verification completes a quest"
  end
end
