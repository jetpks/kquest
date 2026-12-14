# frozen_string_literal: true

require_relative "../support/tool_rig"

# I60 first-try-tools — AC6: TERMINAL-SHAPE names the actual defect, and the
# shorthand terminal is coerced at EVERY terminal site (claim_add's top-level
# basis, claim_set's fields, an evidence_add fused entry); the three typed
# terminals stay three. One validate_terminal! exists (ClaimSet carries no
# copy).
class FirstTryClaimAddTest < Minitest::Test
  # the fused-entry leg runs the dedup probe beside the harness transaction
  # (the nfields/cmd_tuples-for-nil law — the corroboration rig's)
  non_transactional! "the fused dedup probe runs beside the harness transaction (nfields/cmd_tuples for nil)"

  include ToolRig

  def setup
    mint
  end

  # ── the defect naming (the finding §3.6: the refusal recited the shape
  #    and never said the type is unknown — 48 % recovery) ─────────────

  def test_an_invented_type_is_named_by_name
    tool = build_tool("claim_add")
    produced = assert_refusal("claim_add", "terminal-shape",
                              slots: {defect: "type `primary-implementation` is not a terminal type — " \
                                              "one of definitional-mathematical | primary-empirical | residual-uncertainty"},
                              planted: ["primary-implementation"]) do
      execute_tool(tool, text: "a claim", terminal: {"type" => "primary-implementation", "basis" => "the repo"})
    end
    assert_includes produced.message,
                    "type `primary-implementation` is not a terminal type — one of definitional-mathematical | primary-empirical | residual-uncertainty"
    assert_empty conn[:claims].where(quest_id: @quest_id), "a refusal creates nothing"
  end

  def test_a_terminal_without_a_type_is_named
    tool = build_tool("claim_add")
    assert_refusal("claim_add", "terminal-shape",
                   slots: {defect: "terminal carries no type — one of definitional-mathematical | " \
                                   "primary-empirical | residual-uncertainty"}) do
      execute_tool(tool, text: "a claim", terminal: {basis: "only a basis"})
    end
  end

  def test_a_non_object_terminal_is_named
    tool = build_tool("claim_add")
    assert_refusal("claim_add", "terminal-shape",
                   slots: {defect: "terminal must be an object {\"type\":T,\"basis\":\"…\"}"}) do
      execute_tool(tool, text: "a claim", terminal: 42)
    end
  end

  # ── the shorthand coercion (the natural shape — finding §3.6) ───────

  def test_the_shorthand_terminal_with_a_top_level_basis_lands
    tool = build_tool("claim_add")
    answer = execute_tool(tool, text: "the study's finding",
                          terminal: "primary-empirical", basis: "the study's own data")
    row = conn[:claims].where(quest_id: @quest_id).first
    refute_nil row, "the shorthand lands"
    assert_equal "primary-empirical", row[:terminal_type]
    assert_equal "the study's own data", row[:terminal_basis]
    assert_includes answer, "coerced terminal:string→object",
                    "the coercion note names the rewrite (§S1.4)"
  end

  def test_the_shorthand_without_any_basis_refuses_naming_the_blank_basis
    tool = build_tool("claim_add")
    assert_refusal("claim_add", "terminal-shape",
                   slots: {defect: "type `primary-empirical` needs a non-blank basis (what warrants it)"}) do
      execute_tool(tool, text: "a claim", terminal: "primary-empirical")
    end
    assert_empty conn[:claims].where(quest_id: @quest_id)
  end

  def test_an_unknown_shorthand_type_is_named_even_without_a_basis
    tool = build_tool("claim_add")
    assert_refusal("claim_add", "terminal-shape",
                   slots: {defect: "type `primary-implementation` is not a terminal type — " \
                                   "one of definitional-mathematical | primary-empirical | residual-uncertainty"}) do
      execute_tool(tool, text: "a claim", terminal: "primary-implementation")
    end
  end

  # ── claim_set: the same coercion, the basis beside terminal ─────────

  def test_the_shorthand_lands_through_claim_set_fields
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                        text: "to be terminated")
    _ = claim
    tool = build_tool("claim_set")
    answer = execute_tool(tool, node: "K1", fields: {terminal: "residual-uncertainty", basis: "x"})
    row = conn[:claims].where(quest_id: @quest_id, quest_seq: 1).first
    assert_equal "residual-uncertainty", row[:terminal_type]
    assert_equal "x", row[:terminal_basis]
    assert_includes answer, "coerced terminal:string→object"
  end

  def test_a_bare_object_terminal_through_claim_set_stays_the_landed_path
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                text: "to be terminated")
    tool = build_tool("claim_set")
    execute_tool(tool, node: "K1", fields: {"terminal" => {"type" => "primary-empirical", "basis" => "b"}})
    row = conn[:claims].where(quest_id: @quest_id, quest_seq: 1).first
    assert_equal "primary-empirical", row[:terminal_type]
  end

  # ── a fused evidence_add entry: the same coercion inside the entry ──

  def test_the_shorthand_lands_through_a_fused_entry
    source = mint_source(snapshot: "fixture snapshot bytes for the fused entry")
    mint_receipts(source, [[0, 6]])
    tool = build_tool("evidence_add")
    answer = execute_tool(tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                          supports_new: [{"text" => "the fused finding",
                                          "terminal" => "primary-empirical", "basis" => "the data"}])
    row = conn[:claims].where(quest_id: @quest_id).first
    refute_nil row
    assert_equal "primary-empirical", row[:terminal_type]
    assert_equal "the data", row[:terminal_basis]
    assert_includes answer, "coerced terminal:string→object"
  end

  # ── ONE validate_terminal! (ClaimSet carries no copy) ───────────────

  def test_one_validate_terminal_exists
    owner = Kquest::Tools::ClaimSet.instance_method(:validate_terminal!).owner
    assert_equal Kquest::Tools::CreationCommon, owner,
                 "ClaimSet's private copy is deleted (D9)"
    location = Kquest::Tools::ClaimSet.instance_method(:validate_terminal!).source_location.first
    assert_includes location, "creation_common.rb"
  end

  def test_the_three_typed_terminals_stay_three
    assert_equal %w[definitional-mathematical primary-empirical residual-uncertainty],
                 Kquest::Tools::CreationCommon::TERMINAL_TYPES,
                 "BRIEF §3: the three typed terminals stay three (no fourth)"
  end
end

Minitest.after_run { puts "FIRST_TRY_CLAIM_ADD_OK" }
