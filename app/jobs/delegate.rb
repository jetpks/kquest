# frozen_string_literal: true

require "async/job/processor/redis"
require "async/redis"
require "async/redis/endpoint"

module Kquest
  module Jobs
    # The ONE job-system delegate (I08 DR-08: one queue, one worker, many
    # bodies). Routes by payload key: the embed pipeline's rows ride
    # "embed_job_id"; anything else stays the substrate's ProcessDocument
    # example (its "document_id" routing is unchanged — its suite test stays
    # green through this delegate).
    #
    # SINGLE-FLIGHT (2026-11-29 concurrency fix, live-exposed at first
    # boot): the redis processor dequeues EVERY job as an unbounded sibling
    # task, so a job pushed more than once (resumed re-pushes are legal —
    # every chunk completion re-pushes a pending embed; the stale-pending
    # sweep re-pushes too) ran CONCURRENTLY with itself: two executions of
    # one embed job enumerated the same target set from cursor 0 and their
    # combined done_items increments blew ck_embed_jobs_progress — the job
    # died failed at done == total with partial vectors. The semaphore
    # serializes every embed-pipeline body execution in this process:
    # a re-pushed claim finds the row terminal (complete → :noop) or
    # resumes it from the durable cursor — never races it. ONE worker is
    # the deployment shape; two worker processes against one queue is a
    # named non-goal (ledgered). Advisory locks were tried and REJECTED:
    # the gateway's Sequel connection is POOLED — lock and unlock land on
    # different physical connections and the lock leaks.
    class Delegate
      def initialize
        @semaphore = Async::Semaphore.new(1)
      end

      def call(job)
        if job.key?("embed_job_id")
          run_embed_job(job["embed_job_id"])
        else
          ProcessDocument.new.call(job["document_id"])
        end
      end

      def start; end

      def stop; end

      # The single-flight leg: one embed-pipeline body execution at a time
      # per process, blocking the caller until it settles (the Inline test
      # processor's in-request semantics stay synchronous: pushed jobs
      # materialize before the push returns — the suite's chain tests rely
      # on it). Outside a reactor (direct delegate calls) a transient Sync
      # hosts the semaphore task.
      def run_embed_job(job_id)
        if Async::Task.current?
          @semaphore.async { Kquest::Pipeline::Runner.new.call(job_id: job_id) }.wait
        else
          Sync { @semaphore.async { Kquest::Pipeline::Runner.new.call(job_id: job_id) }.wait }
        end
      end

      # Build a Processor::Redis over THIS delegate — the ProcessDocument
      # construction, verbatim. Used by bin/worker.rb and the redis
      # integration test's shape: same construction in both.
      #
      # parent: nil → Server uses Async::Idler (correct for the long-running
      # worker process); parent: task → Server tasks become children of task
      # (needed in tests for clean teardown).
      def self.build_redis_processor(endpoint: nil, prefix: "jobs", parent: nil)
        ep = endpoint || begin
          url = ENV["REDIS_URL"]
          url ? Async::Redis::Endpoint.parse(url) : Async::Redis.local_endpoint
        end
        opts = {endpoint: ep, prefix: prefix}
        opts[:parent] = parent if parent
        Async::Job::Processor::Redis.new(Delegate.new, **opts)
      end
    end
  end
end
