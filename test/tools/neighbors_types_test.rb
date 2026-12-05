# frozen_string_literal: true

require_relative "../support/tool_rig"
require "kernel/sync"

# The relation filter's boundary law (BACKLOG H4 / I14 G2): `types` is an
# Array, NON-empty, a subset of the three edge relations — `[]` is a shape
# error, never "all" — and the live derive-only filter walks. Every
# refusal byte-matches the frozen types-invalid line; through the REAL
# harness the audit row carries the WORD-CLASS.
class NeighborsTypesTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @k1 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                              seq: 1, text: "center claim")
    @k2 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                              seq: 2, text: "parent claim text here")
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: @k1,
                                    parent_claim_id: @k2, position: 1)
    @source = mint_source(snapshot: "the supports passage bytes\n")
    @evidence = conn[:evidence].insert(
      user_id: @user_id, quest_id: @quest_id, source_id: @source[:id],
      snapshot_byte_count: @source[:text].bytesize, byte_start: 0,
      byte_end: @source[:text].bytesize, reading: "the supported reading"
    )
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id,
                                 evidence_id: @evidence, claim_id: @k1,
                                 relation: "supports", position: 1)
    @tool = build_tool("neighbors")
  end

  def harness_invoke(**args)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                              config: Kquest::Engine.config(conn))
    Sync { harness.invoke(@tool, audit_name: "neighbors", **args) }
  end

  # (1) `[]` is a shape error, not "all" — the frozen line with the
  # value's inspect.
  def test_empty_types_refuse_as_a_shape_error
    assert_refusal("neighbors", "types-invalid", slots: {types: "[]"}, planted: ["[]"]) do
      execute_tool(@tool, node: "K1", types: [])
    end
  end

  # (2) an unknown member refuses with the given value's inspect.
  def test_unknown_member_refuses
    assert_refusal("neighbors", "types-invalid",
                   slots: {types: '["supports", "bogus"]'},
                   planted: ["bogus"]) do
      execute_tool(@tool, node: "K1", types: ["supports", "bogus"])
    end
  end

  # (3) a String is not an Array — refused, never silently wrapped.
  def test_string_types_refuse
    assert_refusal("neighbors", "types-invalid",
                   slots: {types: "\"supports\""},
                   planted: ["supports"]) do
      execute_tool(@tool, node: "K1", types: "supports")
    end
  end

  # (4) THE LIVE SHAPE: a derive-only filter is LEGAL and the walk
  # succeeds — the derivation parent is listed, never a raw
  # PG::SyntaxError from a built `IN ()`.
  def test_derive_only_walk_succeeds_lists_the_derivation_parent
    answer = execute_tool(@tool, node: "K1", types: ["derives_from"])
    assert_includes answer, "K2", "the derivation parent is in the hood"
    refute_includes answer, "E1", "the evidence edge is filtered out"
  end

  # (5) types: nil keeps the every-edge default as today.
  def test_nil_types_lists_every_edge_type
    answer = execute_tool(@tool, node: "K1")
    assert_includes answer, "K2", "the derivation edge"
    assert_includes answer, "E1", "the evidence edge"
  end

  # (6) through the REAL harness: the shape error lands in-band with the
  # WORD-CLASS audit row; the derive-only call is a non-error answer.
  def test_real_harness_types_invalid_and_derive_only
    outcome = harness_invoke(node: "K1", types: [])
    assert_equal Kquest::Tools::Texts.refusal("neighbors", "types-invalid", types: "[]"),
                 outcome[:error]
    audit = conn[:tool_calls].where(session_id: @session[:id], tool: "neighbors")
                             .order(:seq).last
    assert_equal "TYPES-INVALID", audit[:error_class]
    refute_includes audit[:error_class], "::"

    outcome = harness_invoke(node: "K1", types: ["derives_from"])
    refute outcome.is_a?(Hash) && outcome.key?(:error),
           "the derive-only walk succeeds in-band"
    assert_includes outcome, "K2"
  end
end
