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

  # A fixed-count tokenizer double (the 2026-11-28 token ruling): the real
  # driver tokenizes the assembled context with gigatoken; tests place the
  # session in a band precisely by declaring its token count.
  FakeTokenizer = Struct.new(:tokens) do
    def encode(_payload) = [0] * tokens
  end

  # `pause_at_ceiling:` (I31 — the hard wall's law is the CALLER's statement):
  # nil omits the keyword, so every other case proves the DEFAULT (true =
  # pause-and-present, today's behavior) — only the end-and-route case passes
  # false, the value PhaseRunner#drive_session states for a work phase.
  def build_engine(contract:, tools: [], config_overrides: {}, max_retries: 0, tenancy: nil,
                   publisher: nil, sleeper: nil, context_tokens: nil, pause_at_ceiling: nil)
    tenancy ||= mint_user!(PipelineFixtures.mint_tenancy(conn))
    @user_id = tenancy[:user_id]
    conn[:llm_providers].where(name: "driver-test-provider").delete
    # dialect "tensorfold" on every driver-test provider row (FM-27): the
    # response-side engine_metadata capture changes no request bytes, and
    # the leak tests need the dialect's kept_tool_calls capture live.
    conn[:llm_providers].insert(name: "driver-test-provider", base_url: @mock.url,
                                api_key_ref: nil, model_id: "engine-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: max_retries, dialect: "tensorfold")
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
                                            # the default loads the real packaged qwen38
                                            # tokenizer (the honest path); a fixed count
                                            # places bands precisely — provider row: hard
                                            # = 8192−512 = 7680, warn = 6912
                                            tokenizer: context_tokens ? FakeTokenizer.new(context_tokens) : nil,
                                            publisher: publisher,
                                            **(pause_at_ceiling.nil? ? {} : {pause_at_ceiling: pause_at_ceiling}),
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

  # The 2026-12-06 console bug: `context_tokens_peak` measured the contract's
  # turn-independent assembly (its message half is the INITIAL user message),
  # so the peak froze at the first turn's ~5k while the provider saw 19.5k —
  # the console's context bar never moved. The measure must read the REAL
  # request body: the accrued conversation on `@chat.messages`.
  def test_the_context_measure_reads_the_accrued_conversation_not_the_assembly
    message = Struct.new(:body) do
      def to_h = {role: "assistant", content: body}
    end
    driver = Kquest::Engine::LoopDriver.allocate
    driver.instance_variable_set(
      :@chat, Struct.new(:messages).new([message.new("the accrued reply")])
    )
    payload = driver.send(:context_payload, {instructions: "the system prompt", messages: []})
    assert_includes payload, "the system prompt", "the system slot still counts"
    assert_includes payload, "the accrued reply",
                    "the measured payload is the request body (@chat.messages), never just the assembly"
  end

  # I28: the provider's tokenizer is loaded ONCE per encoding name and shared
  # by every driver in the process (the packaged load is ~0.4 s of gunzip +
  # parse and never varies — the driver is built per session, so the suite
  # paid it on every construction). The injected `tokenizer:` seam bypasses
  # the memo entirely (the band tests above depend on that).
  def test_the_encoding_load_is_memoized_per_encoding_name_and_the_injected_tokenizer_bypasses_it
    first = Kquest::Engine::LoopDriver.tokenizer_for("r50k_base")
    assert_kind_of Gigatoken::Tokenizer, first
    assert_same first, Kquest::Engine::LoopDriver.tokenizer_for("r50k_base"),
                 "one tokenizer per encoding name — the second ask returns the loaded one"
    refute_same first, Kquest::Engine::LoopDriver.tokenizer_for("cl100k_base"),
                 "keyed by the encoding name"

    driver, = build_engine(contract: text_contract(max_turns: 1), context_tokens: 12)
    assert_instance_of FakeTokenizer, driver.instance_variable_get(:@tokenizer),
                       "the injected tokenizer is the driver's own — it never consults the memo"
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

  # The streaming pane (2026-11-28 SSE ask): the driver publishes the
  # pane's cadence on the quest stream — agent.live (the in-flight turn's
  # deltas, throttled), agent.turn (the persisted turn's blocks AND its
  # tool results, in the conversation's own order). The separate mid-turn
  # agent.result publish died with the ordering fix: results published as
  # each tool completed landed ABOVE the thinking that produced them
  # (publish order ≠ conversation order, the live catch in the fiber
  # quest's transcript).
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

    # agent.live is a PER-DELTA PASS-THROUGH (2026-12-01): every gem event
    # publishes its increment at once as a structured op — no ~1/s
    # coalescing — so the pane streams thinking AS THINKING and a call AS A
    # CALL, token by token; the pane accumulates the ops. (The publisher
    # double records the Ruby hashes: the frame's top level is string-keyed
    # like the agent.turn frame, the ops symbol-keyed like its lines; the
    # wire JSON-round-trips both.)
    lives = events.select { |t, _| t == "agent.live" }.map { |_, d| d }
    assert lives.size >= 2, "one frame per engine event — the start, the argument delta(s), the text"
    lives.each do |frame|
      assert_equal "live", frame.fetch("kind")
      refute frame.key?("body"), "the jumbled single-body live shape is gone"
      assert_equal 1, frame.fetch("delta").size, "a delta frame carries exactly its own increment"
    end
    ops = lives.flat_map { |f| f.fetch("delta") }
    start_op = ops.find { |o| o[:type] == "tool_call" && !o[:append] }
    assert_equal "calc", start_op.fetch(:tool), "the call's START carries its name — it renders as a running tool row before the result"
    assert(ops.any? { |o| o[:type] == "tool_call" && o[:append] && o[:arguments].include?("{") },
           "its argument deltas stream as text")
    assert_equal({type: "text", text: "the streamed turn"}, ops.last, "the text delta streams verbatim, in order")
    # THE ORDERING PIN (the 2026-11-28 live catch): the turn's tool result
    # rides the SAME agent.turn as the blocks, AFTER them — the blob's own
    # order (final, then its tool_result lines), the shape the windowed
    # read serves. Never a mid-turn publish that lands results above the
    # thinking that produced them.
    tool_turn = events.find { |t, d| t == "agent.turn" &&
                                    Array(d["lines"]).any? { |l| l[:kind] == "tool_call" } }
    assert tool_turn, "the tool-call turn published"
    kinds = tool_turn[1].fetch("lines").map { |l| l[:kind] }
    assert_includes kinds, "tool_result", "the turn's result rides the same event"
    assert_operator kinds.index("tool_result"), :>, kinds.index("tool_call"),
                    "the result comes AFTER its call — conversation order"
    result_line = tool_turn[1].fetch("lines").find { |l| l[:kind] == "tool_result" }
    assert_equal "calc", result_line.fetch(:tool)
    assert result_line.fetch(:is_error), "the unknown-tool refusal is an error result"

    assert_empty events.select { |t, _| t == "agent.result" },
                 "the separate mid-turn agent.result event is GONE (it inverted the pane's order)"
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

  # The 2026-11-28 churn fix + token ruling, HARD band: the wall ends the
  # session with the menu AND pauses the quest FOR REAL — before the fix
  # the ceiling arms returned :ceiling_ended without pausing: the failed
  # phase re-ran, and every fresh session burned another window-full —
  # the infinite churn loop (observed live: sessions dying every 4-9
  # minutes for two hours). The measure is the real gigatoken count of the
  # assembled context; the message speaks tokens and the window (hard =
  # 8192 − 512 = 7680 for the test provider).
  def test_FM02_the_hard_wall_ends_with_a_real_pause_not_a_churn_loop
    @mock.script([{type: :text, content: "one turn is enough to cross the hard wall"}])
    driver, = build_engine(contract: text_contract, context_tokens: 8000)

    Sync { driver.run }

    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state),
                 "the hard wall is pause-and-present FOR REAL — the quest leaves active"
    event = conn[:quest_lifecycle_events].where(quest_id: @quest_id)
                     .order(Sequel.desc(:occurred_at)).first
    assert_match(/FM-02: context window exhausted \(8000 of 7680 usable tokens, 104%\)/,
                 event.fetch(:note).to_s,
                 "the lifecycle row speaks tokens and the window (the operator sees the wall)")
    refute_nil conn[:sessions].where(id: @session_id).get(:ended_at),
               "the session is banked at the boundary"
    assert_equal 8000, conn[:sessions].where(id: @session_id).get(:context_tokens_peak),
                 "the real observed peak lands on the session row (the tripwire reads it)"
  end

  # I31 (I04 DR-14 — END-AND-ROUTE, operator ruling 2026-12-05: "4. should
  # be end-and-route" / "the bounding shouldn't be turns, it should be the
  # context window"): when the CALLER states the work-phase law
  # (`pause_at_ceiling: false` — what PhaseRunner#drive_session passes for a
  # work phase), the hard wall ends the session at the turn boundary with NO
  # supervisor call — the quest is NOT paused, no lifecycle row, no DR-06
  # menu record on the phase row (the runner banks the session and writes the
  # wall as provenance on the COMPLETED round) — and the driver's hard-band
  # note carries the record: the measured tokens, the usable window, the
  # percent, the ceiling menu record. The default (omitted) stays
  # pause-and-present — the case above.
  def test_FM02_the_hard_wall_ends_the_session_without_a_pause_when_the_caller_states_end_and_route
    @mock.script([{type: :text, content: "one turn is enough to cross the hard wall"}])
    driver, = build_engine(contract: text_contract, context_tokens: 8000, pause_at_ceiling: false)

    verdict = nil
    Sync { verdict = driver.run }

    assert_equal :ceiling_ended, verdict, "the same raw verdict — the classification is the runner's"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "end-and-route: NO pause — the quest never leaves active"
    assert_empty conn[:quest_lifecycle_events].where(quest_id: @quest_id),
                 "no lifecycle transition — nothing stopped or paused"
    refute conn[:phases].where(id: @phase_id).first[:result].to_s.include?('"ceiling"'),
           "no DR-06 menu record on the phase row — the wall's provenance is the runner's write"
    assert_equal 8000, conn[:sessions].where(id: @session_id).get(:context_tokens_peak),
                 "the real observed peak still lands on the session row (SR-16's measure)"
    wall = driver.result_notes.find { |n| n[:ceiling] == "hard" }
    refute_nil wall, "the hard-band note — the wall's evidence"
    assert_equal 8000, wall[:context_tokens]
    assert_equal 7680, wall[:window_tokens], "hard = 8192 − 512 for the test provider"
    assert_equal 104, wall[:percent]
    assert_equal "A swap-at-the-wall", wall[:menu][:options].first, "the ceiling menu record rides the note as provenance"
    assert_equal "DR-06: the RUNTIME OPERATOR DECIDES — never truncate a live context mid-flight", wall[:menu][:rule]
    assert_equal 1, driver.result_notes.count { |n| n[:ceiling] == "hard" }, "once"
  end

  # The 2026-11-28 ruling: WARN IS NOT A STOP. The warn band (6912-7679
  # tokens for the test provider) refuses NEW ingestion mid-flight, but at
  # the turn boundary the session CONTINUES — one advisory note, no pause,
  # no bank, no phase failure: the model wraps up with what it has and the
  # session completes on its own bounded goal.
  def test_FM02_the_warn_band_is_pressure_not_a_stop
    @mock.script([{type: :text, content: "wrapping up with what I have"},
                  {type: :text, content: "the phase summary"}])
    driver, = build_engine(contract: text_contract, context_tokens: 7000)

    verdict = nil
    Sync { verdict = driver.run }

    assert_equal :terminal, verdict, "the session runs to its natural terminal"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "warn NEVER pauses the quest — only the hard wall does"
    assert_empty conn[:quest_lifecycle_events].where(quest_id: @quest_id),
                 "no lifecycle transition fires for pressure"
    warn_note = driver.result_notes.find { |n| n[:ceiling] == "warn" }
    assert_match(/context window 91% full \(7000 of 7680 usable tokens\)/,
                 warn_note.fetch(:note),
                 "the advisory note speaks tokens and the window — once per session")
    assert_equal 1, driver.result_notes.count { |n| n[:ceiling] == "warn" },
                 "the note fires once, not per boundary"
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

  # The live defect's exact shape (the 2026-11-28 fiber-quest stop,
  # root-caused 2026-11-29): the model emitted tool-call markup for a tool
  # the request never offered (`edges_placeholder`); the engine kept it as
  # TEXT with a kept_tool_calls datum the gateway used to strip. Before the
  # tensorfold dialect the loop sailed on blind — the model believed the
  # edge was added, the three-zeros sweep stopped the quest three phases
  # later. NOW: the metadata arrives, the turn TEACHES (corrective user
  # message + audit row + transcript line + assurance alert), the phase
  # attempt is NOT burned, and the model re-issues with a real tool.
  def test_FM27_a_kept_tool_call_leak_is_a_teachable_moment_not_a_quest_stop
    leak = {type: :leak, content: "Edges added. Let me add K19 to K14.\n<function=edges_placeholder><parameter=arguments>{\"to\": \"K14\", \"from\": \"K19\", \"type\": \"derives_from\"}</parameter></function>",
            tensorfold: {"kept_tool_calls" => {"unoffered" => 1, "malformed" => 0,
                                               "unoffered_names" => ["edges_placeholder"]}}}
    @mock.script([leak, {type: :text, content: "the phase summary — re-issued with a real tool"}])
    alerts = []
    publisher = Struct.new(:pub).new
    publisher.define_singleton_method(:publish_quest) { |_qid, type, data| alerts << [type, data] }
    driver, rig = build_engine(contract: text_contract, publisher: publisher)

    verdict = nil
    Sync { verdict = driver.run }

    assert_equal :terminal, verdict, "the phase ran to its natural terminal — no sweep stop"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "the quest NEVER stops on a teachable moment"

    # The corrective rode the conversation: the SECOND request's last
    # message is the user teaching note naming the leaked tool + the legal
    # surface — the model re-issues instead of sailing on blind.
    requests = @mock.captured_requests
    assert_equal 2, requests.size, "the turn continued after the teaching"
    correction = requests.last["messages"].last
    assert_equal "user", correction["role"]
    assert_match(/TEACHING: your tool-call markup for edges_placeholder/, correction["content"].to_s)
    assert_match(/legal tools: \S+/, correction["content"].to_s,
                 "the corrective names the legal surface (the refusal vocabulary)")

    # E-AUDIT parity: the leaked call audits like any refusal — nothing
    # executed, the error class says what happened.
    row = conn[:tool_calls].where(session_id: @session_id, tool: "edges_placeholder").first
    refute_nil row, "the leaked call landed an audit row"
    refute row[:ok]
    assert_equal "UnofferedToolCall", row[:error_class]

    # The transcript keeps what the model was taught, in stream order —
    # and the leak turn's own final line carries the engine metadata that
    # named it (the datum the gateway used to strip).
    lines = rig[:ledger].sink.blobs.values.join.split("\n").map { |l| JSON.parse(l) }
    teaching = lines.find { |l| l["type"] == "teaching" }
    assert teaching, "the teaching line landed in the blob"
    assert_match(/edges_placeholder/, teaching["body"])
    leak_final = lines.find { |l| l["type"] == "final" && l["turn"] == 0 }
    assert_equal 1, leak_final.dig("message", "engine_metadata", "kept_tool_calls", "unoffered"),
                 "the leak turn's final carries the engine datum (the record keeps the evidence)"

    # The console alert names it; the phase attempt is never burned below
    # the cap (the FM-01 shape).
    assurance = alerts.find { |t, _| t == "assurance_alert" }
    refute_nil assurance, "the leak published its assurance alert"
    assert_equal "unoffered_tool_call", assurance[1]["predicate"]
    assert_match(/1\/3/, assurance[1]["detail"])
    assert_equal 1, conn[:phases].where(id: @phase_id).get(:attempt_no),
                 "a teachable moment NEVER burns a phase attempt below the cap"
  end

  # FM-27 escalation (FM-01's shape): leaks past the teach cap escalate
  # through the phase-attempt machinery — attempts bump at leak #4 and #8,
  # and the ninth-equivalent (attempt 3) banks + raises LOUDLY. The loop
  # keeps teaching through the escalation: the corrective rides every turn.
  def test_FM27_leaks_past_the_teach_cap_escalate_then_bank_loudly
    leak = {type: :leak, tensorfold: {"kept_tool_calls" => {"unoffered" => 1, "malformed" => 0,
                                                          "unoffered_names" => ["edges_placeholder"]}}}
    @mock.script([leak] * 8)
    driver, rig = build_engine(contract: text_contract)

    error = assert_raises(Kquest::Engine::Error) { Sync { driver.run } }
    assert_match(/FM-27: unoffered-tool-call leak exhausted the phase attempt cap \(3\)/, error.message)
    assert_equal 3, conn[:phases].where(id: @phase_id).get(:attempt_no),
                 "leak #4 and #8 each escalated exactly one phase attempt"
    refute_nil conn[:sessions].where(id: @session_id).get(:ended_at), "the session is banked"
    # With N leaks the corrective rides requests 2..N (N−1 of them): the
    # Nth leak's own corrective is appended BEFORE the raise, but no request
    # ever carries it — the run banks + ends. The audit row + blob line for
    # leak 8 DID land (teach through the escalation, the record keeps it).
    taught = @mock.captured_requests.count { |r| r["messages"].last.to_s.include?("TEACHING") }
    assert_equal 7, taught, "every leaked turn that RAN carried its corrective"
    assert_equal 8, conn[:tool_calls].where(session_id: @session_id,
                                            error_class: "UnofferedToolCall").count,
                 "all 8 leaks audited — the record keeps every teachable moment"
  end
end
