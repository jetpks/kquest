# frozen_string_literal: true

module Kquest
  module Pipeline
    # The pre-fix sources' sweep (plan-20261129T052210Z-chunk-chain ENTRY 1
    # §3): the job-worker boot + 60s-periodic pass mints chunk jobs for the
    # sources that predate the fetch-path wiring — the live quest's staged
    # sources can never be re-fetched (web_fetch's DUPLICATE-FETCH law), so
    # the sweep is the ONLY path that makes them chunkable, additively,
    # through the running system.
    #
    # ADDITIVE ONLY: INSERT job rows and push payloads. It never mutates an
    # existing row, never writes chunks directly, never touches
    # sources/quests — the chunks themselves materialize when the minted
    # jobs run (the mint is idem-protected and conflict-tolerant, so the
    # sweep is legal at any concurrency with a live worker; unlike
    # JobSweeper there is NO heartbeat/registry interplay).
    #
    # Default-strategy resolution is the sole-row law of the fetch path
    # (Enqueue.default_strategy_id): LOUD raise on zero-or-many rows — at
    # the worker the raise is caught by the existing boot/periodic
    # rescue-and-Console.logger.error pattern (loud in the log, the worker
    # stays up; the fetch path is where the raise reaches a human directly).
    class Backfill
      # The re-push staleness window: far above normal dequeue latency. A
      # `pending` row older than this was never dequeued (its enqueue push
      # was lost — the noop'd-race heal, Grounds ruling 4), so it is
      # re-pushed. Only `pending`: `running` rows belong to the live worker
      # (JobSweeper's domain, untouched); complete/failed rows are terminal
      # (J-IDEM — a retry is a NEW row sharing the key).
      STALE_PENDING_S = 120

      def initialize(conn: Kquest::App["db.gateway"].connection)
        @conn = conn
      end

      attr_reader :conn

      # → {minted: [job_id…], repushed: [job_id…]}
      def sweep
        strategy_id = Enqueue.default_strategy_id(conn)
        {minted: mint_unchunked_sources(strategy_id),
         embedded: heal_missing_source_embeds(strategy_id),
         repushed: repush_stale_pending}
      end

      private

      # Mint duty: for every source that (a) has a quest membership, (b) has
      # ZERO chunk rows under the default strategy, and (c) has NO
      # pending/running chunk job for that source+strategy — resolve quest =
      # the source's EARLIEST membership (added_at, quest_id —
      # deterministic) and phase = that quest's latest sessioned phase. A
      # quest with NO sessioned phase is SKIPPED on this pass (self-healing:
      # a later pass picks the source up once a session exists — a
      # skipped-inert source is not a silent skip of work, it is a
      # not-yet-reachable target).
      def mint_unchunked_sources(strategy_id)
        minted = []
        each_source_earliest_membership do |source_id, user_id, quest_id|
          next unless conn[:chunks].where(source_id: source_id, strategy_id: strategy_id).empty?
          next if conn[:embed_jobs]
                  .where(kind: "chunk", source_id: source_id, strategy_id: strategy_id)
                  .where(Sequel[:state] =~ %w[pending running])
                  .first

          phase_id = latest_sessioned_phase(quest_id)
          next unless phase_id

          begin
            result = Enqueue.chunk(strategy_id: strategy_id, quest_id: quest_id,
                                   user_id: user_id, phase_id: phase_id,
                                   source_id: source_id, conn: conn, push: false)
          rescue Sequel::UniqueConstraintViolation
            # A concurrent mint won the idem race — the loser skips; the
            # winner's row and push cover it, the next pass heals.
            next
          end
          next unless result[:status] == Enqueue::RESULT_CREATED

          Enqueue.push(result.fetch(:id), status: Enqueue::RESULT_CREATED)
          minted << result.fetch(:id)
        end
        minted
      end

      # Embed-heal duty (2026-11-29 concurrency fix): every source that HAS
      # chunks under the default strategy but NO pending/running/complete
      # embed row for (model, strategy, source) gets its per-source embed job
      # minted. This is the class the first live boot wedged into the dev DB
      # (a family embed double-ran and died failed at 193-of-1664 vectors;
      # a failed family row re-mints nothing — mints happen only at chunk
      # completion), and the same class a crashed worker leaves behind.
      # Idempotent by construction (J-IDEM: an active row mints nothing),
      # additive-only like every sweep duty.
      def heal_missing_source_embeds(strategy_id)
        model_id = Kquest::Queries.config_value(conn, "tools.chunk_embedding_model")
        # The registry row is resolved ONCE, up front: a config pointing at a
        # missing row is a GLOBAL misconfiguration — log it loudly and skip
        # this duty for the pass (never a per-source FK storm, and never an
        # abort of the mint duty — the boot/periodic rescue owns the log).
        unless conn[:embedding_models].where(id: model_id).first
          Console.logger.error(self) { "embed heal skipped: registry model #{model_id} " \
            "(tools.chunk_embedding_model) has no embedding_models row — mint one" }
          return []
        end

        embedded = []
        each_source_earliest_membership do |source_id, user_id, quest_id|
          next if conn[:chunks].where(source_id: source_id, strategy_id: strategy_id).empty?

          next if conn[:embed_jobs]
            .where(kind: "embed", target_kind: "chunk", source_id: source_id,
                   strategy_id: strategy_id, model_id: model_id)
            .where(Sequel[:state] =~ %w[pending running complete])
            .first

          phase_id = latest_sessioned_phase(quest_id)
          next unless phase_id

          begin
            result = Enqueue.embed(model_id: model_id, target_kind: "chunk",
                                   strategy_id: strategy_id, quest_id: quest_id,
                                   user_id: user_id, phase_id: phase_id,
                                   source_id: source_id, conn: conn, push: false)
          rescue Sequel::UniqueConstraintViolation
            # A concurrent mint won the idem race — the loser skips; the
            # winner's row and push cover it, the next pass heals.
            next
          end
          next unless result[:status] == Enqueue::RESULT_CREATED

          Enqueue.push(result.fetch(:id), status: Enqueue::RESULT_CREATED)
          embedded << result.fetch(:id)
        end
        embedded
      end

      # Every (user, source) pair with a quest membership, resolved to its
      # EARLIEST membership: ordered by (source, added_at, quest_id), the
      # first occurrence per source IS the earliest.
      def each_source_earliest_membership
        seen = {}
        conn[:quest_sources]
          .join(:sources,
                Sequel[:sources][:id] => Sequel[:quest_sources][:source_id],
                Sequel[:sources][:user_id] => Sequel[:quest_sources][:user_id])
          .order(Sequel[:quest_sources][:source_id],
                 Sequel[:quest_sources][:added_at], Sequel[:quest_sources][:quest_id])
          .select(Sequel[:quest_sources][:source_id], Sequel[:sources][:user_id],
                  Sequel[:quest_sources][:quest_id])
          .each do |row|
            key = [row.fetch(:user_id), row.fetch(:source_id)]
            next if seen[key]

            seen[key] = true
            yield row.fetch(:source_id), row.fetch(:user_id), row.fetch(:quest_id)
          end
        nil
      end

      # The quest's LATEST sessioned phase (the quest's latest session by
      # started_at DESC, id DESC, its phase_id — deterministic; the same
      # resolution law the chunk body's embed mint carries). nil when the
      # quest has no session yet → the source skips this pass.
      def latest_sessioned_phase(quest_id)
        session = conn[:sessions]
          .where(quest_id: quest_id)
          .order(Sequel.desc(:started_at), Sequel.desc(:id))
          .first
        session && session.fetch(:phase_id)
      end

      # Re-push duty: every `pending` embed_jobs row older than the
      # staleness window is re-pushed verbatim (the runner's own idem/cursor
      # machinery makes the re-dispatch safe — at-least-once).
      def repush_stale_pending
        cutoff = Time.now - STALE_PENDING_S
        ids = conn[:embed_jobs]
          .where(state: "pending")
          .where { created_at < cutoff }
          .select_order_map(:id)
        ids.each { |id| Enqueue.push(id, status: Enqueue::RESULT_RESUMED) }
        ids
      end
    end
  end
end
