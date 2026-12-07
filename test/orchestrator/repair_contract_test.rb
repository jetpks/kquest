# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/repair_contract"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/transcript_ledger"

# The RepairContract (I06-RS A2): the BriefingContract shape bound to an open
# RepairSession — the four parts of the repair assembly (the frozen REPAIR
# PROMPT LAW, the carried stop markers as provenance, the three-zero
# definitions referenced from PhaseContract, the parity status surface) and
# the durable conversation rebuilt from the ledger blob (L7). NO
# phase_task_text row is required — the repair law is a frozen constant, so
# the phase-less paused quest edge assembles. Keyless.
class RepairContractTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, state: "paused")
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                     round_no: 3, attempt_no: 1, state: "complete",
                                     started_at: Time.now, ended_at: Time.now)
    @session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                         phase_id: @phase_id, mode: "interactive",
                                         driver: "operator", model: "operator",
                                         purpose: "repair")
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def session_hash
    {id: @session_id, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
     model: "operator", driver: "operator"}
  end

  def config(process: {})
    {engine: Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} },
     tools: Kquest::Tools.config(conn),
     process: process,
     model_config: {},
     stop_rules: conn[:stop_rules].order(:rule_id).to_a}
  end

  def ledger
    @ledger ||= Kquest::Engine::TranscriptLedger.new(conn: conn, session: session_hash)
  end

  def contract(process: {})
    Kquest::Orchestrator::RepairContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: session_hash, config: config(process: process), ledger: ledger
    )
  end

  def plant_stop_marker
    conn[:phases].where(id: @phase_id).update(
      result: Sequel.lit("?::jsonb", JSON.generate(
        "stop" => {"rule_id" => "graph_invalid", "phase_no" => 3, "phase_kind" => "decompose",
                   "reason" => "the three-zeros sweep refused the boundary (bare=0 " \
                               "unreferenced=0 dual_arm=2)",
                   "route" => "stop-loud"}
      ))
    )
  end

  # ── part 1: the REPAIR PROMPT LAW (a frozen constant, never config) ──

  def test_the_repair_law_is_present_and_names_the_session_shape
    instructions = contract.assemble_context(0).fetch(:instructions)

    assert_includes instructions, Kquest::Orchestrator::RepairContract::REPAIR_PROMPT_LAW
    assert_includes instructions, "NOT a general quest chat"
    assert_includes instructions, "repair directive"
    assert_includes instructions, "repair summary"
    assert_includes instructions, "resumeability"
  end

  def test_no_phase_task_text_row_is_required
    # The briefing assembly raises LOUD without its seeded task row; the
    # repair law is a constant — the assembly works over a swept tool_config
    # (the phase-less paused quest edge).
    conn[:tool_config].delete

    instructions = contract.assemble_context(0).fetch(:instructions)

    assert_includes instructions, "REPAIR SESSION:"
  end

  # ── part 2: the carried STOP MARKERS as provenance ──────────────────

  def test_the_failing_stop_marker_rides_as_provenance
    plant_stop_marker

    instructions = contract.assemble_context(0).fetch(:instructions)

    assert_includes instructions, "STOP MARKERS (provenance"
    assert_includes instructions, "PROCESS_STOP: graph_invalid at phase 3 (decompose)"
    assert_includes instructions, "dual_arm=2"
    assert_includes instructions, "stop-loud"
  end

  def test_no_markers_is_no_marker_section
    refute_includes contract.assemble_context(0).fetch(:instructions), "STOP MARKERS"
  end

  # ── part 3: the three-zero definitions (referenced, never re-worded) ──

  def test_the_three_zero_definitions_are_referenced_from_phase_contract
    instructions = contract.assemble_context(0).fetch(:instructions)

    assert_includes instructions, "GRAPH ZERO LAWS:"
    assert_includes instructions, Kquest::Orchestrator::PhaseContract::THREE_ZERO_DEFINITIONS,
                  "referenced ONCE from PhaseContract — never re-worded"
  end

  # ── part 4: the parity status surface ────────────────────────────────

  def test_the_status_surface_carries_the_parity_fields_without_briefing_state
    instructions = contract.assemble_context(0).fetch(:instructions)

    assert_match(/STATUS: .*bare_claims=0 unreferenced=0 dual_arm_claims=0/, instructions)
    refute_includes instructions, "agenda_staged",
                   "a repair session steers the graph, not the briefing"
  end

  # ── the inherited halves (the BriefingContract shape) ────────────────

  def test_the_durable_conversation_is_rebuilt_from_the_ledger_blob
    Sync do
      ledger.append_operator!(body: "clear the terminals on K9 and K11")
      ledger.record_tool_result!(tool: "claim_set", args: {node: "K9"},
                                 content: "K9 updated", is_error: false)
      ledger.append_turn(
        final: Fast::Completions::Message.assistant(
          [{type: :text, text: "K9 cleared."},
           {type: :tool_call, id: "call-1", name: "claim_set", arguments: {node: "K9"}}]
        ), turn: 0
      )
      ledger.append_operator!(body: "now K11, then re-check status")
    end

    messages = contract.assemble_context(0).fetch(:messages)

    assert_equal 4, messages.size, "operator + assistant(+tool result) + operator"
    assert_equal :user, messages[0].role
    assert_equal "clear the terminals on K9 and K11", messages[0].content
    assert_equal :tool_result, messages[2].role
    assert_equal "call-1", messages[2].tool_call_id, "the tool_result pairs the assistant's id"
    assert_equal :user, messages[3].role
    assert_equal "now K11, then re-check status", messages[3].content,
                 "the newest operator line IS the new message"
  end

  def test_terminal_and_max_turns_are_the_briefing_contract_shapes
    chat = Fast::Completions::Chat.new(client: Object.new, model: Object.new)
    assert_equal false, contract.terminal?(turn: 0, chat: chat), "turn 0 is never terminal"
    chat.add_message(Fast::Completions::Message.user("op"))
    chat.add_message(Fast::Completions::Message.assistant([{type: :text, text: "the summary"}]))
    assert_equal true, contract.terminal?(turn: 1, chat: chat)
    assert_equal 64, contract.max_turns
    assert_equal 12, contract(process: {"phase.max_turns" => 12}).max_turns
  end
end
