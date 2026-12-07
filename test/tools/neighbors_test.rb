# frozen_string_literal: true

require_relative "../support/tool_rig"

# neighbors — bounded-radius cycle-safe neighborhood (Q3's shape).
class NeighborsTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../design/I05-tool-surface/artifacts/fixtures/neighbors.md", __dir__)

  def setup
    mint
    @k1 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                      text: "the center claim")
    @k2 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 2,
                                      text: "the parent claim")
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: @k1,
                                    parent_claim_id: @k2, position: 1)
    @tool = build_tool("neighbors")
  end

  def test_bounded_cycle_safe_walk
    # wire K2 back to K1 — a cycle the walk must survive
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: @k2,
                                    parent_claim_id: @k1, position: 1)
    lines = execute_tool(@tool, node: "K1").split("\n")
    assert lines.any? { |l| l.include?("K2") }
    assert lines.any? { |l| l.include?("derivation") || l.include?("claim") }
  end

  def test_type_and_direction_filters
    lines = execute_tool(@tool, node: "K1", types: ["supports"]).split("\n")
    refute lines.any? { |l| l.include?("K2") }, "a supports-only filter sees no derivation parent"
  end

  def test_unknown_node_refusal_byte_matched
    assert_refusal("neighbors", "unknown-node", slots: {id: "K77"}, planted: ["K77"]) do
      execute_tool(@tool, node: "K77")
    end
  end

  # The ENTRY 2 evidence preview: the cited range's CANONICAL snapshot bytes
  # (read through the ONE canonical read at render time) — the record is the
  # range + the reading, so the preview pulls the bytes.
  def test_evidence_preview_renders_the_cited_ranges_snapshot_bytes
    snapshot = "the evidence preview slices the canonical snapshot bytes at render time"
    source = mint_source(snapshot: snapshot)
    byte_start = snapshot.index("slices")
    byte_end = byte_start + "slices the canonical".bytesize
    evidence_id = conn[:evidence].insert(
      user_id: @user_id, quest_id: @quest_id, source_id: source[:id],
      snapshot_byte_count: snapshot.bytesize,
      byte_start: byte_start, byte_end: byte_end, reading: "the reading"
    )
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id,
                                 evidence_id: evidence_id, relation: "supports",
                                 claim_id: @k1, position: 1)
    lines = execute_tool(@tool, node: "K1", types: ["supports"]).split("\n")
    preview = lines.find { |l| l.include?("evidence") }
    assert_includes preview, "E1 slices the canonical",
                    "the first 48 chars of the cited range's slice"
  end
end
