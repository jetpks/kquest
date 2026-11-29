# frozen_string_literal: true

module Kquest
  module Tools
    # Grep-over-content (I05 §7.3): pattern → matching line numbers + context
    # lines; the locate-first half of grep-then-slice; runs under the tool
    # deadline (the class-B wedge law — the harness wraps every execute).
    #
    # Every successful call with at least one served line writes ONE serve
    # receipt per CONTIGUOUS served block (an answer may carry several
    # disjoint context blocks) through Kquest::Tools::ServeReceipts — each
    # block's range runs from its first served line's first byte through its
    # last served line's terminator (supervisor ruling 1). Refusals write
    # nothing; a pattern with zero matches serves no bytes → no receipts.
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

        regex = Regexp.new(Regexp.escape(pattern), args[:ignore_case] ? Regexp::IGNORECASE : 0)
        context = (args[:context] || 0).to_i
        text = snapshot_text(source)
        lines = text.lines
        spans = line_byte_spans(text)

        out = []
        lines.each_with_index do |line, i|
          next unless line.match?(regex)

          ((i - context)..(i + context)).each do |j|
            next if j.negative? || j >= lines.size || out.any? { |(n, _)| n == j + 1 }

            out << [j + 1, lines[j].chomp]
          end
        end
        record_receipts!(source, spans, out.map(&:first))
        out.map { |(n, text)| "#{n}: #{text}" }.join("\n")
      end

      private

      # The canonical UTF-8 read (the source_read/C9 law: binary-tagged
      # snapshots + regex = incompatible-encoding explosions).
      def snapshot_text(source)
        Kquest::Pipeline::ReadSnapshot.call(user_id: user_id,
                                            source_urn: source.fetch(:urn))
      end

      # Per-line [start, end) BYTE spans over the canonical snapshot bytes.
      def line_byte_spans(text)
        spans = []
        pos = 0
        text.each_line do |line|
          spans << [pos, pos + line.bytesize]
          pos += line.bytesize
        end
        spans
      end

      # The receipts: ONE per contiguous served block of lines (the answer's
      # line numbers are ascending; non-consecutive line numbers split the
      # blocks). Zero served lines → zero receipts.
      def record_receipts!(source, spans, served_lines)
        return if served_lines.empty?

        ranges = served_lines.slice_when { |a, b| b != a + 1 }.map do |block|
          [spans[block.first - 1][0], spans[block.last - 1][1]]
        end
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
