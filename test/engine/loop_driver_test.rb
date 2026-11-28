# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/mock_completions_server"

# The LoopDriver — the turn cycle (I04 §2.2). FM-01 / FM-17 / E-NOECHO land
# here. All keyless: the hermetic mock IS the wire.
class LoopDriverTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @mock = MockCompletionsServer.new.start
    @sleeps = []
    @tool_results = []
    @config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
  end

  def teardown
    @mock&.stop
    # two builds in the E-NOECHO test mint TWO tenancies — clean every one
    Array(@minted_users).each { |uid| PipelineFixtures.cleanup(conn, user_id: uid) }
  end

  def mint_user!(tenancy)
    (@minted_users ||= []) << tenancy[:user_id]
    tenancy
  end

  def build_engine(contract:, tools: [], config_overrides: {}, max_retries: 0, tenancy: nil,
                   publisher: nil, sleeper: nil, ceiling: nil)
    tenancy ||= mint_user!(PipelineFixtures.mint_tenancy(conn))
    @user_id = tenancy[:user_id]
    conn[:llm_providers].where(name: "driver-test-provider").delete
    ceiling_cols = ceiling ? {transcript_ceiling_warn_bytes: ceiling,
                              transcript_ceiling_hard_bytes: ceiling + 100} : {}
    conn[:llm_providers].insert(name: "driver-test-provider", base_url: @mock.url,
                                api_key_ref: nil, model_id: "engine-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: max_retries, **ceiling_cols)
    row = conn[:llm_providers].where(name: "driver-test-provider").first
    session = {id: tenancy[:session_id], user_id: tenancy[:user_id], quest_id: tenancy[:quest_id],
               phase_id: tenancy[:phase_id], model: row[:model_id]}
    @session_id = session[:id]
    @quest_id = session[:quest_id]
    @phase_id = session[:phase_id]
    desk = Kquest::Engine::ProviderDesk.new(conn: conn, provider_row: row, session: session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    budgeter = Kquest::Engine::ContextBudgeter.new(conn: conn, session: session, desk: desk,
                                                   config: @config.merge(config_overrides))
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(session[:id])
    governor = Kquest::Engine::RetryGovernor.new(conn: conn, config: @config.merge(config_overrides),
                                                 supervisor: supervisor,
                                                 sleeper: ->(s) { @sleeps << s })
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger,
                                              config: @config.merge(config_overrides),
                                              write_guard: supervisor.write_guard_for(session),
                                              # the streaming pane's on_result seam — recorded,
                                              # and published when a publisher is present (the
                                              # phase runner's own wiring, mirrored)
                                              on_result: ->(tool, content, is_error) {
                                                (@tool_results ||= []) << [tool, content[0, 40], is_error]
                                                rig_desk_session = rig[0]&.then { |r| r.instance_variable_get(:@desk)&.session } rescue nil
                                              })
    driver = Kquest::Engine::LoopDriver.new(conn: conn, desk: desk, harness: harness, ledger: ledger,
                                            budgeter: budgeter, watch: nil, governor: governor,
                                            supervisor: supervisor, contract: contract,
                                            config: @config.merge(config_overrides), tools: tools,
                                            publisher: publisher,
                                            # the drain window's sleeper records like the
                                            # governor's — no test ever sleeps for real
                                            sleeper: sleeper || ->(s) { @sleeps << s })
    [driver, {tenancy: tenancy, session: session, row: row, desk: desk, ledger: ledger,
              budgeter: budgeter, supervisor: supervisor, governor: governor, harness: harness}]
  end

  def text_contract(max_turns: 10)
    contract = Object.new
    contract.define_singleton_method(:assemble_context) do |turn|
      {instructions: "the scripted phase instructions", messages: []}
    end
    last = ->(chat) { chat.messages.last&.to_h }
    contract.define_singleton_method(:terminal?) do |turn:, chat:|
      message = last.call(chat)
      chat.complete? && turn >= 1 && message && message[:content].is_a?(Array) &&
        message[:content].any? { |b| b.is_a?(Hash) && b[:type] == :text && !b[:text].strip.empty? }
    end
    contract.define_singleton_method(:max_turns) { max_turns }
    contract
  end

  # FM-01 (reclassified 2026-11-28): an empty completion is TRANSPORT-CLASS —
  # it retries the turn with a FRESH seed in-session, bounded by
  # engine.transport_retry_cap, publishes an assurance alert, and NEVER burns
  # a phase attempt below the transport cap (the shakedown: TensorFold's
  # empty generations were crossing SR-08 and pausing quests).
  def test_FM01_empty_completion_retries_fresh_seed_without_burning_a_phase_attempt
    @mock.script([{type: :empty}, {type: :text, content: "recovered"}])
    alerts = []
    publisher = Struct.new(:pub).new
    publisher.define_singleton_method(:publish_quest) do |qid, type, data|
      alerts << [type, data]
    end
    driver, rig = build_engine(contract: text_contract, publisher: publisher)

    Sync { driver.run }

    seeds = @mock.captured_requests.map { |b| b["seed"] }
    assert_equal 2, seeds.size
    refute_equal seeds[0], seeds[1], "the retry carries a FRESH seed (E-SEED)"
    assert_equal 1, conn[:phases].where(id: @phase_id).get(:attempt_no),
                 "a transport-class empty NEVER burns a phase attempt below the cap"
    assurance = alerts.select { |t, _| t == "assurance_alert" }
    assert_equal 1, assurance.size,
                 "each empty generation publishes its alert (the double records the agent cadence too now)"
    assert_equal "provider_empty_generation", assurance.first[1]["predicate"]
    assert_match(/1\/3/, assurance.first[1]["detail"])
  end

  # The streaming pane (2026-11-28 SSE ask): the driver publishes the pane's
  # cadence on the quest stream — agent.live (the in-flight turn's deltas,
  # throttled), agent.turn (the persisted turn's blocks, the pane's own line
  # mapping), and agent.result (tool results through the harness seam).
  def test_the_driver_publishes_the_streaming_pane_events
    events = []
    publisher = Object.new
    publisher.define_singleton_method(:publish_quest) { |qid, type, data| events << [type, data] }
    @mock.script([
      {type: :tool_use, tool_calls: [{id: "c1", name: "calc", arguments: {a: 1}}]},
      {type: :text, content: "the streamed turn"}
    ])
    driver, rig = build_engine(contract: text_contract, publisher: publisher)

    Sync { driver.run }

    types = events.map(&:first)
    assert_includes types, "agent.live"
    assert_includes types, "agent.turn"

    turn = events.find { |t, d| t == "agent.turn" &&
                              Array(d["lines"]).any? { |l| l[:kind] == "assistant" } }[1]
    assistant = turn.fetch("lines").find { |l| l[:kind] == "assistant" }
    assert_equal "the streamed turn", assistant.fetch(:body),
                 "the persisted turn carries the pane's line mapping"
    refute_nil turn.fetch("phase_kind"), "the boundary fields ride the turn"

    live = events.find { |t, _| t == "agent.live" }[1]
    assert_match(/the streamed turn|tool/i, live.fetch("body").to_s,
                 "the in-flight deltas streamed (throttled, the pane's live tail)")

    assert_includes @tool_results.map(&:first), "calc",
                 "tool results ride the harness on_result seam (the phase runner publishes them)"
  end

  # The drain window (the 2026-11-28 overnight concurrency finding): after
  # an empty completion, the retry turn WAITS engine.transport_drain_s — the
  # gem client's pooled connection and the gateway's per-model upstream pool
  # are one-stream-at-a-time (tart's shape; the overnight churn re-fired
  # retries into a still-draining original until every session died at the
  # transport cap). One empty → one drain → the recovery turn.
  def test_FM01_the_retry_turn_waits_the_drain_window
    @mock.script([{type: :empty}, {type: :text, content: "recovered"}])
    driver, rig = build_engine(contract: text_contract)

    Sync { driver.run }

    drains = @sleeps.select { |s| s == 45 }
    assert_equal 1, drains.size,
                 "exactly one 45s drain before the retry turn (the mid-flight generation " \
                 "gets to finish and release the serving layer's pool)"
  end

  # The 2026-11-28 churn fix: the ceiling arms (FM-02) banked the session
  # and returned :ceiling_ended WITHOUT pausing the quest — the runner
  # wrote a pause-and-present note on an ACTIVE quest, the failed phase
  # re-ran, and every fresh session burned another ceiling of transcript:
  # an infinite session-churn loop (observed live: sessions dying every
  # 4-9 minutes for two hours). The ceiling now pauses the quest for real
  # (FM-17's own shape); resume rides a fresh context window.
  def test_FM02_the_ceiling_ends_with_a_real_pause_not_a_churn_loop
    @mock.script([{type: :text, content: "one turn is enough to cross a tiny ceiling"}])
    driver, rig = build_engine(contract: text_contract, ceiling: 10)

    quest_state = nil
    Sync { driver.run }
    quest_state = conn[:quests].where(id: @quest_id).get(:state)

    assert_equal "paused", quest_state,
                 "the ceiling is pause-and-present FOR REAL — the quest leaves active"
    event = conn[:quest_lifecycle_events].where(quest_id: @quest_id)
                     .order(Sequel.desc(:occurred_at)).first
    assert_match(/FM-02: transcript ceiling/, event.fetch(:note).to_s,
                 "the lifecycle row names the ceiling (the operator sees the wall)")
    refute_nil conn[:sessions].where(id: @session_id).get(:ended_at),
               "the session is banked at the boundary"
  end

  # FM-01 escalation (the second line of defense): empties past the
  # TRANSPORT cap escalate to the phase-attempt machinery — attempts bump,
  # and at the phase cap the session banks + raises LOUDLY. transport(3) x
  # phase(3) = the ninth empty raises; the fourth and eighth each bump an
  # attempt.
  def test_FM01_empties_past_the_transport_cap_escalate_then_bank_loudly
    @mock.script([{type: :empty}] * 8)
    driver, rig = build_engine(contract: text_contract)

    error = assert_raises(Kquest::Engine::Error) { Sync { driver.run } }
    assert_match(/FM-01: empty completion exhausted the phase attempt cap \(3\)/, error.message)
    assert_equal 3, conn[:phases].where(id: @phase_id).get(:attempt_no),
                 "empty #4 and #8 each escalated exactly one phase attempt"
    refute_nil conn[:sessions].where(id: @session_id).get(:ended_at), "the session is banked"
  end

  # FM-17 — a tiny `quests.token_budget`: the turn-boundary rollup (over
  # usage_events — L10, budgets read the ledger) stops new turns and pauses
  # the quest; the never-reportless ROUTE is recorded (the finisher itself
  # is ENTRY 4's).
  def test_FM17_tiny_token_budget_stops_new_turns_and_pauses_quest
    tenancy = mint_user!(PipelineFixtures.mint_tenancy(conn))
    @user_id = tenancy[:user_id]
    conn[:quests].where(id: tenancy[:quest_id]).update(token_budget: 1)
    conn[:usage_events].insert(user_id: tenancy[:user_id], quest_id: tenancy[:quest_id],
                               phase_id: tenancy[:phase_id], session_id: tenancy[:session_id],
                               kind: "llm", model: "engine-test-model", input_tokens: 100,
                               output_tokens: 5)
    @mock.script([{type: :text, content: "never reached"}])
    driver, rig = build_engine(contract: text_contract, tenancy: tenancy)

    result = Sync { driver.run }

    assert_equal :budget_paused, result
    assert_equal "paused", conn[:quests].where(id: tenancy[:quest_id]).get(:state)
    event = conn[:quest_lifecycle_events].where(quest_id: tenancy[:quest_id]).first
    assert_equal ["active", "paused"], [event[:from_state], event[:to_state]]
    assert_match(/never-reportless/, driver.result_notes.first[:route])
    assert_equal 0, @mock.captured_requests.size, "no new turn starts at the boundary"
  end

  # E-NOECHO — the assembled prompt carries NO model/config identity strings;
  # identity lives in sessions.model/usage_events.model only.
  def test_E_NOECHO_assembled_context_carries_no_identity_strings
    @mock.script([{type: :text, content: "fine"}])
    driver, rig = build_engine(contract: text_contract)
    Sync { driver.run } # the clean contract passes

    leaking = text_contract
    model_id = rig[:row][:model_id]
    leaking.define_singleton_method(:assemble_context) do |_t|
      {instructions: "oops: #{model_id}", messages: []}
    end
    driver2, _ = build_engine(contract: leaking)
    @mock.rearm!

    error = assert_raises(Kquest::Engine::Error) { Sync { driver2.run } }
    assert_match(/prompt-echo prohibition \(E-NOECHO\)/, error.message)
  end
end
