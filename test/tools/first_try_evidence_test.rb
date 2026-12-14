# frozen_string_literal: true

require_relative "../support/tool_rig"

# I60 first-try-tools — AC5: the independence protocol accepts the natural
# shapes and refuses the wrong ones by the ACTUAL defect (INDEPENDENCE-OF-
# INVALID over three located defects — the renamed class, R3), `supports`
# accepts the bare alias, the canonical declares independence ONCE, and
# `source_list` renders the declared cell. Each clause its own case; each
# refusal byte-matched with its slots.
class FirstTryEvidenceTest < Minitest::Test
  # the fused dedup probe runs beside the harness transaction (nfields for nil)
  non_transactional! "the dedup probe runs beside the harness transaction (nfields/cmd_tuples for nil)"

  include ToolRig

  SNAPSHOT = "fixture snapshot bytes for anchoring the natural-shape citations"

  def setup
    mint
    @tool = build_tool("evidence_add")
    @cited = mint_source(snapshot: SNAPSHOT, added_at: Time.at(1_700_000_000))
    mint_receipts(@cited, [[0, SNAPSHOT.bytesize]])
    @other = mint_source(snapshot: "the OTHER source's snapshot bytes", added_at: Time.at(1_700_000_100))
    claim(1, "wired claim")
    claim(2, "second claim")
  end

  def claim(seq, text = "claim #{seq}")
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq, text: text)
  end

  def source_row(source)
    conn[:sources].where(id: source[:id]).first
  end

  # ── the bare alias in supports (§3.5: 32 FUSED-SHAPE failures) ──────

  def test_a_bare_alias_in_supports_wires_and_carries_the_coercion_note
    answer = execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                          supports: "K1")
    assert_includes answer, "E1 created on C1 supports K1"
    assert_includes answer, "coerced supports:string→array",
                   "the existing coercion note names the rewrite"
    assert_equal 1, conn[:evidence_edges].where(quest_id: @quest_id).count
  end

  def test_a_bare_claim_urn_in_supports_wires_the_same_way
    urn = conn[:claims].where(quest_id: @quest_id, quest_seq: 2).first.fetch(:urn)
    answer = execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                          supports: urn)
    assert_includes answer, "supports K2"
    assert_includes answer, "coerced supports:string→array"
  end

  def test_a_non_ref_string_in_supports_still_refuses_fused_shape
    assert_refusal("evidence_add", "fused-shape", slots: {}) do
      execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                   supports: "not a ref")
    end
    assert_empty conn[:evidence].where(quest_id: @quest_id), "a refusal creates nothing"
  end

  # ── the one-argument independence form (D8) ─────────────────────────

  def test_the_one_argument_form_declares_on_the_cited_source_row
    answer = execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                          independence: "derives-from:C2")
    assert_includes answer, "E1 created on C1"
    row = source_row(@cited)
    assert_equal "derives-from", row[:independence_kind]
    assert_equal conn[:sources].where(id: @other[:id]).first.fetch(:id), row[:independence_of],
                 "independence_of is the REFERENCED source's id (C2 = the other staged source)"
    assert_equal "model", row[:independence_set_by]
  end

  def test_a_disagreeing_explicit_independence_of_refuses_independence_of_invalid
    assert_refusal("evidence_add", "independence-of-invalid",
                   slots: {src: "C1",
                           defect: "the call names two different sources (`C2` inside independence, " \
                                   "`C3` in independence_of) — pass one"}) do
      execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                   independence: "derives-from:C2", independence_of: "C3")
    end
    assert_equal "unknown", source_row(@cited)[:independence_kind],
                 "a refusal writes nothing (the row keeps its undeclared default)"
  end

  # ── the three located defects (R3: ONE class, one %{defect} slot) ───

  def test_independence_of_naming_the_cited_source_refuses_with_the_actual_defect
    assert_refusal("evidence_add", "independence-of-invalid",
                   slots: {src: "C1",
                           defect: "`C1` names the cited source itself — independence_of is the OTHER source"},
                   planted: ["C1"]) do
      execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                   independence: "derives-from", independence_of: "C1")
    end
  end

  def test_independence_of_naming_an_evidence_id_refuses_the_same_class
    execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                 independence: "derives-from:C2")
    assert_refusal("evidence_add", "independence-of-invalid",
                   slots: {src: "C1",
                           defect: "`E1` is an evidence id — independence_of names a SOURCE by its " \
                                   "C-id or kb:src: urn (E1 cites C1)"},
                   planted: ["`E1` is an evidence id", "(E1 cites C1)"]) do
      execute_tool(@tool, src: "C1", byte_start: 12, byte_end: 18, reading: "r2",
                   independence: "same-sphere", independence_of: "E1")
    end
  end

  def test_independence_of_naming_an_unstaged_source_refuses_the_same_class
    assert_refusal("evidence_add", "independence-of-invalid",
                   slots: {src: "C1",
                           defect: "`C99` is not a source staged in this quest — source_list shows " \
                                   "the staged corpus"}) do
      execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                   independence: "derives-from", independence_of: "C99")
    end
  end

  def test_unknown_source_is_never_raised_for_independence_of
    %w[E1 C99].each do |ref|
      produced = assert_raises(Kquest::Engine::Error) do
        execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                     independence: "derives-from", independence_of: ref)
      end
      refute_equal "UNKNOWN-SOURCE", produced.error_class,
                   "independence_of is validated under INDEPENDENCE-OF-INVALID alone (R3)"
      assert_equal Kquest::Tools::Texts.error_class("evidence_add", "independence-of-invalid"),
                   produced.error_class
    end
  end

  # ── the inherit path: the declaration is written ONCE ───────────────

  def test_a_second_call_without_independence_arguments_leaves_the_row
    execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                 independence: "derives-from:C2")
    execute_tool(@tool, src: "C1", byte_start: 12, byte_end: 18, reading: "r2")
    row = source_row(@cited)
    assert_equal "derives-from", row[:independence_kind], "an omitted independence never clobbers"
    assert_equal conn[:sources].where(id: @other[:id]).first.fetch(:id), row[:independence_of]
  end

  def test_source_list_renders_the_declared_cell
    execute_tool(@tool, src: "C1", byte_start: 0, byte_end: 6, reading: "r",
                 independence: "derives-from:C2")
    listing = Sync { build_tool("source_list").execute }
    assert_includes listing, " independence=derives-from→C2",
                    "the declared source's line names what it derives from (D8)"
  end

  def test_the_fixture_carries_the_one_argument_canonical
    canonicals = Kquest::Tools::Texts.canonical_calls("evidence_add")
    assert canonicals.any? { |c| c.include?('"derives-from:C7"') },
           "the canonical declares independence ONCE (a third canonical JSON, §S1.3)"
  end
end

Minitest.after_run { puts "FIRST_TRY_EVIDENCE_OK" }
