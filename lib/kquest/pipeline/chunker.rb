# frozen_string_literal: true

module Kquest
  module Pipeline
    # L1 verbatim chunker: every chunk is `text.bytes[byte_start...byte_end]`
    # byte-exact (byte offsets are UTF-8 BYTE offsets into the snapshot —
    # chunks' ck_chunks_len_coherent compares SQL octet_length). A chunk
    # boundary NEVER splits a multibyte character: the paragraph strategy is
    # boundary-aligned by construction (paragraphs end at newlines), and the
    # window strategy's byte slide adjusts forward to the next character
    # boundary. Parameters are the chunk_strategies ROW's data, never code.
    #
    # paragraph_aligned: accumulate whole paragraphs toward target_bytes; a
    # paragraph longer than the target stands alone (over-target chunks are
    # legal); overlap re-carries trailing paragraphs (paragraph granularity).
    #
    # THE HARD CAP (the 2026-11-29 shakedown law): a paragraph span longer
    # than CAP_FACTOR × target_bytes is window-sliced at character
    # boundaries into cap-sized sub-spans (step = cap − overlap, the window
    # slide's own law) BEFORE accumulation — the live incident was a
    # 10,801-byte unbroken PDF-extracted line standing alone as one chunk,
    # which the embed body's whole-job refusal turned into a permanently
    # dense-dead source. No span-chunk exceeds the cap, whatever the
    # extraction did to the text. The cap is TARGET-DERIVED, never the
    # embed model's ceiling: a model's max input is a truncation ceiling,
    # not a chunking recommendation (notes/research-20261129T222041Z §BLUF).
    # The embed body's per-target skip is the independent backstop.
    #
    # not paragraph_aligned: slide byte windows of target_bytes with
    # overlap_bytes between them (boundary-adjusted, so the overlap is at
    # least overlap_bytes where a slide lands mid-character).
    module Chunker
      Chunk = Struct.new(:byte_start, :byte_end, :text, keyword_init: true)

      module_function

      def call(text, target_bytes:, overlap_bytes:, paragraph_aligned:)
        raise Error, "target_bytes must be positive (got #{target_bytes.inspect})" unless target_bytes.to_i > 0

        if paragraph_aligned
          paragraph_chunks(text, target_bytes.to_i, overlap_bytes.to_i)
        else
          window_chunks(text, target_bytes.to_i, overlap_bytes.to_i)
        end
      end

      # Paragraph spans as [start, end) BYTE offsets; the separator newline
      # rides the END of its paragraph so concatenation is verbatim.
      def paragraph_spans(text)
        spans = []
        pos = 0
        text.each_line("\n") do |line|
          spans << [pos, pos + line.bytesize]
          pos += line.bytesize
        end
        spans
      end

      # A span longer than CAP_FACTOR × target_bytes is window-sliced (the
    # 2026-11-29 hard-cap law — see the class comment). Slices slide with
    # step = cap − overlap so the strategy's own overlap semantics survive
    # inside a sliced blob; boundaries adjust forward to UTF-8 characters.
    CAP_FACTOR = 2

    def paragraph_chunks(text, target_bytes, overlap_bytes)
        spans = paragraph_spans(text)
        return [] if spans.empty?

        spans = slice_oversized_spans(text, spans, target_bytes, overlap_bytes)

        chunks = []
        # start_idx: the index the next chunk STARTS at (carried tail); i:
        # the next paragraph not yet covered by any chunk.
        i = 0
        start_idx = 0
        while i < spans.size
          j = i
          size = spans[start_idx...i].sum { |s, e| e - s }
          has_carry = start_idx < i
          loop do
            para_size = spans[j][1] - spans[j][0]
            # A paragraph longer than the target stands alone — but only
            # when nothing is carried (after a carry, at least one NEW
            # paragraph joins the chunk: no duplicate standalone emission).
            break unless size.zero? || size + para_size <= target_bytes || (j == i && has_carry)

            size += para_size
            j += 1
            break if j >= spans.size
          end
          chunks << span_chunk(text, spans, start_idx, j - 1)

          # Overlap: re-carry trailing paragraphs of the emitted chunk while
          # they fit in overlap_bytes. carry_start tracks the FIRST carried
          # paragraph; the default is no carry (overlap 0, or the last
          # paragraph alone exceeds the overlap budget) — the next chunk
          # then starts at the first uncovered paragraph.
          carry_start = j
          last = j - 1
          last_size = spans[last][1] - spans[last][0]
          if overlap_bytes > 0 && last_size <= overlap_bytes
            carry_start = last
            carry_size = last_size
            while carry_start > start_idx
              k = carry_start - 1
              break unless carry_size + (spans[k][1] - spans[k][0]) <= overlap_bytes

              carry_size += spans[k][1] - spans[k][0]
              carry_start = k
            end
          end
          i = j
          start_idx = carry_start
        end
        chunks
      end

      # The hard cap's expansion: any span over CAP_FACTOR × target becomes
      # cap-sized window slices (byte ranges into the SAME text — L1 verbatim
      # holds; the sub-spans are just shorter "paragraphs" to the accumulator).
      def slice_oversized_spans(text, spans, target_bytes, overlap_bytes)
        cap = CAP_FACTOR * target_bytes
        step = cap - overlap_bytes
        raise Error, "overlap_bytes (#{overlap_bytes}) must be < the cap (#{cap})" unless step.positive?

        spans.flat_map do |s, e|
          next [[s, e]] if e - s <= cap

          sliced = []
          start = s
          while start < e
            stop = char_boundary(text, [start + cap, e].min, e)
            sliced << [start, stop]
            break if stop >= e

            # step > 0 and char_boundary only move forward, so this always
            # advances; with overlap the next slice starts BEFORE the last
            # stop (the intended overlap), never past it (no byte gap: L1).
            start = char_boundary(text, start + step, e)
          end
          sliced
        end
      end

      def span_chunk(text, spans, first, last)
        byte_start = spans[first][0]
        byte_end = spans[last][1]
        Chunk.new(byte_start: byte_start, byte_end: byte_end, text: text.byteslice(byte_start, byte_end - byte_start))
      end

      def window_chunks(text, target_bytes, overlap_bytes)
        step = target_bytes - overlap_bytes
        raise Error, "overlap_bytes (#{overlap_bytes}) must be < target_bytes (#{target_bytes})" if step <= 0

        size = text.bytesize
        chunks = []
        start = 0
        while start < size
          # Slide with step = target − overlap; both edges adjust FORWARD to
          # the next UTF-8 character boundary (a chunk boundary never splits
          # a multibyte character — L1-bytes). ASCII inputs adjust by zero,
          # keeping byte-identical boundaries to the char chunker.
          stop = char_boundary(text, [start + target_bytes, size].min, size)
          chunks << Chunk.new(byte_start: start, byte_end: stop, text: text.byteslice(start, stop - start))
          # A window reaching the end of the text ends the slide — a later
          # start would only re-emit a suffix the last window already covers.
          break if stop >= size

          start = char_boundary(text, start + step, size)
        end
        chunks
      end

      # The next character boundary at or after byte offset `off` (a
      # continuation byte 10xxxxxx means the offset sits INSIDE a character).
      def char_boundary(text, off, size)
        off += 1 while off < size && text.getbyte(off).between?(0x80, 0xBF)
        off
      end
    end
  end
end
