# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../support/identity_fixtures"

# I24 `map-visibility` (I05 DR-16) — THE SKELETON IN EVERY PROMPT. Before
# this the prompt carried `TOPIC_QUESTIONS 1..N` and never said a chapter
# list existed: decompose r1 believed "no chapters yet" nineteen minutes
# after six chapters were seeded. `PhaseContract#topic_text` now renders
# the `chapters` TABLE under the topic questions for EVERY kind (every
# prompt is assembled through the one method); a quest with no chapter rows
# says so — never silence.
class TopicSkeletonTest < Minitest::Test
  # ck_phases_kind's ten work kinds (briefing has its own contract).
  KINDS = %w[decompose frontier-build descent synthesis verification descent-drain
             settle corroborate explore survey].freeze
  HEADER = "CHAPTERS (the skeleton — chapter N answers question N above):".freeze

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    seed_rows
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  # The config tables are swept by the shared cleanup (the standing law):
  # re-heal the rows through the seeds file itself.
  def seed_rows
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def config
    {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
     process: {}, model_config: {}, stop_rules: []}
  end

  def chapter(position:, state: "active", title: "chapter #{position}", intent: nil)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, intent: intent, state: state, source: "propose")
  end

  # I50 `proposal-unit`: a quest's questions ARE its chapters' `intent || title`
  # — there is no `phases.result` carrier any more, and a planted one is
  # proved unread by `test_a_planted_carrier_is_never_read` below.
  def plant_chapters(*questions, state: "active", from: 1)
    questions.each_with_index do |q, i|
      chapter(position: from + i, title: "chapter #{from + i}", intent: q, state: state)
    end
  end

  def instructions(kind)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                                    round_no: 90, state: "pending")
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: config
    ).assemble_context(0).fetch(:instructions)
  end

  def test_every_work_kind_carries_the_chapter_list_under_the_topic_questions
    chapter(position: 1, title: "the signatures chapter", intent: "what do the signatures prove")
    chapter(position: 2, title: "the key chapter", intent: "how is the key kept secret")

    KINDS.each do |kind|
      text = instructions(kind)
      questions_at = text.index("TOPIC_QUESTIONS (the accepted skeleton's questions — your anchors):")
      refute_nil questions_at, "#{kind}: the topic questions ride every prompt"
      assert_includes text, "\n1. what do the signatures prove\n2. how is the key kept secret\n",
                      "#{kind}: the questions block is byte-identical to the landed shape"
      header_at = text.index(HEADER)
      refute_nil header_at, "#{kind}: the skeleton header rides the prompt"
      assert_operator questions_at, :<, header_at, "#{kind}: the chapter list sits UNDER the questions"
      assert_includes text, "CHAPTER 1 — \"the signatures chapter\" [theta=balanced]\n" \
                            "CHAPTER 2 — \"the key chapter\" [theta=balanced]",
                      "#{kind}: one line per chapter, each carrying its resolved θ (I47)"
      assert_operator header_at, :<, text.index("STATUS:"), "#{kind}: before the status surface"
    end
  end

  def test_the_chapter_lines_come_from_the_chapters_table_in_position_order
    chapter(position: 2, title: "the second chapter", intent: "q2")
    chapter(position: 4, state: "retired", title: "the retired chapter", intent: "q4")
    chapter(position: 1, title: "the first chapter", intent: "q1")
    chapter(position: 3, state: "further_work", title: "the parked chapter", intent: "q3")

    text = instructions("settle")
    assert_includes text, "CHAPTERS (the skeleton — chapter N answers question N above):\n" \
                          "CHAPTER 1 — \"the first chapter\" [theta=balanced]\n" \
                          "CHAPTER 2 — \"the second chapter\" [theta=balanced]\n" \
                          "CHAPTER 3 — \"the parked chapter\" (further_work) [theta=balanced]\n" \
                          "CHAPTER 4 — \"the retired chapter\" (retired) [theta=balanced]",
                    "position order from the chapters table; a non-active chapter says its state; " \
                    "the θ cell is appended LAST so the state marker keeps its place (I47)"
  end

  def test_a_quest_with_no_chapters_says_so
    text = instructions("decompose")
    assert_includes text, "TOPIC: Orchestrator fixture quest\nCHAPTERS: none seeded\n",
                    "never silence"
    refute_includes text, "TOPIC_QUESTIONS", "no chapters → no question lines at all"
  end

  # AC6's positional-and-total pairing, both halves: no `intent` falls back to
  # the title on BOTH lines, and a STAGED chapter contributes to NEITHER.
  def test_the_pairing_is_positional_and_a_staged_chapter_contributes_to_neither
    chapter(position: 1, title: "the titled one", intent: nil)
    chapter(position: 2, title: "the staged one", intent: "the staged question", state: "proposed")

    text = instructions("settle")
    assert_includes text, "\n1. the titled one\n", "no intent → the title, on the question line"
    refute_includes text, "the staged question", "a staged chapter contributes to neither line"
    refute_includes text, '"the staged one"', "nor to the CHAPTERS list"
    assert_includes text, 'CHAPTER 1 — "the titled one" [theta=balanced]' 
  end

  def test_a_planted_carrier_is_never_read
    conn[:phases].insert(
      user_id: @user_id, quest_id: @quest_id, kind: "decompose", round_no: 1, state: "complete",
      result: Sequel.lit("?::jsonb",
                         JSON.generate({"topic_questions" => ["a dead carrier's question"]}))
    )
    text = instructions("decompose")
    refute_includes text, "a dead carrier's question",
                    "the phases.result topic_questions carrier is not read any more"
  end

  def test_chapters_are_listed_even_when_no_phase_carries_anything
    chapter(position: 1, title: "the seeded chapter")

    assert_includes instructions("corroborate"), "CHAPTER 1 — \"the seeded chapter\""
  end

  def test_another_quests_chapters_are_invisible
    chapter(position: 1, title: "this quest's chapter")
    other_user = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                     github_uid: SecureRandom.uuid,
                                     username: "u#{SecureRandom.hex(6)}", name: "Other Fixture",
                                     created_at: Time.now)
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: other_user, topic: "elsewhere",
                                       web_call_budget: 16, token_budget: 1_000_000,
                                       spend_budget_usd: 1.0)
    conn[:chapters].insert(user_id: other_user, quest_id: other_quest, position: 1,
                           title: "the foreign chapter", state: "active", source: "test")

    text = instructions("explore")
    assert_includes text, "CHAPTER 1 — \"this quest's chapter\""
    refute_includes text, "the foreign chapter"

    conn[:chapters].where(quest_id: other_quest).delete
    conn[:quests].where(id: other_quest).delete
    conn[:users].where(id: other_user).delete
  end
end
