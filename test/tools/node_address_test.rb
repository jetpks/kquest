# frozen_string_literal: true

require_relative "../support/tool_rig"
require "kernel/sync"

# The node-address seam (BACKLOG H10 / I14 G5): ONE composer (`find_node!`)
# whose id slot is NEVER empty — a blank/missing ref renders the frozen
# composed locate — the E-id shape is taught before the seam, and
# frontier_close's raise site (which had NO frozen section) now lands its
# byte-identical seventh copy of unknown-node. Through the REAL harness
# the audit rows carry the WORD-CLASS.
class NodeAddressTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @k1 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                              seq: 1, text: "the center claim")
    @k2 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                              seq: 2, text: "the parent claim")
    @node_get = build_tool("node_get")
    @claim_set = build_tool("claim_set")
    @edge_add = build_tool("edge_add")
    @frontier_add = build_tool("frontier_add")
    @frontier_close = build_tool("frontier_close")
  end

  def harness_invoke(tool, audit_name, **args)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                              config: Kquest::Engine.config(conn))
    Sync { harness.invoke(tool, audit_name: audit_name, **args) }
  end

  # The id slot of an unknown-node refusal, extracted from the frozen line
  # shape (REFUSAL: UNKNOWN-NODE: <id> does not exist) — the never-empty law.
  def id_slot_of(message)
    message[/\AREFUSAL: UNKNOWN-NODE: (.*) does not exist/, 1]
  end

  # (1) the E-id shape is LISTED, never resolved: E90 teaches the resume
  # route past the asked ordinal; E1 (and E0) teach the bare listing.
  def test_e_ordinal_refuses_with_the_listing_route
    assert_refusal("node_get", "evidence-id",
                   slots: {id: "E90", route: '{"label":"evidence","after":"E89"}'},
                   planted: ["E90", '{"label":"evidence","after":"E89"}']) do
      execute_tool(@node_get, node: "E90")
    end
    assert_refusal("node_get", "evidence-id",
                   slots: {id: "E1", route: '{"label":"evidence"}'},
                   planted: ["E1", '{"label":"evidence"}']) do
      execute_tool(@node_get, node: "E1")
    end
    assert_refusal("node_get", "evidence-id",
                   slots: {id: "E0", route: '{"label":"evidence"}'},
                   planted: ["E0"]) do
      execute_tool(@node_get, node: "E0")
    end
  end

  # (2) frontier_close's unwired unknown-node now lands its OWN frozen
  # copy (the KeyError → raw path is dead).
  def test_frontier_close_unknown_node_from_its_own_copy
    produced = assert_refusal("frontier_close", "unknown-node",
                              slots: {id: "K99"}, planted: ["K99"]) do
      execute_tool(@frontier_close, claim: "K99")
    end
    assert_equal "UNKNOWN-NODE", produced.error_class
    refute_includes produced.message, "%{", "the frozen line renders, never a template residue"
  end

  # (3) the BLANK refs render the frozen composed locate for their param —
  # the id slot is never empty.
  #
  # frontier_add's own case moved with I48: `claim=` is OPTIONAL now, so the
  # live audit row #6's shape (the whole call wrapped as a `fields:` JSON
  # string) no longer names a claim AT ALL — it names no anchor. The teaching
  # line for that shape is `no-anchor`, which names the three anchors and the
  # top-level form; the composed locate still owns the BLANK claim
  # (`claim: ""`), proved right below.
  def test_blank_refs_render_the_composed_locate
    anchors = assert_refusal("frontier_add", "no-anchor",
                             slots: {aliases: "claim=<K-alias>, parent=<Q-alias>, " \
                                             "chapter_position=<N>"},
                             planted: ["claim=<K-alias>", "parent=<Q-alias>",
                                       "chapter_position=<N>"]) do
      execute_tool(@frontier_add,
                   fields: "{\"claim\":\"K87\",\"need\":\"x\",\"relevance\":4,\"uncertainty\":3}")
    end
    refute_equal "", anchors.message

    produced = assert_refusal("frontier_add", "unknown-node",
                              slots: {id: "(no claim in the call — pass the claim alias " \
                                      "at the top level, e.g. claim:\"K<n>\", " \
                                      "never nested under fields:)"},
                              planted: ["never nested under fields:"]) do
      execute_tool(@frontier_add, claim: "", chapter_position: 1, need: "x",
                    uncertainty: 3, relevance: 4)
    end
    refute_equal "", id_slot_of(produced.message)

    [["node_get", @node_get, {}], ["claim_set", @claim_set, {}],
     ["edge_add", @edge_add, {from: "K1"}]].each do |tool_name, tool, args|
      produced = assert_refusal(tool_name, "unknown-node",
                                slots: {id: "(no #{tool_name == "edge_add" ? "to" : "node"} " \
                                        "in the call — pass the claim alias at the top " \
                                        "level, e.g. #{tool_name == "edge_add" ? "to" : "node"}:" \
                                        "\"K<n>\", never nested under fields:)"},
                                planted: ["never nested under fields:"]) do
        execute_tool(tool, **args)
      end
      refute_equal "", id_slot_of(produced.message)
    end
  end

  # (4) the SEVEN unknown-node copies are byte-identical.
  def test_seven_unknown_node_copies_are_byte_identical
    lines = %w[node_get neighbors paths claim_set edge_add frontier_add frontier_close]
              .map { |tool| frozen_refusal(tool, "unknown-node") }
    assert_equal 7, lines.size
    assert_equal 1, lines.uniq.size, "the seven copies are byte-identical"
  end

  # (5) non-blank unknowns still render their id.
  def test_non_blank_unknowns_still_render_their_id
    produced = assert_refusal("node_get", "unknown-node", slots: {id: "K7"},
                              planted: ["K7"]) do
      execute_tool(@node_get, node: "K7")
    end
    assert_equal "K7", id_slot_of(produced.message)
    produced = assert_refusal("frontier_close", "unknown-node", slots: {id: "K99"},
                              planted: ["K99"]) do
      execute_tool(@frontier_close, claim: "K99")
    end
    assert_equal "K99", id_slot_of(produced.message)
  end

  # (6) through the REAL harness the two classes land as WORD-CLASS audit
  # rows — never a raw :: class.
  def test_real_harness_lands_word_class_audit_rows
    outcome = harness_invoke(@frontier_close, "frontier_close", claim: "K99")
    assert_includes outcome[:error], "UNKNOWN-NODE"
    audit = conn[:tool_calls].where(session_id: @session[:id], tool: "frontier_close")
                             .order(:seq).last
    assert_equal "UNKNOWN-NODE", audit[:error_class]
    refute_includes audit[:error_class], "::"

    outcome = harness_invoke(@node_get, "node_get", node: "E90")
    assert_includes outcome[:error], "EVIDENCE-ID"
    audit = conn[:tool_calls].where(session_id: @session[:id], tool: "node_get")
                             .order(:seq).last
    assert_equal "EVIDENCE-ID", audit[:error_class]
    refute_includes audit[:error_class], "::"
  end
end
