# frozen_string_literal: true

module Kquest
  module Tools
    # The ONE serve-side chunking seam (I07): both read tools resolve their
    # chunk rows through `ensure_chunks!` — when the rows exist it only
    # queries; when they do not it makes ONE inline construction attempt on
    # the caller's own connection (the per-source REPLACE rides the tool's
    # harness savepoint — no second connection), then re-queries. Still
    # empty → the frozen `unchunked-source` refusal fires here, borrowed
    # from source_read's fixture (the one-copy borrow both tools shared
    # before the seam; no second frozen copy exists). Bounded by
    # construction: a single attempt, no loops, no timers, no engine
    # surface. The construction's own failure domain (strategy
    # misconfiguration, missing strategy row, chunker law, missing snapshot
    # blob) becomes attempt-yielded-nothing with ONE loud Console log line —
    # the refusal is the in-band surface, the log is the operator's;
    # everything else propagates to the harness's audited StandardError arm
    # (an in-band, model-actionable error). The embed stage stays async: the
    # door's mint is `push: false` inside the savepoint and the Backfill
    # sweep's re-push is the sanctioned heal.
    module ServeDoor
      module_function

      # The source's chunk rows in the deterministic serving order — the
      # strategy that produced them is provenance, never an ordering law.
      # SINGLE-FLIGHT (I15 C2, BACKLOG H5): the lock-free fast path first;
      # on empty the per-source advisory build lock serializes the door's
      # ONE construction attempt — the re-query under the lock SERVES the
      # winner's committed rows (the loser adopts them; the winner's chunk
      # ids stay valid), and only a still-empty query reaches the frozen
      # terminal fallback. A construction whose rescue fires still re-queries
      # — a stubbed/failed writer's committed rows are adopted too.
      def ensure_chunks!(conn:, session:, source:)
        rows = chunk_rows(conn, session, source)
        return rows unless rows.empty?

        Kquest::Pipeline::ChunkBody.with_build_lock(conn, source[:id]) do
          rows = chunk_rows(conn, session, source)
          if rows.empty?
            begin
              Kquest::Pipeline::ChunkBody.construct_source!(
                conn: conn,
                source: source,
                strategy_id: Kquest::Pipeline::Enqueue.default_strategy_id(conn),
                quest_id: session.fetch(:quest_id),
                phase_id: session.fetch(:phase_id)
              )
            rescue Kquest::Pipeline::Error, Errno::ENOENT, Sequel::UniqueConstraintViolation => e
              # another-writer-won rides the same ONE loud line: a writer
              # that did not take the lock lost the ordinal race — its rows
              # are the serve corpus (the re-query below adopts them).
              Console.logger.error(
                "serve-door",
                "inline chunk construction yielded nothing for #{source.fetch(:urn)} — " \
                "#{e.class.name}: #{e.message}"
              )
            end
            rows = chunk_rows(conn, session, source)
          end
        end

        return rows unless rows.empty?

        # The terminal fallback: the single construction attempt yielded
        # nothing — teach the transient honestly (the frozen line's own
        # prose names the indexing-behind-the-fetch state and the
        # grep/retrieve once-landed route).
        raise Kquest::Engine::Error.new(
          Texts.refusal("source_read", "unchunked-source", src: source.fetch(:urn)),
          error_class: Texts.error_class("source_read", "unchunked-source")
        )
      end

      def chunk_rows(conn, session, source)
        conn[:chunks].where(source_id: source.fetch(:id), user_id: session.fetch(:user_id))
                     .order(:byte_start, :byte_end, :id).to_a
      end
    end
  end
end
