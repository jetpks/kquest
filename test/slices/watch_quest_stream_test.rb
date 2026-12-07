# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
# Kquest::SSE loads by PATH (the acronym constant can't ride the app
# autoloader — lib/kquest/sse.rb's own require note): this file references
# Kquest::SSE::Fanout at RUNTIME, and a parallel worker whose file set never
# loads sse_test.rb never loads SSE — the order-dependent NameError the
# 2026-11-30 gate flake exposed (the carry-forward ledger's ruled fix: add
# the require, guard the ensure local — ARCHITECT.md carry-forward).
require_relative "../../lib/kquest/sse"
require_relative "../support/identity_fixtures"
require "json"

# The watch slice's quest stream (I08 §3): the GATES run BEFORE any SSE
# header (403 for anonymous, 404-shaped ordinary JSON for absent/invisible
# quests), the envelope is the adopted two-field frame, and the transport
# behaviors (backlog-then-live, Last-Event-ID resume, heartbeat) are the
# substrate's, exercised here against the REAL route + real local redis with
# test-prefixed keys + cleanup.
class WatchQuestStreamTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @redis = OrchestratorFixtures.redis_client
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    Sync do
      @redis&.call("DEL", stream_key, "kquest:sse:user:#{@tenancy[:user_id]}")
    rescue StandardError
      nil
    end
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
    OrchestratorFixtures.cleanup(conn, user_id: @other_user_id) if @other_user_id
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # The CANONICAL stream key (the action's frozen shape) — cleanup deletes
  # the exact keys this test touches (the quest/user uuids are per-test).
  def stream_key = "kquest:sse:quest:#{@tenancy[:quest_id]}"

  def get_stream_for(path)
    env = Rack::MockRequest.env_for(path, "REQUEST_METHOD" => "GET")
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  # The tenancy's OWN user row (minted by the fixtures — never a second row).
  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    user = Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                     name: row[:name], email: row[:email], avatar_url: row[:avatar_url])
    sign_in(user)
    user
  end

  def test_anonymous_request_is_403_json_before_any_sse_header
    status, headers, body = get_stream_for("/quests/#{@tenancy[:quest_id]}/stream")
    assert_equal 403, status
    assert_match "application/json", headers["content-type"]
    assert_equal JSON.parse(Array(body).join), {"error" => "Forbidden"}
  end

  def test_absent_quest_is_404_json
    sign_in_as_owner
    status, headers, body = get_stream_for("/quests/#{SecureRandom.uuid}/stream")
    assert_equal 404, status
    assert_match "application/json", headers["content-type"]
    assert_equal JSON.parse(Array(body).join), {"error" => "Not found"}
  end

  def test_invisible_quest_is_404_json_existence_not_leaked
    sign_in_as_owner
    @other_user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                         github_uid: SecureRandom.uuid,
                                         username: "u#{SecureRandom.hex(6)}",
                                         name: "Other", created_at: Time.now)
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @other_user_id, topic: "not yours",
                                       web_call_budget: 1, token_budget: 1,
                                       spend_budget_usd: 1)
    status, headers, body = get_stream_for("/quests/#{other_quest}/stream")
    assert_equal 404, status, "an invisible quest is indistinguishable from an absent one"
    assert_equal JSON.parse(Array(body).join), {"error" => "Not found"}
  ensure
    conn[:quests].where(id: other_quest).delete if other_quest
  end

  def test_public_source_grant_makes_the_quest_visible
    sign_in_as_owner
    @other_user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                         github_uid: SecureRandom.uuid,
                                         username: "u#{SecureRandom.hex(6)}",
                                         name: "Other", created_at: Time.now)
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @other_user_id, topic: "shared quest",
                                       web_call_budget: 1, token_budget: 1,
                                       spend_budget_usd: 1)
    source = OrchestratorFixtures.mint_source(conn, user_id: @other_user_id,
                                              quest_id: other_quest, snapshot: "public text")
    conn[:resource_grants].insert(source_id: source[:id], owner_user_id: @other_user_id,
                                  is_public: true)

    status, headers, = get_stream_for("/quests/#{other_quest}/stream")
    assert_equal 200, status, "a public grant on one of the quest's sources opens the stream"
    assert_equal "text/event-stream", headers["content-type"]
  ensure
    conn[:resource_grants].where(source_id: source[:id]).delete if source
    conn[:quest_sources].where(source_id: source[:id]).delete if source
    conn[:sources].where(id: source[:id]).delete if source
    conn[:quests].where(id: other_quest).delete if other_quest
  end

  def test_owner_streams_the_backlog_then_live_with_last_event_id_resume
    sign_in_as_owner
    Sync do
      first = @redis.call("XADD", stream_key, "*", "type", "quest.state", "data",
                          %({"type":"quest.state","to_state":"active"}))
      @redis.call("XADD", stream_key, "*", "type", "phase.state", "data",
                  %({"type":"phase.state"}))

      # Pre-registered through the public constructor seam with a client
      # factory that SIGNALS when the fanout's XREAD BLOCK is registered —
      # the live-tail XADD fires only then (deterministic live delivery,
      # never a sleep, never a backlog replay masquerading as the tail).
      signalled = Queue.new
      Kquest::SSE::Fanout.for(stream_key, @redis, client_factory: lambda {
        XreadSignal.new(Async::Redis::Client.new(@redis.endpoint, protocol: @redis.protocol), signalled)
      })

      status, headers, body = get_stream("/quests/#{@tenancy[:quest_id]}/stream")
      assert_equal 200, status
      assert_equal "text/event-stream", headers["content-type"]

      task = Async do
        signalled.pop # the fanout is blocked in XREAD — the XADD can only arrive live
        @redis.call("XADD", stream_key, "*", "type", "tool.event", "data", %({"tool":"status"}))
      end

      # Sentinel: the live tail frame is present → the body stops at once.
      chunks = collect_sse_chunks(body, timeout: 5, stop_when: ->(c) { c.join.include?('"tool":"status"') })
      task.wait

      text = chunks.join
      assert_includes text, "id: #{first}", "the backlog replay carries redis ids"
      assert_includes text, '"quest.state"', "the two-field envelope rides the frame"
      assert_includes text, '"tool":"status"', "the live tail delivers"
    end
  end

  def test_last_event_id_resume_is_exclusive
    sign_in_as_owner
    Sync do
      first = @redis.call("XADD", stream_key, "*", "type", "quest.state", "data",
                          %({"type":"quest.state"}))
      @redis.call("XADD", stream_key, "*", "type", "phase.state", "data", %({"type":"phase.state"}))

      env = Rack::MockRequest.env_for("/quests/#{@tenancy[:quest_id]}/stream",
                                      "REQUEST_METHOD" => "GET")
      env["HTTP_COOKIE"] = @session_cookie
      env["HTTP_LAST_EVENT_ID"] = first
      _, _, body = app.call(env)

      chunks = collect_sse_chunks(body, timeout: 3, stop_when: ->(c) { c.size >= 1 })
      text = chunks.join
      refute_includes text, '"quest.state"',
                      "the cursor is exclusive — earlier entries do not replay"
      assert_includes text, '"phase.state"', "post-cursor entries replay"
    end
  end

  def test_heartbeat_pings_between_events
    sign_in_as_owner
    # The heartbeat interval comes from the FANOUT'S constructor seam, never a
    # swapped constant: the fanout is pre-registered with a short heartbeat
    # BEFORE the request (the action's own Fanout.for memoizes it); the
    # production default (Fanout::HEARTBEAT_SECONDS = 15) is untouched.
    Kquest::SSE::Fanout.for(stream_key, @redis, heartbeat_seconds: 0.05)
    _, _, body = get_stream("/quests/#{@tenancy[:quest_id]}/stream")
    # Sentinel: the first ping — the pop timed out after the injected
    # interval — stops the body (the 3 s bound is the upper bound only).
    chunks = collect_sse_chunks(body, timeout: 3, stop_when: ->(c) { c.join.include?(": ping") })
    assert_includes chunks.join, ": ping", "the heartbeat idiom pings on idle"
  ensure
    Kquest::SSE::Fanout.stop(stream_key)
  end

  # The ONE real-timer smoke (I28): the PRODUCTION constants end to end
  # through the REAL route — no injection of any kind. The action builds its
  # own fanout (Fanout.for(key, redis) — the defaults ARE the constants);
  # the sentinel captures THAT instance mid-stream and the backlog frames
  # stop the body at once. Runs in milliseconds; the bound is 3 s.
  def test_the_production_constants_smoke_backlog_then_live_through_the_real_route
    sign_in_as_owner
    Sync do
      @redis.call("XADD", stream_key, "*", "type", "quest.state", "data",
                  %({"type":"quest.state","to_state":"active"}))
      @redis.call("XADD", stream_key, "*", "type", "phase.state", "data", %({"type":"phase.state"}))

      action_fanout = nil
      _, _, body = get_stream("/quests/#{@tenancy[:quest_id]}/stream")
      chunks = collect_sse_chunks(body, timeout: 3, stop_when: lambda { |c|
        action_fanout ||= Kquest::SSE::Fanout.instance_variable_get(:@registry)[stream_key]
        c.size >= 2
      })
      text = chunks.join
      assert_includes text, '"quest.state"'
      assert_includes text, '"phase.state"'
      refute_includes text, ": ping", "no heartbeat inside the 15 s production interval"

      assert_equal 15, Kquest::SSE::Fanout::HEARTBEAT_SECONDS, "the production heartbeat default"
      assert_equal 10, Kquest::SSE::Fanout::FAILURE_CAP, "the production failure cap"
      refute_nil action_fanout, "the action built its own fanout for this key"
      assert_equal Kquest::SSE::Fanout::HEARTBEAT_SECONDS, action_fanout.heartbeat_seconds,
                   "the app's fanout runs the production heartbeat"
    end
  end
end
