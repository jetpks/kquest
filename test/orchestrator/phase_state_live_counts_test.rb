# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/event_publisher"
require_relative "../../lib/kquest/orchestrator/ledger_projector"

# U16 (2026-12-06): the console rail's live fields on the existing SSE
# catalog — additive payload fields, NEVER a new channel. The phase tuple
# carries the tool-call count and the session's peak context tokens, so a tool
# call republishes phase.state (the console's rail refreshes at tool cadence);
# spend.tick carries a CUMULATIVE mirror so the client never sums ticks (a
# reconnect's backlog replay double-counted before this entry).
class PhaseStateLiveCountsTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "descent")
    @session_id = conn[:sessions].insert(
      user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
      mode: "autonomous", driver: "orchestrator", model: "live-model"
    )
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
  end

  def teardown
    conn[:llm_providers].where(name: "live-provider").delete
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_key = "#{@prefix}:sse:quest:#{@quest_id}"

  def events(type)
    Sync do
      (@redis.call("XRANGE", quest_key, "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h }
        .select { |e| e["type"] == type }
        .map { |e| JSON.parse(e["data"]) }
    end
  end

  def project!
    Kquest::Orchestrator::LedgerProjector.new(conn: conn, publisher: @publisher)
                                        .project(@quest_id)
  end

  def test_the_phase_payload_carries_the_console_rails_live_fields
    conn[:phases].where(id: @phase_id).update(started_at: Time.now.utc, state: "running")
    project!
    data = events("phase.state").last
    %w[started_at ended_at model session_id session_started_at turns tool_calls context_tokens
       context_window web_calls_used claims evidence dual_arm_claims].each do |field|
      assert data.key?(field), "the phase payload carries #{field} (U16)"
    end
    assert_equal 0, data["tool_calls"]
    refute_nil data["started_at"], "the phase's clock rides the payload"
  end

  def test_a_tool_call_republishes_the_phase_so_the_rail_is_not_stale
    conn[:phases].where(id: @phase_id).update(started_at: Time.now.utc, state: "running")
    project!
    before = events("phase.state").size
    conn[:tool_calls].insert(
      user_id: @user_id, quest_id: @quest_id, session_id: @session_id, seq: 1,
      tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
      result: Sequel.lit("'{}'::jsonb"), ok: true
    )
    project!
    after = events("phase.state")
    assert_operator after.size, :>, before, "the live tool count is part of the phase tuple"
    assert_equal 1, after.last["tool_calls"]
    assert_equal 1, after.last["web_calls_used"],
                 "the SR-02 web-call counter rides the same republish"
  end

  def test_context_peak_republishes_the_phase
    conn[:phases].where(id: @phase_id).update(started_at: Time.now.utc, state: "running")
    project!
    before = events("phase.state").size
    conn[:sessions].where(id: @session_id).update(context_tokens_peak: 55_000)
    project!
    after = events("phase.state")
    assert_operator after.size, :>, before, "the context peak is part of the phase tuple"
    assert_equal 55_000, after.last["context_tokens"]
  end

  def test_the_usable_window_comes_from_the_provider_row
    conn[:llm_providers].insert(
      name: "live-provider", base_url: "http://localhost", model_id: "live-model",
      context_window: 100_000, max_tokens: 8_000, reasoning: false
    )
    conn[:phases].where(id: @phase_id).update(started_at: Time.now.utc, state: "running")
    project!
    assert_equal 92_000, events("phase.state").last["context_window"],
                 "the SR-15 formula: context_window − max_tokens when it fits"
  end

  def test_the_turn_count_is_the_latest_sessions_llm_calls
    # The turn cap is per SESSION: an older session's calls never count
    # toward it, and embedding rows are a different workload.
    older = conn[:sessions].insert(
      user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
      mode: "autonomous", driver: "orchestrator", model: "live-model",
      started_at: Time.now - 3600
    )
    conn[:usage_events].insert(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                               session_id: older, kind: "llm", model: "live-model",
                               input_tokens: 1, output_tokens: 1)
    2.times do |i|
      conn[:usage_events].insert(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                                 session_id: @session_id, kind: "llm", model: "live-model",
                                 input_tokens: 10, output_tokens: 2)
    end
    conn[:usage_events].insert(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                               session_id: @session_id, kind: "embedding", model: "embed-model",
                               input_tokens: 3, output_tokens: 0)
    # Tool calls are the LATEST session's too (operator, 2026-12-06: the other
    # numbers are the current session's; a phase-wide sum read as a naked
    # total across banked attempts).
    conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: older, seq: 1,
                             tool: "status", args: Sequel.lit("'{}'::jsonb"),
                             result: Sequel.lit("'{}'::jsonb"), ok: true)
    2.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: @session_id,
                               seq: i + 1, tool: "status", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
    # The context bar resets with a fresh context window: the LATEST session's
    # peak, never the phase's historical max.
    conn[:sessions].where(id: older).update(context_tokens_peak: 190_000)
    conn[:sessions].where(id: @session_id).update(context_tokens_peak: 9_000)
    conn[:phases].where(id: @phase_id).update(started_at: Time.now.utc, state: "running")
    project!
    data = events("phase.state").last
    assert_equal 2, data["turns"],
                 "one llm row per loop turn; the latest session's count is the cap's numerator"
    assert_equal 2, data["tool_calls"],
                 "the latest session's tool calls — never the phase sum across attempts"
    assert_equal 9_000, data["context_tokens"],
                 "the latest session's peak — a fresh session starts its bar over"
  end

  def test_spend_tick_carries_the_cumulative_mirror
    conn[:usage_events].insert(
      user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
      session_id: @session_id, kind: "llm", model: "live-model",
      input_tokens: 10, output_tokens: 5, cache_read_tokens: 3,
      cache_write_tokens: 2, reasoning_tokens: 1, cost_usd: "0.5"
    )
    project!
    cum = events("spend.tick").last.fetch("cum")
    assert_equal 10, cum["input_tokens"]
    assert_equal 5, cum["output_tokens"]
    assert_equal 3, cum["cache_read_tokens"]
    assert_equal 2, cum["cache_write_tokens"]
    assert_equal 1, cum["reasoning_tokens"]
    assert_equal "0.5", cum["cost_usd"].to_s
  end
end
