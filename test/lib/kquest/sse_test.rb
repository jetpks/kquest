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
#
# The loop's clocks are CONSTRUCTOR seams (lib/kquest/sse/fanout.rb — I28):
# `heartbeat_seconds:` (default HEARTBEAT_SECONDS), `failure_cap:` (default
# FAILURE_CAP), `backoff:` (default DEFAULT_BACKOFF — n × 0.25 s capped at
# 2.0 s) and `sleeper:` (default the reactor's own sleep). These tests inject
# a recording sleeper and a recording backoff and assert the SCHEDULE at
# millisecond values — nothing sleeps; the production defaults are pinned by
# the defaults test below and smoked end to end by the ONE real-route test
# (WatchQuestStreamTest#test_the_production_constants_smoke_…).

# Speaks xread's result shape: [[key, [[entry_id, fields], ...]]]. The
# script's steps: :raise (a transient redis blip), :block (a parked BLOCK —
# interruptible by task stop), or an xread result to deliver.
class FlakyFanoutClient
  def initialize(key, script)
    @key = key
    @script = script.dup
    @closed = false
    @raises = 0
  end

  attr_reader :closed, :raises

  def xread(*_args)
    step = @script.shift
    if step == :raise
      @raises += 1
      raise "redis blip (scripted)"
    end
    Async::Task.current.sleep(30) if step == :block # a parked XREAD BLOCK — the subject (interruptible by task stop), never a wait the test outlives
    [[@key, [step]]]
  end

  def close
    @closed = true
  end
end

# Records every backoff the loop ASKS FOR and never sleeps: the schedule is
# the assertion, not the wait.
class RecordingSleeper
  attr_reader :waits

  def initialize = @waits = []

  def call(seconds) = (@waits << seconds)
end

