# frozen_string_literal: true

require_relative "../../test_helper"
# The acronym constant can't ride the app autoloader (see the require note in
# lib/kquest/sse.rb) — required by path like every other consumer.
require_relative "../../../lib/kquest/sse"

class SseTest < Minitest::Test
  SSE = Kquest::SSE

  # --- entry_bound -------------------------------------------------------------------

  def test_entry_bound_nil_returns_default
    assert_equal "-", SSE.entry_bound(nil)
  end

  def test_entry_bound_bare_id_is_exclusive_bound
    assert_equal "(1776700000000-9", SSE.entry_bound("1776700000000-9")
  end

  def test_entry_bound_prefixed_id_takes_the_tail_after_the_last_colon
    assert_equal "(1776700000000-10", SSE.entry_bound("anything:1776700000000-10")
  end

  def test_entry_bound_junk_returns_default_but_valid_tail_wins
    assert_equal "-", SSE.entry_bound("junk")
    assert_equal "-", SSE.entry_bound("not-an-id")
    assert_equal "(123-0", SSE.entry_bound("x:123-0")
  end

  # --- entry_key ---------------------------------------------------------------------

  def test_entry_key_orders_numerically_at_same_ms
    early = SSE.entry_key("1776700000000-9")
    late  = SSE.entry_key("1776700000000-10")
    assert_equal(-1, early <=> late)
    assert_equal(1, late <=> early)
    # The property the numeric rule exists for: at same-ms seq >= 10 the plain
    # string compare flips the order — the latent drop the tuple fixes.
    assert_operator "1776700000000-10", :<, "1776700000000-9"
  end

  def test_entry_key_orders_across_ms
    assert_equal(1, SSE.entry_key("1776700000001-0") <=> SSE.entry_key("1776700000000-99"))
  end

  def test_entry_key_junk_degrades_to_zero_tuple
    assert_equal [0, 0], SSE.entry_key("junk")
    assert_equal [0, 0], SSE.entry_key(nil)
  end

  # --- frame -------------------------------------------------------------------------

  def test_frame_is_id_data_and_blank_line
    frame = SSE.frame("1776700000000-0", ["type", "tick", "data", %({"type":"tick","n":1})])
    assert_equal "id: 1776700000000-0\ndata: {\"type\":\"tick\",\"n\":1}\n\n", frame
  end

  def test_frame_missing_data_field_defaults_to_the_typed_envelope
    assert_equal "id: 1776700000000-0\ndata: {\"type\":\"tick\"}\n\n",
                 SSE.frame("1776700000000-0", ["type", "tick"])
  end

  def test_frame_merges_the_redis_type_field_into_the_data_envelope
    # The REAL publisher shape (EventPublisher#xadd): `type` and `data` as
    # separate redis fields, the data WITHOUT a type key — the shakedown
    # finding: the old frame shipped data only, so every client-side event
    # read as type "event".
    frame = SSE.frame("1776700000000-0",
                      ["type", "spend.tick", "data", %({"quest_id":"q1","cost_usd":"0.001"})])
    assert_equal "id: 1776700000000-0\ndata: {\"quest_id\":\"q1\",\"cost_usd\":\"0.001\",\"type\":\"spend.tick\"}\n\n",
                 frame
  end

  def test_frame_leaves_self_typed_payloads_unchanged
    frame = SSE.frame("1776700000000-0", ["type", "tick", "data", %({"type":"tick","n":1})])
    assert_equal "id: 1776700000000-0\ndata: {\"type\":\"tick\",\"n\":1}\n\n", frame
  end
end

# --- the fanout's resilient loop (the 2026-11-28 ops-feed death) -----------

# One transient redis error used to kill the fanout's reader task outright:
# every existing subscriber's queue went silent forever while their SSE
# connections stayed open (a dead feed that looks live — the console's
# "no transcript growth" lie while the transcript visibly worked). The loop
# retries: delivery to the SAME subscriber queue resumes after failures.
class FlakyFanoutClient
  # Speaks xread's result shape: [[key, [[entry_id, fields], ...]]].
  # The script's steps: :raise (a transient redis blip), :block (a parked
  # BLOCK — interruptible by task stop), or an xread result to deliver.
  def initialize(key, script)
    @key = key
    @script = script.dup
    @closed = false
  end

  attr_reader :closed

  def xread(*_args)
    step = @script.shift
    raise "redis blip (scripted)" if step == :raise
    Async::Task.current.sleep(30) if step == :block
    [[@key, [step]]]
  end

  def close
    @closed = true
  end
end

class FanoutResilienceTest < Minitest::Test
  KEY = "kquest:sse:fanout-test"

  # The 2026-11-28 ops-feed death: one transient redis error used to kill
  # the fanout's reader task — every existing subscriber's queue went
  # silent forever while their SSE connections stayed open (a dead feed
  # that looks live — the console's "no transcript growth" lie while the
  # transcript visibly worked). The loop retries; delivery to the SAME
  # subscriber queue resumes after the blips.
  def test_the_xread_loop_survives_transient_failures_and_delivery_resumes
    flaky = FlakyFanoutClient.new(KEY, [:raise, :raise, ["entry-1", %w[type t]], :block])
    fanout = Kquest::SSE::Fanout.new(KEY, redis_double, client_factory: -> { flaky })

    received = nil
    Sync do
      queue = fanout.subscribe
      consumer = Async do
        entry, = queue.dequeue
        received = entry
      end
      deadline = Async::Clock.now + 5
      until received || Async::Clock.now > deadline
        Async::Task.current.sleep(0.05)
      end
      consumer.stop
      fanout.stop
    end

    assert_equal "entry-1", received,
                 "delivery resumed to the same subscriber after two transient xread failures"
    assert flaky.closed, "the failed dedicated client was closed (the pool law)"
  ensure
    fanout&.stop
  end

  # The give-up law: after FAILURE_CAP consecutive failures the task ends
  # (no infinite tight retry against a dead redis) — and the NEXT
  # subscribe() revives it (alive? is false; the start guard rebuilds).
  def test_the_loop_gives_up_after_the_failure_cap_and_a_resubscribe_revives_it
    fanout = Kquest::SSE::Fanout.new(KEY, redis_double, client_factory: -> {
      FlakyFanoutClient.new(KEY, [:raise] * 40)
    })

    Sync do
      fanout.subscribe
      deadline = Async::Clock.now + 30
      until !fanout.instance_variable_get(:@task)&.alive? || Async::Clock.now > deadline
        Async::Task.current.sleep(0.1)
      end
      refute fanout.instance_variable_get(:@task)&.alive?,
             "the loop gave up after the failure cap (no infinite tight retry)"
      fanout.subscribe # a fresh subscriber revives the dead fanout
      assert fanout.instance_variable_get(:@task)&.alive?,
             "a fresh subscribe revives a given-up fanout"
      fanout.stop
    end
  ensure
    fanout&.stop
  end

def redis_double
    @redis_double ||= Struct.new(:endpoint, :protocol).new("redis://localhost:6379", 2)
  end
end
