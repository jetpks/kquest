# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"

# evidence_add — evidence byte-range citation + the fused claims (the
# fixture IS the acceptance test; every refusal class a named byte-match
# test — AC3). The fused evidence form of the split creation union; the
# plain claim form lives in claim_add_test.rb.
class EvidenceAddTest < Minitest::Test
  # evidence_add — concurrent attach fibers each hold their own connection (nfields/cmd_tuples for nil)
  non_transactional! "concurrent attach fibers each hold their own connection (nfields/cmd_tuples for nil)"

  include ToolRig

  FIXTURE = File.expand_path("../../lib/kquest/tools/fixtures/evidence_add.md", __dir__)

  def setup
    mint
    @claims_text = "Momentum profits persist after controlling for market beta in the fixture literature."
  end

  # ── the evidence form (fused, the default) ──────────────────────────────

  def snapshot_text
    <<~TEXT
      line one of the fixture snapshot
      line two of the fixture snapshot
      line three of the fixture snapshot mentions Brinson
      line four of the fixture snapshot
      line five of the fixture snapshot
    TEXT
  end

  # A staged source whose whole snapshot was served to this quest (the
  # receipts the containment guard demands).
  def served_source(snapshot = snapshot_text)
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])
    source
  end

  def cited_range
    span = "line three of the fixture snapshot mentions Brinson"
    [snapshot_text.index(span), snapshot_text.index(span) + span.bytesize]
  end

  def test_fused_evidence_creates_evidence_claims_edges_atomically
    byte_start, byte_end = cited_range
    source = served_source
    tool = build_tool("evidence_add")
    answer = execute_tool(tool, src: "C1",
                          byte_start: byte_start, byte_end: byte_end,
                          reading: "the fixture snapshot's third line",
                          supports_new: [{"text" => @claims_text}])

    evidence = conn[:evidence].where(quest_id: @quest_id).first
    claim = conn[:claims].where(quest_id: @quest_id).first
    edge = conn[:evidence_edges].where(quest_id: @quest_id).first
    assert evidence
    assert_equal source[:id], evidence[:source_id]
    assert_equal byte_start, evidence[:byte_start]
    assert_equal byte_end, evidence[:byte_end]
    assert_equal snapshot_text.bytesize, evidence[:snapshot_byte_count]
    refute_includes conn[:evidence].columns, :span_text,
                    "the record is the range + the reading — NO text column"
    assert claim, "the fused form creates the claim"
    assert edge, "and the edge"
    assert_equal "supports", edge[:relation]
    assert_includes answer, "K1"
    assert_includes answer, "E1"
  end

  # The law's headline: the model cites by COPYING rendered coordinates —
  # it never reproduces the bytes. The stored row holds no text; the answer
  # carries no span.
  def test_success_without_reproducing_any_bytes
    byte_start, byte_end = cited_range
    served_source
    answer = execute_tool(build_tool("evidence_add"), src: "C1",
                          byte_start: byte_start, byte_end: byte_end, reading: "r")
    assert_match(/\AE\d+ created on C\d+\z/, answer.to_s)
    assert_equal 1, conn[:evidence].count
  end

  # ── range validity (invalid-range: ONE class, all failure modes) ────────

  def test_invalid_range_order_refusal_byte_matched
    source = mint_source(snapshot: snapshot_text)
    mint_receipts(source, [[0, snapshot_text.bytesize]])
    reversed = cited_range.reverse
    assert_refusal("evidence_add", "invalid-range",
                   slots: {bad: "byte range #{reversed[0]}..#{reversed[1]}",
                           bounds: "0..#{snapshot_text.bytesize} bytes",
                           src: source[:urn]},
                   planted: ["precede byte_end"]) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: reversed[0], byte_end: reversed[1], reading: "r")
    end
  end

  def test_invalid_range_bounds_refusal_byte_matched
    source = mint_source(snapshot: snapshot_text)
    mint_receipts(source, [[0, snapshot_text.bytesize]])
    assert_refusal("evidence_add", "invalid-range",
                   slots: {bad: "byte range 0..999999",
                           bounds: "0..#{snapshot_text.bytesize} bytes",
                           src: source[:urn]},
                   planted: [snapshot_text.bytesize.to_s]) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: 0, byte_end: 999_999, reading: "r")
    end
  end

  # A boundary that splits a multibyte character is mechanically invalid —
  # since the snapshot is valid UTF-8, the slice's validity IS the alignment.
  def test_invalid_range_multibyte_split_refusal
    snapshot = "café naïve résumé — 日本語の段落 — Zürich."
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])
    # cut inside the 2-byte 'é' (byte 4 is its second byte)
    assert_refusal("evidence_add", "invalid-range",
                   slots: {bad: "byte range 0..4",
                           bounds: "0..#{snapshot.bytesize} bytes",
                           src: source[:urn]},
                   planted: ["multibyte"]) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: 0, byte_end: 4, reading: "r")
    end
    assert_empty conn[:evidence].where(quest_id: @quest_id), "a refusal creates nothing"
  end

  def test_multibyte_aligned_ranges_ingest_cleanly
    snapshot = "café naïve résumé."
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])
    answer = execute_tool(build_tool("evidence_add"), src: "C1",
                          byte_start: 0, byte_end: "café".bytesize, reading: "r")
    assert_match(/E\d+ created on/, answer.to_s)
  end

  # ── receipt containment (unread-range) ──────────────────────────────

  def test_unread_range_refusal_without_any_receipt_names_nothing_yet
    source = mint_source(snapshot: snapshot_text)
    byte_start, byte_end = cited_range
    assert_refusal("evidence_add", "unread-range",
                   slots: {cited: "bytes #{byte_start}–#{byte_end}",
                           served: "served so far: nothing yet",
                           src: source[:urn]},
                   planted: ["never served to this quest"]) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: byte_start, byte_end: byte_end, reading: "r")
    end
  end

  def test_unread_range_refusal_names_the_nearest_served_range
    source = mint_source(snapshot: snapshot_text)
    byte_start, byte_end = cited_range # outside the served prefix
    mint_receipts(source, [[0, 40]])
    assert_refusal("evidence_add", "unread-range",
                   slots: {cited: "bytes #{byte_start}–#{byte_end}",
                           served: "served so far: 0–40",
                           src: source[:urn]},
                   planted: ["read first"]) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: byte_start, byte_end: byte_end, reading: "r")
    end
  end

  def test_two_reads_jointly_covering_one_range_ingest
    source = mint_source(snapshot: snapshot_text)
    byte_start, byte_end = cited_range
    mint_receipts(source, [[0, 40], [40, snapshot_text.bytesize]])
    answer = execute_tool(build_tool("evidence_add"), src: "C1",
                          byte_start: byte_start, byte_end: byte_end, reading: "r")
    assert_match(/E\d+ created on/, answer.to_s, "multi-receipt coverage is legal")
  end

  def test_receipts_from_another_session_of_the_same_quest_count
    source = mint_source(snapshot: snapshot_text)
    byte_start, byte_end = cited_range
    other_session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                  phase_id: @session.fetch(:phase_id))
    conn[:serve_receipts].insert(
      user_id: @user_id, quest_id: @quest_id, session_id: other_session,
      source_id: source[:id], byte_start: 0, byte_end: snapshot_text.bytesize
    )
    answer = execute_tool(build_tool("evidence_add"), src: "C1",
                          byte_start: byte_start, byte_end: byte_end, reading: "r")
    assert_match(/E\d+ created on/, answer.to_s)
  end

  def test_receipts_of_another_quest_never_cover
    source = mint_source(snapshot: snapshot_text)
    byte_start, byte_end = cited_range
    # a SECOND quest of the SAME user (the receipt FKs pin the user to both
    # the quest and the source — the guard's scoping is the quest, not the
    # user): its receipts never cover this quest's citations
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "another fixture quest",
                                       web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0)
    other_phase = conn[:phases].insert(user_id: @user_id, quest_id: other_quest, kind: "decompose")
    other_session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: other_quest,
                                                  phase_id: other_phase)
    conn[:serve_receipts].insert(
      user_id: @user_id, quest_id: other_quest, session_id: other_session,
      source_id: source[:id], byte_start: 0, byte_end: snapshot_text.bytesize
    )
    assert_raises(Kquest::Engine::Error) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: byte_start, byte_end: byte_end, reading: "r")
    end
    assert_empty conn[:evidence].where(quest_id: @quest_id)
  end

  # ── duplicates + the overlap note ────────────────────────────────────

  def test_duplicate_range_refuses_byte_matched_naming_the_e_alias
    byte_start, byte_end = cited_range
    served_source
    tool = build_tool("evidence_add")
    execute_tool(tool, src: "C1",
                 byte_start: byte_start, byte_end: byte_end,
                 reading: "r", supports_new: [{"text" => @claims_text}])

    assert_refusal("evidence_add", "duplicate-range",
                   slots: {located: "E1 on C1, bytes #{byte_start}–#{byte_end}"},
                   planted: ["E1", "C1"]) do
      execute_tool(tool, src: "C1",
                   byte_start: byte_start, byte_end: byte_end, reading: "r2")
    end
  end

  def test_overlapping_distinct_range_ingests_with_the_overlap_note
    byte_start, byte_end = cited_range
    source = served_source
    tool = build_tool("evidence_add")
    execute_tool(tool, src: "C1", byte_start: byte_start, byte_end: byte_end, reading: "r")

    # a distinct overlapping range (widened both sides)
    answer = execute_tool(tool, src: "C1",
                          byte_start: byte_start - 2, byte_end: byte_end + 2, reading: "a different reading")
    assert_includes answer,
                    Kquest::Tools::Texts.overlap_note("E1, bytes #{byte_start}–#{byte_end}"),
                    "the note names the lowest-E-ordinal intersecting row"
    assert_equal 2, conn[:evidence].where(quest_id: @quest_id).count
  end

  def test_exact_duplicate_still_refused_after_an_overlap_ingest
    byte_start, byte_end = cited_range
    served_source
    tool = build_tool("evidence_add")
    execute_tool(tool, src: "C1", byte_start: byte_start, byte_end: byte_end, reading: "r")
    execute_tool(tool, src: "C1", byte_start: byte_start - 2, byte_end: byte_end + 2, reading: "r2")

    assert_raises(Kquest::Engine::Error) do
      execute_tool(tool, src: "C1", byte_start: byte_start, byte_end: byte_end, reading: "r3")
    end
  end

  def test_refusal_creates_nothing_per_class
    source = mint_source(snapshot: snapshot_text)
    byte_start, byte_end = cited_range
    tool = build_tool("evidence_add")
    assert_raises(Kquest::Engine::Error) do
      execute_tool(tool, src: "C99", byte_start: byte_start, byte_end: byte_end, reading: "r")
    end
    assert_raises(Kquest::Engine::Error) do
      execute_tool(tool, src: "C1", byte_start: byte_start, byte_end: byte_end, reading: "r",
                   supports_new: "garbage")
    end
    assert_raises(Kquest::Engine::Error) do
      execute_tool(tool, src: "C1", byte_start: 0, byte_end: 999_999, reading: "r")
    end
    assert_raises(Kquest::Engine::Error) do
      execute_tool(tool, src: "C1", byte_start: byte_start, byte_end: byte_end, reading: "r")
    end
    assert_empty conn[:evidence].where(quest_id: @quest_id), "a refusal creates nothing — L1/L5/L6"
    assert_empty conn[:claims].where(quest_id: @quest_id)
    assert_empty conn[:evidence_edges].where(quest_id: @quest_id)
  end

  # The R-003 amendment (2026-11-28): agenda sources are citable corpus
  # members — citing a role-agenda source WORKS (role is provenance, never
  # a permission).
  def test_an_agenda_source_is_citable
    source = mint_source(snapshot: snapshot_text, role: "agenda")
    mint_receipts(source, [[0, snapshot_text.bytesize]])
    byte_start, byte_end = cited_range
    answer = execute_tool(build_tool("evidence_add"), src: "C1",
                          byte_start: byte_start, byte_end: byte_end, reading: "r")
    assert_match(/E\d+ created on C\d+/, answer)
    refute_nil conn[:evidence].order(:created_at).last
  end

  # The fused leg rides the claim-text byte cap (claim_add's frozen copy,
  # the terminal-shape borrow precedent): a passage-length fused claim blows
  # the canonical index the same way, and the refusal rolls back the whole
  # one-call write (evidence + claims + edges are atomic).
  def test_fused_claim_text_too_long_refuses_and_nothing_lands
    byte_start, byte_end = cited_range
    served_source
    cap = Kquest::Tools::CreationCommon::CLAIM_TEXT_BYTE_CAP
    assert_refusal("claim_add", "text-too-long", slots: {bytes: cap + 1}) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: byte_start, byte_end: byte_end,
                   reading: "r", supports_new: [{"text" => "x" * (cap + 1)}])
    end
    assert_equal 0, conn[:evidence].where(quest_id: @quest_id).count,
                 "the fused write is atomic — the evidence row rolls back with the refusal"
    assert_equal 0, conn[:claims].where(quest_id: @quest_id).count
    assert_equal 0, conn[:evidence_edges].where(quest_id: @quest_id).count
  end

  def test_fused_shape_refusal_on_garbage_supports_new
    byte_start, byte_end = cited_range
    served_source
    assert_refusal("evidence_add", "fused-shape", slots: {}) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: byte_start, byte_end: byte_end,
                   reading: "r", supports_new: "not-a-json-array")
    end
  end

  # The deleted union classes have no fixture section and no code path: a
  # stray unknown field on the evidence call is silently ignored (the
  # schema teaches), and the fused form creates the evidence.
  def test_stray_parameters_are_silently_ignored
    byte_start, byte_end = cited_range
    served_source
    answer = execute_tool(build_tool("evidence_add"), src: "C1", label: "evidence",
                          byte_start: byte_start, byte_end: byte_end,
                          reading: "r", text: "a stray claim field")
    assert_match(/E\d+ created on/, answer, "the strays never refuse")
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("evidence_add", "unknown-field") }
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("evidence_add", "span-beyond-snapshot") }
  end

  # ── I61 `section-drafts` (AC5): the container cannot mint claims ───────

  # Every recognised container spelling refuses with the ONE frozen text,
  # BEFORE the source lookup and before any write — no claim, no evidence,
  # no edge (R9/D13: one predicate in the one place src is parsed).
  def test_a_container_reference_refuses_container_not_evidence_before_any_write
    {
      "working:1.1" => "working:1.1",
      "Container: 2.1" => "Container: 2.1",
      "section_drafts/2.1/working" => "section_drafts/2.1/working",
      "WORKING" => "WORKING"
    }.each do |src, ref|
      assert_refusal("evidence_add", "container-not-evidence", slots: {ref: ref}) do
        execute_tool(build_tool("evidence_add"), src: src,
                     byte_start: 0, byte_end: 12, reading: "a reading",
                     supports_new: [{"text" => @claims_text}])
      end
    end
    assert_empty conn[:evidence].where(quest_id: @quest_id), "no evidence behind the refusals"
    assert_empty conn[:claims].where(quest_id: @quest_id), "no claim (the container cannot mint)"
    assert_empty conn[:evidence_edges].where(quest_id: @quest_id), "no edge"
  end

  # The reads keep their landed class: the container is diagnosed as an
  # unknown SOURCE there, never as a container (R9 — one door refuses, the
  # reads keep UNKNOWN-SOURCE).
  def test_source_read_keeps_unknown_source_for_a_container_reference
    assert_refusal("source_read", "unknown-source", slots: {src: "working:1.1"}) do
      execute_tool(build_tool("source_read"), src: "working:1.1", offset: 0, limit: 10)
    end
  end
end

Minitest.after_run { puts "CONTAINER_NOT_EVIDENCE_OK" }
