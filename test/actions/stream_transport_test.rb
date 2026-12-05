# frozen_string_literal: true

require_relative "action_test_helper"
require "async"
require "async/redis"
require "async/redis/endpoint"
require_relative "../../lib/kquest/sse"

# The demo ticker's full-chain SSE coverage, re-homed onto a test-local
# stream action: the transport's contract is that ANY StreamAction subclass
# works (app/stream_action.rb's own header), so the suite proves the whole
# chain — headers, backlog replay, live tail, Last-Event-ID resume,
# heartbeat — against a test-local key, no shipped route.
class TestStreamAction < Kquest::StreamAction
  STREAM_KEY = "sse:stream_transport_test"

  def handle(req, res)
    render_stream(req, res, key: STREAM_KEY)
  end
end

# (The fanout's constructor seams — heartbeat_seconds:, client_factory: — are
# lib/kquest/sse/fanout.rb's; the real-route heartbeat and live-tail tests
# pre-register through Fanout.for, so no constant is ever swapped.)
class StreamTransportTest < Minitest::Test
  include ActionTestHelper

  STREAM_KEY = TestStreamAction::STREAM_KEY

  def teardown
    Kquest::SSE::Fanout.stop(STREAM_KEY)
  end

  def redis_endpoint
    url = ENV["REDIS_URL"]
    # The 2026-11-28 hardening: the silent fallback to Async::Redis's default
    # (db 0) pointed this suite's `del(STREAM_KEY)` at DEV'S keyspace when
    # REDIS_URL was unset (a bare single-file run under development env).
    # The fixtures' own law applies here too: refuse loudly, never touch db 0.
    raise "REDIS_URL must be set (an isolated, non-zero test database) — " \
          "refusing the db-0 fallback (dev runs against db 0)" if url.to_s.empty?

    endpoint = Async::Redis::Endpoint.parse(url)
    if endpoint.database.to_i.zero?
      raise "REDIS_URL must be a non-zero test database (got db 0 — dev's " \
            "keyspace); the suite deletes its stream keys"
    end
    endpoint
  end

  # The action invoked DIRECTLY as the rack endpoint it is — never routed.
  def get_stream_body(extra_env: {})
    env = Rack::MockRequest.env_for("/", "REQUEST_METHOD" => "GET")
    env.merge!(extra_env)
    TestStreamAction.new.call(env)
  end

  # data payloads of the collected frames, in order (scan yields one array
  # per match — destructure the single capture group).
  def sse_ns(chunks)
    chunks.join.scan(/^data: (.+)$/).map { |(data)| JSON.parse(data)["n"] }
  end

  # --- headers --------------------------------------------------------------------------

  def test_stream_returns_sse_headers
    status, headers, = get_stream_body
    assert_equal 200, status
    assert_equal "text/event-stream", headers["content-type"]
    assert_equal "no-cache", headers["cache-control"]
    assert_equal "no", headers["x-accel-buffering"]
  end

  # --- backlog replay --------------------------------------------------------------------

  def test_stream_backlog_replays_seeded_entries
    Sync do
      redis_client = Async::Redis::Client.new(redis_endpoint)
      redis_client.del(STREAM_KEY)
      first = redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":1}))
      _     = redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":2}))
      _     = redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":3}))

      _, _, body = get_stream_body
      # Sentinel: all three backlog frames written → the body stops at once.
      chunks = collect_sse_chunks(body, timeout: 5, stop_when: ->(c) { sse_ns(c).size >= 3 })

      text = chunks.join
      assert_equal [1, 2, 3], sse_ns(chunks)
      assert_match "id: #{first}", text, "each entry carries its redis id for resume"
    ensure
      redis_client&.close
    end
  end

  # --- live tail via the fanout ------------------------------------------------------------

  def test_stream_live_tail_delivers_entries_via_fanout
    Sync do
      redis_client = Async::Redis::Client.new(redis_endpoint)
      redis_client.del(STREAM_KEY)

      # Pre-registered through the public constructor seam with a client
      # factory that SIGNALS the fanout's XREAD BLOCK registration — the
      # XADD fires only once the fanout is blocked in XREAD (deterministic
      # LIVE delivery: never a sleep, never a backlog replay in its place).
      signalled = Queue.new
      Kquest::SSE::Fanout.for(STREAM_KEY, redis_client, client_factory: lambda {
        XreadSignal.new(Async::Redis::Client.new(redis_endpoint), signalled)
      })

      _, _, body = get_stream_body

      producer = Async do
        signalled.pop
        redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":7}))
      end

      # Sentinel: the live frame is written → the body stops at once.
      chunks = collect_sse_chunks(body, timeout: 5, stop_when: ->(c) { sse_ns(c) == [7] })
      producer.wait

      assert_equal [7], sse_ns(chunks)
    ensure
      redis_client&.close
    end
  end

  # --- Last-Event-ID resume ------------------------------------------------------------------

  def test_stream_last_event_id_replays_only_post_cursor_entries
    Sync do
      redis_client = Async::Redis::Client.new(redis_endpoint)
      redis_client.del(STREAM_KEY)
      redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":1}))
      second = redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":2}))
      redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":3}))

      _, _, body = get_stream_body(extra_env: {"HTTP_LAST_EVENT_ID" => second})
      chunks = collect_sse_chunks(body, timeout: 5, stop_when: ->(c) { sse_ns(c).size >= 1 })

      assert_equal [3], sse_ns(chunks), "reconnect replays exactly the post-cursor entries"
    ensure
      redis_client&.close
    end
  end

  # --- heartbeat --------------------------------------------------------------------------------

  def test_stream_heartbeat_pings_after_the_backlog
    # The heartbeat interval is the FANOUT'S constructor seam, never a swapped
    # constant: pre-registered short BEFORE the request (the action's own
    # Fanout.for memoizes it) — the production 15 s posture is untouched.
    Sync do
      redis_client = Async::Redis::Client.new(redis_endpoint)
      redis_client.del(STREAM_KEY)
      Kquest::SSE::Fanout.for(STREAM_KEY, redis_client, heartbeat_seconds: 0.05)

      # One entry with nothing after it: the backlog emits, then the pop
      # timeout must fire the heartbeat comment between events.
      redis_client.xadd(STREAM_KEY, "*", "type", "tick", "data", %({"type":"tick","n":0}))

      _, _, body = get_stream_body
      # Sentinel: the first ping stops the body (the 3 s bound is the upper bound only).
      chunks = collect_sse_chunks(body, timeout: 3, stop_when: ->(c) { c.join.include?(": ping") })

      text = chunks.join
      assert_match %("n":0), text
      assert_match ": ping", text, "heartbeat comment must arrive between events"
    ensure
      redis_client&.close
    end
  end
end
