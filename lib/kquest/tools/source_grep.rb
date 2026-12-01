# frozen_string_literal: true

module Kquest
  module Tools
    # Grep-over-content (I05 §7.3, ENTRY 2 chunk-parcel flip): pattern → the
    # CHUNK WINDOWS containing the matches ± `context` chunks each side (a
    # CHUNK count, default 0 — the locate-first half of grep-then-read);
    # runs under the tool deadline (the class-B wedge law — the harness
    # wraps every execute). Matching runs over chunk TEXT as a REAL Ruby
    # Regexp (the 2026-11-29 shakedown law — the RE in grep is regular
    # expression: the live agent wrote alternations, the I05
    # Regexp.escape'd-literal law silently returned empty, and a tool named
    # grep with a pattern parameter will always receive regexes —
    # notes/note-20261129T222623Z §1): `ignore_case` maps to the flag; a
    # per-regex Regexp.timeout bounds catastrophic backtracking
    # (RegexpError/TimeoutError → the pattern-invalid teaching refusal);
    # adjacent served chunks MERGE into windows; windows render as parcels
    # exactly like source_read's — each parcel carrying its absolute
    # document byte range (the cite handle) and the chunk id (the fetch
    # handle).
    #
    # Receipts: ONE per rendered chunk (full ranges — grep serves whole
    # chunks), written through Kquest::Tools::ServeReceipts inside the
    # harness savepoint. Refusals write nothing; a pattern with zero
    # matches serves no bytes → no receipts. Chunk resolution (and the
    # inline construction of a not-yet-chunked source) is the ONE shared
    # seam's law — ServeDoor owns it for both read tools.
    class SourceGrep < Base
      tool_name "source_grep"

      # The per-regex match budget (the ReDoS bound — a model-supplied
      # pattern against up to ~125KB of chunk text; the harness tool
      # deadline remains the outer bound).
      REGEX_TIMEOUT = 0.25

      parameters do
        {"type" => "object",
         "properties" => {"src" => {"type" => "string"},
                          "pattern" => {"type" => "string"},
                          "ignore_case" => {"type" => "boolean"},
                          "context" => {"type" => "integer"}},
         "required" => ["src"]}
      end

      def execute(**args)
        source = Kquest::Queries.resolve_source(conn, user_id: user_id, quest_id: quest_id,
                                                       ref: args[:src].to_s)
        unless source
          refuse("source_grep", "unknown-source", src: args[:src].to_s)
        end

        pattern = args[:pattern].to_s
        refuse("source_grep", "pattern-required") if pattern.strip.empty?

        chunks = ServeDoor.ensure_chunks!(conn: conn, session: session, source: source)
        # The src token: the addressed source's C-id, however the model
        # addressed it (H7 — the ONE parcel rendering carries it).
        c_id = Kquest::Queries.source_c_id(conn, user_id: user_id, quest_id: quest_id,
                                                  source_id: source.fetch(:id))

        regex =
          begin
            Regexp.new(pattern, args[:ignore_case] ? Regexp::IGNORECASE : 0, timeout: REGEX_TIMEOUT)
          rescue RegexpError, SyntaxError => e
            refuse("source_grep", "pattern-invalid",
                   pattern: pattern, reason: e.message, timeout: "#{REGEX_TIMEOUT}s")
          end
        context = (args[:context] || 0).to_i

        served = []
        begin
          chunks.each_with_index do |chunk, i|
            next unless chunk.fetch(:text).match?(regex)

            ((i - context)..(i + context)).each do |j|
              next if j.negative? || j >= chunks.size || served.include?(j)

              served << j
            end
          end
        rescue Regexp::TimeoutError
          refuse("source_grep", "pattern-invalid",
                 pattern: pattern,
                 reason: "matching exceeded the per-chunk time bound (catastrophic backtracking)",
                 timeout: "#{REGEX_TIMEOUT}s")
        end
        # Zero matches answer EXPLICITLY (I15 E3 — the RULED-IN frozen
        # answer): a SUCCESS outcome that serves NO bytes and writes NO
        # receipt (record_receipts! stays below) — the answer teaches, it
        # never serves; never the silent empty string.
        return Texts.answer("source_grep", "zero-matches",
                            pattern: pattern, src: args[:src].to_s,
                            urn: source.fetch(:urn)) if served.empty?

        record_receipts!(source, served.sort.map { |j| c = chunks[j]; [c.fetch(:byte_start), c.fetch(:byte_end)] })
        served.sort.map { |j| parcel(chunks[j], c_id) }.join("\n\n")
      end

      private

      # The receipts (ONE per rendered chunk — grep serves whole chunks),
      # quest-scoped to the SESSION's quest and session-stamped. The write
      # rides the tool's own conn (the harness savepoint).
      def record_receipts!(source, ranges)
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
