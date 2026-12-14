# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/orchestrator/phase_runner"

# THE BOUNDARY NAMES THE TREE (I48 `question-tree`; BRIEF §6 L17, §3; AC6).
# The REAL `PhaseContract` renders a `TREE:` line in EVERY kind's boundary
# state — per chapter, its open question count and deepest live descent, then
# the map's own — and the settle / survey queue lines name each question's
# position, so the agent reads at the boundary whether it is working a root or
# a descent.
class QuestionBoundaryTest < Minitest::Test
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
    conn[:tool_config].where(key: "ui.listing_cap.frontier").delete
    conn[:tool_config].insert(key: "ui.listing_cap.frontier", num_value: 50,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  def config
    {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
     process: {}, model_config: {}, stop_rules: []}
  end

  # A fresh phase row per call: (quest, kind, round_no, attempt_no) is unique,
  # so the mint carries its own counter.
  def phase_id(kind, round_no = nil)
    @phase_seq = (@phase_seq || 0) + 1
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                         round_no: round_no || (100 + @phase_seq), state: "pending",
                         created_at: Time.now - 600)
  end

  def instructions(kind, at: nil)
    pid = at || phase_id(kind)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: pid).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: pid, model: "test-model"},
      config: config
    ).assemble_context(0).fetch(:instructions)
  end

  def chapter(position:, title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def question(need:, at:, chapter_id: nil, parent_id: nil, phase: nil)
    row = {user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: 3, relevance: 3,
           state: "open", spawned_by_phase_id: phase || phase_id("descent"),
           opened_at: Time.now + at, parent_id: parent_id}
    if chapter_id
      row[:chapter_id] = chapter_id
      row[:chapter_set_by] = "model"
    end
    if parent_id
      row[:expansion_kind] = "refinement"
      row[:expansion_set_by] = "model"
      row[:expansion_reason] = "why"
    end
    conn[:frontier_entries].insert(row)
  end

  def tree_line(text) = text.lines.map(&:chomp).find { |l| l.start_with?("TREE: ") }

  def test_every_kind_carries_the_tree_line
    ch = chapter(position: 1, title: "the only chapter")
    question(need: "a filed question", at: -300, chapter_id: ch)

    %w[decompose frontier-build descent synthesis verification descent-drain settle corroborate
       explore survey remediate].each do |kind|
      assert_equal "TREE: ch.1 \"the only chapter\" open=1 depth=1 · map open=0",
                   tree_line(instructions(kind)), "#{kind} carries the TREE line"
    end
  end

  def test_the_tree_line_sits_beside_the_mass_line
    ch = chapter(position: 1)
    question(need: "a filed question", at: -300, chapter_id: ch)
    text = instructions("decompose")
    lines = text.lines.map(&:chomp)
    mass_at = lines.index { |l| l.start_with?("MASS: ") }
    refute_nil mass_at
    assert_equal "TREE: ", lines[mass_at + 1][0, 6], "the TREE line follows MASS, every kind"
  end

  def test_the_tree_line_counts_a_chapters_whole_tree
    ch1 = chapter(position: 1, title: "one")
    chapter(position: 2, title: "two")
    root = question(need: "the filed root", at: -400, chapter_id: ch1)
    question(need: "its descent", at: -300, parent_id: root)
    question(need: "a map question", at: -200)

    assert_equal "TREE: ch.1 \"one\" open=2 depth=2 · ch.2 \"two\" open=0 · map open=1",
                 tree_line(instructions("settle")),
                 "a chapter's whole tree, its deepest live descent, and the map's own"
  end

  def test_the_tree_line_says_none_open_at_zero
    chapter(position: 1, title: "one")
    assert_equal "TREE: ch.1 \"one\" open=0 · map open=0", tree_line(instructions("settle"))
    conn[:chapters].where(quest_id: @quest_id).delete
    assert_equal "TREE: none open", tree_line(instructions("settle")),
                 "no chapters and nothing open still says so — never silence"
  end

  def test_the_settle_queue_names_each_questions_position
    ch = chapter(position: 1, title: "the hinge chapter")
    root = question(need: "the filed root", at: -400, chapter_id: ch)
    question(need: "its descent", at: -300, parent_id: root)

    text = instructions("settle")
    line = text.lines.map(&:chomp).find { |l| l.start_with?("SETTLE QUEUE (") }
    assert_includes line, "Q2", "the descent is named by its own alias"
    assert_includes line, "(ch.1 \"the hinge chapter\", from Q1 refinement, depth 2)"
    assert_includes line, "beside ch.1 \"the hinge chapter\", root"
  end

  def test_the_map_line_names_the_position_too
    root = question(need: "a map root", at: -300)
    question(need: "a map descent", at: -200, parent_id: root)
    line = instructions("settle").lines.map(&:chomp).find { |l| l.start_with?("MAP (unfiled") }
    assert_includes line, "[map root]"
    assert_includes line, "[map, from Q1 refinement, depth 1]"
  end

  def test_the_survey_queue_names_each_questions_position
    ch = chapter(position: 2, title: "the library chapter")
    root = question(need: "a filed untried question", at: -300, chapter_id: ch)
    question(need: "its descent", at: -200, parent_id: root)

    line = instructions("survey").lines.map(&:chomp).find { |l| l.start_with?("SURVEY QUEUE (") }
    assert_includes line, "beside ch.2 \"the library chapter\", root"
    assert_includes line, "from Q1 refinement, depth 2"
  end
end

Minitest.after_run { puts "QUESTION_BOUNDARY_OK" }
