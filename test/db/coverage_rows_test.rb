# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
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
# iteration exists to fix. Both repeat rows fire `→ decompose
# (counter-exit)`, so which a state reaches first is immaterial — the truth
# table here proves it on the live seeded table, and the guard variable reads
# the ONE reader (Kquest::Queries::ChapterCoverage).
class CoverageRowsTest < Minitest::Test
  # The two θ-free loop rows (DR-29's unmined backstop, DR-31's coverage row).
  DR29_GUARD = "v_decompose_remaining > 0"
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
  REPEAT = ["decompose", "phase_complete", "decompose", "counter-exit"].freeze

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy.fetch(:user_id)
    @quest_id = @tenancy.fetch(:quest_id)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def rows = @rows ||= conn[:phase_transitions].order(:ordinal).to_a
  def row_at(ordinal) = rows.find { |r| r[:ordinal] == ordinal }

  def shape(row) = [row[:from_phase], row[:event], row[:to_phase], row[:phase_kind_exit]]

  # ── the two loop rows, their place in the table ────────────────────

  # I57 `build-yields-to-owed`: the loop rows MOVED (they now sit BELOW the
  # decompose hand-offs — BRIEF §6 L3's re-read: the loop is the last
  # resort), never their meaning (shape and evidence byte-unchanged; I57's
  # §S1.3 order: the hand-offs → the θ-free owed rows → the map-promote →
  # the loop rows → the termini).
  def test_the_two_loop_rows_sit_below_the_theta_hand_offs
    dr29 = rows.find { |r| r[:guard] == DR29_GUARD }
    coverage = rows.find { |r| r[:guard] == COVERAGE_GUARD }
    refute_nil dr29, "DR-29's unmined backstop"
    refute_nil coverage, "the coverage row — ONE, θ-free (the base's mode split is gone)"
    # I66 continuous-acceptance §G6 re-aim: [47, 48] → [51, 52] (+4 across the
    # 46–75 span: the five band entries joined, R7's deletion absorbed one)
    assert_equal [51, 52], [dr29[:ordinal], coverage[:ordinal]],
                 "the loop follows the hand-offs and the owed rows (I57 §S1.3: the loop is the last resort)"
    assert_equal REPEAT, shape(dr29)
    assert_equal REPEAT, shape(coverage)
    assert_match(/design-law \(I01\/DR-29\)/, dr29[:evidence], "the row cites its decision")
    assert_match(/design-law \(I01\/DR-31\)/, coverage[:evidence])
    assert_match(/v_unbuilt_chapters = 0/, coverage[:evidence], "the hand-off's condition is named in the row")
    {dr29 => /bare_claims|unreferenced|dual_arm_claims/,
     coverage => /bare_claims|unreferenced|dual_arm_claims/}.each do |row, zeros|
      refute_match(zeros, row[:guard], "no zeros clause — the boundary's sweep owns the zeros for decompose")
    end
    # I66 continuous-acceptance §G6 re-aim: the θ hand-offs [40, 41, 42] →
    # [45, 46, 47] (the decompose band-entry row joins at 44, +5)
    assert_equal [45, 46, 47], [row_at(45), row_at(46), row_at(47)].map { |r| r[:ordinal] },
                 "the three θ hand-offs precede the loop rows"
    assert_equal %w[settle corroborate explore], [45, 46, 47].map { |o| row_at(o)[:to_phase] },
                 "balanced → settle, depth → corroborate, breadth → explore"
    assert_equal ["quest_theta = balanced AND v_settle_queue > 0",
                  "quest_theta = depth AND v_corroborate_queue > 0",
                  "quest_theta = breadth AND v_explore_queue > 0"],
                 [45, 46, 47].map { |o| row_at(o)[:guard] },
                 "I57: the hand-offs carry I47's band hand-offs' conjunct — θ's own band is entered only when it owes work"
    [45, 46, 47].each { |o| assert_equal "autonomy-handoff", row_at(o)[:phase_kind_exit] }
    # I66 continuous-acceptance §G6 re-aim (R7): [43, 44, 45] → [48, 49] — the
    # θ-free EXPLORE owed-band row is DELETED (the digest's [47, 48, 49]
    # bracket predates the R7 deletion; the mechanical map is authoritative):
    # two θ-free owed rows remain, in the table's band order.
    assert_equal %w[settle corroborate], [48, 49].map { |o| row_at(o)[:to_phase] },
                 "the θ-free owed-band rows follow (settle, corroborate — R7 deleted the explore one)"
    assert_equal ["v_settle_queue > 0", "v_corroborate_queue > 0"],
                 [48, 49].map { |o| row_at(o)[:guard] }
    [48, 49].each { |o| assert_equal "autonomy-handoff", row_at(o)[:phase_kind_exit] }
    assert_empty [row_at(50)].select { |r| r[:guard] == "v_explore_queue > 0" },
                 "R7: no θ-free explore owed-band row survives"
    assert_equal ["quest_stop = churn AND v_survey_queue > 0", "survey", "map-promote"],
                 [row_at(50)[:guard], row_at(50)[:to_phase], row_at(50)[:phase_kind_exit]],
                 "churn's map-promote precedes the loop rows (I56's rule 3 at the decompose boundary; I66 §G6 re-aim: 46 → 50)"
  end

  def test_the_table_closes_with_the_wildcards_and_the_loop_rows_are_the_only_ones
    # I66 §G6 re-aim: 102 → 108 (the seven section-loop rows join, R7's row leaves)
    assert_equal 108, rows.size
    # I66 §G6 re-aim: old live 52 (the budget checkpoint) → 56
    assert_equal %w[decompose budget_exhausted paused], rows[55].values_at(:from_phase, :event, :to_phase),
                 "the build's budget checkpoint follows the termini (I56 re-guarded it; I57 moved the termini above it)"
    # I66 §G6 re-aim: rows[94] → rows[99] (the route row leads the wildcard block at 100)
    assert_equal %w[any-phase graph_invalid remediate], rows[99].values_at(:from_phase, :event, :to_phase) # I64: rows[80] → rows[87]; I65 §G6: rows[87] → rows[94]; I66 §G6: rows[94] → rows[99]
    # I66 §G6 re-aim: the wildcard block 95..102 → 100..108 and GAINS the
    # crossing split (any-finisher-phase, R4)
    assert_equal %w[any-phase any-phase any-phase any-phase any-phase any-work-phase any-finisher-phase any-finisher-phase any-work-phase],
                 rows.last(9).map { |r| r[:from_phase] }, "ordinals 100..108 are the wildcard block (I65 §G6: 88..95 → 95..102; I66 §G6: 95..102 → 100..108)"
    coverage = rows.select { |r| r[:from_phase] == "decompose" && r[:guard] == "v_unbuilt_chapters > 0" }
    # I66 §G6 re-aim: 48 → 52
    assert_equal [52], coverage.map { |r| r[:ordinal] },
                 "exactly ONE decompose row whose guard IS the counter — the loop row (BRIEF §6 L3)"
    returns = rows.select { |r| r[:guard].include?("v_unbuilt_chapters") && r[:from_phase] != "decompose" }
    # I66 §G6 re-aim: [8, 17, 26, 35] → [9, 19, 29, 39]
    assert_equal [9, 19, 29, 39], returns.map { |r| r[:ordinal] },
                 "the four build-return rows carry the counter as a disjunct: Q = 0 ∧ (unbuilt ∨ unmined)"
    returns.each do |r|
      assert_equal ["decompose", "counter-exit"], [r[:to_phase], r[:phase_kind_exit]],
                   "a drained band returns to the build — a route, not a stop"
      assert_match(/I57 build-yields-to-owed/, r[:evidence], "the build-return names its iteration")
    end
    refute rows.any? { |r| r[:guard].match?(/mode/) }, "no guard names a retired mode (AC1)"
  end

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

  # The loop is θ-FREE at the guard level too: the same state evaluates true
  # for every admitted θ — the base's mode conjuncts are gone.
  def test_the_loop_guards_evaluate_for_every_theta
    runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn), publisher: nil, stderr: StringIO.new
    )
    chapter(1)
    Kquest::Queries::Theta::THETAS.each do |theta|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      fresh = Kquest::Orchestrator::GuardValues.new(
        conn: conn, quest: conn[:quests].where(id: @quest_id).first, phase: nil,
        config: {engine: {}, tools: {}, process: {}, stop_rules: []}, session_id: nil, watcher: nil
      )
      assert_equal true, runner.send(:evaluate_guard, COVERAGE_GUARD, fresh),
                   "#{theta}: an unbuilt chapter loops the build"
    end
    conn[:chapters].where(quest_id: @quest_id).update(state: "retired")
    built = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first, phase: nil,
      config: {engine: {}, tools: {}, process: {}, stop_rules: []}, session_id: nil, watcher: nil
    )
    assert_equal false, runner.send(:evaluate_guard, COVERAGE_GUARD, built),
                 "no active unbuilt chapter → the hand-off may fire"
  end
end
