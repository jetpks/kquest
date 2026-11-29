# frozen_string_literal: true

require_relative "texts_test"

# source_read — CHUNK-PARCEL reads; the hard-mode cap refusal; the fetch
# handle (`chunk`) opens the window; every parcel carries its absolute byte
# range (the cite handle).
class SourceReadTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../design/I05-tool-surface/artifacts/fixtures/source_read.md", __dir__)

  CHUNKS = 12

  def setup
    mint
    # 12 chunkable lines; each chunk is one line's byte span
    lines = (1..CHUNKS).map { |i| "chunk line #{i} of the fixture snapshot with Brinson content" }
    @snapshot = lines.join("\n") + "\n"
    @source = mint_source(snapshot: @snapshot)
    @chunks = mint_chunks(@source, chunk_cuts(@snapshot))
    @tool = build_tool("source_read")
  end

  # One chunk per line, in snapshot order ([start, end) half-open cuts).
  def chunk_cuts(snapshot)
    pos = 0
    snapshot.lines.map do |line|
      cut = [pos, pos + line.bytesize]
      pos += line.bytesize
      cut
    end
  end

  def chunk_id(i) = @chunks[i].to_s

  def test_window_of_chunks_renders_parcels_with_absolute_coordinates
    text = execute_tool(@tool, src: "C1", chunk: chunk_id(1), limit: 2)
    lines = @snapshot.lines
    expected =
      "chunk #{chunk_id(1)} bytes [#{chunk_start(1)},#{chunk_end(1)})\n" \
      "#{lines[1].chomp}\n\n" \
      "chunk #{chunk_id(2)} bytes [#{chunk_start(2)},#{chunk_end(2)})\n" \
      "#{lines[2].chomp}"
    assert_equal expected, text, "parcels join with exactly one blank line"
  end

  def chunk_start(i) = @snapshot.lines[0...i].sum(&:bytesize)

  def chunk_end(i) = chunk_start(i) + @snapshot.lines[i].bytesize

  def test_omitted_chunk_reads_from_the_first_parcel
    text = execute_tool(@tool, src: "C1", limit: 1)
    assert text.start_with?("chunk #{chunk_id(0)} bytes [0,")
  end

  def test_default_limit_is_5_chunks_and_truncates_silently_at_the_last_chunk
    text = execute_tool(@tool, src: "C1") # limit defaults to 5
    assert_equal 5, text.scan(/^chunk \h{8}-\h{4}/).size, "the default window is 5 chunks"
    full = execute_tool(@tool, src: "C1", chunk: chunk_id(CHUNKS - 3), limit: 5)
    assert_equal 3, full.scan(/^chunk \h{8}-\h{4}/).size, "the window truncates at the source's last chunk"
  end

  def test_window_beyond_eof_refusal_byte_matched
    absent = SecureRandom.uuid
    assert_refusal("source_read", "window-beyond-eof",
                   slots: {id: "chunk #{absent}",
                           count: "(#{CHUNKS} chunks)",
                           src: @source[:urn]},
                   planted: ["is not a chunk of"]) do
      execute_tool(@tool, src: "C1", chunk: absent)
    end
  end

  def test_unchunked_source_refusal_byte_matched
    mint_source(snapshot: "no chunk rows for this one\n") # C2
    assert_refusal("source_read", "unchunked-source", slots: {src: Kquest::Queries.resolve_source(
      conn, user_id: @user_id, quest_id: @quest_id, ref: "C2"
    )[:urn]}, planted: ["no chunk parcels yet"]) do
      execute_tool(@tool, src: "C2")
    end
  end

  def test_non_sliced_read_refusal_byte_matched_hard_mode
    big = "x" * 9000
    big_source = mint_source(snapshot: big) # C2
    mint_chunks(big_source, [[0, big.bytesize]]) # one huge chunk
    conn[:engine_config].insert(key: "engine.read_slice_cap_chars", value: 8000, mode: "hard",
                                provenance: "test-minted hard line (I05 DR-04 ruling A)")
    cfg = Kquest::Engine.config(conn)
    tool = build_tool("source_read", config: cfg)
    assert_refusal("source_read", "non-sliced-read",
                   slots: {src: big_source[:urn], cap_seg: "cap 8000 chars/read"},
                   planted: [big_source[:urn]]) do
      execute_tool(tool, src: "C2")
    end
  end

  def test_advisory_mode_truncates_with_the_cap_continuation_note
    big = "x" * 9000
    big_source = mint_source(snapshot: big) # C2
    chunk = mint_chunks(big_source, [[0, big.bytesize]]).first
    conn[:engine_config].where(key: "engine.read_slice_cap_chars").update(mode: "advisory")
    cfg = Kquest::Engine.config(conn)
    tool = build_tool("source_read", config: cfg)
    text = execute_tool(tool, src: "C2")
    assert_includes text, Kquest::Tools::Texts.cap_note(n: 8000, last_id: chunk.to_s),
                    "last_id = the last served chunk id"
    assert text.start_with?("chunk #{chunk} bytes [0,#{big.bytesize})\n"),
           "the truncated answer still renders the parcel header"
  end

  def test_unknown_source_refusal_byte_matched
    assert_refusal("source_read", "unknown-source", slots: {src: "C99"}, planted: ["C99"]) do
      execute_tool(@tool, src: "C99")
    end
  end

  def test_limit_zero_serves_the_pre_entry_empty_answer
    assert_equal "", execute_tool(@tool, src: "C1", limit: 0),
                 "limit < 1 is the pre-ENTRY successful empty answer"
    assert_equal "", execute_tool(@tool, src: "C1", limit: -3)
  end

  # The C9 shakedown (2026-11-28): the canonical read retags + scrubs — the
  # tool serves text, never an encoding error.
  def test_binary_tagged_snapshots_read_as_utf8_never_an_encoding_error
    binary_snapshot = String.new("chunk one \xC2\xB7 the middot page\nchunk two plain\n",
                                 encoding: Encoding::ASCII_8BIT)
    minted = mint_source(snapshot: binary_snapshot) # C2
    line1 = binary_snapshot.lines.first.bytesize
    mint_chunks(minted, [[0, line1], [line1, binary_snapshot.bytesize]])
    text = execute_tool(@tool, src: "C2", limit: 1)
    assert_includes text, String.new("chunk one \xC2\xB7 the middot page", encoding: Encoding::UTF_8)
  end
end
