# frozen_string_literal: true

require "async"
require "async/queue"
require "async/redis"

module Kquest
  module SSE
    # Live fan-out of one redis stream key to every connected SSE client:
    # a single XREAD BLOCK 0 task per key pushes each new entry into an
    # Async::Queue per subscriber. HEARTBEAT_SECONDS is the pop timeout the
    # streaming action reads at queue-pop time — the gap between the
    # fanout's own deliveries, not a timer of its own.
    class Fanout
      HEARTBEAT_SECONDS = 15

      @registry = {}

      # `**options` are the constructor's timing seams (tests pre-register a
      # fanout with a short heartbeat BEFORE the request; the action's own
      # call passes none and memoizes the production default).
      def self.for(key, redis, **options)
        @registry[key] ||= new(key, redis, **options)
      end

      def self.stop(key)
        @registry.delete(key)&.stop
      end

      # client_factory: the constructor seam for the resilient loop's
      # dedicated clients (tests inject scripted flaky clients; production
      # gets the real Async::Redis one).
      # The timing seams (I28): every clock value the loop reads is a
      # constructor keyword whose DEFAULT is the production constant above —
      # the app constructs through `for(key, redis)` alone, so production
      # runs exactly these defaults. Tests inject a short heartbeat, a fake
      # `sleeper` and a recording `backoff` and assert the SCHEDULE instead
      # of sleeping through it.
      def initialize(key, redis, client_factory: nil, heartbeat_seconds: HEARTBEAT_SECONDS,
                     failure_cap: FAILURE_CAP, backoff: nil, sleeper: nil)
        @key = key
        @redis = redis
        @client_factory = client_factory || -> {
          Async::Redis::Client.new(@redis.endpoint, protocol: @redis.protocol)
        }
        @heartbeat_seconds = heartbeat_seconds
        @failure_cap = failure_cap
        @backoff = backoff || DEFAULT_BACKOFF
        @sleeper = sleeper || ->(seconds) { Async::Task.current.sleep(seconds) }
        @subscribers = []
        @task = nil
      end

      attr_reader :heartbeat_seconds

      def subscribe
        queue = Async::Queue.new
        @subscribers << queue
        start
        queue
      end

      def unsubscribe(queue)
        @subscribers.delete(queue)
        self.class.stop(@key) if @subscribers.empty?
      end

      def stop
        @task&.stop
        @task = nil
      end

      private

      # The resilient loop (the 2026-11-28 ops-feed death): one transient
      # redis error used to kill this task outright — every EXISTING
      # subscriber's queue went silent forever while their SSE connections
      # (and EventSources) stayed open, never reconnecting: a dead feed that
      # looks live. The loop now RETRIES: each xread failure closes the
      # dedicated client, backs off, and rebuilds; delivery resumes to the
      # same subscribers. Only after FAILURE_CAP consecutive failures does
      # the task give up — and the next subscribe() revives it (alive?
      # is false, the start guard rebuilds).
      #
      # The dedicated-client law (unchanged): this loop's XREAD BLOCK 0
      # parks a connection with Redis indefinitely. Riding the shared,
      # pooled `@redis` for that would be a defect: stopping this loop
      # mid-block (a client disconnect) unwinds through async-pool's
      # `acquire { }`, which releases the connection back into the shared
      # pool looking healthy — but Redis still owes it a response for the
      # abandoned block. The next fanout to acquire that connection queues
      # forever behind a block that never returns. A dedicated client —
      # created for this loop, closed (never released to a pool) on every
      # exit — has nothing to share and nothing to poison. Mirrors
      # Context::Subscription's own-connection pattern in async-redis
      # (context/subscription.rb: explicit `@connection.close` ahead of
      # `release`).
      FAILURE_CAP = 10

      # The backoff SCHEDULE: failure n waits n × BACKOFF_STEP_SECONDS, capped
      # at BACKOFF_MAX_SECONDS (the 0.25 s / 2.0 s the loop always used).
      BACKOFF_STEP_SECONDS = 0.25
      BACKOFF_MAX_SECONDS = 2.0
      DEFAULT_BACKOFF = ->(failures) { [failures * BACKOFF_STEP_SECONDS, BACKOFF_MAX_SECONDS].min }

      def start
        return if @task&.alive?
        @task = Async do
          dedicated = nil
          last_id = "$"
          failures = 0
          begin
            loop do
              begin
                dedicated ||= @client_factory.call
                results = dedicated.xread("BLOCK", "0", "STREAMS", @key, last_id)
                break if results.nil?
                next if results.empty?

                failures = 0
                entries = results.first[1]
                entries.each do |entry_id, fields|
                  last_id = entry_id
                  @subscribers.each { |q| q << [entry_id, fields] }
                end
              rescue StandardError
                failures += 1
                break if failures > @failure_cap
                begin
                  dedicated&.close
                ensure
                  dedicated = nil
                end
                @sleeper.call(@backoff.call(failures))
              end
            end
          ensure
            begin
              dedicated&.close
            rescue StandardError
              nil
            end
          end
        end
      end
    end
  end
end
