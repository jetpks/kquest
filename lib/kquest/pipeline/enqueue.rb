# frozen_string_literal: true

require "kernel/sync"

module Kquest
  module Pipeline
    # The caller-side mint (ENTRY 3+'s seam). Find-or-create by idem key over
    # the connection — the key derivations reproduce the I03 seed's example
    # forms verbatim. A failed attempt never pins the key
    # (uq_embed_jobs_idem_active excludes failed rows): the retry is a NEW
    # row sharing the idem key (the seed's j08→j07 pair).
    #
    # The push rides the app's ONE job queue (the Inline processor runs the
    # body in-request under test env — the full
    # enqueue→queue→runner→wire→ledger round is a named test).
    module Enqueue
      RESULT_CREATED = :created
      RESULT_RESUMED = :resumed
      RESULT_NOOP = :noop

      module_function

      # `embed:<model>:claim:quest:<qid>` / `embed:<model>:need:quest:<qid>`
      # / `embed:<model>:chunk:<strategy>`.
      #
      # `push:` (default true — zero behavior change for existing callers):
      # false performs the find-or-create and returns {status:, id:} WITHOUT
      # queueing — the caller pushes later via Enqueue.push(id, status:).
      # The fetch door's ingestion transaction mints this way: the body must
      # never run against an uncommitted mint (the push lands after the
      # transaction returns — plan-20261129T052210Z-chunk-chain ENTRY 1 §1).
      def embed(model_id:, target_kind:, quest_id:, user_id:, phase_id: nil, strategy_id: nil,
                source_id: nil, push: true, conn: Kquest::App["db.gateway"].connection)
        key = case target_kind
              when "claim" then "embed:#{model_id}:claim:quest:#{quest_id}"
              when "frontier_need" then "embed:#{model_id}:need:quest:#{quest_id}"
              when "chunk"
                # PER-SOURCE (2026-11-29 concurrency fix): the chain's chunk
                # leg mints one embed job per (model, strategy, SOURCE) — a
                # quest-wide family row is minted once per (model, strategy)
                # forever (a complete row PINS the idem key: find_or_create
                # no-ops), so any chunk landing after the family row completed
                # was never embedded — retrieve went permanently blind to
                # every post-family source. The per-source key makes every
                # source's embed a fresh row minted by ITS OWN chunk job's
                # completion, whatever landed before it. The family key stays
                # reachable for direct/manual quest-wide mints (source_id: nil).
                if source_id
                  "embed:#{model_id}:chunk:#{strategy_id}:src:#{source_id}"
                else
                  "embed:#{model_id}:chunk:#{strategy_id}"
                end
              else raise Error, "unknown embed target_kind: #{target_kind.inspect}"
              end
        find_or_create(conn, key, user_id: user_id, quest_id: quest_id, phase_id: phase_id,
                       kind: "embed", model_id: model_id, target_kind: target_kind,
                       strategy_id: strategy_id, source_id: source_id, push: push)
      end

      # `chunk:<strategy>:quest:<qid>` / `chunk:<strategy>:src:<sid>`.
      # `push:` — see embed (the same mint-now/push-after-commit seam).
      def chunk(strategy_id:, quest_id:, user_id:, source_id: nil, phase_id: nil,
                push: true, conn: Kquest::App["db.gateway"].connection)
        key = if source_id
                "chunk:#{strategy_id}:src:#{source_id}"
              else
                "chunk:#{strategy_id}:quest:#{quest_id}"
              end
        find_or_create(conn, key, user_id: user_id, quest_id: quest_id, phase_id: phase_id,
                       kind: "chunk", model_id: nil, target_kind: nil,
                       strategy_id: strategy_id, source_id: source_id, push: push)
      end

      # The sole-row default-strategy resolution (plan ENTRY 1 §1, the
      # provider sole-row-fallback precedent — briefing_executor
      # #resolve_provider's shape): the chunk_strategies table carries
      # exactly ONE row (the seeded para-800 day-one strategy). ZERO rows →
      # LOUD (the operator action is named); MORE than one → the same LOUD
      # raise — an ambiguous default is a misconfiguration, never an
      # arbitrary pick (multi-strategy is the named future and carries its
      # own config pin when it lands). NEVER a silent skip, NEVER an id
      # literal — resolution is by sole-row (G-REG: no strategy uuid in code).
      def default_strategy_id(conn)
        rows = conn[:chunk_strategies].all
        if rows.empty?
          raise Error, "no chunk_strategies row is available for the default-strategy " \
                       "resolution (chunk_strategies is empty) — re-run `hanami db prepare` " \
                       "(it seeds the para-800 day-one strategy) or mint a strategy row " \
                       "before staging sources"
        end
        if rows.size > 1
          raise Error, "#{rows.size} chunk_strategies rows are available for the default-strategy " \
                       "resolution — an ambiguous default is a misconfiguration, never an " \
                       "arbitrary pick; keep exactly one strategy row (multi-strategy default " \
                       "resolution is the named future and carries its own config pin)"
        end
        rows.first.fetch(:id)
      end

      def find_or_create(conn, key, user_id:, quest_id:, phase_id:, kind:,
                         model_id:, target_kind:, strategy_id:, source_id:, push: true)
        existing = conn[:embed_jobs]
          .where(idem_key: key)
          .where(Sequel[:state] =~ %w[pending running complete])
          .first
        if existing
          status = existing[:state] == "complete" ? RESULT_NOOP : RESULT_RESUMED
          return push(existing[:id], status: status) if push

          return {status: status, id: existing[:id]}
        end

        job_id = conn[:embed_jobs].insert(
          user_id: user_id,
          quest_id: quest_id,
          phase_id: phase_id,
          kind: kind,
          model_id: model_id,
          target_kind: target_kind,
          strategy_id: strategy_id,
          source_id: source_id,
          state: "pending",
          idem_key: key
        )
        return {status: RESULT_CREATED, id: job_id} unless push

        push(job_id, status: RESULT_CREATED)
      rescue Sequel::UniqueConstraintViolation
        # CONFLICT-TOLERANT (2026-11-29 concurrency fix): two concurrent
        # mints of the same key race the check-then-insert window; the
        # loser's UniqueViolation is the idem key WORKING, not a failure —
        # re-find and adopt the winner's row (noop/resumed), never raise
        # into the minting body (a raw escape marks a healthy chunk job
        # failed — live-exposed at first boot). If the re-find still misses,
        # the row vanished mid-race (impossible against the active-state
        # filter) — re-raise loudly rather than invent a row.
        winner = conn[:embed_jobs]
          .where(idem_key: key)
          .where(Sequel[:state] =~ %w[pending running complete])
          .first
        raise unless winner

        status = winner[:state] == "complete" ? RESULT_NOOP : RESULT_RESUMED
        return {status: status, id: winner[:id]} unless push

        push(winner[:id], status: status)
      end

      # THE PUSH (2026-11-29 live fix, the vanishing-push hunt): the push is
      # QUEUE-KINDED.
      #   • Inline (test env): the in-request processor — unchanged semantics
      #     (direct call in-task, Sync wrap outside a task). The Idler load
      #     gate lives here; callers that must not block detach before
      #     reaching this method.
      #   • Redis (dev/prod): a FRESH producer per push. The container's
      #     boot-built Server holds a pooled connection born at eager
      #     provider start — outside the quest worker's live reactor — and
      #     its buffered writes VANISH SILENTLY from the tool-task context
      #     (live-hunted end-to-end: the fetch door's evalsha returns
      #     success, no EVALSHA reaches redis — monitor-proven — the minted
      #     row sat pending until the 120s sweep heal; every fetch's reads
      #     hit the unchunked window). A fresh Server+client per push costs
      #     a local TCP connect + the five SCRIPT loads (~2-5ms) and lands
      #     in every context — probe-proven from root tasks, child tasks,
      #     and deadline-wrapped children alike.
      def push(job_id, status:)
        payload = {"embed_job_id" => job_id}
        queue = Kquest::App["job_queue"]
        if queue.is_a?(Async::Job::Processor::Inline)
          if Async::Task.current?
            queue.call(payload)
          else
            Sync { queue.call(payload) }
          end
        else
          Sync { Kquest::Jobs::Delegate.build_redis_processor.call(payload) }
        end
        {status: status, id: job_id}
      end
    end
  end
end
