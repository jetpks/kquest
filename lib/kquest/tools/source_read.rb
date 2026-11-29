# frozen_string_literal: true

module Kquest
  module Tools
    # CHUNK-PARCEL reads (ENTRY 2, the plan's chunk id = fetch handle law):
    # `chunk` (optional chunk id — omitted = the source's first chunk) opens
    # a window of `limit` consecutive chunks (default 5, silently truncating
    # at the source's last chunk); the source's chunk rows order by
    # (byte_start, byte_end, id) regardless of strategy — deterministic,
    # multi-strategy-safe. Every rendered parcel carries its ABSOLUTE
    # document byte coordinates — the range the model cites — and the chunk
    # id as the fetch handle. Capped at `engine.read_slice_cap_chars`
    # (8000) chars of RENDERED text per call (the cap key's char
    # denomination survives — ContextBudgeter shares the row): mode HARD →
    # the frozen `non-sliced-read` refusal (re-taught to chunk windows); an
    # operator flip to advisory truncates and appends the cap-continuation
    # note with last_id = the last served chunk id — never silent.
    #
    # Receipts: ONE per rendered chunk covering the chunk's full
    # [byte_start, byte_end) — and for the truncation-cut chunk, the
    # truncated prefix [chunk.byte_start, chunk.byte_start +
    # rendered-prefix.bytesize) (byte-precise, never past the last rendered
    # byte — I02 ruling 1). Refusals and empty serves write NOTHING (the
    # limit-0 law: `limit < 1` is the pre-ENTRY successful "" with no
    # receipt). Every successful call writes through
    # Kquest::Tools::ServeReceipts inside the harness savepoint.
    class SourceRead < Base
      tool_name "source_read"

      DEFAULT_LIMIT = 5

      parameters do
        {"type" => "object",
         "properties" => {"src" => {"type" => "string"},
                          "chunk" => {"type" => "string"},
                          "limit" => {"type" => "integer"}},
         "required" => ["src"]}
      end

      def execute(**args)
        source = resolve(args[:src])
        chunks = source_chunks(source)
        if chunks.empty?
          refuse("source_read", "unchunked-source", src: source.fetch(:urn))
        end

        start_idx = 0
        unless args[:chunk].nil?
          start_idx = chunks.index { |c| c.fetch(:id).to_s == args[:chunk].to_s }
          unless start_idx
            refuse("source_read", "window-beyond-eof",
                   id: "chunk #{args[:chunk]}",
                   count: "(#{chunks.size} chunks)",
                   src: source.fetch(:urn))
          end
        end

        limit = args[:limit] || DEFAULT_LIMIT
        window = limit >= 1 ? chunks[start_idx, limit] || [] : []
        parcels = window.map { |c| parcel(c) }
        slice = parcels.join("\n\n")

        cap = cfg("engine.read_slice_cap_chars")
        if slice.length > cap
          if cfg_mode("engine.read_slice_cap_chars") == "hard"
            refuse("source_read", "non-sliced-read",
                   src: source.fetch(:urn),
                   cap_seg: "cap #{cap} chars/read")
          end
          # advisory mode truncates WITH the cap-continuation note — never
          # silent; the receipts stop at the truncation (byte-precise).
          ranges, last_served = truncated_receipts(window, parcels, cap)
          record_receipts!(source, ranges)
          return slice[0, cap] + " " + cap_note(n: cap, last_id: last_served)
        end

        record_receipts!(source, window.map { |c| [c.fetch(:byte_start), c.fetch(:byte_end)] })
        slice
      end

      private

      def resolve(ref)
        source = Kquest::Queries.resolve_source(conn, user_id: user_id, quest_id: quest_id, ref: ref.to_s)
        unless source
          refuse("source_read", "unknown-source", src: ref.to_s)
        end
        source
      end

      # The source's chunk rows in the deterministic serving order — the
      # strategy that produced them is provenance, never an ordering law.
      def source_chunks(source)
        conn[:chunks].where(source_id: source.fetch(:id), user_id: user_id)
                     .order(:byte_start, :byte_end, :id).to_a
      end

      # The rendered parcel: the absolute byte range (the cite handle) on
      # the header line, the full chunk text below it (the fetch handle is
      # the id the model resolves windows and grep hits by). The text
      # renders chomped so parcels join with EXACTLY one blank line
      # whatever trailing newline the chunk's own bytes carry.
      def parcel(chunk)
        "chunk #{chunk.fetch(:id)} bytes [#{chunk.fetch(:byte_start)},#{chunk.fetch(:byte_end)})\n" \
          "#{chunk.fetch(:text).chomp}"
      end

      # The per-chunk header's char length — the parcel prefix before the
      # chunk's own text begins (the only part of a parcel that is not
      # snapshot bytes).
      def header_len(chunk)
        "chunk #{chunk.fetch(:id)} bytes [#{chunk.fetch(:byte_start)},#{chunk.fetch(:byte_end)})\n".length
      end

      # The advisory-cap receipts: one range per chunk with RENDERED text —
      # full for fully rendered chunks, the rendered prefix's bytesize for
      # the truncation-cut chunk. Returns [ranges, last_served_chunk_id].
      def truncated_receipts(window, parcels, cap)
        ranges = []
        last_served = nil
        pos = 0
        window.each_with_index do |chunk, i|
          parcel = parcels[i]
          rendered = [[cap - pos, 0].max, parcel.length].min
          text_chars = rendered - header_len(chunk)
          if text_chars.positive?
            prefix = chunk.fetch(:text)[0, text_chars]
            ranges << [chunk.fetch(:byte_start),
                       chunk.fetch(:byte_start) + prefix.bytesize]
            last_served = chunk.fetch(:id).to_s
          end
          pos += parcel.length + 2 # the blank-line join between parcels
        end
        # Nothing rendered (a cap smaller than one header — config data, not
        # a law): the resume point is the window's first chunk.
        last_served ||= window.fetch(0).fetch(:id).to_s
        [ranges, last_served]
      end

      # The receipts (ONE per rendered chunk), quest-scoped to the SESSION's
      # quest and session-stamped — never a tool argument. The write rides
      # the tool's own conn (the harness savepoint).
      def record_receipts!(source, ranges)
        return if ranges.empty?

        Kquest::Tools::ServeReceipts.record(
          conn,
          user_id: session.fetch(:user_id),
          quest_id: session.fetch(:quest_id),
          session_id: session.fetch(:id),
          source_id: source.fetch(:id),
          ranges: ranges
        )
      end
    end
  end
end
