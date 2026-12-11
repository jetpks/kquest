# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/queries/chapter_coverage"

# THE COVERAGE ROWS (I26 `coverage-gate`, I01 DR-31 — the operator's coverage
# ruling (2), 2026-12-04 — re-earned at I47 `theta-replaces-mode`; BRIEF §6
# L3). The build LOOPS while an ACTIVE chapter has none of the four signals
# (declaration, built-for claim, filed need, chapter_claims link — OR) or a
# staged source is unmined, and it loops for EVERY θ: the base's mode-guarded
# pair (report / depth only; `library` — the mode both live probes ran — had
# no coverage row at all) is now ONE θ-free row, which is the mechanism this
# iteration exists to fix. The two loop rows are RETIRED as a table (I68
# `router-cutover`): the loop law is `Kquest::Routing`'s RULES 52/51, proven
# over literal states through the pure decider — and the guard variable still
# reads the ONE reader (Kquest::Queries::ChapterCoverage).
class CoverageRowsTest < Minitest::Test
  # The two θ-free loop RULES (DR-29's unmined backstop, DR-31's coverage row).
  LOOP_ORDINAL = 52
  BACKSTOP_ORDINAL = 51
  COVERAGE_GUARD = "v_unbuilt_chapters > 0"
  # The reader's OWN definition moved twice, deliberately: at I48 the `filed`
  # signal began counting the chapter's whole TREE
  # (`v_question.root_chapter_id`, an inheritance the walk derives) instead of
  # the row's own `chapter_id`. This pin is byte-EQUALITY against the bytes of
  # the iteration that last moved the reader (I48, `9eaf9f6`, blob
  # `3d6a3754…`) — the reader keeps ONE definition, and the guard proves it
  # reads that one. When the reader's bytes move again, RE-POINT this SHA at
  # the iteration that moved them; never weaken the pin back to a content
  # assertion (I48's weakening is what F-4 closed).
  LANDED_READER_SHA = "9eaf9f6" # the iteration that last moved the `filed` signal

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy.fetch(:user_id)
    @quest_id = @tenancy.fetch(:quest_id)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # ── the guard variable reads the ONE reader ────────────────────────────

  # A FRESH GuardValues per read: value() memoizes per name inside one instance.
  def values
    Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first, phase: nil,
      config: {engine: {}, tools: {}, process: {}, stop_rules: []}, session_id: nil, watcher: nil
    )
  end

  def chapter(position, state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "chapter #{position}", state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # ── the anti-drift pin (I49 F-4): the reader's BYTES ──────────────────

  # Equality of two git blob hashes IS byte equality — `git hash-object` of
  # the landed blob at LANDED_READER_SHA and of the file on disk, computed
  # here in Ruby (never through `shasum`, and never with a content assertion:
  # I48 replaced this byte check with `assert_includes`/`refute_includes` over
  # the source, which no mutation outside the two quoted substrings can fail —
  # the defect this pin closes).
  def landed_reader_bytes_equal?
    top = `git rev-parse --show-toplevel`.strip # the checkout's root, whatever worktree this is
    expected, = Open3.capture2("git", "-C", top, "show",
                               "#{LANDED_READER_SHA}:lib/kquest/queries/chapter_coverage.rb")
    expected_blob, = Open3.capture2("git", "-C", top, "hash-object", "--stdin", stdin_data: expected)
    actual_blob, = Open3.capture2("git", "-C", top, "hash-object",
                                  "lib/kquest/queries/chapter_coverage.rb")
    [expected_blob, actual_blob]
  end

  def test_the_readers_bytes_are_the_landed_bytes
    expected_blob, actual_blob = landed_reader_bytes_equal?
    assert_equal expected_blob, actual_blob,
                 "lib/kquest/queries/chapter_coverage.rb's bytes moved: re-point " \
                 "LANDED_READER_SHA at the iteration that moved them, never weaken the pin"
  end

  def test_the_guard_variable_is_the_one_readers_count
    assert_equal 0, values.value("v_unbuilt_chapters"), "no skeleton → nothing unbuilt"
    chapter(1)
    chapter(2)
    retired = chapter(3, state: "retired")
    assert_equal 2, values.value("v_unbuilt_chapters")
    assert_equal Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: @quest_id),
                 values.value("v_unbuilt_chapters"), "the guard IS the ONE reader's count — never a second definition"
    refute_includes Kquest::Queries::ChapterCoverage.new(conn: conn).unbuilt(quest_id: @quest_id).map { |c| c[:id] },
                    retired, "a retired chapter with nothing is never unbuilt"
  end

  # THE LOOP RULES' IDENTITY (the retired rows' own cells, as code): names,
  # evidence citations and the backstop's guard are the landed rows' law —
  # the guard variable is the ONE reader's counter, and exactly ONE rule
  # carries it (the base's mode split is gone, never duplicated).
  def test_the_loop_rules_identity_is_the_landed_rows_law
    coverage = Kquest::Routing::RULES.find { |r| r.ordinal == LOOP_ORDINAL }
    backstop = Kquest::Routing::RULES.find { |r| r.ordinal == BACKSTOP_ORDINAL }
    assert_equal("build-loop.unbuilt", coverage.name, "the coverage row's landed name")
    assert_equal("build-loop.unmined", backstop.name, "DR-29's backstop's landed name")
    assert_match(/design-law \(I01\/DR-31\)/, coverage.evidence, "the coverage row cites its decision")
    assert_match(/design-law \(I01\/DR-29\)/, backstop.evidence, "the backstop cites its decision")
    assert_equal("v_decompose_remaining > 0", backstop.guard, "the backstop's own counter")
    assert_equal("decompose", backstop.from, "both loop rows fire at the build boundary")
    assert_equal([coverage], Kquest::Routing::RULES.select { |r| r.guard == COVERAGE_GUARD },
                 "ONE coverage row — the base's mode split is gone, never duplicated")
  end

  # THE ROW ORDER AROUND THE LOOP (the deleted table-order test's law, as
  # code): the θ hand-offs and the θ-free owed-band rows stand ABOVE the loop
  # rows — a draftable section and an owed band come before the build loops
  # (I57), and churn's map-promote divert stands above the termini.
  def test_the_theta_hand_offs_and_owed_band_rows_stand_above_the_loop_rows
    hand_offs = [45, 46, 47].map { |o| Kquest::Routing::RULES.find { |r| r.ordinal == o } }
    assert_equal(%w[settle corroborate explore], hand_offs.map(&:to),
                 "the post-agenda hand-off names the band the resolved θ selects")
    assert_equal(
      ["quest_theta = balanced AND v_settle_queue > 0",
       "quest_theta = depth AND v_corroborate_queue > 0",
       "quest_theta = breadth AND v_explore_queue > 0"],
      hand_offs.map(&:guard), "each hand-off reads quest_theta AND its band's owed queue"
    )
    assert_equal(%w[autonomy-handoff autonomy-handoff autonomy-handoff], hand_offs.map(&:exit),
                 "the decompose block's own hand-off label")
    owed = [48, 49].map { |o| Kquest::Routing::RULES.find { |r| r.ordinal == o } }
    assert_equal(%w[settle corroborate], owed.map(&:to), "the θ-free owed-band rows, in band order")
    assert_equal(["v_settle_queue > 0", "v_corroborate_queue > 0"], owed.map(&:guard),
                 "the selector is owed-ness, not θ")
    promote = Kquest::Routing::RULES.find { |r| r.ordinal == 50 }
    assert_equal(["quest_stop = churn AND v_survey_queue > 0", "survey", "map-promote"],
                 [promote.guard, promote.to, promote.exit],
                 "churn's map-promote divert stands above the termini")
    assert_operator(47, :<, LOOP_ORDINAL, "the hand-offs precede the loop rows' block")
  end

  # THE BUILD-RETURN ROWS (I57): every band's drained boundary yields to owed
  # build work — a route, not a stop — and no guard anywhere names a retired
  # mode (AC1): the loop is θ-free at the guard level too.
  def test_the_build_return_rows_yield_to_owed_build_work_from_every_band
    returns = [9, 19, 29, 39].map { |o| Kquest::Routing::RULES.find { |r| r.ordinal == o } }
    assert_equal(%w[settle corroborate explore survey], returns.map(&:from),
                 "every band's drained boundary yields to the build")
    returns.each do |rule|
      assert_equal(["phase_complete", "decompose", "counter-exit"], [rule.event, rule.to, rule.exit],
                   "rule #{rule.ordinal}: the return routes a NEW build round, silently")
      assert_includes(rule.guard, "v_unbuilt_chapters > 0 OR v_decompose_remaining > 0",
                      "rule #{rule.ordinal}: the guard reads the build's two counters")
      assert_match(/I57 build-yields-to-owed/, rule.evidence, "the build-return names its iteration")
    end
    assert_empty(Kquest::Routing::RULES.select { |r| r.guard.include?("mode") },
                 "no guard names a retired mode (AC1)")
  end

  # THE PRIORITY LAW BETWEEN THE LOOP ROWS AND THE TERMINI BEHIND THEM: with
  # both counters owed the unmined backstop fires FIRST (row order is
  # load-bearing, I65-R20); with both drained, staged scope pauses, churn
  # promotes from a non-empty map and ends over an empty one.
  def test_the_loop_rows_order_and_the_termini_behind_them
    both = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
      v_unbuilt_chapters: 1, v_decompose_remaining: 1
    ))
    assert_equal(BACKSTOP_ORDINAL, both.ordinal,
                 "both counters owed: the unmined backstop fires first (row order is the priority law)")
    staged = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
      v_unbuilt_chapters: 0, v_decompose_remaining: 0, v_staged_proposals: 2
    ))
    assert_equal("staged-wait", staged.exit, "the build done, undisposed scope pauses (never ends over it)")
    assert_equal("paused", staged.target)
    churned = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
      quest_stop: "churn", v_unbuilt_chapters: 0, v_decompose_remaining: 0, v_survey_queue: 3
    ))
    assert_equal("map-promote", churned.exit, "churn with a non-empty map promotes before any terminus")
    empty_map = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
      quest_stop: "churn", v_unbuilt_chapters: 0, v_decompose_remaining: 0, v_survey_queue: 0
    ))
    assert_equal("map-empty-exit", empty_map.exit, "churn with an empty map ends at the blind-spot note")
  end

  # The loop is θ-FREE at the guard level too: the same state decides the loop
  # for every admitted θ — the base's mode conjuncts are gone. The law is the
  # pure decider over literal states (I68: the table and the guard
  # mini-language are retired; `decide` is the routing).
  def test_the_loop_guards_evaluate_for_every_theta
    loop_rule = Kquest::Routing::RULES.find { |r| r.ordinal == LOOP_ORDINAL }
    assert_equal(COVERAGE_GUARD, loop_rule.guard,
                 "the coverage RULE's guard IS the counter — the ONE reader's variable")
    assert_equal(
      ["decompose", "phase_complete", "decompose", "counter-exit"],
      [loop_rule.from, loop_rule.event, loop_rule.to, loop_rule.exit],
      "the loop routes decompose → decompose, counter-exit (a route, not a stop)"
    )
    Kquest::Queries::Theta::THETAS.each do |theta|
      looped = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
        quest_theta: theta, v_unbuilt_chapters: 1
      ))
      assert_equal(LOOP_ORDINAL, looped.ordinal, "#{theta}: an unbuilt chapter loops the build")
      assert_equal(:table, looped.stage)
      assert_equal("decompose", looped.target)
      assert_equal("counter-exit", looped.exit)
      backstopped = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
        quest_theta: theta, v_decompose_remaining: 1
      ))
      assert_equal(BACKSTOP_ORDINAL, backstopped.ordinal,
                   "#{theta}: staged sources unmined loop the build (DR-29's backstop)")
    end
    drained = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
      v_unbuilt_chapters: 0, v_decompose_remaining: 0
    ))
    assert_equal("queue-drained-exit", drained.exit,
                 "nothing unbuilt and nothing unmined → the drained build's terminus")
    assert_equal("synthesis", drained.target, "the terminus routes to synthesis")
  end
end
