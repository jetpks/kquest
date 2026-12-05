# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/orchestrator/briefing_contract"
require_relative "../../lib/kquest/engine/loop_driver"
require_relative "../../lib/kquest/engine/session_supervisor"

# The turn-end three-zeros guard (I06-RS A4): an invalid graph at a
# phase-ending terminal does NOT accept the terminal — the LoopDriver's
# respond_to?-guarded seam consults the contract's `terminal_remediation`,
# which rides the remediation (the status line + the THREE-ZERO DEFINITIONS +
# the repair directive) into the conversation as a USER message, lands a
# durable `teaching` line, publishes the assurance alert, and CONTINUES the
# loop. Bounded: under-cap remediation then a clean graph accepts; at/over
# the quest-local cap accepts and the boundary refuses exactly as today.
# BriefingContract has NO hook — the seam is inert there. Keyless.
class TerminalGuardTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @completions = MockCompletionsServer.new.start
    @alerts = []
    @publisher = Object.new
    @publisher.define_singleton_method(:publish_quest) do |qid, type, data|
      @alerts_target << [type, data]
    end
    @publisher.instance_variable_set(:@alerts_target, @alerts)
  end

  def teardown
    @completions&.stop
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def mint_rig(process_config: {})
    t = OrchestratorFixtures.mint_tenancy(conn, process_config: process_config)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                     round_no: 1, attempt_no: 1, state: "running",
                                     started_at: Time.now)
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "guard-test-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "guard-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
    # The phase task text row is config data the cleanup sweep empties — the
    # tests mint their own (the standing law).
    conn[:tool_config].where(key: "phase_task_text.decompose").delete
    conn[:tool_config].insert(key: "phase_task_text.decompose",
                              text_value: "Decompose the topic into claims.",
                              provenance: "test-minted config data")
    # The shared preamble row (I19) — every kind's text carries it.
    OrchestratorFixtures.seed_preamble(conn)
    @session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                         phase_id: @phase_id, mode: "autonomous",
                                         driver: "orchestrator", model: "guard-test-model")
    # The invalid graph the round-4 incident minted: a claim carrying BOTH a
    # terminal and a derives_from edge.
    from = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: 1, text: "the dual-arm claim",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
      terminal_type: "primary-empirical", terminal_basis: "the shakedown"
    )
    to = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: 2, text: "the grounding claim",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
      terminal_type: "definitional-mathematical", terminal_basis: "the grounded definition"
    )
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: from,
                                    parent_claim_id: to, position: 1)
    # Both claims carry evidence anchors — the repair (clearing the terminal)
    # must leave ALL THREE zeros holding, not trade dual_arm for unreferenced.
    # ONE evidence row anchors BOTH claims (the edges are the anchor; the
    # quest-range uniqueness forbids duplicate ranges per source).
    snapshot = "fixture snapshot bytes for anchoring"
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source.fetch(:id),
                                         reading: "the anchored reading",
                                         byte_start: 0, byte_end: 6,
                                         snapshot_byte_count: snapshot.bytesize)
    [from, to].each_with_index do |claim_id, i|
      conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id,
                                   evidence_id: evidence_id, relation: "supports",
                                   claim_id: claim_id, position: i + 1)
    end
    [from, to]
  end

  def build_driver(contract)
    row = conn[:llm_providers].where(name: "guard-test-provider").first
    session = {id: @session_id, user_id: @user_id, quest_id: @quest_id,
               phase_id: @phase_id, model: row.fetch(:model_id)}
    desk = Kquest::Engine::ProviderDesk.new(conn: conn, provider_row: row, session: session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    config = {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
              process: {}, model_config: {}, stop_rules: conn[:stop_rules].order(:rule_id).to_a}
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(session.fetch(:id))
    budgeter = Kquest::Engine::ContextBudgeter.new(conn: conn, session: session, desk: desk,
                                                   config: config.fetch(:engine))
    governor = Kquest::Engine::RetryGovernor.new(conn: conn, config: config.fetch(:engine),
                                                 supervisor: supervisor,
                                                 sleeper: ->(_s) {})
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger,
                                              config: config.fetch(:engine),
                                              write_guard: supervisor.write_guard_for(session),
                                              budgeter: budgeter)
    tools = Kquest::Tools.registry(
      Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE,
      conn: conn, session: session, ledger: ledger, config: config.fetch(:tools)
    )
    chat = Fast::Completions::Chat.new(client: desk.client, model: desk.model)
    context = contract.assemble_context(0)
    chat.with_instructions(context[:instructions]) if context[:instructions]
    Array(context[:messages]).each { |m| chat.add_message(m) }
    driver = Kquest::Engine::LoopDriver.new(conn: conn, desk: desk, harness: harness,
                                            ledger: ledger, budgeter: budgeter, watch: nil,
                                            governor: governor, supervisor: supervisor,
                                            contract: contract, config: config.fetch(:engine),
                                            tools: tools, chat: chat,
                                            publisher: @publisher,
                                            sleeper: ->(_s) {})
    [driver, ledger]
  end

  def phase_contract(process_config: {})
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: {id: @session_id, user_id: @user_id, quest_id: @quest_id,
                phase_id: @phase_id, model: "guard-test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: process_config, model_config: {},
               stop_rules: conn[:stop_rules].order(:rule_id).to_a}
    )
  end

  def assurance_alerts
    @alerts.select { |t, _| t == "assurance_alert" }
  end

  # ── the guard end-to-end ──────────────────────────────────────────────

  def test_an_invalid_graph_at_a_phase_ending_terminal_is_not_accepted
    mint_rig
    # Turn 0: a read (status — never terminal at turn 0). Turn 1: the model
    # ends the phase over an invalid graph → remediation. Turn 2: the model
    # repairs (claim_set clears the terminal). Turn 3: the clean graph → the
    # terminal accepted.
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "gx0", name: "status", arguments: {}}]},
      {type: :text, content: "the phase summary — done"},
      {type: :tool_use, tool_calls: [{id: "gx1", name: "claim_set",
                                      arguments: {node: "K1", terminal: nil}}]},
      {type: :text, content: "the graph is clean — all three zeros hold"}
    ])
    driver, ledger = build_driver(phase_contract)

    verdict = Sync { driver.run }

    assert_equal :terminal, verdict, "the loop CONTINUED through the remediation and ended clean"
    requests = @completions.captured_requests
    assert_equal 4, requests.size, "read → remediation → repair tool call → clean terminal"
    correction = requests[2]["messages"].last
    assert_equal "user", correction["role"], "the remediation rides as a USER message"
    assert_match(/REMEDIATION: the three-zeros sweep is RED/, correction["content"].to_s)
    assert_match(/bare_claims=0 unreferenced=0 dual_arm_claims=1/, correction["content"].to_s,
                 "the status line carries the three values")
    assert_match(/TERMINATES or DERIVES, never both/, correction["content"].to_s,
                 "the DEFINITIONS ride the remediation")
    assert_match(/REPAIR DIRECTIVE: repair the graph now/, correction["content"].to_s)
    assert_match(/remediation 1\/2/, correction["content"].to_s)

    # The durable transcript `teaching` line.
    lines = ledger.sink.blobs.values.join.split("\n").map { |l| JSON.parse(l) }
    teaching = lines.find { |l| l["type"] == "teaching" }
    assert teaching, "the teaching line landed in the blob"
    assert_match(/REMEDIATION:/, teaching["body"])

    # The assurance alert (predicate graph_invalid_terminal).
    alert = assurance_alerts.find { |_, d| d["predicate"] == "graph_invalid_terminal" }
    refute_nil alert, "the guard published its assurance alert"

    # The repair actually landed: the graph is clean at the accepted terminal.
    assert_nil conn[:claims].where(quest_id: @quest_id, quest_seq: 1).get(:terminal_type)
  end

  def test_the_phase_prompt_carries_the_three_zero_definitions
    mint_rig

    instructions = phase_contract.assemble_context(0).fetch(:instructions)

    assert_includes instructions, "GRAPH ZERO LAWS:"
    assert_includes instructions,
                   Kquest::Orchestrator::PhaseContract::THREE_ZERO_DEFINITIONS,
                   "every phase kind carries the definitions (the round-4 misdefinition case)"
  end

  def test_at_cap_the_terminal_is_accepted_and_the_boundary_refuses_into_remediate
    # cap 0: the FIRST terminal is accepted (no remediation) — and the
    # still-invalid graph is still REFUSED at the boundary; since I30 (I01
    # DR-32) the refusal routes loudly to a fresh `remediate` round instead of
    # stopping the quest (the sweep itself is unchanged).
    mint_rig(process_config: {"phase.repair_teach_cap" => 0})
    @completions.script([{type: :text, content: "the phase summary — done"}])
    driver, = build_driver(phase_contract(process_config: {"phase.repair_teach_cap" => 0}))

    verdict = Sync { driver.run }

    assert_equal :terminal, verdict, "at/over cap → accept"
    assert_equal 1, @completions.captured_requests.size, "no remediation turn ran"
    assert_empty assurance_alerts.select { |_, d| d["predicate"] == "graph_invalid_terminal" }

    # The boundary refuses — the phase is marked complete first (the real
    # flow: the boundary runs AFTER the attempt completes).
    conn[:phases].where(id: @phase_id).update(state: "complete", ended_at: Time.now)
    runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn)
    )
    phase = conn[:phases].where(id: @phase_id).first
    quest = conn[:quests].where(id: @quest_id).first
    verdict = runner.evaluate_boundary(quest: quest, phase: phase,
                                       config: runner.send(:read_config, quest),
                                       event: "phase_complete")
    assert_equal :entered, verdict, "the refusal routes to remediate (I30) — never a silent continue"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "remediate").first
  end

  def test_over_cap_remediations_stop_remediating
    # cap 1: one remediation, then the second terminal attempt is accepted.
    mint_rig(process_config: {"phase.repair_teach_cap" => 1})
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "gy0", name: "status", arguments: {}}]},
      {type: :text, content: "the phase summary — done"},
      {type: :text, content: "still red but the cap is spent — accepted"}
    ])
    driver, = build_driver(phase_contract(process_config: {"phase.repair_teach_cap" => 1}))

    verdict = Sync { driver.run }

    assert_equal :terminal, verdict
    requests = @completions.captured_requests
    assert_equal 3, requests.size, "exactly one remediation turn under a cap of 1"
    assert_match(/remediation 1\/1/, requests[2]["messages"].last["content"].to_s)
  end

  def test_zeros_ok_accepts_immediately_without_a_remediation
    # A clean graph at the phase-ending terminal: the contract's consult
    # sees zeros_ok → nil → the terminal accepted, no alert, no teaching.
    mint_rig
    conn[:evidence_edges].where(quest_id: @quest_id).delete
    conn[:evidence].where(quest_id: @quest_id).delete
    conn[:claim_derivations].where(quest_id: @quest_id).delete
    conn[:claims].where(quest_id: @quest_id).delete
    @completions.script([{type: :text, content: "the phase summary — done"}])
    driver, ledger = build_driver(phase_contract)

    verdict = Sync { driver.run }

    assert_equal :terminal, verdict
    assert_equal 1, @completions.captured_requests.size
    lines = ledger.sink.blobs.values.join.split("\n").map { |l| JSON.parse(l) }
    assert_empty lines.select { |l| l["type"] == "teaching" }
    assert_empty assurance_alerts.select { |_, d| d["predicate"] == "graph_invalid_terminal" }
  end

  # ── the briefing contract has NO hook — the driver seam is inert ──────

  def test_the_briefing_contract_has_no_terminal_remediation_hook
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    phase_id = conn[:phases].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                    kind: "decompose", round_no: 1, state: "pending")
    contract = Kquest::Orchestrator::BriefingContract.new(
      conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first,
      phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: t[:user_id], quest_id: t[:quest_id],
                phase_id: phase_id, model: "m", driver: "operator"},
      config: {engine: {}, tools: {}, process: {}, model_config: {}, stop_rules: []},
      ledger: Kquest::Engine::TranscriptLedger.new(
        conn: conn, session: {id: SecureRandom.uuid, user_id: t[:user_id],
                              quest_id: t[:quest_id], phase_id: phase_id, model: "m",
                              driver: "operator"}
      )
    )

    refute_respond_to contract, :terminal_remediation,
                      "byte-preservation by construction — no hook, no definitions"
  end

  def test_a_contract_without_the_hook_accepts_the_terminal_unchanged
    # The respond_to? guard: a hook-less contract's terminal is accepted on
    # the FIRST content-bearing final, exactly as today.
    mint_rig
    conn[:evidence_edges].where(quest_id: @quest_id).delete
    conn[:evidence].where(quest_id: @quest_id).delete
    conn[:claim_derivations].where(quest_id: @quest_id).delete
    conn[:claims].where(quest_id: @quest_id).delete
    @completions.script([{type: :text, content: "the phase summary — done"}])
    contract = Object.new
    contract.define_singleton_method(:assemble_context) do |_turn|
      {instructions: "the scripted phase instructions", messages: []}
    end
    contract.define_singleton_method(:terminal?) do |turn:, chat:|
      chat.complete? && turn >= 1
    end
    driver, = build_driver(contract)

    assert_equal :terminal, Sync { driver.run }
    assert_equal 1, @completions.captured_requests.size
  end
end
