# frozen_string_literal: true

require_relative "texts_test"
require_relative "../support/mock_embeddings_server"

# The serve-receipts law (chunk-substrate §6): every successful
# source_read/source_grep/retrieve call leaves exactly the law's rows with
# byte-precise ranges against a MULTIBYTE snapshot fixture; quest/session
# stamps correct; every refusal class of the three tools leaves ZERO rows.
# Receipts are byte ranges (never chunk ids): each range byte-slices the
# canonical snapshot exactly.
class ServeReceiptsTest < Minitest::Test
  include ToolRig

  # Multibyte snapshot: byte offsets and char offsets disagree from line 1 —
  # a receipt range is BYTE-precise only if it byte-slices these lines.
  SNAPSHOT = "café naïve résumé.\n" \
             "Zürich straße im Brinson pass.\n" \
             "Ω-measure μ metros.\n" \
             "日本語の段落です。\n" \
             "the tail line.\n"

  def setup
    mint
    @source = mint_source(snapshot: SNAPSHOT) # C1
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def receipts = conn[:serve_receipts].where(user_id: @user_id).order(:byte_start).all

  # The law's own byte-precision probe: the range byte-slices the canonical
  # snapshot to exactly [start, end).
  def assert_range_slices(range)
    assert_equal SNAPSHOT.byteslice(range[:byte_start], range[:byte_end] - range[:byte_start]),
                 SNAPSHOT.bytes[range[:byte_start]...range[:byte_end]].pack("C*").force_encoding(Encoding::UTF_8),
                 "the receipt range byte-slices the canonical snapshot"
  end

  # ── source_read ──────────────────────────────────────────────────────

  def test_source_read_leaves_one_receipt_covering_the_served_lines_span
    text = execute_tool(build_tool("source_read"), src: "C1", offset: 2, limit: 2)
    assert_includes text, "Zürich straße im Brinson pass."
    rows = receipts
    assert_equal 1, rows.size, "ONE receipt per successful call"
    row = rows.first
    assert_equal @source[:id], row[:source_id]
    assert_equal @session.fetch(:quest_id), row[:quest_id], "quest-scoped to the SESSION's quest"
    assert_equal @session.fetch(:id), row[:session_id]
    assert_equal @user_id, row[:user_id]
    assert_range_slices(byte_start: row[:byte_start], byte_end: row[:byte_end])
    # Lines 2–3: from line 2's first byte through line 3's terminator.
    line1, line2, line3 = SNAPSHOT.lines[0, 3].map(&:bytesize)
    assert_equal line1, row[:byte_start]
    assert_equal line1 + line2 + line3, row[:byte_end]
  end

  def test_source_read_records_the_truncated_subrange_in_advisory_cap_mode
    big = "x" * 9000 # one unterminated line, no multibyte needed here
    mint_source(snapshot: big) # C2
    conn[:engine_config].where(key: "engine.read_slice_cap_chars").update(mode: "advisory")
    text = execute_tool(build_tool("source_read", config: Kquest::Engine.config(conn)), src: "C2")
    assert_includes text, Kquest::Tools::Texts.cap_note(n: 8000, last_id: "L60")
    rows = receipts
    assert_equal 1, rows.size
    # The truncated subrange actually rendered: [0, 8000) — byte-precise,
    # never past the last rendered byte.
    assert_equal [0, 8000], [rows.first[:byte_start], rows.first[:byte_end]]
  end

  def test_source_read_hard_cap_refusal_writes_nothing
    mint_source(snapshot: "x" * 9000) # C2
    conn[:engine_config].insert(key: "engine.read_slice_cap_chars", value: 8000, mode: "hard",
                                provenance: "test-minted hard line")
    assert_raises(Kquest::Engine::Error) do
      execute_tool(build_tool("source_read", config: Kquest::Engine.config(conn)), src: "C2")
    end
    assert_empty receipts, "hard-cap refusal → no receipt"
  end

  def test_source_read_refusal_classes_write_nothing
    assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_read"), src: "C99") }
    assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_read"), src: "C1", offset: 5000) }
    assert_empty receipts, "refusal-creates-nothing (unknown-source + offset-beyond-eof)"
  end

  # The I02 remedy regression: `limit` is a bare integer (no minimum), so
  # limit: 0 is a schema-legal call the pre-ENTRY tool answered successfully
  # with "" — an empty served window. Nothing was rendered, so NO receipt
  # row may exist: at offset 1 the unguarded span index degraded to
  # spans[-1] (a receipt covering the ENTIRE snapshot — over-cover, the
  # rejected failure mode), and at offset ≥ 2 it produced a zero-width range
  # tripping ck_serve_receipts_offsets (turning the successful empty answer
  # into a constraint error). The empty answer itself is byte-identical to
  # pre-ENTRY behavior.
  def test_source_read_limit_zero_serves_nothing_and_writes_no_receipt
    assert_equal "", execute_tool(build_tool("source_read"), src: "C1", offset: 1, limit: 0),
                 "limit: 0 at offset 1 is the pre-ENTRY successful empty answer"
    assert_empty receipts, "empty served window at offset 1 writes NO receipt (over-cover guard)"

    assert_equal "", execute_tool(build_tool("source_read"), src: "C1", offset: 3, limit: 0),
                 "limit: 0 at offset ≥ 2 is the pre-ENTRY successful empty answer"
    assert_empty receipts, "empty served window at offset ≥ 2 writes NO receipt (zero-width guard)"
  end

  # ── source_grep ──────────────────────────────────────────────────────

  def test_source_grep_leaves_one_receipt_per_contiguous_served_block
    text = execute_tool(build_tool("source_grep"), src: "C1", pattern: "Brinson", context: 1)
    assert_includes text, "2: Zürich straße im Brinson pass."
    rows = receipts
    assert_equal 1, rows.size, "the context block (lines 1–3) is ONE contiguous block"
    # Block spans line 1's first byte through line 3's terminator.
    line1, line2, line3 = SNAPSHOT.lines[0, 3].map(&:bytesize)
    assert_equal 0, rows.first[:byte_start]
    assert_equal line1 + line2 + line3, rows.first[:byte_end]
    assert_range_slices(byte_start: rows.first[:byte_start], byte_end: rows.first[:byte_end])
  end

  def test_source_grep_disjoint_blocks_leave_disjoint_receipts
    # Match on line 1 and line 4 with context 0 → two disjoint single-line
    # blocks (lines 1 and 4).
    text = execute_tool(build_tool("source_grep"), src: "C1", pattern: "résumé", context: 0)
    execute_tool(build_tool("source_grep"), src: "C1", pattern: "日本語", context: 0)
    rows = receipts
    assert_equal 2, rows.size, "ONE receipt per contiguous served block"
    sizes = SNAPSHOT.lines.map(&:bytesize)
    assert_equal [0, sizes[0]], [rows.first[:byte_start], rows.first[:byte_end]]
    assert_equal [sizes[0] + sizes[1] + sizes[2], sizes[0] + sizes[1] + sizes[2] + sizes[3]],
                 [rows.last[:byte_start], rows.last[:byte_end]]
  end

  def test_source_grep_refusals_and_empty_answers_write_nothing
    assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_grep"), src: "C99", pattern: "x") }
    assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_grep"), src: "C1", pattern: " ") }
    execute_tool(build_tool("source_grep"), src: "C1", pattern: "no-such-pattern-anywhere")
    assert_empty receipts, "refusals and a zero-match answer serve no bytes"
  end

  # ── retrieve ─────────────────────────────────────────────────────────

  def test_retrieve_writes_preview_ranges_only_for_chunk_hits
    @mock = MockEmbeddingsServer.new.start
    mock_registry_config(@mock)
    # The chunk rows sit on the multibyte snapshot at KNOWN byte offsets —
    # a 4-paragraph chunk whose 80-char preview is a STRICT byte prefix.
    strategy = PipelineFixtures.mint_strategy(conn)
    chunk_bytes = SNAPSHOT.lines.sum(&:bytesize)
    chunk1 = conn[:chunks].insert(
      source_id: @source[:id], user_id: @user_id, strategy_id: strategy, ordinal: 1,
      text: SNAPSHOT.byteslice(0, chunk_bytes), byte_start: 0,
      byte_end: chunk_bytes,
      snapshot_byte_count: SNAPSHOT.bytesize
    )
    vec = Array.new(384, 0.5)
    @mock.script([{type: :embeddings, vectors: [vec]}])
    job = PipelineFixtures.mint_embed_job(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], kind: "embed",
                                          model_id: PipelineFixtures::MINILM_MODEL_ID,
                                          target_kind: "chunk", idem_key: "embed:receipts:c1")
    conn[:emb_minilm_ab_384].insert(
      model_id: PipelineFixtures::MINILM_MODEL_ID, model_status: "active", user_id: @user_id,
      target_kind: "chunk", chunk_id: chunk1, embedding: "[#{vec.join(',')}]",
      embedded_text: SNAPSHOT.byteslice(0, chunk_bytes)[0, 20], job_id: job
    )

    hits = execute_tool(build_tool("retrieve"), query: "Brinson", kinds: ["chunk"])
    assert_includes hits, "[chunk]", "the hit surfaces with its kind"
    rows = receipts
    assert_equal 1, rows.size, "ONE receipt per chunk hit"
    row = rows.first
    assert_equal @source[:id], row[:source_id]
    preview = SNAPSHOT.byteslice(0, chunk_bytes)[0, 80]
    assert_equal 0, row[:byte_start]
    assert_equal preview.bytesize, row[:byte_end],
                 "the receipt covers the PREVIEW's byte range only"
    assert_operator row[:byte_end], :<, chunk_bytes,
                    "citing deeper requires a read — the receipt stops at the preview"
  end

  def test_retrieve_claim_and_need_hits_and_refusals_write_nothing
    @mock = MockEmbeddingsServer.new.start
    mock_registry_config(@mock)
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                        text: "a fixture claim", session_id: @session.fetch(:id))
    vec = Array.new(384, 0.5)
    @mock.script([{type: :embeddings, vectors: [vec]}])
    job = PipelineFixtures.mint_embed_job(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], kind: "embed",
                                          model_id: PipelineFixtures::MINILM_MODEL_ID,
                                          target_kind: "claim", idem_key: "embed:receipts:claim")
    conn[:emb_minilm_ab_384].insert(
      model_id: PipelineFixtures::MINILM_MODEL_ID, model_status: "active", user_id: @user_id,
      target_kind: "claim", claim_id: claim, embedding: "[#{vec.join(',')}]",
      embedded_text: "fixture", job_id: job
    )
    execute_tool(build_tool("retrieve"), query: "fixture claim", kinds: ["claim"])
    assert_empty receipts, "claim hits serve no source bytes"
    assert_raises(Kquest::Engine::Error) do
      execute_tool(build_tool("retrieve"), query: "q", model: "some-model")
    end
    assert_empty receipts, "model-name-refused → no receipt"
  end
end
