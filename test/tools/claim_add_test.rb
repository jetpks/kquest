# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/mock_embeddings_server"

# claim_add — claim creation (the fixture IS the acceptance test; every
# refusal class a named byte-match test — AC3). The claim form of the split
# creation union; the fused evidence form lives in evidence_add_test.rb.
class ClaimAddTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../lib/kquest/tools/fixtures/claim_add.md", __dir__)

  def setup
    mint
    @claims_text = "Momentum profits persist after controlling for market beta in the fixture literature."
  end

  def test_claim_creation_mints_alias_urn_and_embed_job
    tool = build_tool("claim_add")
    answer = execute_tool(tool, text: @claims_text)
    claim = conn[:claims].where(quest_id: @quest_id).first

    assert claim
    assert_equal 1, claim[:quest_seq]
    assert_match(/\AK1 created/, answer)
    assert_match(/\Akb:claim:[1-9A-HJ-NP-Za-km-z]{10}\z/, claim[:urn])
    job = conn[:embed_jobs].where(quest_id: @quest_id, kind: "embed", target_kind: "claim").first
    refute_nil job, "a successful claim creation mints the quest-level idem-keyed claim embed job"
    assert_equal "embed:#{Kquest::Tools::DEFAULT_CONFIG.fetch('tools.claim_embedding_model')}:claim:quest:#{@quest_id}",
                 job[:idem_key]
  end

  def test_claim_created_satisfying_nothing_carries_the_frozen_notes
    tool = build_tool("claim_add")
    answer = execute_tool(tool, text: @claims_text)
    assert_includes answer, Kquest::Tools::Texts.bare_note
    assert_includes answer, Kquest::Tools::Texts.unreferenced_note
  end

  def test_typed_claim_carries_the_bare_note_never_the_unreferenced_one_absent
    tool = build_tool("claim_add")
    answer = execute_tool(tool, text: @claims_text,
                          terminal: {"type" => "primary-empirical", "basis" => "the fixture corpus"})
    refute_includes answer, Kquest::Tools::Texts.bare_note
    assert_includes answer, Kquest::Tools::Texts.unreferenced_note
  end

  def test_duplicate_label_refuses_byte_matched
    tool = build_tool("claim_add")
    execute_tool(tool, text: @claims_text)

    assert_refusal("claim_add", "duplicate-label", slots: {existing: "K1"}, planted: ["K1"]) do
      execute_tool(tool, text: @claims_text)
    end
    assert_equal 1, conn[:claims].where(quest_id: @quest_id).count, "a refusal creates nothing"
  end

  # I60 D9: the refusal names the ACTUAL defect (an unknown type BY NAME)
  def test_terminal_shape_refusal
    tool = build_tool("claim_add")
    assert_refusal("claim_add", "terminal-shape",
                   slots: {defect: "type `vibes` is not a terminal type — one of " \
                                   "definitional-mathematical | primary-empirical | residual-uncertainty"}) do
      execute_tool(tool, text: @claims_text, terminal: {"type" => "vibes", "basis" => "x"})
    end
  end

  # The claim-text byte cap (the 2026-11-29 live crash: a passage-length
  # claim text blew PG::ProgramLimitExceeded on uq_claims_quest_canonical —
  # index row 2752 > btree v4 max 2704 — a raw PG error in the transcript
  # instead of a teaching refusal). The cap is BYTES (the index bound is
  # bytes; char counts lie under multibyte) and fires BEFORE the dedup probe
  # (a passage wastes a wire call on the embed probe).
  def test_text_too_long_refusal_byte_matched
    tool = build_tool("claim_add")
    cap = Kquest::Tools::CreationCommon::CLAIM_TEXT_BYTE_CAP
    assert_refusal("claim_add", "text-too-long", slots: {bytes: cap + 1}) do
      execute_tool(tool, text: "x" * (cap + 1))
    end
    assert_equal 0, conn[:claims].where(quest_id: @quest_id).count, "a refusal creates nothing"
    assert_equal 0, conn[:embed_jobs].where(quest_id: @quest_id).count,
                 "the cap fires before the dedup probe and the embed-job mint — nothing is spent"
  end

  def test_at_cap_claim_text_creates_cleanly
    tool = build_tool("claim_add")
    cap = Kquest::Tools::CreationCommon::CLAIM_TEXT_BYTE_CAP
    answer = execute_tool(tool, text: "x" * cap)
    claim = conn[:claims].where(quest_id: @quest_id).first
    assert claim, "an at-cap claim text is a legal atomic statement — the cap is a passage guard, not a content limit"
    assert_equal cap, claim[:text].bytesize
    assert_match(/\AK1 created/, answer)
  end

  # The union's refusal classes die with the label discriminator: the
  # parameters that caused them are absent from the schema, so the call is
  # unrepresentable — a stray parameter (the old label key, a claim-side
  # supports_new, an unknown field) is SILENTLY IGNORED, never refused.
  def test_stray_parameters_are_silently_ignored
    tool = build_tool("claim_add")
    answer = execute_tool(tool, text: @claims_text,
                          label: "claim", basis: "stray",
                          supports_new: [{"text" => "a fused claim"}])
    assert_match(/\AK1 created/, answer, "the stray parameters never refuse")
    assert_equal 1, conn[:claims].where(quest_id: @quest_id).count
    assert_nil conn[:claims].where(quest_id: @quest_id).first[:terminal_type],
               "the stray supports_new created nothing fused"
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("claim_add", "unknown-field") }
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("claim_add", "fused-direction") }
  end

  # ── the dedup candidate check (I03 family d at the tool) ────────────────

  def test_exact_leg_blind_to_near_duplicates_near_leg_surfaces_the_note
    mock = MockEmbeddingsServer.new.start
    cfg = mock_registry_config(mock)
    mock.script([{type: :embeddings, vectors: [Array.new(384) { |i| (i % 97) / 97.0 * 0.9 + 0.01 }]}])

    # the existing claim + its vector (the near-dup family member)
    existing = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                           text: "Net-of-cost momentum persists modestly once the cost assumptions are applied.")
    mock.script([{type: :embeddings, vectors: [Array.new(384) { |i| (i % 97) / 97.0 * 0.9 + 0.01 }]}])
    mint_claim_vector(existing, Array.new(384) { |i| (i % 97) / 97.0 * 0.9 + 0.01 })

    tool = build_tool("claim_add", config: cfg)
    answer = execute_tool(tool,
                          text: "Net-of-cost momentum persists modestly once the cost assumptions are used here.")

    assert_includes answer, Kquest::Tools::Texts.dedup_candidates_note("K1 (near_dup, cosine 1.0)"),
                    "near-dups NEVER refuse — the frozen note surfaces them"
    assert_equal 2, conn[:claims].where(quest_id: @quest_id).count
  ensure
    mock&.stop
  end

  def test_stringified_terminal_is_coerced_stored_parsed_and_taught
    tool = build_tool("claim_add")
    answer = execute_tool(tool, text: @claims_text,
                          terminal: "{\"type\":\"primary-empirical\",\"basis\":\"the fixture corpus\"}")
    claim = conn[:claims].where(quest_id: @quest_id).first
    assert_equal "primary-empirical", claim[:terminal_type], "the PARSED value is stored (write-back)"
    assert_equal "the fixture corpus", claim[:terminal_basis]
    assert_includes answer, Kquest::Tools::Texts.coercion_note("terminal:string→object")
  end
end
