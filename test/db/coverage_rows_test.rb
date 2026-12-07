# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/queries/chapter_coverage"

# I26 `coverage-gate` (I01 DR-31 — the operator's rulings (2) and (3),
# 2026-12-04): THE TWO COVERAGE ROWS, THE GUARD VARIABLE, AND THE ORDER'S
# IMMATERIALITY. DR-29's declared proxy ("every staged source has ≥1
# anchor") is superseded-as-proxy by the skeleton's own predicate — the
# row STAYS as the structural backstop: `v_unbuilt_chapters` (the ONE
# reader, Kquest::Queries::ChapterCoverage) loops the build while an
# ACTIVE chapter has none of the four signals (declaration, built-for
# claim, filed need, chapter_claims link — OR), for report (ruling (2))
# and for depth (ruling (3)); breadth and library have no coverage row.
# Both repeat rows fire `→ decompose (counter-exit)`, so which of them a
# state reaches first is immaterial — the truth table here proves it on
# the live seeded table.
class CoverageRowsTest < Minitest::Test
  REPORT_GUARD = "quest_mode = report AND v_unbuilt_chapters > 0"
  DEPTH_GUARD = "quest_mode = depth AND v_unbuilt_chapters > 0"
  DR29_GUARD = "quest_mode = report AND v_decompose_remaining > 0"
  LANDED_READER_SHA = "fbde295b" # the I25 integrate SHA — the bytes `chapter_coverage.rb` landed with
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

  # ── the two rows, their place in the table ─────────────────────────────

  def test_the_report_coverage_row_sits_below_dr_29_and_directly_above_the_report_hand_off
    row = rows.find { |r| r[:guard] == REPORT_GUARD }
    refute_nil row, "the report coverage repeat row"
    assert_equal 20, row[:ordinal], "ordinal 20: DR-29's unmined row stays 19, the report hand-off moves to 21"
    assert_equal REPEAT, shape(row), "→ decompose, counter-exit (the counter's exit — no CHECK change)"
    assert_equal DR29_GUARD, row_at(19)[:guard], "DR-29's row STAYS above it (the structural backstop)"
    assert_equal ["quest_mode = report", "settle", "autonomy-handoff"],
                 [row_at(21)[:guard], row_at(21)[:to_phase], row_at(21)[:phase_kind_exit]],
                 "directly above the report hand-off — nothing specific between"
    refute_match(/bare_claims|unreferenced|dual_arm_claims/, row[:guard], "no zeros clause (I21's law)")
    assert_match(/design-law \(I01\/DR-31\)/, row[:evidence], "the row cites its decision")
    assert_match(/v_unbuilt_chapters = 0/, row[:evidence], "the hand-off's condition is named in the row")
  end

  def test_the_depth_coverage_row_sits_directly_above_the_depth_hand_off
    row = rows.find { |r| r[:guard] == DEPTH_GUARD }
    refute_nil row, "the depth coverage repeat row"
    assert_equal 22, row[:ordinal], "ordinal 22: the report hand-off (21) stays above it, the depth hand-off moves to 23"
    assert_equal REPEAT, shape(row)
    assert_equal ["quest_mode = depth", "corroborate", "autonomy-handoff"],
                 [row_at(23)[:guard], row_at(23)[:to_phase], row_at(23)[:phase_kind_exit]],
                 "directly above the depth hand-off — nothing specific between"
    refute_match(/bare_claims|unreferenced|dual_arm_claims/, row[:guard], "no zeros clause")
    assert_match(/design-law \(I01\/DR-31\)/, row[:evidence])
  end

  def test_the_four_hand_offs_keep_their_relative_order_and_the_wildcards_close_the_table
    assert_equal %w[settle corroborate explore survey],
                 [21, 23, 24, 25].map { |o| row_at(o)[:to_phase] },
                 "report, depth, breadth, library — the I21 order, the two repeats interleaved above their own hand-off"
    assert_equal ["quest_mode = report", "quest_mode = depth", "quest_mode = breadth", "quest_mode = library"],
                 [21, 23, 24, 25].map { |o| row_at(o)[:guard] }
    # I30 (I01 DR-32): the zeros-refusal route row leads the wildcard block;
    # ENTRY 4b `budget-enforcement` (R-13) puts the build's budget-pause row
    # at ordinal 54 (I01 DR-34 moved it four places), so the route row leads
    # the block at 55 and the base seven follow byte-identical at 56..62.
    assert_equal 62, rows.size
    assert_equal %w[decompose budget_exhausted paused], rows[53].values_at(:from_phase, :event, :to_phase)
    assert_equal %w[any-phase graph_invalid remediate], rows[54].values_at(:from_phase, :event, :to_phase)
    assert_equal %w[any-phase any-phase any-phase any-phase any-work-phase any-finisher-phase any-work-phase],
                 rows.last(7).map { |r| r[:from_phase] }, "ordinals 56..62 are the base wildcard block"
    coverage = rows.select { |r| r[:guard].include?("v_unbuilt_chapters") }
    assert_equal [20, 22], coverage.map { |r| r[:ordinal] }, "exactly the two coverage rows (ruling (3): no breadth/library twin)"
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
    landed = `git -C #{File.expand_path("../..", __dir__)} show #{LANDED_READER_SHA}:lib/kquest/queries/chapter_coverage.rb`
    assert_equal landed, File.read(File.expand_path("../../lib/kquest/queries/chapter_coverage.rb", __dir__)),
                 "the ONE reader is byte-identical to the bytes I25 landed (read-only for I26 — never re-derived)"
  end

  def test_the_guard_strings_evaluate_under_the_runner
    runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn), publisher: nil, stderr: StringIO.new
    )
    chapter(1)
    conn[:quests].where(id: @quest_id).update(mode: "report")
    one = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first, phase: nil,
      config: {engine: {}, tools: {}, process: {}, stop_rules: []}, session_id: nil, watcher: nil
    )
    assert_equal true, runner.send(:evaluate_guard, REPORT_GUARD, one), "report, one unbuilt"
    assert_equal false, runner.send(:evaluate_guard, DEPTH_GUARD, one), "the depth twin names depth ONLY"
    conn[:quests].where(id: @quest_id).update(mode: "depth")
    two = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first, phase: nil,
      config: {engine: {}, tools: {}, process: {}, stop_rules: []}, session_id: nil, watcher: nil
    )
    assert_equal true, runner.send(:evaluate_guard, DEPTH_GUARD, two)
    assert_equal false, runner.send(:evaluate_guard, REPORT_GUARD, two)
  end
end
