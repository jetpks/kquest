# frozen_string_literal: true

require_relative "../support/tool_rig"

# I60 first-try-tools — AC9: the reads the repair sessions reach for.
# `node_get` reads ONE evidence by its E-ordinal (the render's JSON key set
# is the law — the fixture keeps its ONE frozen answer block, §G11(6));
# the EVIDENCE-ID refusal narrows to an ordinal that matches NO evidence of
# this quest; `source_read`'s two chunk refusals carry the source's REAL
# chunk ids (D14 — the ids are in hand at refusal time).
class FirstTryReadsTest < Minitest::Test
  include ToolRig

  SNAPSHOT = "fixture snapshot bytes for the reads the repair sessions reach for"

  def setup
    mint
    @source = mint_source(snapshot: SNAPSHOT)
    mint_chunks(@source, [[0, 20], [20, 40], [40, 60]])
    mint_receipts(@source, [[0, 6]])
    @claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                         text: "the anchored claim")
    @evidence_id = conn[:evidence].insert(
      user_id: @user_id, quest_id: @quest_id, source_id: @source[:id],
      snapshot_byte_count: SNAPSHOT.bytesize,
      byte_start: 0, byte_end: 6, reading: "the reading", created_at: Sequel.lit("clock_timestamp()")
    )
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: @evidence_id,
                                 relation: "supports", claim_id: @claim, position: 1)
    @tool = build_tool("node_get")
  end

  def test_node_get_reads_one_evidence_by_its_ordinal
    out = execute_tool(@tool, node: "E1")
    rendered = JSON.parse(out)
    assert_equal %w[alias bytes edges independence label reading source title urn],
                 rendered.keys.sort,
                 "the E-id render's JSON keys (§S1.7; the fixture keeps its ONE frozen answer block)"
    assert_equal "E1", rendered["alias"]
    assert_equal "evidence", rendered["label"]
    assert_equal "C1", rendered["source"]
    assert_equal @source[:urn], rendered["urn"]
    assert_equal "Fixture source", rendered["title"]
    assert_equal [0, 6], rendered["bytes"]
    assert_equal "the reading", rendered["reading"]
  end

  def test_an_e_ordinal_matching_no_evidence_refuses_evidence_id
    assert_refusal("node_get", "evidence-id",
                   slots: {id: "E99"},
                   planted: ["is not an evidence of this quest",
                             "ONE evidence by its E-ordinal"]) do
      execute_tool(@tool, node: "E99")
    end
  end

  # ── source_read: the refusals carry REAL chunk ids (D14) ────────────

  def hard_read_tool
    conn[:engine_config].where(key: "engine.read_slice_cap_chars")
                        .update(value: 10, mode: "hard")
    build_tool("source_read", config: Kquest::Engine.config(conn))
  end

  def first_chunks_cell
    conn[:chunks].where(source_id: @source[:id]).order(:ordinal).limit(3)
                 .map { |c| "#{c[:id]} (bytes [#{c[:byte_start]},#{c[:byte_end]}))" }
                 .join(", ")
  end

  def test_non_sliced_read_carries_two_real_chunk_ids
    tool = hard_read_tool
    produced = assert_refusal("source_read", "non-sliced-read",
                              slots: {src: @source[:urn], cap_seg: "cap 10 chars/read",
                                      first_chunks: first_chunks_cell}) do
      execute_tool(tool, src: "C1")
    end
    chunk = conn[:chunks].where(source_id: @source[:id]).order(:ordinal).first
    assert_includes produced.message, "#{chunk[:id]} (bytes [0,20))",
                    "the refusal carries a REAL chunk id with its byte range (D14)"
    assert_includes produced.message, "(bytes [20,40))", "two real chunk ids carried"
    conn[:engine_config].where(key: "engine.read_slice_cap_chars").delete
  end

  def test_mismatched_chunk_owner_carries_a_real_chunk_id
    produced = assert_refusal("source_read", "mismatched-chunk-owner",
                              slots: {id: "chunk 0", count: "(3 chunks)", src: @source[:urn],
                                      owner: Kquest::Tools::SourceRead::NO_CHUNK_ROW_LOCATE,
                                      first_chunks: first_chunks_cell}) do
      execute_tool(build_tool("source_read"), src: "C1", chunk: "0")
    end
    first = conn[:chunks].where(source_id: @source[:id]).order(:ordinal).first
    second = conn[:chunks].where(source_id: @source[:id]).order(:ordinal).offset(1).first
    assert_includes produced.message, "#{first[:id]} (bytes [0,20))"
    assert_includes produced.message, "#{second[:id]} (bytes [20,40))",
                    "up to three real chunk ids, comma-joined"
  end
end

Minitest.after_run { puts "FIRST_TRY_READS_OK" }
