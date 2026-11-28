# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# The QUEST-PHASE prompt (PhaseContract — the autonomous loop's context,
# not the briefing's): the 2026-11-28 shakedown fix pins the topic part.
# The prompt used to carry "enumerate the topic's clusters" WITHOUT the
# topic — the agent confabulated one from tool-fixture examples (Brinson,
# from design/I05 fixtures) and honestly flagged its own guess. The
# prompt now names the quest's topic and carries the briefing's DR-14
# questions, numbered.
class PhaseContractTest < Minitest::Test
  def setup
    OrchestratorFixtures.sweep_all(conn)
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "frontier-build",
                                     round_no: 3, attempt_no: 1, state: "pending")
    @session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                         phase_id: @phase_id, mode: "autonomous",
                                         driver: "orchestrator", model: "engine-test-model")
    conn[:tool_config].insert(key: "phase_task_text.frontier-build", num_value: nil,
                              text_value: "Enumerate the topic's clusters.", provenance: "test")
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def contract
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: {id: @session_id, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id},
      config: {engine: Kquest::Engine.config(conn), tools: {}, process: {},
               model_config: {}, stop_rules: conn[:stop_rules].to_a}
    )
  end

  def test_the_prompt_names_the_topic_and_carries_the_briefing_questions
    conn[:quests].where(id: @quest_id).update(topic: "ruby fibers vs other green threads")
    conn[:phases].where(id: @phase_id).update(
      result: Sequel.lit("?::jsonb", JSON.generate(
        "topic_questions" => ["where does the fiber context switch live?",
                              "what is goroutine stack growth?"]
      ))
    )
    instructions = contract.assemble_context(0).fetch(:instructions)
    assert_includes instructions, "TOPIC: ruby fibers vs other green threads"
    assert_includes instructions, "TOPIC_QUESTIONS (the briefing's decomposition"
    assert_includes instructions, "1. where does the fiber context switch live?"
    assert_includes instructions, "2. what is goroutine stack growth?"
  end

  def test_the_prompt_distinguishes_the_quest_budget_from_the_context_window
    conn[:quests].where(id: @quest_id).update(topic: "the budget probe")
    instructions = contract.assemble_context(0).fetch(:instructions)
    assert_includes instructions, "BUDGETS:",
                   "the budgets line rides the status surface"
    assert_includes instructions, "NOT yours to ration",
                   "the quest's token ledger is not the agent's constraint"
    assert_includes instructions, "THIS session's",
                   "the context window is — never skip a needed read to save tokens"
  end

  def test_the_topic_alone_when_no_questions_recorded
    conn[:quests].where(id: @quest_id).update(topic: "the bare topic")
    instructions = contract.assemble_context(0).fetch(:instructions)
    assert_includes instructions, "TOPIC: the bare topic"
    refute_includes instructions, "TOPIC_QUESTIONS"
  end
end
