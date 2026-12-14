# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/proposal_fixtures"

# THE BRIEFING READS THE ROWS (I50 `proposal-unit`; AC6, §S8, §S7).
#
# Four things move together and this file proves each one against the live
# machinery: the REGISTRATION (`one out, one in, the same count`), the two
# prompt assemblies (`PhaseContract#topic_text` for the eleven work kinds, and
# `BriefingContract#boundary_state` for the briefing), the θ preference's ONE
# OWNER (`Queries::Theta::BAND`), and the seeded instrument's text.
#
# The page prop lives in `test/slices/quest_briefing_index_test.rb` (the real
# request stack); the full exchange in `test/integration/briefing_exchange_test.rb`.
class BriefingProposeTest < Minitest::Test
  include ToolRig

  KINDS = %w[decompose frontier-build descent synthesis verification descent-drain
             settle corroborate explore survey remediate].freeze

  def setup
    mint
    OrchestratorFixturesFake.seed_briefing_task_text(conn)
  end

  # ── the registration ───────────────────────────────────────────────────

  def test_the_briefing_surface_is_one_out_one_in_the_same_count
    assert_equal %w[web_search web_fetch agenda_stage propose],
                 Kquest::Orchestrator::BriefingExecutor::BRIEFING_SURFACE
    refute_includes Kquest::Orchestrator::BriefingExecutor::BRIEFING_SURFACE, "topic_questions"
    assert_equal 4, Kquest::Orchestrator::BriefingExecutor::BRIEFING_SURFACE.size
  end

  def test_the_phase_surfaces_carry_propose_and_neither_dispose_nor_edit
    [Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE,
     Kquest::Orchestrator::Ladder::OPERATOR_SURFACE].each do |surface|
      assert_includes surface, "propose", "a build round can propose (§2.5)"
      refute_includes surface, "dispose"
      refute_includes surface, "edit"
    end
  end

  def test_the_three_verbs_are_constructible_on_the_briefing_surface
    tools = Kquest::Tools.registry(Kquest::Orchestrator::BriefingExecutor::BRIEFING_SURFACE,
                                   conn: conn, session: @session, ledger: nil,
                                   config: default_config)
    assert_equal %w[web_search web_fetch agenda_stage propose], tools.map(&:name)
  end

  # ── the two prompt assemblies ──────────────────────────────────────────

  def accepted_chapter(position:, title:, intent:)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, intent: intent, state: "active", source: "propose")
  end

  def staged_chapter(position:, title:, intent:)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, intent: intent, state: "proposed", source: "propose")
  end

  # `uq_phases_quest_kind_round_attempt` is a real key and this file builds
  # several contracts per test: mint a fresh round each time.
  # (The tenancy's own phase is decompose/1/1 — `PipelineFixtures.mint_tenancy`
  # — so the rounds this file mints start well clear of it.)
  def next_round = @round = (@round || 10) + 1

  def phase_contract(kind)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                                    round_no: next_round, state: "pending")
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: phase_id).first,
      session: {id: @session.fetch(:id), user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {}, stop_rules: []}
    )
  end

  def briefing_contract
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                    round_no: next_round, state: "pending")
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

  def test_every_work_kind_pairs_topic_questions_n_with_chapter_n_from_the_same_row
    accepted_chapter(position: 1, title: "the first", intent: "what the first asks")
    accepted_chapter(position: 2, title: "the second", intent: nil)
    staged_chapter(position: 3, title: "a staged root", intent: "the staged question")

    KINDS.each do |kind|
      contract = phase_contract(kind)
      text = contract.send(:topic_text)
      assert_includes text, "TOPIC_QUESTIONS (the accepted skeleton's questions — your anchors):"
      assert_includes text, "1. what the first asks\n2. the second\n",
                      "#{kind}: no intent → the title, on BOTH lines"
      refute_includes text, "the staged question", "#{kind}: a staged chapter contributes to neither"
      lines = contract.send(:chapter_lines)
      assert lines.any? { |l| l.start_with?("CHAPTER 1 — ") }
      assert lines.any? { |l| l.start_with?("CHAPTER 2 — ") }
      refute lines.any? { |l| l.start_with?("CHAPTER 3 — ") }
    end
  end

  def test_the_briefing_names_the_staged_questions_because_that_is_where_they_live
    accepted_chapter(position: 1, title: "the first", intent: "what the first asks")
    staged_chapter(position: 2, title: "a staged root", intent: "the staged question")
    state = briefing_contract.send(:boundary_state)
    assert_includes state, "TOPIC QUESTIONS: what the first asks | the staged question",
                    "the briefing lists the staged row — the operator disposes of it there"
    assert_includes state, "STANCE:"
  end

  def test_an_unproposed_quest_reads_the_empty_sentence
    assert_includes briefing_contract.send(:boundary_state), "TOPIC QUESTIONS: none proposed yet"
  end

  # ── the θ preference has ONE owner, and a mutation moves the line ──────

  def test_the_stance_line_equals_the_band_table_cell
    %w[depth balanced breadth].each do |theta|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      line = briefing_contract.send(:boundary_state).lines.find { |l| l.start_with?("STANCE:") }
      refute_nil line
      cell = Kquest::Queries::Theta::BAND.fetch(theta).fetch(:stance)
      assert_includes line, cell, "#{theta}: the line IS the table's cell"
      assert_includes line, "theta=#{theta}"
      assert_includes line, "never a gate", "nothing refuses on θ (§G7, L15)"
    end
  end

  def test_mutating_the_table_moves_the_line
    conn[:quests].where(id: @quest_id).update(theta: "depth")
    Kquest::Queries::Theta::BAND["depth"].define_singleton_method(:fetch) { |*| "a mutated preference" }
    line = briefing_contract.send(:boundary_state).lines.find { |l| l.start_with?("STANCE:") }
    assert_includes line, "a mutated preference",
                    "the prompt cannot drift from the table: change the cell, the line changes"
  ensure
    Kquest::Queries::Theta::BAND["depth"].singleton_class.send(:remove_method, :fetch)
  end

  # ── the seeded instrument ──────────────────────────────────────────────

  def test_the_seeded_briefing_task_text_names_propose_and_no_dead_tool
    row = conn[:tool_config].where(key: "phase_task_text.briefing").first
    refute_nil row
    text = row[:text_value]
    assert_includes text, "propose"
    assert_includes text, "the operator disposes"
    refute_includes text, "topic_questions"
    assert_includes row[:provenance], "I50 `proposal-unit`",
                    "the provenance cell records the amendment (L10)"
  end
end

# The one row this file needs from the seeded instrument, so the test does not
# depend on another suite's seed load order.
module OrchestratorFixturesFake
  module_function

  def seed_briefing_task_text(conn)
    return if conn[:tool_config].where(key: "phase_task_text.briefing").first

    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end
end

Minitest.after_run { puts "BRIEFING_PROPOSE_OK" }
