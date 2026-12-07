# frozen_string_literal: true

require_relative "../test_helper"
require "kernel/sync"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/repair_executor"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"

# The RepairExecutor (I06-RS A2): the generalized BriefingExecutor seam —
# the FULL registered surface (the registration IS the restriction), the
# RepairContract, the repair-door refusal wording — with the briefing
# executor's queue mechanics INHERITED, never duplicated. A mutating repair
# call lands its tool_calls row; a write-time refusal (the edge_add dual-arm
# class, the frozen 50th fixture) returns in-band teaching and audits
# ok: false. Keyless (the mock rigs ARE the wires).
class RepairExecutorTest < Minitest::Test
  # repair_executor — the mutating repair call's audit row lands on another connection
  non_transactional! "the mutating repair call's audit row lands on another connection"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @completions = MockCompletionsServer.new.start
    tenancy = OrchestratorFixtures.mint_tenancy(conn, state: "paused")
    @user_id = tenancy[:user_id]
    @quest_id = tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                     round_no: 3, attempt_no: 1, state: "complete",
                                     started_at: Time.now, ended_at: Time.now)
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "repair-test-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "repair-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
    @session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                         phase_id: @phase_id, mode: "interactive",
                                         driver: "operator", model: "repair-test-provider",
                                         purpose: "repair")
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @liveness_before = @supervisor.live_sessions.dup
    @executor = Kquest::Orchestrator::RepairExecutor.new(conn: conn, supervisor: @supervisor)
  end

  def teardown
    @completions&.stop
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def session_row
    conn[:sessions].where(id: @session_id).first
  end

  def quest_row
    conn[:quests].where(id: @quest_id).first
  end

  def enqueue(body, seq)
    conn[:briefing_turns].insert(user_id: @user_id, quest_id: @quest_id,
                                 session_id: @session_id, seq: seq, body: body)
  end

  def run_exchange
    Sync do
      row = @executor.consume_next!(quest: quest_row, session: session_row)
      @executor.exchange!(quest: quest_row, session: session_row, row: row)
    end
  end

  def mint_dual_arm_claims
    # K1 carries a typed terminal AND a derives_from edge — the frozen
    # dual-arm violation the shakedown stop-loud was built on.
    from = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: 1,
      text: "the terminal-bearing claim",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
      terminal_type: "primary-empirical", terminal_basis: "the shakedown stop-loud"
    )
    to = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: 2, text: "the grounding claim",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    )
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: from,
                                    parent_claim_id: to, position: 1)
    [from, to]
  end
  def test_the_surface_is_the_full_registered_operator_surface
    assert_equal Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE, @executor.surface,
                 "the repair exchange registers the FULL surface (the plan's pre-ruling)"
    assert_includes @executor.surface, "claim_add"
    assert_includes @executor.surface, "edge_add"
    assert_includes @executor.surface, "source_read"
    assert_includes @executor.surface, "web_search"
  end

  def test_a_mutating_repair_call_lands_its_tool_calls_row
    enqueue("mint the missing claim", 1)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "rx1", name: "claim_add",
                                      arguments: {text: "the repaired claim"}}]},
      {type: :text, content: "repair summary: claim minted — resumeability: not yet, " \
                             "the frontier needs closing"}
    ])

    verdict = run_exchange

    assert_equal :completed, verdict
    rows = conn[:tool_calls].where(session_id: @session_id).to_a
    assert_equal 1, rows.size
    assert_equal "claim_add", rows.first[:tool]
    assert rows.first[:ok], "the mutating call executed and audited ok"
    assert_equal 1, conn[:claims].where(quest_id: @quest_id).count, "the mutation LANDED"
    assert_nil conn[:sessions].where(id: @session_id).get(:ended_at),
               "the executor never banks the operator session (held-by-row until sign-off)"
    refute_includes @supervisor.live_sessions, @session_id,
                    "the in-process claim released after the exchange"
    assert_equal @liveness_before, @supervisor.live_sessions
  end

  def test_a_write_time_dual_arm_refusal_returns_in_band_teaching_and_audits_ok_false
    from_id, = mint_dual_arm_claims
    enqueue("wire K1 to K2", 1)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "rx2", name: "edge_add",
                                      arguments: {from: "K1", to: "K2",
                                                  type: "derives_from"}}]},
      {type: :text, content: "repair summary: the dual-arm refusal taught — resumeability: " \
                             "red until the terminal is cleared via claim_set"}
    ])

    verdict = run_exchange

    assert_equal :completed, verdict, "a refusal-that-teach rides IN BAND — the exchange continues"
    row = conn[:tool_calls].where(session_id: @session_id, tool: "edge_add").first
    refute_nil row, "the refused call still audits"
    refute row[:ok]
    result = row[:result].is_a?(String) ? JSON.parse(row[:result]) : row[:result]
    assert_equal true, result["is_error"]
    assert_includes result["content"], "REFUSAL: DUAL-ARM",
                    "the frozen 50th fixture class guards the repair path too (byte-matched)"
    assert_includes result["content"], "claim_set",
                    "the teaching names the clear path"
    assert_empty conn[:claim_derivations].where(claim_id: from_id)
                            .where(Sequel[:position] > 1),
                 "the refused edge must not write (the mint's own derivation row is the " \
                 "dual-arm shape, position 1)"
  end

  def test_an_unregistered_call_is_refused_naming_the_repair_surface
    # The registration IS the restriction — even at the FULL surface,
    # subagent tools are not the operator's repair surface.
    enqueue("spawn a survey", 1)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "rx3", name: "subagent_spawn",
                                      arguments: {profile: "survey"}}]},
      {type: :text, content: "understood — working within the repair surface"}
    ])

    verdict = run_exchange

    assert_equal :completed, verdict
    row = conn[:tool_calls].where(session_id: @session_id, tool: "subagent_spawn").first
    refute_nil row
    result = row[:result].is_a?(String) ? JSON.parse(row[:result]) : row[:result]
    assert_equal true, result["is_error"],
                 "the interception lands an is_error teaching result (the landed harness law)"
    assert_includes result["content"], "no such tool: subagent_spawn"
    assert_includes result["content"], "claim_add", "the refusal names the legal surface"
  end

  def test_the_missing_binding_phase_refusal_names_the_repair_door
    # The FK (fk_sessions_phase) makes a phase-less session row uninsertable
    # — the requirement's seam is exercised directly (the wording IS the
    # override; the queue row is untouched either way).
    error = assert_raises(Kquest::Engine::Error) do
      @executor.send(:require_binding_phase!, id: @session_id, phase_id: SecureRandom.uuid)
    end

    assert_includes error.message, "the repair exchange cannot assemble"
    assert_includes error.message, "the repair door"
    assert_empty conn[:briefing_turns].where(session_id: @session_id).to_a,
                 "no turn was enqueued — nothing consumed"
  end
end
