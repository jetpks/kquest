# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"

# The state-aware serve branch (I06-RS A1): run_next's operator-session
# branch generalizes from active-only to quest-state-aware — an open session
# on an ACTIVE quest serves the briefing exchange (byte-preserved), an open
# session on a PAUSED/STOPPED quest serves the REPAIR session (the new
# :repair_hold/:repair_ran verdicts, the briefing catch shape). The named
# edge: a paused quest with NO phase rows serves repair through the
# round-one phase open_session! mints. Keyless (the mock rigs ARE the wires).
class RepairServeTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @stderr = StringIO.new
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
  end

  def teardown
    @completions&.stop
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def mint_quest(state:)
    t = OrchestratorFixtures.mint_tenancy(conn, state: state)
    @user_id = t[:user_id]
    t[:quest_id]
  end

  def mint_phase(quest_id, kind: "decompose", round_no: 3, state: "complete")
    conn[:phases].insert(user_id: @user_id, quest_id: quest_id, kind: kind,
                         round_no: round_no, state: state,
                         started_at: Time.now, ended_at: state == "pending" ? nil : Time.now)
  end

  def runner
    @runner ||= Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: @supervisor,
                                                      stderr: @stderr)
  end

  def open_session(quest_id, phase_id:, purpose: "repair")
    OrchestratorFixtures.open_operator_session(conn, user_id: @user_id, quest_id: quest_id,
                                               phase_id: phase_id, purpose: purpose)
  end

  def enqueue(quest_id, session_id, seq)
    conn[:briefing_turns].insert(user_id: @user_id, quest_id: quest_id,
                                 session_id: session_id, seq: seq, body: "repair K9 and K11")
  end

  def mint_repair_rig
    @completions = MockCompletionsServer.new.start
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "repair-test-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "repair-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
  end

  # The test's OWN engine config row (the standing law — every consumer
  # upserts its own rows; OrchestratorFixtures.cleanup wipes engine_config
  # after each test). The governor's backoff is a REAL sleep on this path
  # (the runner constructs the governor with the production sleeper — no
  # seam reaches it from here), so the cap row is where the test states its
  # operating point: 0 = the first server error IS the exhausted cap, no
  # backoff is ever slept. The retry-with-backoff law itself is pinned with
  # an injected sleeper by RetryGovernorTest (FM-05/06/08).
  def set_server_error_retry_cap(value)
    conn[:engine_config].where(key: "engine.server_error_retry_cap").delete
    conn[:engine_config].insert(key: "engine.server_error_retry_cap", value: value, mode: "advisory",
                                provenance: "I28 test rig — the test's own operating point (no backoff slept)")
  end

  # ── the state-aware branch ────────────────────────────────────────────

  def test_paused_quest_with_open_session_and_empty_queue_holds_with_zero_exchange_evidence
    quest_id = mint_quest(state: "paused")
    phase_id = mint_phase(quest_id)
    session_id = open_session(quest_id, phase_id: phase_id)

    verdict = runner.run_next(quest_id)

    assert_equal :repair_hold, verdict
    # ZERO exchange evidence: no tool_calls rows, no transcript writes, no
    # claims — a hold consumes nothing and writes nothing.
    assert_empty conn[:tool_calls].where(quest_id: quest_id).to_a
    assert_empty conn[:claims].where(quest_id: quest_id).to_a
    assert_empty conn[:usage_events].where(quest_id: quest_id).to_a
    assert_empty conn[:briefing_turns].where(session_id: session_id).to_a,
                 "a hold consumes nothing — the queue is untouched"
    assert_equal 1, conn[:sessions].where(quest_id: quest_id).count,
                 "the hold serves the OPERATOR session — no second session"
  end

  def test_enqueued_repair_turn_runs_exactly_one_exchange
    mint_repair_rig
    quest_id = mint_quest(state: "paused")
    phase_id = mint_phase(quest_id)
    session_id = open_session(quest_id, phase_id: phase_id)
    enqueue(quest_id, session_id, 1)
    @completions.script([{type: :text, content: "repair summary: K9 terminal cleared — " \
                                               "resumeable opinion: green"}])

    # The exchange runs ON an async task (the gem's chat step is fiber-native
    # — the briefing_executor_test shape).
    verdict = Sync { runner.run_next(quest_id) }

    assert_equal :repair_ran, verdict
    assert_equal "consumed", conn[:briefing_turns].where(session_id: session_id).get(:state)
    assert_equal 1, conn[:sessions].where(quest_id: quest_id).count,
                 "the exchange serves the OPERATOR session — no second session"
    assert_nil conn[:sessions].where(id: session_id).get(:ended_at),
               "the operator session is still open after the exchange"
    assert_empty conn[:tool_calls].where(quest_id: quest_id).to_a,
                 "a text-only repair turn called no tools"
  end

  def test_repair_exchange_error_is_loud_and_the_row_stays_consumed
    mint_repair_rig
    set_server_error_retry_cap(0)
    quest_id = mint_quest(state: "paused")
    phase_id = mint_phase(quest_id)
    session_id = open_session(quest_id, phase_id: phase_id)
    enqueue(quest_id, session_id, 1)
    @completions.script(Array.new(6, {type: :status, status: 500, message: "provider down"}))

    verdict = Sync { runner.run_next(quest_id) }

    assert_equal :repair_ran, verdict,
                 "the turn WAS consumed and executed; the engine's own law owned the failure"
    assert_equal "consumed", conn[:briefing_turns].where(session_id: session_id).get(:state),
                 "the queue row is the turn's receipt — consumed in every error shape"
    assert_includes @stderr.string, "REPAIR_EXCHANGE_FAILED:", "never silent"
    assert_includes @stderr.string, "retry cap exhausted",
                 "the engine's own law (the governor's loud path) owned the failure"
  end

  def test_active_quest_with_open_session_still_serves_briefing_byte_preserved
    quest_id = mint_quest(state: "active")
    phase_id = mint_phase(quest_id, state: "pending")
    # I51: the contract is the DOOR's (`purpose`), never the quest's state — an
    # `active` quest's BRIEFING session serves the briefing, byte-preserved.
    open_session(quest_id, phase_id: phase_id, purpose: "briefing")
    fake = Class.new do
      attr_reader :served

      def initialize
        @served = []
      end

      def consume_next!(quest:, session:)
        @served << session.fetch(:id)
        nil
      end
    end.new
    runner.instance_variable_set(:@briefing_executor, fake)

    verdict = runner.run_next(quest_id)

    assert_equal :briefing_hold, verdict,
                 "the ACTIVE branch is byte-preserved — the briefing executor serves"
    assert_equal 1, fake.served.size, "the briefing executor consumed the queue"
    assert_nil runner.instance_variable_get(:@repair_executor),
               "the repair executor was never built on the active branch"
  end

  def test_paused_quest_serves_repair_never_briefing
    quest_id = mint_quest(state: "paused")
    phase_id = mint_phase(quest_id)
    open_session(quest_id, phase_id: phase_id, purpose: "repair")
    repair = Class.new do
      attr_reader :calls

      def initialize
        @calls = []
      end

      def consume_next!(quest:, session:)
        @calls << [:consume, session.fetch(:id)]
        nil
      end
    end.new
    runner.instance_variable_set(:@repair_executor, repair)

    verdict = runner.run_next(quest_id)

    assert_equal :repair_hold, verdict
    assert_equal 1, repair.calls.size, "the repair executor served the open session"
    assert_nil runner.instance_variable_get(:@briefing_executor),
               "the briefing executor was never built on the paused branch"
  end

  def test_the_named_edge_paused_quest_with_no_phase_rows_serves_repair
    # The Grounds edge: open_session! mints the round-one decompose phase for
    # a phase-less quest — the repair path never requires a briefing-shaped
    # or running phase. The minted r1 row IS the session's binding phase.
    quest_id = mint_quest(state: "paused")
    phase_id = mint_phase(quest_id, round_no: 1, state: "pending")
    session_id = open_session(quest_id, phase_id: phase_id)

    verdict = runner.run_next(quest_id)

    assert_equal :repair_hold, verdict,
                 "the round-one phase open_session! mints serves the repair path"
    assert_equal "pending", conn[:phases].where(id: phase_id).get(:state)
    assert_equal 1, conn[:sessions].where(quest_id: quest_id, driver: "operator").count
    _ = session_id
  end

  def test_stopped_quest_with_open_session_serves_repair
    quest_id = mint_quest(state: "stopped")
    phase_id = mint_phase(quest_id)
    open_session(quest_id, phase_id: phase_id)

    assert_equal :repair_hold, runner.run_next(quest_id)
  end

  def test_paused_quest_without_a_session_still_refuses_not_active
    quest_id = mint_quest(state: "paused")
    mint_phase(quest_id)

    assert_equal :not_active, runner.run_next(quest_id),
                 "no operator session → the existing state gate, UNCHANGED"
  end

  # I51 `briefing-pen` (AC2.2's second half, inverted): the door decides BOTH
  # ways. A BRIEFING session on a PAUSED quest is served as a briefing (the
  # reported bug), and a REPAIR session on an ACTIVE quest is served as a repair.
  def test_a_paused_quests_briefing_session_serves_the_briefing_exchange
    quest_id = mint_quest(state: "paused")
    phase_id = mint_phase(quest_id)
    open_session(quest_id, phase_id: phase_id, purpose: "briefing")

    assert_equal :briefing_hold, runner.run_next(quest_id),
                 "the BRIEFING door's session is a briefing on ANY allowed state"
    assert_nil runner.instance_variable_get(:@repair_executor),
               "the repair executor was never built"
  end

  def test_an_active_quests_repair_session_serves_the_repair_exchange
    quest_id = mint_quest(state: "active")
    phase_id = mint_phase(quest_id)
    open_session(quest_id, phase_id: phase_id, purpose: "repair")

    assert_equal :repair_hold, runner.run_next(quest_id),
                 "the REPAIR door's session is a repair on ANY state"
    assert_nil runner.instance_variable_get(:@briefing_executor),
               "the briefing executor was never built"
  end

  def test_session_end_unresumed_exits_the_loop_via_not_active
    # The worker's clean exit: after the session ends unresumed (sign-off),
    # the next run_next is paused/stopped with NO open session → :not_active.
    quest_id = mint_quest(state: "paused")
    phase_id = mint_phase(quest_id)
    session_id = open_session(quest_id, phase_id: phase_id)
    assert_equal :repair_hold, runner.run_next(quest_id)

    @supervisor.bank_session!(session_id: session_id)

    assert_equal :not_active, runner.run_next(quest_id),
                 "the session ended unresumed — the worker exits cleanly"
  end
end
