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

      def self.for(key, redis)
        @registry[key] ||= new(key, redis)
      end

      def self.stop(key)
        @registry.delete(key)&.stop
      end

      # client_factory: the constructor seam for the resilient loop's
      # dedicated clients (tests inject scripted flaky clients; production
      # gets the real Async::Redis one).
      def initialize(key, redis, client_factory: nil)
        @key = key
        @redis = redis
        @client_factory = client_factory || -> {
          Async::Redis::Client.new(@redis.endpoint, protocol: @redis.protocol)
        }
        @subscribers = []
        @task = nil
      end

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
                break if failures > FAILURE_CAP
                begin
                  dedicated&.close
                ensure
                  dedicated = nil
                end
                Async::Task.current.sleep([failures * 0.25, 2.0].min)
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