class FanoutResilienceTest < Minitest::Test
  KEY = "kquest:sse:fanout-test"

  # The PRODUCTION defaults ARE the constants the app runs: a fanout built
  # with no options carries the heartbeat and the cap, and its backoff is the
  # landed schedule (n × 0.25 s, capped at 2.0 s) — the same numbers the loop
  # always slept.
  def test_the_production_defaults_are_the_constants
    fanout = Kquest::SSE::Fanout.new(KEY, redis_double)
    assert_equal 15, Kquest::SSE::Fanout::HEARTBEAT_SECONDS
    assert_equal 10, Kquest::SSE::Fanout::FAILURE_CAP
    assert_equal Kquest::SSE::Fanout::HEARTBEAT_SECONDS, fanout.heartbeat_seconds
    backoff = Kquest::SSE::Fanout::DEFAULT_BACKOFF
    assert_equal [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.0, 2.0],
                 (1..10).map { |n| backoff.call(n) }, "n × 0.25 s capped at 2.0 s"
    assert_equal 0.05, Kquest::SSE::Fanout.new(KEY, redis_double, heartbeat_seconds: 0.05).heartbeat_seconds,
                 "the heartbeat is constructor-injectable"
  end

  # The 2026-11-28 ops-feed death: one transient redis error used to kill
  # the fanout's reader task — every existing subscriber's queue went
  # silent forever while their SSE connections stayed open (a dead feed
  # that looks live — the console's "no transcript growth" lie while the
  # transcript visibly worked). The loop retries; delivery to the SAME
  # subscriber queue resumes after the blips — after EXACTLY the scheduled
  # backoff for each failure in a row (0.25 s, then 0.5 s).
  def test_the_xread_loop_survives_transient_failures_and_delivery_resumes
    flaky = FlakyFanoutClient.new(KEY, [:raise, :raise, ["entry-1", %w[type t]], :block])
    sleeper = RecordingSleeper.new
    fanout = Kquest::SSE::Fanout.new(KEY, redis_double, client_factory: -> { flaky },
                                     backoff: Kquest::SSE::Fanout::DEFAULT_BACKOFF, sleeper: sleeper)

    received = nil
    Sync do |task|
      queue = fanout.subscribe
      received = task.with_timeout(5) { queue.dequeue }.first
      fanout.stop
    end

    assert_equal "entry-1", received,
                 "delivery resumed to the same subscriber after two transient xread failures"
    assert_equal [0.25, 0.5], sleeper.waits, "the backoff SCHEDULE — one wait per consecutive failure"
    assert flaky.closed, "the failed dedicated client was closed (the pool law)"
  ensure
    fanout&.stop
  end

  # The give-up law: after EXACTLY FAILURE_CAP consecutive failures the task
  # ends (no infinite tight retry against a dead redis) — the (cap + 1)th
  # failure is the one that breaks, after cap backoffs on the landed schedule
  # — and the NEXT subscribe() revives it immediately (alive? is false; the
  # start guard rebuilds — there is no revival delay in the loop).
  def test_the_loop_gives_up_after_the_failure_cap_and_a_resubscribe_revives_it
    # Eleven raises then a parked BLOCK: the first run gives up on the
    # eleventh; the revived run's first xread parks (alive) — with no real
    # sleep anywhere the revival must be asserted after ONE reactor turn.
    flaky = FlakyFanoutClient.new(KEY, [:raise] * 11 + [:block])
    sleeper = RecordingSleeper.new
    fanout = Kquest::SSE::Fanout.new(KEY, redis_double, client_factory: -> { flaky }, sleeper: sleeper)

    Sync do
      fanout.subscribe
      task = fanout.instance_variable_get(:@task)
      task.wait

      refute task.alive?, "the loop gave up after the failure cap (no infinite tight retry)"
      assert_equal Kquest::SSE::Fanout::FAILURE_CAP + 1, flaky.raises,
                   "exactly FAILURE_CAP consecutive failures, then one more ends the loop"
      assert_equal [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.0, 2.0], sleeper.waits,
                   "one backoff per failure BEFORE the cap — the cap itself adds none"

      fanout.subscribe # a fresh subscriber revives the dead fanout — at once
      Async::Task.current.sleep(0) # one reactor turn (no time passes): the new task starts and parks in BLOCK
      assert fanout.instance_variable_get(:@task)&.alive?,
             "a fresh subscribe revives a given-up fanout"
      fanout.stop
    end
  ensure
    fanout&.stop
  end

  # CONSECUTIVE is the word: a delivered entry between two bursts resets the
  # streak, so twenty failures with one success in the middle never reach
  # the cap — and the second burst's schedule restarts at the first step.
  def test_a_delivered_entry_resets_the_failure_streak_so_the_cap_counts_consecutive_failures_only
    flaky = FlakyFanoutClient.new(KEY, [:raise] * 10 + [["entry-1", %w[type t]]] + [:raise] * 10 + [:block])
    sleeper = RecordingSleeper.new
    fanout = Kquest::SSE::Fanout.new(KEY, redis_double, client_factory: -> { flaky }, sleeper: sleeper)

    Sync do |task|
      queue = fanout.subscribe
      received = task.with_timeout(5) { queue.dequeue }.first
      assert_equal "entry-1", received, "the entry between the bursts was delivered"
      # Let the loop run its second burst to the parked BLOCK (no real sleep
      # anywhere — one reactor turn per step).
      Async::Task.current.sleep(0) until flaky.raises == 20 && sleeper.waits.size == 20 # one reactor turn per step — no time passes
      assert fanout.instance_variable_get(:@task)&.alive?,
             "twenty failures with one success between them never reach the cap"
      assert_equal [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.0, 2.0] * 2, sleeper.waits,
                   "the second burst restarts the schedule at the first step"
      fanout.stop
    end
  ensure
    fanout&.stop
  end

  # The cap is a constructor value too: a fanout built with failure_cap: 2
  # gives up after three consecutive failures on the same schedule's first
  # two steps.
  def test_the_failure_cap_is_constructor_injectable
    flaky = FlakyFanoutClient.new(KEY, [:raise] * 40)
    sleeper = RecordingSleeper.new
    fanout = Kquest::SSE::Fanout.new(KEY, redis_double, client_factory: -> { flaky },
                                     failure_cap: 2, sleeper: sleeper)

    Sync do
      fanout.subscribe
      fanout.instance_variable_get(:@task).wait
      assert_equal 3, flaky.raises
      assert_equal [0.25, 0.5], sleeper.waits
      fanout.stop
    end
  ensure
    fanout&.stop
  end

def redis_double
  @redis_double ||= Struct.new(:endpoint, :protocol).new("redis://localhost:6379", 2)
end
end
