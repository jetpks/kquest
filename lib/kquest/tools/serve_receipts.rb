# frozen_string_literal: true

module Kquest
  module Tools
    # The serve-receipt seam (chunk-substrate): the ONE writer of
    # `serve_receipts` rows. The serving tools call it with the byte ranges
    # they actually rendered — a multi-row call takes the ranges; each row is
    # a [byte_start, byte_end) range of the snapshot bytes that reached the
    # model, never a chunk id (chunk regeneration must not invalidate a
    # receipt).
    #
    # The write rides the CALLER's `conn` — inside the harness that is the
    # tool's savepoint (rulings addendum #4), so a refused or failed call
    # writes NO receipt (refusal-creates-nothing comes free; no autocommit
    # side channel — a phantom receipt would over-cover ENTRY 2's guard).
    # Receipts are quest-scoped to the SESSION's quest and session-stamped by
    # the caller's tenancy, never by a tool argument.
    #
    # This is bookkeeping, not a mutation: no serving tool declares
    # `mutates?` — the write-guard must never gate a read (the receipt write
    # is the `tool_calls` audit row's class of write).
    module ServeReceipts
      module_function

      # Insert one receipt row per range. `ranges` are [byte_start, byte_end)
      # pairs into the source's canonical snapshot bytes.
      def record(conn, user_id:, quest_id:, session_id:, source_id:, ranges:)
        ranges.each do |byte_start, byte_end|
          conn[:serve_receipts].insert(
            user_id: user_id,
            quest_id: quest_id,
            session_id: session_id,
            source_id: source_id,
            byte_start: byte_start,
            byte_end: byte_end
          )
        end
        nil
      end
    end
  end
end
