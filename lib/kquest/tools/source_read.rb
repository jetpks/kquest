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

      # The no-owner branch of the true-owner locate (a stale, altered,
      # example, or non-id value — the live audit rows carried `chunk:
      # "first"` and the canonical's own example uuid).
      NO_CHUNK_ROW_LOCATE = "no chunk row owns this id — it matches no chunk in this " \
                            "user's corpus (a stale, altered, example, or non-id value: " \
                            "the fetch handle is the full chunk id copied from a SERVED " \
                            "parcel header)".freeze

      parameters do
        {"type" => "object",
         "properties" => {"src" => {"type" => "string"},
                          "chunk" => {"type" => "string",
                                      "description" => "the window's first chunk — the FULL chunk id copied " \
                                                       "VERBATIM from a served parcel header (a uuid); omitted, " \
                                                       "the read starts at the source's first chunk"},
                          "limit" => {"type" => "integer"}},
         "required" => ["src"]}
      end

      def execute(**args)
        source = resolve(args[:src])
        chunks = ServeDoor.ensure_chunks!(conn: conn, session: session, source: source)
        # The src token: the addressed source's C-id (the staging ordinal),
        # however the model addressed it — "C13" or the kb:src: urn (H7).
        c_id = Kquest::Queries.source_c_id(conn, user_id: user_id, quest_id: quest_id,
                                                  source_id: source.fetch(:id))

        start_idx = 0
        unless args[:chunk].nil?
          start_idx = chunks.index { |c| c.fetch(:id).to_s == args[:chunk].to_s }
          unless start_idx
            # D14 (I60): the ids are IN HAND at refusal time — carry the
            # source's first real chunk ids so the model copies one instead
            # of guessing a shape (the finding §3.9: the refusal said
            # chunk:"<chunk id>" and the model guessed "0").
            refuse("source_read", "mismatched-chunk-owner",
                   id: "chunk #{args[:chunk]}",
                   count: "(#{chunks.size} chunks)",
                   src: source.fetch(:urn),
                   owner: chunk_owner(args[:chunk].to_s),
                   first_chunks: first_chunks(chunks))
          end
        end

        limit = args[:limit] || DEFAULT_LIMIT
        window = limit >= 1 ? chunks[start_idx, limit] || [] : []
        parcels = window.map { |c| parcel(c, c_id) }
        slice = parcels.join("\n\n")

        cap = cfg("engine.read_slice_cap_chars")
        if slice.length > cap
          if cfg_mode("engine.read_slice_cap_chars") == "hard"
            refuse("source_read", "non-sliced-read",
                   src: source.fetch(:urn),
                   cap_seg: "cap #{cap} chars/read",
                   first_chunks: first_chunks(chunks))
          end
          # advisory mode truncates WITH the cap-continuation note — never
          # silent; the receipts stop at the truncation (byte-precise).
          ranges, last_served = truncated_receipts(window, parcels, cap, c_id)
          record_receipts!(source, ranges)
          return slice[0, cap] + " " + cap_note(n: cap, last_id: last_served)
        end

        record_receipts!(source, window.map { |c| [c.fetch(:byte_start), c.fetch(:byte_end)] })
        slice
      end

      private

      # D14: the source's first <= 3 REAL chunk ids, comma-joined, each as
      # `<id> (bytes [a,b))` — the exact fetch-handle shape a served parcel
      # header carries.
      def first_chunks(chunks)
        chunks.first(3).map { |c| "#{c.fetch(:id)} (bytes [#{c.fetch(:byte_start)},#{c.fetch(:byte_end)}))" }
              .join(", ")
      end

      def resolve(ref)
        source = Kquest::Queries.resolve_source(conn, user_id: user_id, quest_id: quest_id, ref: ref.to_s)
        unless source
          refuse("source_read", "unknown-source", src: ref.to_s)
        end
        source
      end

      # The TRUE-owner locate (the renamed class's new slot — the pair
      # check itself is unchanged: another source's bytes are NEVER served
      # under this src). Composes the chunk's actual owner from data:
      #   (i)  uuid-shaped AND its source staged in THIS quest → the real
      #        source urn + its C-id, with the re-address recipe;
      #   (ii) the chunk row exists but its source is staged only in
      #        another quest → the uncitable-here truth;
      #   (iii) no chunk row (a non-uuid shape, or a stale/altered/example
      #        id) → the no-owner truth.
      # The uuid SHAPE CHECK precedes any query — a non-id value
      # (`chunk: "first"`, a live shape) never reaches a uuid cast (a raw
      # PG::InvalidTextRepresentation before this locate).
      def chunk_owner(id)
        unless id.match?(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i)
          return NO_CHUNK_ROW_LOCATE
        end

        chunk = conn[:chunks].where(id: id, user_id: user_id).first
        return NO_CHUNK_ROW_LOCATE unless chunk

        urn = conn[:sources].where(id: chunk.fetch(:source_id)).first.fetch(:urn)
        c_id = Kquest::Queries.source_c_id(conn, user_id: user_id, quest_id: quest_id,
                                                  source_id: chunk.fetch(:source_id))
        if c_id
          "it is a chunk of #{urn} (#{c_id}) — re-address the read with src:\"#{c_id}\""
        else
          "it is a chunk of #{urn} — a source staged in another quest, " \
          "not this one (uncitable here)"
        end
      end

      # The per-chunk header's char length — the parcel prefix before the
      # chunk's own text begins (the only part of a parcel that is not
      # snapshot bytes); derives from the ONE composer (Base#parcel_header)
      # so the advisory-cap receipt math stays byte-precise with the longer
      # src'd header.
      def header_len(chunk, c_id)
        parcel_header(chunk, c_id).length + 1
      end

      # The advisory-cap receipts: one range per chunk with RENDERED text —
      # full for fully rendered chunks, the rendered prefix's bytesize for
      # the truncation-cut chunk. Returns [ranges, last_served_chunk_id].
      def truncated_receipts(window, parcels, cap, c_id)
        ranges = []
        last_served = nil
        pos = 0
        window.each_with_index do |chunk, i|
          parcel = parcels[i]
          rendered = [[cap - pos, 0].max, parcel.length].min
          text_chars = rendered - header_len(chunk, c_id)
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
