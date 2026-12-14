# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# The QUEST-PHASE prompt (PhaseContract — the autonomous loop's context,
# not the briefing's): the 2026-11-28 shakedown fix pins the topic part.
# The prompt used to carry "enumerate the topic's clusters" WITHOUT the
# topic — the agent confabulated one from tool-fixture examples (Brinson,
# from the I05 tool fixtures) and honestly flagged its own guess. The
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
    conn[:tool_config].where(key: "phase_task_text.frontier-build").delete
    conn[:tool_config].insert(key: "phase_task_text.frontier-build", num_value: nil,
                              text_value: "Enumerate the topic's clusters.", provenance: "test")
    # The shared preamble row (I19) — every kind's text carries it.
    OrchestratorFixtures.seed_preamble(conn)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # A chapter row — the repointed source of the prompt's question lines.
  def chapter(position:, title:, intent: nil, state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, intent: intent, state: state, source: "propose")
  end

  def contract(process: {})
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: {id: @session_id, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id},
      config: {engine: Kquest::Engine.config(conn), tools: {}, process: process,
               model_config: {}, stop_rules: Kquest::Routing::StopRules.rows}
    )
  end

  # I50 `proposal-unit`: the questions are the ACCEPTED CHAPTERS' own text
  # (`intent || title`, position order) — the `phases.result` carrier is not
  # read, and a planted one proves it.
  def test_the_prompt_names_the_topic_and_carries_the_accepted_chapters_questions
    conn[:quests].where(id: @quest_id).update(topic: "ruby fibers vs other green threads")
    chapter(position: 1, title: "the switch", intent: "where does the fiber context switch live?")
    chapter(position: 2, title: "what is goroutine stack growth?")
    conn[:phases].where(id: @phase_id).update(
      result: Sequel.lit("?::jsonb", JSON.generate("topic_questions" => ["a dead carrier"]))
    )
    instructions = contract.assemble_context(0).fetch(:instructions)
    assert_includes instructions, "TOPIC: ruby fibers vs other green threads"
    assert_includes instructions, "TOPIC_QUESTIONS (the accepted skeleton's questions — your anchors):"
    assert_includes instructions, "1. where does the fiber context switch live?"
    assert_includes instructions, "2. what is goroutine stack growth?",
                    "no intent → the title, on both lines"
    refute_includes instructions, "a dead carrier", "the carrier is not read"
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

  def test_the_topic_alone_when_no_chapters_exist
    conn[:quests].where(id: @quest_id).update(topic: "the bare topic")
    instructions = contract.assemble_context(0).fetch(:instructions)
    assert_includes instructions, "TOPIC: the bare topic"
    refute_includes instructions, "TOPIC_QUESTIONS"
  end

  # ── I06-RS A4: the three-zero definitions ride EVERY phase prompt, and
  # the turn-end remediation hook is bounded by the quest-local cap ──

  def test_the_prompt_carries_the_three_zero_definitions
    instructions = contract.assemble_context(0).fetch(:instructions)

    assert_includes instructions, "GRAPH ZERO LAWS:"
    assert_includes instructions,
                   Kquest::Orchestrator::PhaseContract::THREE_ZERO_DEFINITIONS,
                   "the round-4 misdefinition case: the definitions are IN the prompt, " \
                   "never guessed"
  end

  def mint_dual_arm_claim
    from = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: 1, text: "the dual-arm claim",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
      terminal_type: "primary-empirical", terminal_basis: "the shakedown"
    )
    to = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: 2, text: "the grounding claim",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    )
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: from,
                                    parent_claim_id: to, position: 1)
  end

  def test_terminal_remediation_is_the_bounded_remediation_message
    mint_dual_arm_claim
    c = contract

    first = c.terminal_remediation
    assert_match(/REMEDIATION: the three-zeros sweep is RED/, first.to_s)
    assert_match(/bare_claims=1 unreferenced=2 dual_arm_claims=1/, first.to_s,
                 "the status line carries the three values (the grounding claim is bare, " \
                 "both claims unanchored — the definitions' own reading)")
    assert_includes first, Kquest::Orchestrator::PhaseContract::THREE_ZERO_DEFINITIONS
    assert_match(/REPAIR DIRECTIVE: repair the graph now/, first.to_s)

    second = c.terminal_remediation
    assert_match(/remediation 2\/2/, second.to_s, "the per-instance counter advances")

    assert_nil c.terminal_remediation,
               "at/over cap → nil (accept — the boundary then refuses exactly as today)"
  end

  def test_terminal_remediation_honors_the_quest_local_cap
    mint_dual_arm_claim
    assert_nil contract(process: {"phase.repair_teach_cap" => 0}).terminal_remediation,
               "cap 0: the first terminal is accepted — no remediation turn"
  end

  def test_terminal_remediation_is_nil_when_the_zeros_hold
    assert_nil contract.terminal_remediation,
               "zeros_ok → nil (accept) — no consult noise on a clean graph"
  end
end
