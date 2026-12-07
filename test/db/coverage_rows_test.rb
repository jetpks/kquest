# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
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
  # The reader's OWN definition moved once, deliberately, at I48: the `filed`
  # signal now counts the chapter's whole TREE (`v_question.root_chapter_id`,
  # an inheritance the walk derives) instead of the row's own `chapter_id`.
  # The anti-drift pin is re-pointed to the iteration that moved it — the
  # reader keeps ONE definition, and the guard proves it reads that one.
  LANDED_READER_SHA = "318e6d2" # the I48 iteration base — the last SHA whose bytes this file pinned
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

  # ── the two loop rows, their place in the table ───────────────────────

  def test_the_two_loop_rows_sit_directly_above_the_theta_hand_offs
    dr29 = rows.find { |r| r[:guard] == DR29_GUARD }
    coverage = rows.find { |r| r[:guard] == COVERAGE_GUARD }
    refute_nil dr29, "DR-29's unmined backstop"
    refute_nil coverage, "the coverage row — ONE, θ-free (the base's mode split is gone)"
    assert_equal [28, 29], [dr29[:ordinal], coverage[:ordinal]], "the loop leads the decompose block"
    assert_equal REPEAT, shape(dr29)
    assert_equal REPEAT, shape(coverage)
    assert_match(/design-law \(I01\/DR-29\)/, dr29[:evidence], "the row cites its decision")
    assert_match(/design-law \(I01\/DR-31\)/, coverage[:evidence])
    assert_match(/v_unbuilt_chapters = 0/, coverage[:evidence], "the hand-off's condition is named in the row")
    {dr29 => /bare_claims|unreferenced|dual_arm_claims/,
     coverage => /bare_claims|unreferenced|dual_arm_claims/}.each do |row, zeros|
      refute_match(zeros, row[:guard], "no zeros clause — the boundary's sweep owns the zeros for decompose")
    end
    assert_equal [30, 31, 32], [row_at(30), row_at(31), row_at(32)].map { |r| r[:ordinal] },
                 "the three θ hand-offs follow the loop"
    assert_equal %w[settle corroborate explore], [30, 31, 32].map { |o| row_at(o)[:to_phase] },
                 "balanced → settle, depth → corroborate, breadth → explore"
    assert_equal ["quest_theta = balanced", "quest_theta = depth", "quest_theta = breadth"],
                 [30, 31, 32].map { |o| row_at(o)[:guard] }
    [30, 31, 32].each { |o| assert_equal "autonomy-handoff", row_at(o)[:phase_kind_exit] }
  end

  def test_the_table_closes_with_the_wildcards_and_the_loop_rows_are_the_only_ones
    assert_equal 69, rows.size
    assert_equal %w[decompose budget_exhausted paused], rows[32].values_at(:from_phase, :event, :to_phase),
                 "the build's budget checkpoint closes the decompose block"
    assert_equal %w[any-phase graph_invalid remediate], rows[61].values_at(:from_phase, :event, :to_phase)
    assert_equal %w[any-phase any-phase any-phase any-phase any-phase any-work-phase any-finisher-phase any-work-phase],
                 rows.last(8).map { |r| r[:from_phase] }, "ordinals 62..69 are the wildcard block"
    coverage = rows.select { |r| r[:guard].include?("v_unbuilt_chapters") }
    assert_equal [29], coverage.map { |r| r[:ordinal] },
                 "exactly ONE coverage row — every θ loops the build (BRIEF §6 L3)"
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
    source = File.read(File.expand_path("../../lib/kquest/queries/chapter_coverage.rb", __dir__))
    assert_includes source, "SELECT root_chapter_id AS chapter_id, count(*) AS filed FROM v_question",
                    "I48: the filed signal counts the chapter's whole TREE (the walk's inheritance)"
    refute_includes source, "FROM frontier_entries\n",
                    "the row's own chapter_id is no longer the signal — a descent inherits its branch's"
    # The rest of the reader is exactly what it was: one class, one signals
    # query, four LEFT JOINs, and the OR combinator — never a second definition.
    assert_equal 1, source.scan("def signals(quest_id:)").size
    assert_equal 4, source.scan("LEFT JOIN (").size, "the four signals, no more"
    assert_includes source, "def count(quest_id:)",
                    "the guard variable's number is still THIS reader's (asserted above)"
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
