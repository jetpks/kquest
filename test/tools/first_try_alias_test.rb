# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/mock_completions_server"
require "fast/completions"

# I60 first-try-tools — AC8 (R1): `claim_get` is a DISPATCH ALIAS of
# `node_get`, resolved in the harness's `intercept_unknown!` BEFORE any
# unknown handling — through the REAL dispatch (a scripted turn over the
# gem's before-hook and name lookup). The audit row is written under
# `node_get` (the per-tool first-try measurement keeps counting the real
# tool); `claim_get` is a registry row NOWHERE (ruling (c): the census's
# tool figure cannot move by an alias).
class FirstTryAliasTest < Minitest::Test
  non_transactional! "the scripted loop turns run beside the harness transaction (nfields/cmd_tuples for nil)"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @mock = MockCompletionsServer.new.start
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @quest_id = tenancy[:quest_id]
    @session_id = tenancy[:session_id]
    @phase_id = tenancy[:phase_id]
    @claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                         text: "the aliased claim")
    conn[:llm_providers].where(name: "alias-test-provider").delete
    conn[:llm_providers].insert(name: "alias-test-provider", base_url: @mock.url,
                                api_key_ref: nil, model_id: "alias-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
  end

  def teardown
    @mock&.stop
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── the rig (the finish_refusal shape: desk → ledger → supervisor →
  #    harness → driver, the gem's before-hook and lookup, LIVE) ────────

  def build_driver(tools:, contract: nil)
    row = conn[:llm_providers].where(name: "alias-test-provider").first
    session = {id: @session_id, user_id: @user_id, quest_id: @quest_id,
               phase_id: @phase_id, model: row.fetch(:model_id)}
    desk = Kquest::Engine::ProviderDesk.new(conn: conn, provider_row: row, session: session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    config = {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
              process: {}, model_config: {}, stop_rules: []}
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(session.fetch(:id))
    budgeter = Kquest::Engine::ContextBudgeter.new(conn: conn, session: session, desk: desk,
                                                   config: config.fetch(:engine))
    governor = Kquest::Engine::RetryGovernor.new(conn: conn, config: config.fetch(:engine),
                                                 supervisor: supervisor, sleeper: ->(_s) {})
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger,
                                              config: config.fetch(:engine),
                                              write_guard: supervisor.write_guard_for(session),
                                              budgeter: budgeter)
    chat = Fast::Completions::Chat.new(client: desk.client, model: desk.model)
    chat.with_instructions("alias proof")
    driver = Kquest::Engine::LoopDriver.new(conn: conn, desk: desk, harness: harness,
                                            ledger: ledger, budgeter: budgeter, watch: nil,
                                            governor: governor, supervisor: supervisor,
                                            contract: contract || terminal_contract,
                                            config: config.fetch(:engine),
                                            tools: tools, chat: chat, sleeper: ->(_s) {})
    [driver, harness, ledger]
  end

  def terminal_contract
    contract = Object.new
    contract.define_singleton_method(:assemble_context) { |_t| {instructions: "i", messages: []} }
    last = ->(chat) { chat.messages.last&.to_h }
    contract.define_singleton_method(:terminal?) do |turn:, chat:|
      message = last.call(chat)
      chat.complete? && turn >= 1 && message && message[:content].is_a?(Array) &&
        message[:content].any? { |b| b.is_a?(Hash) && b[:type] == :text && !b[:text].strip.empty? }
    end
    contract.define_singleton_method(:max_turns) { 10 }
    contract
  end

  def node_get_tool
    Kquest::Tools.build("node_get", conn: conn,
                                    session: {id: @session_id, user_id: @user_id, quest_id: @quest_id,
                                              phase_id: @phase_id, model: "alias-test-model"},
                                    ledger: nil, config: Kquest::Tools.config(conn))
  end

  def tool_results(ledger)
    ledger.sink.blobs.values.join.split("\n")
          .map { |line| JSON.parse(line) rescue nil }.compact
          .select { |r| r.is_a?(Hash) && r["type"] == "tool_result" }
          .map { |r| r["content"] }
  end

  # ── AC8 ─────────────────────────────────────────────────────────────

  def test_claim_get_returns_byte_equal_to_node_get_through_the_real_dispatch
    @mock.script([
                   {type: :tool_use, tool_calls: [{id: "a1", name: "claim_get",
                                                   arguments: {node: "K1"}}]},
                   {type: :text, content: "done"}
                 ])
    driver, _harness, ledger = build_driver(tools: [node_get_tool])
    Sync { driver.run }
    dispatched = tool_results(ledger).first

    direct = Sync { node_get_tool.execute(node: "K1") }
    assert_equal direct, dispatched,
                 "the alias resolves to node_get's byte-equal render through the REAL dispatch"

    audit = conn[:tool_calls].where(quest_id: @quest_id, tool: "node_get").first
    refute_nil audit, "the audit row is written under node_get (the real tool)"
    assert audit.fetch(:ok), "the aliased call is a successful node_get row"
    assert_empty conn[:tool_calls].where(quest_id: @quest_id, tool: "claim_get"),
                 "claim_get audits nowhere (it is not a tool)"
  end

  def test_three_consecutive_claim_gets_never_raise_a_wedge
    @mock.script([
                   {type: :tool_use, tool_calls: [{id: "w1", name: "claim_get", arguments: {node: "K1"}}]},
                   {type: :tool_use, tool_calls: [{id: "w2", name: "claim_get", arguments: {node: "K1"}}]},
                   {type: :tool_use, tool_calls: [{id: "w3", name: "claim_get", arguments: {node: "K1"}}]},
                   {type: :text, content: "done"}
                 ])
    driver, harness, _ledger = build_driver(tools: [node_get_tool])
    Sync { driver.run }
    assert_empty harness.alerts.select { |a| a[:type] == "wedge_guard" },
                 "the alias resets the unknown streak — three consecutive claim_gets are never a wedge"
  end

  def test_an_unknown_name_still_takes_the_unknown_tool_path_byte_for_byte
    @mock.script([
                   {type: :tool_use, tool_calls: [{id: "u1", name: "claim_fetch",
                                                   arguments: {node: "K1"}}]},
                   {type: :text, content: "done"}
                 ])
    driver, harness, ledger = build_driver(tools: [node_get_tool])
    Sync { driver.run }
    expected = harness.unknown_tool_refusal("claim_fetch")
    assert_equal expected, tool_results(ledger).first,
                 "an unknown name takes the frozen unknown-tool refusal byte-for-byte"
  end

  def test_an_alias_whose_target_is_not_registered_falls_through_to_unknown
    @mock.script([
                   {type: :tool_use, tool_calls: [{id: "f1", name: "claim_get",
                                                   arguments: {node: "K1"}}]},
                   {type: :text, content: "done"}
                 ])
    # a restricted surface WITHOUT node_get (the registration IS the restriction)
    status_tool = Kquest::Tools.build("status", conn: conn,
                                               session: {id: @session_id, user_id: @user_id,
                                                         quest_id: @quest_id, phase_id: @phase_id,
                                                         model: "alias-test-model"},
                                               ledger: nil, config: Kquest::Tools.config(conn))
    driver, _harness, ledger = build_driver(tools: [status_tool])
    Sync { driver.run }
    result = tool_results(ledger).first
    assert result.start_with?("REFUSAL: no such tool: claim_get"),
           "the alias falls through to the unknown path when the target is not registered"
    assert_includes result, "this session's legal tools: status",
                    "the teaching names the SURFACE the session actually has — never a tool it cannot call"
  end

  # ── the registry arms (the census cannot move by an alias) ──────────

  def test_the_alias_table_is_exactly_claim_get_to_node_get
    assert_equal({"claim_get" => "node_get"}, Kquest::Tools::DISPATCH_ALIASES)
  end

  def test_claim_get_is_a_registry_row_nowhere
    refute Kquest::Tools::TOOL_CLASSES.key?("claim_get")
    refute Kquest::Tools::INVENTORY.include?("claim_get")
    assert_raises(KeyError, "no fixture file — the fixture census carries no claim_get") do
      Kquest::Tools::Texts.parse_fixture("claim_get")
    end
  end

  def test_the_alias_is_resolved_in_the_harness
    source = File.read(File.expand_path("../../lib/kquest/engine/tool_harness.rb", __dir__))
    assert_includes source, "DISPATCH_ALIASES",
                    "the alias arm sits in intercept_unknown! (R1's one file)"
  end
end

Minitest.after_run { puts "FIRST_TRY_ALIAS_OK" }
