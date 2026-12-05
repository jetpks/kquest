# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/mock_embeddings_server"

# The serve-receipts law (chunk-substrate §6, carried through the ENTRY 2
# chunk-parcel flip): every successful source_read/source_grep/retrieve
# call leaves exactly the law's rows with byte-precise ranges against a
# MULTIBYTE snapshot fixture; quest/session stamps correct; every refusal
# class and empty serve of the three tools leaves ZERO rows. Receipts are
# byte ranges (never chunk ids): each range byte-slices the canonical
# snapshot exactly.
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
    @chunks = mint_chunks(@source, line_cuts(SNAPSHOT))
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def receipts = conn[:serve_receipts].where(user_id: @user_id).order(:byte_start).all

  # One chunk per line ([start, end) half-open byte cuts).
  def line_cuts(snapshot)
    pos = 0
    snapshot.lines.map do |line|
      cut = [pos, pos + line.bytesize]
      pos += line.bytesize
      cut
    end
  end

  def chunk_id(i) = @chunks[i].to_s

  # The law's own byte-precision probe: the range byte-slices the canonical
  # snapshot to exactly [start, end).
  def assert_range_slices(range)
    assert_equal SNAPSHOT.bytes[range[:byte_start]...range[:byte_end]].pack("C*").force_encoding(Encoding::UTF_8),
                 SNAPSHOT.byteslice(range[:byte_start], range[:byte_end] - range[:byte_start]),
                 "the receipt range byte-slices the canonical snapshot"
  end

  # ── source_read ──────────────────────────────────────────────────────

  def test_source_read_leaves_one_receipt_per_rendered_chunk
    text = execute_tool(build_tool("source_read"), src: "C1", chunk: chunk_id(1), limit: 2)
    assert_includes text, "Zürich straße im Brinson pass."
    rows = receipts
    assert_equal 2, rows.size, "ONE receipt per rendered chunk"
    rows.zip(SNAPSHOT.lines[1, 2]).each do |row, line|
      assert_equal @source[:id], row[:source_id]
      assert_equal @session.fetch(:quest_id), row[:quest_id], "quest-scoped to the SESSION's quest"
      assert_equal @session.fetch(:id), row[:session_id]
      assert_equal @user_id, row[:user_id]
      assert_equal line.bytesize, row[:byte_end] - row[:byte_start]
      assert_range_slices(row)
    end
  end

  def test_source_read_records_the_truncated_prefix_in_advisory_cap_mode
    big = "ｘ" * 9000 # a MULTIBYTE fill: 3 bytes per char, 27_000 bytes
    big_source = mint_source(snapshot: big) # C2
    chunk_id = mint_chunks(big_source, [[0, big.bytesize]]).first.to_s
    conn[:engine_config].where(key: "engine.read_slice_cap_chars").update(mode: "advisory")
    text = execute_tool(build_tool("source_read", config: Kquest::Engine.config(conn)), src: "C2")
    assert_includes text, Kquest::Tools::Texts.cap_note(n: 8000, last_id: chunk_id)
    rows = receipts
    assert_equal 1, rows.size
    # The truncated prefix actually rendered: the 8000-char cut lands inside
    # the chunk's text (the parcel header is not snapshot bytes) — the
    # receipt stops at that prefix's last rendered BYTE (I02 ruling 1).
    header = "chunk #{chunk_id} src=C2 bytes [0,#{big.bytesize})\n"
    assert_equal [0, (8000 - header.length) * 3],
                 [rows.first[:byte_start], rows.first[:byte_end]]
  end

  def test_source_read_hard_cap_refusal_writes_nothing
    big = "x" * 9000
    big_source = mint_source(snapshot: big) # C2
    mint_chunks(big_source, [[0, big.bytesize]])
    # The seeds carry this config row (8000/hard) and the rollback keeps it
    # present — the mint must tolerate it (source_read_test's insert_conflict
    # form; the upsert is value-identical to the seeded row).
    conn[:engine_config].insert_conflict(constraint: :engine_config_pkey).insert(
      key: "engine.read_slice_cap_chars", value: 8000, mode: "hard",
      provenance: "test-minted hard line"
    )
    assert_raises(Kquest::Engine::Error) do
      execute_tool(build_tool("source_read", config: Kquest::Engine.config(conn)), src: "C2")
    end
    assert_empty receipts, "hard-cap refusal → no receipt"
  end

  def test_source_read_refusal_classes_write_nothing
    assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_read"), src: "C99") }
    assert_raises(Kquest::Engine::Error) do
      execute_tool(build_tool("source_read"), src: "C1", chunk: SecureRandom.uuid)
    end
    # The unchunked leg rides the door's rescue domain (I07): with no
    # strategy rows the single inline construction attempt fails, the seam
    # re-queries empty, and the frozen terminal fallback fires — still with
    # ZERO receipts (refusal-creates-nothing).
    mint_source(snapshot: "unchunked\n") # C2
    without_chunk_strategies do
      assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_read"), src: "C2") }
    end
    assert_empty receipts, "refusal-creates-nothing (unknown-source + mismatched-chunk-owner + unchunked-source)"
  end

  # The I02 remedy regression, carried to the chunk surface: `limit` is a
  # bare integer (no minimum), so limit: 0 is a schema-legal call the
  # pre-ENTRY tool answered successfully with "" — an empty served window.
  # Nothing was rendered, so NO receipt row may exist.
  def test_source_read_limit_zero_serves_nothing_and_writes_no_receipt
    assert_equal "", execute_tool(build_tool("source_read"), src: "C1", limit: 0),
                 "limit: 0 is the pre-ENTRY successful empty answer"
    assert_empty receipts, "empty served window writes NO receipt"
  end

  # ── source_grep ──────────────────────────────────────────────────────

  def test_source_grep_leaves_one_receipt_per_rendered_chunk
    text = execute_tool(build_tool("source_grep"), src: "C1", pattern: "Brinson", context: 1)
    assert_includes text, "Zürich straße im Brinson pass."
    rows = receipts
    # ONE match (line 1), context 1 → the merged window serves chunks 0..2 —
    # grep serves WHOLE chunks, full ranges.
    assert_equal 3, rows.size, "ONE receipt per rendered chunk"
    rows.each_with_index do |row, i|
      line = SNAPSHOT.lines[i]
      assert_equal [SNAPSHOT.lines[0...i].sum(&:bytesize),
                    SNAPSHOT.lines[0...i].sum(&:bytesize) + line.bytesize],
                   [row[:byte_start], row[:byte_end]]
      assert_range_slices(row)
    end
  end

  def test_source_grep_zero_matches_and_refusals_write_nothing
    assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_grep"), src: "C99", pattern: "x") }
    assert_raises(Kquest::Engine::Error) { execute_tool(build_tool("source_grep"), src: "C1", pattern: " ") }
    execute_tool(build_tool("source_grep"), src: "C1", pattern: "no-such-pattern-anywhere")
    assert_empty receipts, "refusals and a zero-match answer serve no bytes"
  end

  # ── retrieve ─────────────────────────────────────────────────────────

  def test_retrieve_writes_preview_ranges_only_for_chunk_hits
    @mock = MockEmbeddingsServer.new.start
    mock_registry_config(@mock)
    # A FRESH source with exactly ONE whole-snapshot chunk — the 80-char
    # preview is a STRICT byte prefix (the setup's line chunks are dropped:
    # their Brinson line would join the hit set).
    conn[:chunks].where(source_id: @source[:id]).delete
    source = mint_source(snapshot: SNAPSHOT)
    strategy = PipelineFixtures.mint_strategy(conn)
    head_lines = SNAPSHOT # 95 chars / 121 bytes — the 80-char preview is a STRICT prefix
    chunk1 = conn[:chunks].insert(
      source_id: source[:id], user_id: @user_id, strategy_id: strategy, ordinal: 1,
      text: head_lines, byte_start: 0,
      byte_end: head_lines.bytesize,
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
      embedded_text: head_lines[0, 20], job_id: job
    )

    hits = execute_tool(build_tool("retrieve"), query: "Brinson", kinds: ["chunk"])
    assert_includes hits, "[chunk]", "the hit surfaces with its kind"
    rows = receipts
    assert_equal 1, rows.size, "ONE receipt per chunk hit"
    row = rows.first
    assert_equal source[:id], row[:source_id]
    preview = head_lines[0, 80]
    assert_equal 0, row[:byte_start]
    assert_equal preview.bytesize, row[:byte_end],
                 "the receipt covers the PREVIEW's byte range only"
    assert_operator row[:byte_end], :<, head_lines.bytesize,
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
