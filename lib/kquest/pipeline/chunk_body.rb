# frozen_string_literal: true

require "zlib"

module Kquest
  module Pipeline
    # The chunk body: the quest's staged sources (sources ⟕ quest_sources,
    # narrowed by the row's source_id when present), each snapshot read back
    # through the canonical ReadSnapshot (the ONE canonical read — retag,
    # scrub; the byte coordinates and the serve receipts derive from the
    # same canonical bytes), chunked per the strategy ROW's data into BYTE
    # offsets, then written from the cursor onward — per source ONE
    # transaction (per-chunk REPLACE on uq_chunks_source_strategy_ordinal +
    # the cursor advance; a kill between sources loses nothing, re-writes
    # nothing). Completes with NO usage row (chunking spends no tokens).
    # Determinism: the same snapshot + strategy ROW regenerate
    # byte-identical coordinates (verified on fresh ingest — the backfill
    # was ruled moot on the wiped DB).
    class ChunkBody
      # The per-source BUILD lock namespace (I15 C1, BACKLOG H5): a lock
      # object NO other machinery touches — one off the funnel's
      # ALLOCATION_LOCK_NAMESPACE (27_505, Kquest::Tools::Base), never a
      # domain row, never held across a wire probe — the door holds it
      # across the snapshot read, the chunking, and the writes ONLY.
      SOURCE_BUILD_LOCK_NAMESPACE = 27_506

      # The funnel's shape under its OWN namespace (tools.rb's
      # with_quest_allocation_lock precedent): a transaction-scope advisory
      # lock keyed on the source id. Released by the enclosing COMMIT — or
      # by a ROLLBACK TO SAVEPOINT taken above it (BACKLOG P4; on the door's
      # refusal path nothing was written, so the early release is harmless).
      # NO unlock code — the funnel's law. Under the Async reactor a blocked
      # acquire YIELDS the fiber (pg's async_* are Fiber-scheduler
      # compatible) — waiting never pins a pool connection's thread.
      def self.with_build_lock(conn, source_id)
        conn["SELECT pg_advisory_xact_lock(?, ?)",
             SOURCE_BUILD_LOCK_NAMESPACE, Zlib.crc32(source_id.to_s) & 0x7FFFFFFF].get
        yield
      end

      def initialize(conn: Kquest::App["db.gateway"].connection)
        @conn = conn
      end

      attr_reader :conn

      # ── the inline serve-door interface (I07) ──────────────────────────
      # The serve-side chunking door's ONE construction attempt: chunk ONE
      # source (the caller's tenancy supplies quest_id + phase_id loudly —
      # the D10 chain law), write the per-source REPLACE on the CALLER's
      # connection (nested savepoint under the tool's harness transaction),
      # mint the per-source chunk-embed job with `push: false` when the list
      # is non-empty (embed stays async — never run in-request), and return
      # the list (possibly empty — the caller's refusal domain).
      def self.construct_source!(conn:, source:, strategy_id:, quest_id:, phase_id:)
        new(conn: conn).construct_source!(source: source, strategy_id: strategy_id,
                                           quest_id: quest_id, phase_id: phase_id)
      end

      def construct_source!(source:, strategy_id:, quest_id:, phase_id:)
        strategy = conn[:chunk_strategies].where(id: strategy_id).first
        raise Error, "chunk strategy #{strategy_id} not found" unless strategy
        unless quest_id && phase_id
          raise Error, "inline chunk construction requires quest_id and phase_id — the D10 " \
                       "spend chain (user→quest→phase→session) must be total; refusing to construct"
        end

        text = ReadSnapshot.call(user_id: source[:user_id], source_urn: source[:urn])
        list = Chunker.call(text,
          target_bytes: strategy[:target_bytes],
          overlap_bytes: strategy[:overlap_bytes],
          paragraph_aligned: strategy[:paragraph_aligned])
        write_source_chunks!(source, strategy, text, list)
        unless list.empty?
          mint_source_embed!(strategy_id: strategy[:id], quest_id: quest_id,
                             user_id: source[:user_id], phase_id: phase_id,
                             source_id: source[:id], push: false)
        end
        list
      end

      def run(row)
        strategy = conn[:chunk_strategies].where(id: row[:strategy_id]).first
        raise Error, "chunk strategy #{row[:strategy_id]} not found" unless strategy
        unless row[:quest_id]
          raise Error, "chunk job #{row[:id]} has no quest_id — the membership join needs the quest"
        end

        work = sources(row).map do |source|
          text = Kquest::Pipeline::ReadSnapshot.call(user_id: source[:user_id],
                                                     source_urn: source[:urn])
          list = Chunker.call(text,
            target_bytes: strategy[:target_bytes],
            overlap_bytes: strategy[:overlap_bytes],
            paragraph_aligned: strategy[:paragraph_aligned])
          [source, text, list]
        end
        total = work.sum { |_, _, list| list.size }

        if row[:done_items] > total
          raise Error, "chunk job #{row[:id]}: durable cursor #{row[:done_items]} is past the " \
                       "deterministic chunk list (#{total}) — the target set SHRANK; refusing to write"
        end

        State.mark_running!(conn, row, total)

        # Each source's chunk list occupies a cumulative range of the job's
        # deterministic list; the cursor always sits at a source boundary
        # (per-source transactions are atomic). A source whose range END is
        # past the cursor is REPLACED whole — its done_items advance to the
        # range end (an absolute cursor, never cursor + size: a partially
        # written source re-writes the source's already-durable head too).
        range_end = 0
        work.each do |source, text, list|
          range_end += list.size
          next if range_end <= row[:done_items] # fully written on an earlier pass

          replace_source_chunks!(row, source, strategy, text, list, range_end)
        end

        # The chain's second leg (plan-20261129T052210Z-chunk-chain ENTRY 1
        # §2, per-source as of the 2026-11-29 concurrency fix): the
        # chunk-embed job(s) are minted BEFORE mark_complete! — a mint
        # failure leaves the row failed-with-reason (chunks durable,
        # retry-safe; never the complete→failed flip). Idempotence: a
        # resumed/re-run chunk job re-mints (find_or_create: noop/resume,
        # conflict-tolerant) — J-IDEM holds on every path.
        mint_chunk_embed_jobs!(row, work)

        State.mark_complete!(conn, row, total)
        nil
      end

      private

      # PER-SOURCE mints: a src-scoped chunk job mints ITS source's embed;
      # a quest-scoped job (no source_id) mints one embed per source it
      # chunked. The model is CONFIG data (G-REG: no model name or uuid
      # literal anywhere in the pipeline); the mint itself never raises for
      # config reasons — the key has a frozen DEFAULT_CONFIG fallback, and
      # a missing registry row surfaces as the insert's FK law, loudly.
      # What may fail later is the embed body's own failure domain
      # (ledgered, retryable).
      def mint_chunk_embed_jobs!(row, work)
        mint_source_embed!(strategy_id: row[:strategy_id], quest_id: row[:quest_id],
                           user_id: row[:user_id], phase_id: embed_phase_id(row),
                           source_id: row[:source_id] || work.dig(0, 0)&.fetch(:id),
                           push: true)
        work.drop(1).each do |source, _text, _list| # quest-scoped: the rest
          mint_source_embed!(strategy_id: row[:strategy_id], quest_id: row[:quest_id],
                             user_id: row[:user_id], phase_id: embed_phase_id(row),
                             source_id: source[:id], push: true)
        end if row[:source_id].nil?
        nil
      end

      # The ONE embed-mint shape (worker path and inline door share it): the
      # model is CONFIG data (G-REG: no model name or uuid literal anywhere
      # in the pipeline); `push:` decides the queueing — the worker mints
      # with the default push, the inline door with `push: false` (never run
      # the embed body in-request).
      def mint_source_embed!(strategy_id:, quest_id:, user_id:, phase_id:, source_id:, push:)
        Enqueue.embed(
          model_id: Kquest::Queries.config_value(conn, "tools.chunk_embedding_model"),
          target_kind: "chunk",
          strategy_id: strategy_id,
          quest_id: quest_id,
          user_id: user_id,
          phase_id: phase_id,
          source_id: source_id,
          push: push,
          conn: conn
        )
      end

      # The D10 spend chain must be total — EmbedBody's complete_with_spend!
      # raises without a sessioned phase. The job's own phase when it carries
      # one; else the quest's LATEST session's phase (started_at DESC, id
      # DESC — deterministic). Neither exists → LOUD Kquest::Pipeline::Error
      # naming the D10 chain requirement: a wedged row is human-visible,
      # never silent. Every production-staged source's quest has ≥1 sessioned
      # phase (the phase that staged it) — this raise is the
      # unreachable-by-the-real-door backstop.
      def embed_phase_id(row)
        return row[:phase_id] if row[:phase_id]

        session = conn[:sessions]
          .where(quest_id: row[:quest_id])
          .order(Sequel.desc(:started_at), Sequel.desc(:id))
          .first
        return session.fetch(:phase_id) if session

        raise Error, "chunk job #{row[:id]}: quest #{row[:quest_id]} has no sessioned phase — " \
                     "the D10 spend chain (user→quest→phase→session) must be total; " \
                     "refusing to mint the chunk-embed job"
      end

      # Sequel hash-key joins do NOT qualify — explicit Sequel[:table][:col]
      # qualifications throughout (the digest's recorded seam).
      def sources(row)
        ds = conn[:sources]
          .join(:quest_sources,
                Sequel[:quest_sources][:source_id] => Sequel[:sources][:id],
                Sequel[:quest_sources][:user_id] => Sequel[:sources][:user_id])
          .where(Sequel[:quest_sources][:quest_id] => row[:quest_id],
                 Sequel[:sources][:user_id] => row[:user_id])
        ds = ds.where(Sequel[:sources][:id] => row[:source_id]) if row[:source_id]
        ds.order(Sequel[:sources][:id]).select_all(:sources)
      end

      # The per-source REPLACE write core, shared by the worker path and the
      # inline door: delete the source's chunks for this strategy, insert
      # the list fresh, inside ONE transaction (a nested savepoint under a
      # caller's own transaction). The optional block (the worker's cursor
      # advance) rides the SAME transaction.
      #
      # Single-flight + idempotent (I15 C3, BACKLOG H5): the per-source
      # advisory build lock is the transaction's FIRST statement — the
      # worker's REPLACE holds it to its own commit, and the door's
      # savepoint path re-acquires it reentrantly (an xact lock is
      # session-scoped). The committed rows ALREADY EQUAL the deterministic
      # list → nothing is written (the worker's late chunk job no longer
      # rewrites what the door built; a RESUME over partial rows never
      # matches and still replaces whole) but the block still yields (the
      # cursor advance).
      def write_source_chunks!(source, strategy, snapshot_text, list)
        conn.transaction do
          self.class.with_build_lock(conn, source[:id]) do
            next if source_rows_match?(source, strategy, list)

            # REPLACE semantics on uq_chunks_source_strategy_ordinal: delete
            # the source's chunks for this strategy, insert the list fresh.
            conn[:chunks].where(source_id: source[:id], strategy_id: strategy[:id]).delete
            list.each_with_index do |chunk, i|
              conn[:chunks].insert(
                source_id: source[:id],
                user_id: source[:user_id],
                strategy_id: strategy[:id],
                ordinal: i + 1,
                text: chunk.text,
                byte_start: chunk.byte_start,
                byte_end: chunk.byte_end,
                snapshot_byte_count: snapshot_text.bytesize
              )
            end
          end
          yield if block_given?
        end
        nil
      end

      # The idempotence predicate (I15 C3): TRUE when the source's rows for
      # the strategy carry the list's count AND the same
      # (ordinal, byte_start, byte_end) per ordinal — the deterministic
      # list's own coordinates. Text is deliberately NOT compared: the
      # coordinates ARE the deterministic identity (the same snapshot +
      # strategy ROW regenerate byte-identical coordinates), and the
      # incident's double construction minted fresh ids for identical
      # coordinates — the skip is what keeps the served ids stable.
      def source_rows_match?(source, strategy, list)
        rows = conn[:chunks]
                 .where(source_id: source[:id], strategy_id: strategy[:id])
                 .order(:ordinal)
                 .select(:ordinal, :byte_start, :byte_end).to_a
        return false unless rows.size == list.size

        rows.each_with_index.all? do |row, i|
          row[:ordinal] == i + 1 &&
            row[:byte_start] == list[i].byte_start &&
            row[:byte_end] == list[i].byte_end
        end
      end

      def replace_source_chunks!(row, source, strategy, snapshot_text, list, range_end)
        write_source_chunks!(source, strategy, snapshot_text, list) do
          conn[:embed_jobs].where(id: row[:id]).update(done_items: range_end)
        end
      end
    end
  end
end
