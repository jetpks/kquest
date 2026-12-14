# frozen_string_literal: true

require_relative "../support/tool_rig"

# THE PREFERENCE NAMES ONE DECOMPOSITION STANCE; THE RIVAL STATEMENT IS ITS
# OWNER'S CELL (I59 `rivals` §S1.2; AC3, BRIEF §6 L23 as amended).
#
# `rival` appears in NONE of BAND's three strings — a rival is a SEPARATE
# concern from the θ's preference, its own proposal at every θ. The teaching
# lives in `Queries::Theta::RIVAL_STATEMENT`, beside `BAND` in the same file,
# and the briefing renders it as a second `RIVAL:` line from that ONE owner —
# a mutation of the owner moves the line, so the prompt cannot drift from the
# table (the landed briefing_propose_test.rb harness).
class RivalsBandTest < Minitest::Test
  include ToolRig

  KINDS = %w[depth balanced breadth].freeze

  def setup
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    mint
    OrchestratorFixturesFake.seed_briefing_task_text(conn)
  end

  def teardown
    puts format("RIVALS_BAND_WALL %-56s %.3fs", name,
                Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0)
  end

  # ── the table's cells ─────────────────────────────────────────────────

  def test_no_preference_string_names_rival
    KINDS.each do |theta|
      cell = Kquest::Queries::Theta::BAND.fetch(theta).fetch(:stance)
      refute_includes cell, "rival", "#{theta}: the preference names ONE decomposition stance"
    end
  end

  def test_depths_string_is_byte_unchanged
    assert_equal "refinement (strictly narrower — a descent that cuts its mover's " \
                 "question into the part that still has to be answered)",
                 Kquest::Queries::Theta::BAND.fetch("depth").fetch(:stance)
  end

  def test_balanced_and_breadth_carry_the_ruled_strings
    assert_equal "aspect + refinement (your recorded choice between the two — say in " \
                 "the reason how the new row stands to its mover)",
                 Kquest::Queries::Theta::BAND.fetch("balanced").fetch(:stance)
    assert_equal "aspect (the same granularity, another face of the mover's question)",
                 Kquest::Queries::Theta::BAND.fetch("breadth").fetch(:stance)
  end

  # ── the statement, the ONE owner ──────────────────────────────────────

  def test_the_rival_statement_carries_the_teaching_and_never_a_preference
    statement = Kquest::Queries::Theta::RIVAL_STATEMENT
    assert_includes statement, "at every θ"
    assert_includes statement, "never owed"
    assert_includes statement, "expansion=rival"
    assert_includes statement, "up to three"
    refute_includes statement, "prefers", "the statement is a proposal shape, never a preference"
  end

  # ── the briefing renders both lines, from the owners ──────────────────

  def boundary
    @round = (@round || 30) + 1
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                    round_no: @round, state: "pending")
    Kquest::Orchestrator::BriefingContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: phase_id).first,
      session: {id: @session.fetch(:id), user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {}, stop_rules: []},
      ledger: Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    )
  end

  def test_every_theta_renders_the_stance_line_and_the_rival_line
    KINDS.each do |theta|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      state = boundary.send(:boundary_state)
      stance = state.lines.find { |l| l.start_with?("STANCE:") }
      rival = state.lines.find { |l| l.start_with?("RIVAL:") }
      refute_nil stance, "#{theta}: the STANCE line"
      refute_nil rival, "#{theta}: the RIVAL line"
      assert_includes stance, Kquest::Queries::Theta::BAND.fetch(theta).fetch(:stance),
                      "#{theta}: the line IS the table's cell"
      assert_includes stance, "theta=#{theta}"
      assert_includes stance, "never a gate"
      assert_equal "RIVAL: #{Kquest::Queries::Theta::RIVAL_STATEMENT}", rival.chomp,
                   "#{theta}: the RIVAL line is the owner's cell, byte for byte"
      assert_includes rival, "expansion=rival", "#{theta}: the rival line teaches the call"
      assert_includes rival, "up to three", "#{theta}: the rival line teaches the pace"
    end
  end

  def test_mutating_the_owner_moves_the_line
    owner = Kquest::Queries::Theta
    original = owner.send(:remove_const, :RIVAL_STATEMENT)
    owner.const_set(:RIVAL_STATEMENT, "a mutated rival teaching")
    conn[:quests].where(id: @quest_id).update(theta: "balanced")
    line = boundary.send(:boundary_state).lines.find { |l| l.start_with?("RIVAL:") }
    assert_equal "RIVAL: a mutated rival teaching", line.chomp,
                 "the teaching rides the owner's cell: change it, the line changes"
  ensure
    owner = Kquest::Queries::Theta unless defined?(owner)
    owner.send(:remove_const, :RIVAL_STATEMENT) if owner.const_defined?(:RIVAL_STATEMENT)
    owner.const_set(:RIVAL_STATEMENT, original) if original
  end
end

# The one row this file needs from the seeded instrument (the
# briefing_propose_test.rb precedent: another suite's teardown may have
# deleted it).
module OrchestratorFixturesFake
  module_function

  def seed_briefing_task_text(conn)
    return if conn[:tool_config].where(key: "phase_task_text.briefing").first

    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end
end

Minitest.after_run { puts "RIVALS_BAND_OK" }
