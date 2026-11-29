# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"

# L1 verbatim chunking, one named property per frozen law — BYTE coordinates
# (the chunk-substrate flip): every chunk is `text.bytes[byte_start...byte_end]`,
# a boundary never splits a multibyte character, and parameters are the
# chunk_strategies ROW's data, never code.
class ChunkerTest < Minitest::Test
  def chunk(text, **params)
    Kquest::Pipeline::Chunker.call(text, **params)
  end

  # L1-bytes, pinned: for every chunk the canonical byte read equals the
  # chunk's text exactly and the slice is valid UTF-8.
  def test_verbatim_byte_slices_with_exact_offsets
    text = "Alpha beta.\nGamma delta.\n"
    chunks = chunk(text, target_bytes: 12, overlap_bytes: 0, paragraph_aligned: true)
    chunks.each do |c|
      assert_equal c.text, text.byteslice(c.byte_start, c.byte_end - c.byte_start),
                   "L1: every chunk is text.bytes[byte_start...byte_end]"
      assert_equal c.text.bytesize, c.byte_end - c.byte_start, "coherence: bytesize == byte_end - byte_start"
      assert c.text.valid_encoding?, "the byte slice is valid UTF-8"
    end
  end

  def test_accumulation_and_over_target_paragraph_stands_alone
    text = "one\n" \
           "two\n" \
           "X#{'y' * 9}Z\n" \
           "three\n"
    chunks = chunk(text, target_bytes: 8, overlap_bytes: 0, paragraph_aligned: true)
    texts = chunks.map(&:text)
    # Accumulation toward the target: "one\ntwo\n" fits in 8 bytes.
    assert_includes texts, "one\ntwo\n"
    # A paragraph longer than the target but under the hard cap (2× target)
    # still stands ALONE (over-target legal).
    over = chunks.find { |c| c.text.include?("X#{'y' * 9}Z") }
    refute_nil over
    assert_equal "X#{'y' * 9}Z\n", over.text
    assert_operator over.text.bytesize, :>, 8
    assert_operator over.text.bytesize, :<=, 2 * 8
  end

  # The hard cap (the 2026-11-29 shakedown law): a span longer than
  # CAP_FACTOR × target is window-sliced at character boundaries — no
  # span-chunk exceeds the cap, coverage is lossless, and every slice is a
  # verbatim byte range. The live incident: a 10,801-byte unbroken
  # PDF-extracted line stood alone as ONE chunk and killed the source's
  # entire embed at the registry cap.
  def test_oversized_span_is_window_sliced_under_the_hard_cap
    mega = "Z#{'q' * 43}Z\n" # 46 bytes, one line; target 8 → cap 16
    text = "one\n" + mega + "three\n"
    chunks = chunk(text, target_bytes: 8, overlap_bytes: 0, paragraph_aligned: true)

    mega_chunks = chunks.select { |c| c.text.include?("q") }
    refute_empty mega_chunks
    mega_chunks.each do |c|
      assert_operator c.text.bytesize, :<=, 2 * 8, "no span-chunk exceeds the cap"
      assert_equal text.byteslice(c.byte_start, c.byte_end - c.byte_start), c.text, "L1 verbatim"
      assert c.text.valid_encoding?
    end
    # Lossless coverage of the sliced region: the slices concatenate to the
    # original span exactly (overlap 0 → adjacent).
    sliced = mega_chunks.sort_by(&:byte_start)
    assert_equal "Z#{'q' * 43}Z\n", sliced.map(&:text).join
    assert_equal mega, text.byteslice(sliced.first.byte_start,
                                      sliced.last.byte_end - sliced.first.byte_start)
    # The neighboring paragraphs still accumulate independently.
    assert_includes chunks.map(&:text), "one\n"
    assert_includes chunks.map(&:text), "three\n"
  end

  def test_oversized_span_slices_carry_overlap_when_configured
    text = "Z#{'q' * 43}Z\n" # 46 bytes; target 8, overlap 4 → cap 16, step 12
    chunks = chunk(text, target_bytes: 8, overlap_bytes: 4, paragraph_aligned: true)
    sliced = chunks.sort_by(&:byte_start)
    # Consecutive slices overlap by at least the step law: next.byte_start
    # < prev.byte_end (the 4-byte overlap), and every slice stays under cap.
    sliced.each_cons(2) do |prev, nxt|
      assert_operator nxt.byte_start, :<, prev.byte_end, "slices overlap (overlap_bytes honored inside a blob)"
      assert_operator nxt.byte_start, :>, prev.byte_start, "the slide always advances"
    end
    sliced.each do |c|
      assert_operator c.text.bytesize, :<=, 2 * 8
      assert_equal text.byteslice(c.byte_start, c.byte_end - c.byte_start), c.text
    end
    assert_equal text.bytesize, sliced.last.byte_end, "coverage reaches EOF"
  end

  def test_paragraph_overlap_carries_trailing_paragraphs
    text = "aaaa\nbbbb\ncccc\ndddd\n"
    chunks = chunk(text, target_bytes: 10, overlap_bytes: 5, paragraph_aligned: true)
    texts = chunks.map(&:text)
    # First chunk accumulates "aaaa\nbbbb\n" (10 ≤ 10); "cccc\n" would
    # exceed → emit, and the trailing "bbbb\n" (5 ≤ overlap 5) carries.
    assert_equal "aaaa\nbbbb\n", texts[0]
    assert_equal "bbbb\ncccc\n", texts[1]
    assert_equal "cccc\ndddd\n", texts[2]
    # Overlap is verbatim: the carried bytes equal the previous chunk's tail.
    assert_equal texts[0].bytes[-5..], texts[1].bytes[0, 5]
    assert_equal texts[1].bytes[-5..], texts[2].bytes[0, 5]
  end

  def test_non_aligned_window_slide
    text = "abcdefghij" * 2 # 20 bytes
    chunks = chunk(text, target_bytes: 8, overlap_bytes: 2, paragraph_aligned: false)
    # Windows of 8 sliding by (8-2)=6: [0,8) [6,14) [12,20)
    assert_equal [[0, 8], [6, 14], [12, 20]],
      chunks.map { |c| [c.byte_start, c.byte_end] }
    assert_equal "abcdefgh", chunks[0].text
    assert_equal "ghijabcd", chunks[1].text
    assert_equal "cdefghij", chunks[2].text
    # Every window verbatim; the slide is lossless (coverage reaches the end).
    chunks.each { |c| assert_equal text.byteslice(c.byte_start, c.byte_end - c.byte_start), c.text }
    assert_equal text.bytesize, chunks.last.byte_end
  end

  # ── the multibyte corpus (the flip's point: byte law, not char law) ──────

  MULTIBYTE = "café naïve résumé.\nZürich straße ?\nΩ-measure μ metros.\n" \
              "日本語の段落です。\nemoji \u{1F600} tail.\n"

  def test_multibyte_byte_slice_equality_coherence_and_no_split_characters
    chunks = chunk(MULTIBYTE, target_bytes: 24, overlap_bytes: 0, paragraph_aligned: false)
    chunks.each do |c|
      assert_equal c.text, MULTIBYTE.byteslice(c.byte_start, c.byte_end - c.byte_start),
                   "L1-bytes: the canonical UTF-8 read of the range equals the chunk text"
      assert_equal c.text.bytesize, c.byte_end - c.byte_start, "coherence"
      assert c.text.valid_encoding?, "a boundary never splits a multibyte character"
    end
    # The slide reaches EOF byte-exactly.
    assert_equal MULTIBYTE.bytesize, chunks.last.byte_end
  end

  def test_multibyte_paragraph_strategy_is_boundary_aligned_by_construction
    chunks = chunk(MULTIBYTE, target_bytes: 20, overlap_bytes: 6, paragraph_aligned: true)
    chunks.each do |c|
      assert_equal c.text, MULTIBYTE.byteslice(c.byte_start, c.byte_end - c.byte_start)
      assert_equal c.text.bytesize, c.byte_end - c.byte_start
      assert c.text.valid_encoding?
    end
    # Chunk boundaries sit at paragraph boundaries: every chunk's byte_start
    # is the byte offset where some snapshot paragraph starts.
    starts = MULTIBYTE.lines.each_with_object([0]) do |line, acc|
      acc << acc.last + line.bytesize
    end
    chunks.each do |c|
      assert_includes starts, c.byte_start, "chunk starts at a paragraph boundary"
    end
  end

  def test_multibyte_window_targets_are_denominated_in_bytes
    # One CJK paragraph: 12 chars, 36 bytes (3 bytes/char).
    text = "日本語の段落です。\n"
    chunks = chunk(text, target_bytes: 20, overlap_bytes: 0, paragraph_aligned: false)
    # 36 bytes / 20-byte windows → 2 chunks, each ≤ 20 bytes, boundaries on
    # characters (a char chunker with target 20 would need 1 char-window).
    assert_operator chunks.size, :>=, 2, "byte windows split a 36-byte CJK paragraph"
    chunks.each do |c|
      # The byte window respects character boundaries, so a window may
      # overshoot target_bytes by less than one character (≤ 3 bytes here).
      assert_operator c.text.bytesize, :<=, 20 + 3
      assert_operator c.text.bytesize, :>, 0
      assert c.text.valid_encoding?
      assert_equal text.byteslice(c.byte_start, c.byte_end - c.byte_start), c.text
    end
  end

  def test_window_slide_adjusts_forward_to_character_boundaries
    # "é" is 2 bytes: a 3-byte window at step 1 must never start on the
    # second byte of "é" — the slide adjusts to the next character boundary.
    text = "aé" * 6
    chunks = chunk(text, target_bytes: 3, overlap_bytes: 2, paragraph_aligned: false)
    bytes = text.bytes
    chunks.each do |c|
      # start byte is never a UTF-8 continuation byte (10xxxxxx)
      refute bytes[c.byte_start].between?(0x80, 0xBF), "chunk starts on a character boundary"
      assert_equal c.text, text.byteslice(c.byte_start, c.byte_end - c.byte_start)
      assert c.text.valid_encoding?
    end
  end
end
