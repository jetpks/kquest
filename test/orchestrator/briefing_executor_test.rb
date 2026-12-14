# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require "kernel/sync"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../support/mock_exa_server"
require_relative "../../lib/kquest/orchestrator/briefing_executor"
require_relative "../../lib/kquest/engine/session_supervisor"

# The BriefingExecutor (I18 Spec Part 1.6): consume the OLDEST enqueued turn
# in one transaction (consumed + consumed_at), append the operator line into
# the session ledger, and drive the engine loop THROUGH the OPERATOR session
# — never a second session (the gate stays with the operator; L13) — with the
# FOUR-tool briefing registration; claims into liveness for the exchange,
# released after; the session NEVER banked by the executor (held-by-row until
# sign-off); after_turn fires after EVERY exchange turn; error shapes ride
# the engine's own laws with the queue row staying `consumed`. Keyless (the
# mock rigs ARE the wires). The blob read-back goes through the executor's
# OWN ledger instance (captured via a contract-factory spy — the MemorySink
# is per-instance in test, Grounds §4.3).
class BriefingExecutorTest < Minitest::Test
  # briefing_executor — the operator session turn ran on another connection
  non_transactional! "the operator session turn ran on another connection"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @completions = MockCompletionsServer.new.start
    @exa = MockExaServer.new.start
    tenancy = OrchestratorFixtures.mint_tenancy(conn, model_config: {})
    @user_id = tenancy[:user_id]
    @quest_id = tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                     round_no: 1, attempt_no: 1, state: "pending")
    conn[:llm_providers].where(name: "briefing-test-provider").delete
    conn[:llm_providers].insert(name: "briefing-test-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "briefing-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
    conn[:web_providers].where(name: "briefing-exa").delete
    conn[:web_providers].insert(name: "briefing-exa", base_url: @exa.url, api_key_ref: nil,
                                params: Sequel.lit("'{}'::jsonb"))
    conn[:tool_config].where(key: "tools.web_provider").delete
    conn[:tool_config].insert(key: "tools.web_provider", text_value: "briefing-exa",
                              provenance: "test-minted config data")
    conn[:tool_config].where(key: "phase_task_text.briefing").delete
    conn[:tool_config].insert(key: "phase_task_text.briefing",
                              text_value: "Converse with the operator to decompose the question.",
                              provenance: "test-minted config data")
    @session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                         phase_id: @phase_id, mode: "interactive",
                                         driver: "operator", model: "briefing-test-provider",
                                         purpose: "briefing")
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    # The liveness Set is CLASS-level (one process, one registry — the landed
    # shape): other suite tests hold ids in it. Assert the DELTA (this
    # session's claim released), never global emptiness.
    @liveness_before = @supervisor.live_sessions.dup
    @passes = 0
    @captured_ledger = nil
    @executor = Kquest::Orchestrator::BriefingExecutor.new(
      conn: conn, supervisor: @supervisor, after_turn: -> { @passes += 1 },
      contract_factory: ->(args) do
        @captured_ledger = args.fetch(:ledger)
        Kquest::Orchestrator::BriefingContract.new(**args)
      end
    )
  end

  def teardown
    @completions&.stop
    @exa&.stop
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

  def blob_lines
    bytes = @captured_ledger.sink.read(@captured_ledger.location)
    bytes.to_s.split("\n").filter_map { |l| JSON.parse(l) rescue nil }
  end

  def test_consume_next_flips_the_oldest_enqueued_row_consumed_in_order
    enqueue("second typed", 2)
    enqueue("first typed", 1)

    Sync do
      row = @executor.consume_next!(quest: quest_row, session: session_row)
      refute_nil row
      assert_equal "first typed", row.fetch(:body), "the OLDEST enqueued row (ORDER BY seq)"
      stored = conn[:briefing_turns].where(id: row.fetch(:id)).first
      assert_equal "consumed", stored.fetch(:state)
      refute_nil stored.fetch(:consumed_at)
      assert_equal "enqueued", conn[:briefing_turns].where(seq: 2).get(:state)
    end
  end

  def test_consume_next_returns_nil_when_nothing_is_enqueued
    Sync do
      assert_nil @executor.consume_next!(quest: quest_row, session: session_row)
    end
  end

  def test_exchange_drives_the_operator_session_through_the_engine_loop
    enqueue("stage what you find", 1)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "bx1", name: "web_search",
                                      arguments: {query: "decay studies"}}]},
      {type: :tool_use, tool_calls: [{id: "bx2", name: "agenda_stage",
                                      arguments: {url: "https://example.test/primer",
                                                  title: "The primer"}}]},
      {type: :tool_use, tool_calls: [{id: "bx3", name: "propose",
                                      arguments: {question: "What decays first?",
                                                  title: "What decays first?",
                                                  expansion: "refinement",
                                                  reason: "the topic's first cut",
                                                  topic: "Momentum decay"}}]},
      {type: :text, content: "staged and recorded — your call"}
    ])
    @exa.script([
      {type: :results, results: [{url: "https://example.test/primer", title: "The primer",
                                  text: "primer body"}]},
      {type: :results, results: [{url: "https://example.test/primer", title: "The primer",
                                  text: "primer body"}]}
    ])

    verdict = Sync do
      row = @executor.consume_next!(quest: quest_row, session: session_row)
      @executor.exchange!(quest: quest_row, session: session_row, row: row)
    end

    assert_equal :completed, verdict

    # the blob location is the session's own CHECK-law location
    key = conn[:sessions].where(id: @session_id).get(:transcript_blob_key)
    assert_equal "sessions/#{@session_id}/transcript.jsonl", key

    # NO second session was ever launched (the gate stays with the operator)
    assert_equal 1, conn[:sessions].where(quest_id: @quest_id).count
    # the executor never banks the operator session (held-by-row until sign-off)
    assert_nil conn[:sessions].where(id: @session_id).get(:ended_at),
               "the operator session is still open after the exchange"

    # the audit: the three scripted tool calls landed, session-attributed, ok
    tools = conn[:tool_calls].where(session_id: @session_id).order(:seq).select_map(:tool)
    assert_equal %w[web_search agenda_stage propose], tools
    assert conn[:tool_calls].where(session_id: @session_id).to_a.all? { |r| r[:ok] }

    # the ingestion door: a role-agenda source, content-addressed
    source = conn[:sources].where(role: "agenda").first
    refute_nil source
    assert_equal "The primer", source.fetch(:title)
    assert source.fetch(:urn).start_with?("kb:src:")

    # I50 `proposal-unit`: the questions are ROWS, not a carrier. A staged
    # chapter exists and `phases.result` holds no `topic_questions` key.
    staged = conn[:chapters].where(quest_id: @quest_id, state: "proposed").first
    refute_nil staged
    assert_equal "What decays first?", staged[:intent]
    carrier = conn[:phases].where(id: @phase_id).get(Sequel.lit("result::text"))
    refute(carrier && JSON.parse(carrier).key?("topic_questions"),
           "the carrier is no longer written")
    assert_equal "Momentum decay", conn[:quests].where(id: @quest_id).get(:topic)

    # the spend ledger (D10): usage rows landed for the exchange
    assert_operator conn[:usage_events].where(quest_id: @quest_id).count, :>=, 1

    # the transcript blob carries the operator line + the agent's final
    lines = blob_lines
    assert_equal "operator", lines.first["type"], "the operator line lands FIRST in the blob"
    assert_equal "stage what you find", lines.first["body"]
    assert lines.any? { |l| l["type"] == "final" }, "the agent's final line landed"
    assert lines.any? { |l| l["type"] == "tool_result" && l["tool"] == "agenda_stage" }

    # claims released after the exchange (the DELTA law: this session's
    # claim is gone; other tests' ids in the shared Set are not ours)
    refute_includes @supervisor.live_sessions, @session_id,
                    "the in-process claim released"
    assert_equal @liveness_before, @supervisor.live_sessions

    # after_turn fired after EVERY exchange turn (3 tool turns + the final turn)
    assert_equal 4, @passes, "one after_turn per exchange turn (per-turn SSE seam)"
  end

  # The 2026-11-30 repair-visibility fix (found live on the greenthreads
  # quest's RepairSession): the exchange's driver never carried the
  # publisher, so agent.turn/agent.live never published for ANY interactive
  # session — the console pane draws only agent.*/phase.state events, so a
  # live RepairSession showed NOTHING while its tools ran (tool.event /
  # spend.tick / watcher.bytes all publish — the exchange had the publisher —
  # but the pane filters them out; the panel's audit-refresh key also rides
  # agent.turn's stream id, so the boundary preview never refreshed either).
  # RepairExecutor shares this exchange! — the one wiring covers both shapes.
  def test_the_exchange_publishes_agent_turn_onto_the_quest_stream
    redis = OrchestratorFixtures.redis_client
    prefix = OrchestratorFixtures.redis_prefix
    publisher = Kquest::Orchestrator::EventPublisher.new(redis: redis, prefix: prefix)
    executor = Kquest::Orchestrator::BriefingExecutor.new(
      conn: conn, supervisor: @supervisor, publisher: publisher,
      contract_factory: ->(args) { Kquest::Orchestrator::BriefingContract.new(**args) }
    )
    enqueue("say something the pane can draw", 1)
    @completions.script([{type: :text, content: "the turn's reply"}])

    entries = Sync do
      row = executor.consume_next!(quest: quest_row, session: session_row)
      executor.exchange!(quest: quest_row, session: session_row, row: row)
      redis.xrange(publisher.quest_key(@quest_id), "-", "+")
    end

    # async-redis's xrange fields arrive as a FLAT array (f, v, f, v) — pairs
    fields_for = ->(entry) { entry[1].each_slice(2).to_h }
    types = entries.map { |e| fields_for.call(e)["type"] }
    assert_includes types, "agent.turn",
                    "the exchange's persisted turn publishes onto the quest stream " \
                    "(the pane's only turn-shaped event — without it the pane is blank)"
    turn = entries.find { |e| fields_for.call(e)["type"] == "agent.turn" }
    payload = JSON.parse(fields_for.call(turn).fetch("data"))
    assert_equal @quest_id, payload.fetch("quest_id")
    assert_equal @session_id, payload.fetch("session_id")
    assert payload.fetch("lines").any? { |l| l["kind"] == "assistant" },
           "the turn's blocks ride the event (the pane's line kinds)"
  ensure
    Sync { OrchestratorFixtures.cleanup_redis(redis, prefix) } if redis
    redis&.close
  end

  # The test's OWN engine config row (the standing law — every consumer
  # upserts its own rows; OrchestratorFixtures.cleanup wipes engine_config
  # after each test). The governor's backoff is a REAL sleep on this path
  # (the executor constructs the governor with the production sleeper — no
  # seam reaches it from here), so the cap row is where the test states its
  # operating point: 0 = the first server error IS the exhausted cap, no
  # backoff is ever slept. The retry-with-backoff law itself is pinned with
  # an injected sleeper by RetryGovernorTest (FM-05/06/08).
  def set_server_error_retry_cap(value)
    conn[:engine_config].where(key: "engine.server_error_retry_cap").delete
    conn[:engine_config].insert(key: "engine.server_error_retry_cap", value: value, mode: "advisory",
                                provenance: "I28 test rig — the test's own operating point (no backoff slept)")
  end

  def test_error_shape_rides_the_engine_laws_and_the_row_stays_consumed
    set_server_error_retry_cap(0)
    enqueue("trigger the loud path", 1)
    @completions.script(Array.new(6, {type: :status, status: 500, message: "provider down"}))

    Sync do
      row = @executor.consume_next!(quest: quest_row, session: session_row)
      error = assert_raises(Kquest::Engine::Error) do
        @executor.exchange!(quest: quest_row, session: session_row, row: row)
      end
      assert_match(/retry cap exhausted|terminal failure/, error.message)

      # the row is the turn's receipt — consumed in every error shape
      assert_equal "consumed", conn[:briefing_turns].where(id: row.fetch(:id)).get(:state)
      # the engine's own law banked the session (the governor's loud path)
      refute_nil conn[:sessions].where(id: @session_id).get(:ended_at),
                 "the governor banked the session (the engine's own law)"
      # the claims released even through the raise (the DELTA law)
      refute_includes @supervisor.live_sessions, @session_id
      assert_equal @liveness_before, @supervisor.live_sessions
    end
  end

  def test_missing_provider_is_the_loud_resolve_refusal
    enqueue("no provider anywhere", 1)
    conn[:llm_providers].delete

    Sync do
      row = @executor.consume_next!(quest: quest_row, session: session_row)
      error = assert_raises(Kquest::Engine::Error) do
        @executor.exchange!(quest: quest_row, session: session_row, row: row)
      end
      assert_includes error.message, "no llm_providers row is available for the briefing exchange"
      assert_equal "consumed", conn[:briefing_turns].where(id: row.fetch(:id)).get(:state)
      refute_includes @supervisor.live_sessions, @session_id,
                      "released even through the loud refusal"
      assert_equal @liveness_before, @supervisor.live_sessions
    end
  end

  def test_four_tool_registration_is_the_exchange_surface
    # A call to a NON-registered tool lands the frozen unknown-tool teaching
    # refusal (the registration IS the restriction) and is audited ok=false.
    enqueue("use a tool you do not have", 1)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "bx9", name: "claim_add",
                                      arguments: {text: "s"}}]},
      {type: :text, content: "understood — working within the briefing surface"}
    ])

    Sync do
      row = @executor.consume_next!(quest: quest_row, session: session_row)
      verdict = @executor.exchange!(quest: quest_row, session: session_row, row: row)
      assert_equal :completed, verdict

      rows = conn[:tool_calls].where(session_id: @session_id).to_a
      assert_equal 1, rows.size
      assert_equal "claim_add", rows.first[:tool], "audited under the name the MODEL called"
      result = rows.first[:result].is_a?(String) ? JSON.parse(rows.first[:result]) : rows.first[:result]
      assert_equal true, result["is_error"],
                   "the interception lands an is_error teaching result (the landed harness law: " \
                   "an unknown call is an in-band refusal, never an exception)"
      lines = blob_lines
      refusal = lines.find { |l| l["type"] == "tool_result" }
      assert_includes refusal["content"], "no such tool: claim_add"
      assert_includes refusal["content"], "web_search", "the refusal names the FOUR-tool surface"
      assert_includes refusal["content"], "propose"
    end
  end

  # I06-RS A2 (parameterize-in-place): the DEFAULT surface stays the frozen
  # four-tool briefing registration — the injection changes nothing unless a
  # session shape injects (the frozen briefing tests are the no-drift proof).
  def test_the_default_surface_is_the_frozen_briefing_registration
    assert_equal Kquest::Orchestrator::BriefingExecutor::BRIEFING_SURFACE, @executor.surface
    assert_equal %w[web_search web_fetch agenda_stage propose], @executor.surface
  end
end
