# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/orchestrator/phase_runner"

# I26 `coverage-gate` (I01 DR-31): THE PROMPT. `boundary_state` for
# `decompose` renders `UNBUILT CHAPTERS (N): <position> "<title>", …` — the
# `UNMINED:` line's sibling, read through the ONE reader the guard variable
# reads (Kquest::Queries::ChapterCoverage), position order, capped with the
# honest (+N more); zero renders `none` — never silence. No other kind
# carries the line (zero-delta). The decompose task text points the round
# at the unbuilt chapters first and carries the three habits (the claim's
# chapter_position, the filing's chapter_position, chapter_build at round
# end) WITHOUT naming the census's write tools (the domain split's
# abstraction pin — the registry teaches the names).
class UnbuiltChaptersLineTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy.fetch(:user_id)
    @quest_id = @tenancy.fetch(:quest_id)
    seed_rows
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def seed_rows
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
    OrchestratorFixtures.seed_preamble(conn)
  end

  def config
    {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
     process: {}, model_config: {}, stop_rules: []}
  end

  def chapter(position:, title: "chapter #{position}", state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def phase_id(kind = "decompose", round_no = 1)
    at = Time.now - 600
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round_no,
                         state: "pending", created_at: at)
  end

  # Mark chapter `position` built with a declaration (the simplest signal).
  def declare(position)
    conn[:chapter_builds].insert(
      user_id: @user_id, quest_id: @quest_id,
      chapter_id: conn[:chapters].where(quest_id: @quest_id, position: position).first[:id],
      phase_id: phase_id("decompose", 2), note: "worked it"
    )
  end

  def instructions(kind = "decompose")
    pid = kind == "decompose" ? (@decompose_phase ||= phase_id) : phase_id(kind, 90)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: pid).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: pid, model: "test-model"},
      config: config
    ).assemble_context(0).fetch(:instructions)
  end

  # ── the line ───────────────────────────────────────────────────────────

  def unbuilt_line(text) = text.lines.map(&:chomp).find { |l| l.start_with?("UNBUILT CHAPTERS") }

  def test_the_decompose_prompt_lists_the_unbuilt_chapters_in_position_order
    chapter(position: 1, title: "the decay horizon")
    chapter(position: 2, title: "the worked one")
    chapter(position: 3, title: "the decay rate")
    declare(2)

    text = instructions
    assert_includes text, 'UNBUILT CHAPTERS (2): 1 "the decay horizon", 3 "the decay rate"',
                    "the ONE reader's list — position order, the count is the guard variable's number"
    refute_includes unbuilt_line(text), "the worked one", "a built chapter is not listed as unbuilt"
    assert_equal 2, Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: nil, config: config, session_id: nil, watcher: nil
    ).value("v_unbuilt_chapters"), "the prompt's count IS the gate's number"
  end

  def test_zero_renders_none_never_silence_and_no_chapters_reads_none
    text = instructions
    assert_includes text, "UNBUILT CHAPTERS: none", "a quest with no skeleton: nothing unbuilt, said aloud"
    refute_includes unbuilt_line(text), "(+"

    chapter(position: 1)
    declare(1)
    assert_includes instructions, "UNBUILT CHAPTERS: none", "every chapter built: none, said aloud"
  end

  def test_the_line_caps_with_the_honest_overflow
    (1..13).each { |p| chapter(position: p) }

    text = instructions
    assert_includes text, "UNBUILT CHAPTERS (13): 1 \"chapter 1\", 2 \"chapter 2\"",
                    "the first twelve, position order"
    assert_includes text, '12 "chapter 12" (+1 more)', "the cap's honest overflow — the count stays 13"
    refute_includes unbuilt_line(text), "13 \"chapter 13\"", "the thirteenth is named by the overflow, not listed"
    assert_equal 13, Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: nil, config: config, session_id: nil, watcher: nil
    ).value("v_unbuilt_chapters"), "the cap caps the LISTING, never the count"
  end

  def test_a_retired_chapter_is_not_listed_as_unbuilt
    chapter(position: 1)
    chapter(position: 2, state: "retired")
    declare(1)

    assert_includes instructions, "UNBUILT CHAPTERS: none"
  end

  def test_the_line_sits_after_the_unmined_line_in_the_boundary_state
    chapter(position: 1)

    text = instructions
    unmined_at = text.index("UNMINED: ")
    refute_nil unmined_at, "the sibling line keeps its place"
    unbuilt_at = text.index("UNBUILT CHAPTERS (1): 1 \"chapter 1\"")
    refute_nil unbuilt_at
    assert_operator unmined_at, :<, unbuilt_at, "the coverage line follows the unmined line"
    assert text.end_with?("UNBUILT CHAPTERS (1): 1 \"chapter 1\""),
           "the last decompose-specific line of the boundary state (this fixture carries no stop markers)"
  end

  def test_no_other_kind_carries_the_line
    chapter(position: 1)

    %w[settle corroborate explore survey synthesis descent descent-drain verification].each do |kind|
      refute_includes instructions(kind), "UNBUILT CHAPTERS", "#{kind}: zero-delta — decompose's line alone"
    end
  end

  # ── the task text ──────────────────────────────────────────────────────

  def decompose_row = PHASE_TASK_TEXTS.fetch("phase_task_text.decompose")

  def test_the_decompose_row_starts_from_the_unbuilt_chapters_and_carries_the_three_habits
    text = decompose_row[1]
    assert_includes text, "START from the UNBUILT CHAPTERS the boundary state lists",
                    "the round is pointed at the unbuilt chapters first"
    assert_includes text, "when the line reads none, mine the UNMINED sources", "DR-29's counter keeps its turn"
    assert_includes text, "pass chapter_position=<N>", "habit 1 — the claim carries the chapter it answers"
    assert_includes text, "frontier_add chapter_position=<N>", "habit 2 — the need is filed beside the chapter"
    assert_includes text, "chapter_build chapter_position=<N> note=<one sentence>",
                    "habit 3 — the round declares the chapters it worked"
    assert_includes text, "A chapter with none of these reads UNBUILT and the next decompose round starts there again",
                    "the gate is taught at the source"
  end

  def test_the_decompose_row_names_no_census_write_tool
    %w[claim_add evidence_add claim_set].each do |name|
      refute_includes decompose_row[1], name,
                      "the prompt names the parameter; the registry teaches the tool names (the abstraction pin)"
    end
  end

  def test_the_amendment_is_a_logged_instrument_change
    provenance = decompose_row[2]
    assert_includes provenance, "amended 2026-12-05 by I26 coverage-gate"
    assert_includes provenance, "I01 DR-31", "the decision is named"
    assert_includes provenance, "a logged instrument change", "truth quest K69 — the prompt is the codebook"
    assert_includes decompose_row[1], "The citable corpus starts EMPTY: you build it", "the landed clauses stay"
    assert_includes decompose_row[1], "THIS phase: work up to %{fan_out} direction(s)",
                    "I47: the hard-coded breadth setting is the resolved band's fan-out ceiling"
    assert_includes decompose_row[1], "the θ band is %{theta} (%{effort} effort per direction, %{order})"
  end

  def test_the_prompt_puts_the_instruction_before_the_listing_it_names
    chapter(position: 1)

    text = instructions
    task_at = text.index("START from the UNBUILT CHAPTERS the boundary state lists")
    refute_nil task_at, "the task text carries the instruction"
    listing_at = text.index("UNBUILT CHAPTERS (1): 1 \"chapter 1\"")
    refute_nil listing_at
    assert_operator task_at, :<, listing_at, "part 1 (the task) precedes part 4 (the boundary state)"
    assert_operator text.index("TASK: THE SYSTEM"), :<, task_at, "the preamble rides first, as ever"
  end
end
