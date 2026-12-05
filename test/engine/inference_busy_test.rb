# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../support/mock_completions_server"

# The inference-busy rig (I11): the engine learns that the gateway's
# `at_capacity` 429 means WAITING, not failing. The classification match and
# every non-match (a bare 429 keeps FM-07's hosted-quota pause law —
# `PAUSE_ON_EXHAUSTION` stays exactly `%i[rate_limit].freeze`), the UNBOUNDED
# busy retries flattened at `engine.inference_busy_backoff_cap_s` (injected
# sleeper/random — the retry_governor_test chassis), the never-bank /
# never-pause / never-burn law, the standby marker's set/clear lifecycle
# (`quests.awaiting_inference_since` — a MARKER, never a lifecycle state),
# the one-alert-per-burst-entry cadence, the Hash retry return shape, the
# subagent deadline's suspension while the child's session is busy, and the
# keepalive pin through the REAL gem client (comment-only SSE chunks defeat
# the inactivity watchdog — the held-stream contract pinned from kquest's
# side). The mock server's extensions (`code:` on `:status`,
# `:keepalive_comments`) are additive.
#
# Runs under BOTH suites with NO skip marking of any kind; requires no other
# `*_test.rb` — its own census unit. All keyless: the hermetic mock IS the
# wire.
class InferenceBusyTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @mock = MockCompletionsServer.new.start
    @sleeps = []
    @driver_sleeps = []
    @config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    # One process, one registry — start every test from empty.
    Kquest::Engine::InferenceBusy.registry.clear
  end

  def teardown
    @mock&.stop
    Kquest::Engine::InferenceBusy.registry.clear
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # A deterministic `rand`: always 1.0 — the backoff sleep IS the cap term,
  # no jitter noise over the assertions.
  class OneRand
    def rand(*) = 1.0
  end

  # The alert recorder (the publisher duck type: `publish_quest` only; the
  # assurance_alert events are what the cadence law counts).
  class AlertRecorder
    attr_reader :alerts

    def initialize = @alerts = []

    def publish_quest(_quest_id, event, payload)
      @alerts << payload if event == "assurance_alert"
    end
  end

  # ── the classification (E1) ─────────────────────────────────────────

  # `at_capacity?` matches the parsed body's error.code — and NOTHING else.
  # Every non-match stays `:rate_limit`; the hosted-quota pause law is
  # byte-preserved.
  def test_at_capacity_classifies_inference_busy_and_every_other_429_stays_rate_limit
    governor = Kquest::Engine::RetryGovernor.new(conn: conn, config: @config, sleeper: ->(_) {})
    busy_body = JSON.generate({error: {message: "at capacity",
                                       type: "rate_limit_error", code: "at_capacity"}})

    busy = Fast::Completions::RateLimitError.new(status: 429, body: busy_body)
    assert_equal :inference_busy, governor.class_for(busy),
                 "our OWN gateway's capacity signal: waiting, not failing"

    no_code = Fast::Completions::RateLimitError.new(
      status: 429, body: JSON.generate({error: {message: "slow down", type: "rate_limit_error"}})
    )
    assert_equal :rate_limit, governor.class_for(no_code), "an absent code is a hosted quota"

    other_code = Fast::Completions::RateLimitError.new(
      status: 429, body: JSON.generate({error: {message: "monthly cap", code: "monthly_cap"}})
    )
    assert_equal :rate_limit, governor.class_for(other_code), "any OTHER code is a hosted quota"

    unparseable = Fast::Completions::RateLimitError.new(status: 429, body: "<html>slow down</html>")
    assert_equal :rate_limit, governor.class_for(unparseable), "an unparseable body is a hosted quota"

    empty = Fast::Completions::RateLimitError.new(status: 429)
    assert_equal :rate_limit, governor.class_for(empty), "an empty body is a hosted quota"

    # the code alone is not the signal — the CLASS is part of the match
    server = Fast::Completions::ServerError.new(status: 503, body: busy_body)
    assert_equal :server_error, governor.class_for(server)

    # FM-07 byte-preserved: the pause law names exactly :rate_limit
    assert_equal %i[rate_limit], Kquest::Engine::RetryGovernor::PAUSE_ON_EXHAUSTION
  end

  # The non-match through the REAL wire: a bare 429 (no `code`) rides the
  # FM-07 path to its pause — the hosted-quota law untouched end to end.
  def test_a_bare_429_through_the_wire_still_pauses_the_quest
    @mock.script(Array.new(6) { {type: :status, status: 429, message: "slow down"} })
    driver, _rig = build_engine(contract: never_terminal_contract)

    error = assert_raises(Kquest::Engine::Error) { Sync { driver.run } }
    assert_match(/rate_limit retry cap exhausted/, error.message)
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state),
                 "a hosted-quota 429 is operator-visible — the quest pauses (FM-07)"
    assert_equal 1, conn[:quest_lifecycle_events].where(quest_id: @quest_id).count
    assert_nil conn[:quests].where(id: @quest_id).get(:awaiting_inference_since),
               "a hosted-quota pause never sets the standby marker"
  end

  # ── the unbounded busy retry (E2/E3) ────────────────────────────────

  # Busy retries never stop and their jittered backoff flattens at the cap:
  # seven busy 429s ride PAST the rate_limit cap (5) and every other cap,
  # then the quest recovers on the next attempt — no raise, no bank, no
  # pause. With rand pinned to 1.0 the sleeps ARE `min(cap, 0.5·2^attempt)`.
  def test_busy_retries_are_unbounded_and_flatten_at_the_backoff_cap
    @mock.script(Array.new(7) { {type: :status, status: 429, message: "at capacity",
                                 code: "at_capacity"} } +
                 [{type: :text, content: "recovered"}])
    driver, _rig = build_engine(
      contract: never_terminal_contract(max_turns: 8),
      config_overrides: {"engine.inference_busy_backoff_cap_s" => {value: 2, mode: "advisory"}},
      random: OneRand.new
    )

    Sync { driver.run }

    assert_equal 7, @sleeps.size, "seven busy retries — past the rate_limit cap of 5: UNBOUNDED"
    assert_equal [1.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0], @sleeps,
                 "the backoff flattens at engine.inference_busy_backoff_cap_s (2s here) and never stops"
    assert @sleeps.all? { |s| s <= 2 }, "no sleep ever exceeds the busy cap"
  end

  # Never-bank / never-pause / never-burn (E2): the quest stays `active`,
  # `phases.attempt_no` is unmoved (the FM-01 transport-class precedent
  # carried to its own conclusion — not even the phase-attempt machinery is
  # consulted), no lifecycle row lands, the session is not banked.
  def test_busy_retries_never_bank_never_pause_never_burn_a_phase_attempt
    @mock.script(Array.new(4) { {type: :status, status: 429, message: "at capacity",
                                 code: "at_capacity"} } +
                 [{type: :text, content: "recovered"}])
    driver, _rig = build_engine(
      contract: never_terminal_contract(max_turns: 5),
      config_overrides: {"engine.inference_busy_backoff_cap_s" => {value: 2, mode: "advisory"}},
      random: OneRand.new
    )
    attempt_no_before = conn[:phases].where(id: @phase_id).get(:attempt_no)

    Sync { driver.run }

    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "waiting, not failing — the quest never pauses"
    assert_equal attempt_no_before.to_i, conn[:phases].where(id: @phase_id).get(:attempt_no).to_i,
                 "the busy path never burns a phase attempt"
    assert_equal 0, conn[:quest_lifecycle_events].where(quest_id: @quest_id).count,
                 "no ledgered transition — busy is not an operator-visible condition"
    assert_nil conn[:sessions].where(id: @session_id).get(:ended_at),
               "the session is never banked by a busy burst"
    assert_equal 5, conn[:usage_events].where(session_id: @session_id).count,
                 "one zero-token row per completion: the 4 busy attempts + the success"
  end

  # ── the retry return shape (E4) ─────────────────────────────────────

  def test_the_busy_retry_returns_the_hash_shape_and_other_classes_keep_the_integer
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    governor = Kquest::Engine::RetryGovernor.new(conn: conn, config: @config,
                                                 sleeper: ->(_) {}, random: OneRand.new)
    session = {id: tenancy[:session_id], quest_id: tenancy[:quest_id]}

    first = governor.retry!(:inference_busy, session: session, fingerprint: "f1", seed: 1)
    assert_equal({attempts: 1, burst_entry: true}, first,
                 "the burst's first backoff: burst_entry true — the alert rides it")
    second = governor.retry!(:inference_busy, session: session, fingerprint: "f2", seed: 2)
    assert_equal({attempts: 2, burst_entry: false}, second,
                 "a burst continuation is not a burst entry")
    assert Kquest::Engine::InferenceBusy.busy?(tenancy[:session_id]),
           "the busy arm marks the session in the InferenceBusy registry"

    integer = governor.retry!(:timeout, session: session, fingerprint: "f3", seed: 3)
    assert_instance_of Integer, integer, "every other class keeps the Integer return"
  end

  # ── the standby marker's lifecycle (F2/F3) ──────────────────────────

  # Set on the burst's first backoff, cleared on the next successful step,
  # re-set on the next burst, cleared again — read LIVE inside the backoff
  # sleeper (the marker is set BEFORE the sleep lands).
  def test_the_marker_is_set_on_first_backoff_cleared_on_success_and_re_set_on_next_burst
    @mock.script([{type: :status, status: 429, message: "at capacity", code: "at_capacity"},
                  {type: :text, content: "progress"},
                  {type: :status, status: 429, message: "at capacity", code: "at_capacity"},
                  {type: :text, content: "progress again"}])
    reads = []
    sleeper = lambda do |_s|
      reads << {backoff: reads.size + 1,
                marker: conn[:quests].where(id: @quest_id).get(:awaiting_inference_since)}
    end
    driver, _rig = build_engine(contract: never_terminal_contract(max_turns: 4), sleeper: sleeper)

    Sync { driver.run }

    assert_equal 2, reads.size, "two busy backoffs, two bursts"
    reads.each do |read|
      refute_nil read[:marker], "burst #{read[:backoff]}: the marker is set during the backoff"
    end
    assert_nil conn[:quests].where(id: @quest_id).get(:awaiting_inference_since),
               "the final successful step cleared the marker (the clear_inference_busy! seam)"
  end

  # The marker write surface (supervisor-level, deterministic): SET only on
  # the NULL→set transition (the boolean return is the transition), cleared
  # by clear_awaiting_inference!, and a ledgered pause clears it inside its
  # transaction — a paused quest is never awaiting inference.
  def test_mark_is_the_null_to_set_transition_and_pause_clears_the_marker
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)

    assert_equal true, supervisor.mark_awaiting_inference!(quest_id: tenancy[:quest_id]),
                 "NULL → set is the transition"
    assert_equal false, supervisor.mark_awaiting_inference!(quest_id: tenancy[:quest_id]),
                 "an already-set marker is not a second transition (the alert cadence law)"
    refute_nil conn[:quests].where(id: tenancy[:quest_id]).get(:awaiting_inference_since)

    supervisor.clear_awaiting_inference!(quest_id: tenancy[:quest_id])
    assert_nil conn[:quests].where(id: tenancy[:quest_id]).get(:awaiting_inference_since)
    assert_equal true, supervisor.mark_awaiting_inference!(quest_id: tenancy[:quest_id]),
                 "cleared, the next burst re-marks (and re-alerts)"

    supervisor.pause_quest!(user_id: tenancy[:user_id], quest_id: tenancy[:quest_id],
                            note: "test: the pause-clears-marker law")
    assert_nil conn[:quests].where(id: tenancy[:quest_id]).get(:awaiting_inference_since),
               "a paused quest is never awaiting inference"
    assert_equal "paused", conn[:quests].where(id: tenancy[:quest_id]).get(:state)
  end

  # ── the alert cadence (F4) ──────────────────────────────────────────

  # One `awaiting-inference` alert per BURST ENTRY, never per retry: two
  # bursts (1-backoff and 2-backoff) produce exactly two alerts.
  def test_the_standby_alert_publishes_once_per_burst_entry
    @mock.script([{type: :status, status: 429, message: "at capacity", code: "at_capacity"},
                  {type: :text, content: "progress"},
                  {type: :status, status: 429, message: "at capacity", code: "at_capacity"},
                  {type: :status, status: 429, message: "at capacity", code: "at_capacity"},
                  {type: :text, content: "progress again"}])
    publisher = AlertRecorder.new
    driver, _rig = build_engine(contract: never_terminal_contract(max_turns: 5),
                                publisher: publisher, random: OneRand.new)

    Sync { driver.run }

    alerts = publisher.alerts
    assert_equal 2, alerts.size, "one alert per burst entry (2 bursts), NEVER per retry (3 backoffs)"
    alerts.each do |alert|
      assert_equal "awaiting-inference", alert.fetch("predicate")
      assert_equal "inference_busy", alert.fetch("signal")
      assert_includes alert.fetch("detail"), "waiting, not failing",
                      "the detail names the waiting-not-failing law"
      assert_includes alert.fetch("detail"), "180",
                      "the detail names the backoff cap (the seeded default)"
    end
  end

  # ── the subagent deadline suspension (G1/G2) ────────────────────────

  # The countdown does not advance while the child's session is busy: the
  # child outlives its deadline while busy, and the deadline fires only
  # after the registry clears (the E-WEDGE law intact — the never-busy
  # shape is pinned unamended in subagent_runner_test.rb).
  def test_the_subagent_deadline_suspends_while_the_child_session_is_busy
    deadline_s = 0.05
    runner = Kquest::Engine::SubagentRunner.new(
      conn: conn,
      config: {"engine.subagent_timeout_s" => {value: deadline_s, mode: "advisory"},
               "engine.subagent_status_poll_s" => {value: 30, mode: "advisory"}}
    )
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    parent_session = {id: tenancy[:session_id], user_id: tenancy[:user_id],
                      quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id],
                      driver: "orchestrator", model: "engine-test-model"}
    # The choreography is HAND-SHAKED, never clocked: the child holds the
    # busy marker until the parent releases it, so "busy past the deadline"
    # is a fact the parent ESTABLISHES rather than races.
    marker_held = Queue.new   # child → parent: the busy marker is set
    release = Queue.new       # parent → child: the marker may clear
    run_id = nil
    Sync do
      run_id = runner.spawn(parent_session: parent_session, profile: "survey",
                            tools: %w[status],
                            runnable: lambda { |run|
                              Kquest::Engine::InferenceBusy.busy!(run.session_id)
                              marker_held << true
                              release.pop
                              Kquest::Engine::InferenceBusy.clear!(run.session_id)
                              Async::Task.current.sleep(30) # parks until the deadline cancels the child
                            })
      marker_held.pop
      # Models engine.subagent_timeout_s (deadline_s above): the countdown
      # consumes REAL slices and consults the live registry after each — no
      # seam can replace the wait, so the marker is held through MORE than a
      # whole deadline's worth of slices (3 × deadline_s), then the child
      # must still be running.
      sleep(deadline_s * 3) # models engine.subagent_timeout_s (deadline_s above): the countdown consumes real slices and consults the live registry — no seam can replace this wait
      assert_equal "running", runner.status(run_id).fetch(:status),
                   "busy past the deadline: the countdown is suspended, the child is not cancelled"
      release << true
      # The registry cleared: the countdown resumes and fires — bounded poll,
      # never a fixed sleep (the fire is the event, not the clock).
      limit = Async::Clock.now + 5
      until runner.status(run_id).fetch(:status) != "running" || Async::Clock.now > limit
        Async::Task.current.sleep(0.005) # the poll interval of the bounded wait above — the fire is the event, never the clock
      end
    end

    assert_equal "deadline_exceeded", runner.status(run_id).fetch(:status),
                 "the suspension ends when the registry clears — E-WEDGE still bounds the run"
    assert_match(/E-WEDGE|deadline/, runner.status(run_id).fetch(:error))
  end

  # The registry itself (G2): the SessionSupervisor.registry pattern — a
  # process-wide Set keyed by session id, shared across instances.
  def test_the_inference_busy_registry_tracks_sessions_by_id
    registry = Kquest::Engine::InferenceBusy
    refute registry.busy?(42)

    registry.busy!(42)
    assert registry.busy?(42)
    refute registry.busy?(43), "keyed by session id, not global"

    registry.clear!(42)
    refute registry.busy?(42)
    assert_kind_of Set, registry.registry
  end

  # ── the keepalive pin (H1) ──────────────────────────────────────────

  # The held-stream contract pinned from kquest's side, through the REAL gem
  # client: a comment-only SSE upstream (`: keepalive` chunks at a cadence
  # under the window, NO data events) whose total elapsed EXCEEDS the
  # configured inactivity window produces NO inactivity error — the gem's
  # watchdog re-arms on every body chunk, and an SSE comment line IS a body
  # chunk even though the parser drops it. (A defect here would be an
  # ESCALATION against fast-llm, never an in-lane patch.)
  def test_keepalive_comment_chunks_defeat_the_inactivity_watchdog
    @mock.script([{type: :keepalive_comments, comments: 4, interval: 0.15}])
    client = Fast::Completions::Client.new(base_url: @mock.url, inactivity_timeout: 0.3,
                                           max_retries: 0)
    events = []
    t0 = Time.now
    Sync do
      client.raw_stream({model: "engine-test-model", stream: true, messages: []}) do |event|
        events << event
      end
    end
    elapsed = Time.now - t0

    assert_operator elapsed, :>, 0.3,
                    "total elapsed past the configured inactivity window"
    assert_operator elapsed, :>=, 0.55, "four keepalive comments at 0.15s cadence rode out"
    assert_equal 1, events.size,
                 "comment chunks never yield items — the stream carried ONLY the [DONE] sentinel"
    assert events.first.equal?(Fast::Completions::SSE::DONE)
  end

  # ── the chassis ─────────────────────────────────────────────────────

  def build_engine(contract:, config_overrides: {}, max_retries: 0,
                   sleeper: nil, random: Random, publisher: nil)
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    conn[:llm_providers].where(name: "busy-test-provider").delete
    conn[:llm_providers].insert(name: "busy-test-provider", base_url: @mock.url,
                                api_key_ref: nil, model_id: "engine-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: max_retries, dialect: "tensorfold")
    row = conn[:llm_providers].where(name: "busy-test-provider").first
    session = {id: tenancy[:session_id], user_id: tenancy[:user_id], quest_id: tenancy[:quest_id],
               phase_id: tenancy[:phase_id], model: row[:model_id]}
    @session_id = session[:id]
    @quest_id = session[:quest_id]
    @phase_id = session[:phase_id]
    cfg = @config.merge(config_overrides)
    desk = Kquest::Engine::ProviderDesk.new(conn: conn, provider_row: row, session: session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    budgeter = Kquest::Engine::ContextBudgeter.new(conn: conn, session: session, desk: desk, config: cfg)
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(session[:id])
    governor = Kquest::Engine::RetryGovernor.new(conn: conn, config: cfg, supervisor: supervisor,
                                                 sleeper: sleeper || ->(s) { @sleeps << s },
                                                 random: random)
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger, config: cfg)
    driver = Kquest::Engine::LoopDriver.new(conn: conn, desk: desk, harness: harness, ledger: ledger,
                                            budgeter: budgeter, watch: nil, governor: governor,
                                            supervisor: supervisor, contract: contract,
                                            config: cfg, tools: [], publisher: publisher,
                                            # the driver's own sleeper (the empty-completion
                                            # drain window) recorded too — never a real sleep
                                            sleeper: ->(s) { @driver_sleeps << s })
    [driver, {session: session, desk: desk, ledger: ledger, governor: governor, supervisor: supervisor}]
  end

  def never_terminal_contract(max_turns: 12)
    contract = Object.new
    contract.define_singleton_method(:assemble_context) { |_t| {instructions: "i", messages: []} }
    contract.define_singleton_method(:terminal?) { |**_| false }
    contract.define_singleton_method(:max_turns) { max_turns }
    contract
  end
end
