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
    #
    # SET-BASED TRIAGE: each duty's "which sources need work" is ONE
    # statement over the memberships (correlated EXISTS / NOT EXISTS over
    # chunks and embed_jobs); the duty's per-source work is proportional to
    # the survivors, never to the corpus. The pass is a fixed handful of
    # statements whether the corpus holds 10 sources or 10,000.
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

      # → {minted: [job_id…], embedded: [job_id…], repushed: [job_id…]}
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
      #
      # The (a)/(b)/(c) triage is ONE query (`members_needing_chunk_jobs`):
      # the duty's per-source work is proportional to the SURVIVORS (steady
      # state: none), never to the corpus. The 2026-12-07 dev log had the
      # per-source shape at 1,787 memberships × 3 statements every 60 s —
      # 88% of every statement the app issued; this is the fix of that law.
      def mint_unchunked_sources(strategy_id)
        minted = []
        members_needing_chunk_jobs(strategy_id).each do |source_id, user_id, quest_id|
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

        # Same triage law as the mint duty: ONE query over the memberships
        # (`members_needing_embed_jobs`), per-source work for survivors only.
        embedded = []
        members_needing_embed_jobs(strategy_id, model_id).each do |source_id, user_id, quest_id|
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
      # first occurrence per source IS the earliest — DISTINCT ON (source_id)
      # says exactly that in the database. The (user, source) pair key of
      # the old Ruby-side dedupe collapses to the source: a source belongs to
      # ONE user (fk_quest_sources_source over sources(id, user_id)).
      def earliest_memberships
        qs = Sequel[:quest_sources]
        s = Sequel[:sources]
        conn[:quest_sources]
          .join(:sources, s[:id] => qs[:source_id], s[:user_id] => qs[:user_id])
          .order(qs[:source_id], qs[:added_at], qs[:quest_id])
          .select(qs[:source_id], s[:user_id], qs[:quest_id])
          .distinct(qs[:source_id])
      end

      # The mint duty's triage in ONE statement: the earliest memberships
      # (aliased `m`) with NO chunk row under the strategy and NO
      # pending/running chunk job for (source, strategy). Both exclusions are
      # correlated NOT EXISTS — the chunks probe rides
      # uq_chunks_source_strategy_ordinal index-only; the statement returns
      # the SURVIVORS only (steady state: zero rows), so the duty's loop is
      # sized by the work, not by the corpus. Yielded in source_id order.
      def members_needing_chunk_jobs(strategy_id)
        m = Sequel[:m]
        c = Sequel[:chunks]
        j = Sequel[:embed_jobs]
        conn.from(earliest_memberships.as(:m))
          .where(~conn[:chunks].where { (c[:source_id] =~ m[:source_id]) & (c[:strategy_id] =~ strategy_id) }.exists)
          .where(~conn[:embed_jobs].where do
            (j[:kind] =~ "chunk") & (j[:source_id] =~ m[:source_id]) &
              (j[:strategy_id] =~ strategy_id) & (j[:state] =~ %w[pending running])
          end.exists)
          .select(m[:source_id], m[:user_id], m[:quest_id])
          .order(m[:source_id])
          .map { |row| [row.fetch(:source_id), row.fetch(:user_id), row.fetch(:quest_id)] }
      end

      # The embed-heal duty's triage in ONE statement: the earliest
      # memberships WITH a chunk row under the strategy and NO
      # pending/running/complete embed job for (model, strategy, source).
      # Same shape as the mint duty's; survivors only, source_id order.
      def members_needing_embed_jobs(strategy_id, model_id)
        m = Sequel[:m]
        c = Sequel[:chunks]
        j = Sequel[:embed_jobs]
        conn.from(earliest_memberships.as(:m))
          .where(conn[:chunks].where { (c[:source_id] =~ m[:source_id]) & (c[:strategy_id] =~ strategy_id) }.exists)
          .where(~conn[:embed_jobs].where do
            (j[:kind] =~ "embed") & (j[:target_kind] =~ "chunk") & (j[:source_id] =~ m[:source_id]) &
              (j[:strategy_id] =~ strategy_id) & (j[:model_id] =~ model_id) &
              (j[:state] =~ %w[pending running complete])
          end.exists)
          .select(m[:source_id], m[:user_id], m[:quest_id])
          .order(m[:source_id])
          .map { |row| [row.fetch(:source_id), row.fetch(:user_id), row.fetch(:quest_id)] }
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
