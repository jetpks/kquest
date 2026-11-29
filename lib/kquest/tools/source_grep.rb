# frozen_string_literal: true

module Kquest
  module Tools
    # Grep-over-content (I05 §7.3, ENTRY 2 chunk-parcel flip): pattern → the
    # CHUNK WINDOWS containing the matches ± `context` chunks each side (a
    # CHUNK count, default 0 — the locate-first half of grep-then-read);
    # runs under the tool deadline (the class-B wedge law — the harness
    # wraps every execute). Matching runs over chunk TEXT (the same
    # Regexp.escape'd literal + ignore-case flag law); adjacent served
    # chunks MERGE into windows; windows render as parcels exactly like
    # source_read's — each parcel carrying its absolute document byte range
    # (the cite handle) and the chunk id (the fetch handle).
    #
    # Receipts: ONE per rendered chunk (full ranges — grep serves whole
    # chunks), written through Kquest::Tools::ServeReceipts inside the
    # harness savepoint. Refusals write nothing; a pattern with zero
    # matches serves no bytes → no receipts. `unchunked-source` is
    # BORROWED from source_read's frozen copy (the one-copy borrow
    # precedent — the unknown-source shape).
    class SourceGrep < Base
      tool_name "source_grep"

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

        chunks = conn[:chunks].where(source_id: source.fetch(:id), user_id: user_id)
                              .order(:byte_start, :byte_end, :id).to_a
        if chunks.empty?
          # the borrowed class: ONE frozen copy lives in source_read's fixture
          raise Kquest::Engine::Error.new(
            Texts.refusal("source_read", "unchunked-source", src: source.fetch(:urn)),
            error_class: Texts.error_class("source_read", "unchunked-source")
          )
        end

        regex = Regexp.new(Regexp.escape(pattern), args[:ignore_case] ? Regexp::IGNORECASE : 0)
        context = (args[:context] || 0).to_i

        served = []
        chunks.each_with_index do |chunk, i|
          next unless chunk.fetch(:text).match?(regex)

          ((i - context)..(i + context)).each do |j|
            next if j.negative? || j >= chunks.size || served.include?(j)

            served << j
          end
        end
        return "" if served.empty?

        record_receipts!(source, served.sort.map { |j| c = chunks[j]; [c.fetch(:byte_start), c.fetch(:byte_end)] })
        served.sort.map { |j| parcel(chunks[j]) }.join("\n\n")
      end

      private

      # The rendered parcel — the source_read law's exact shape (one frozen
      # rendering; the tools are the two sides of the same parcel surface;
      # chomped so parcels join with exactly one blank line).
      def parcel(chunk)
        "chunk #{chunk.fetch(:id)} bytes [#{chunk.fetch(:byte_start)},#{chunk.fetch(:byte_end)})\n" \
          "#{chunk.fetch(:text).chomp}"
      end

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
