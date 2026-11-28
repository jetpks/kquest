# frozen_string_literal: true

require_relative "texts_test"

# evidence_add — evidence span anchoring + the fused claims (the fixture IS
# the acceptance test; every refusal class a named byte-match test — AC3).
# The fused evidence form of the split creation union; the plain claim form
# lives in claim_add_test.rb.
class EvidenceAddTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../design/I05-tool-surface/artifacts/fixtures/evidence_add.md", __dir__)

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

  def source_with_span(span)
    snapshot = snapshot_text
    refute_nil snapshot.index(span), "test span must be byte-present"
    mint_source(snapshot: snapshot)
  end

  def test_fused_evidence_creates_evidence_claims_edges_atomically
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    answer = execute_tool(tool, src: "C1",
                          span: "line three of the fixture snapshot mentions Brinson",
                          reading: "the fixture snapshot's third line",
                          supports_new: [{"text" => @claims_text}])

    evidence = conn[:evidence].where(quest_id: @quest_id).first
    claim = conn[:claims].where(quest_id: @quest_id).first
    edge = conn[:evidence_edges].where(quest_id: @quest_id).first
    assert evidence
    assert_equal source[:id], evidence[:source_id]
    assert_equal "line three of the fixture snapshot mentions Brinson".length,
                 evidence[:span_end] - evidence[:span_start]
    assert claim, "the fused form creates the claim"
    assert edge, "and the edge"
    assert_equal "supports", edge[:relation]
    assert_includes answer, "K1"
    assert_includes answer, "E1"
  end

  def test_duplicate_span_refuses_byte_matched
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    execute_tool(tool, src: "C1",
                 span: "line three of the fixture snapshot mentions Brinson",
                 reading: "r", supports_new: [{"text" => @claims_text}])

    assert_refusal("evidence_add", "duplicate-span", slots: {located: "E1 on C1"}, planted: ["E1", "C1"]) do
      execute_tool(tool, src: "C1",
                   span: "line three of the fixture snapshot mentions Brinson",
                   reading: "r2")
    end
  end

  def test_unanchored_span_refusal_locates_fragments_and_junction
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    # a re-flowed span (the §3.8 defect): joined across the line junction
    reflowed = "fixture snapshot line three of the fixture snapshot mentions"
    produced = assert_refusal("evidence_add", "unanchored-span",
                              slots: {fragments: refergent_fragments(reflowed, source),
                                      junction: refergent_junction(reflowed, source),
                                      src_seg: "blob of #{source[:urn]}"},
                              planted: [source[:urn]]) do
      execute_tool(tool, src: "C1", span: reflowed, reading: "r")
    end
    _ = produced
  end

  # The locating algorithm's own output (the nearest whitespace-normalized
  # fragments + the line junction), recomputed here so the byte-match is
  # against the frozen line WITH the tool's located slots.
  def refergent_fragments(span, source)
    frag1 = span.gsub(/\s+/, " ")[0, 40].to_s.strip
    frag2 = span.gsub(/\s+/, " ")[-40, 40].to_s.strip
    "nearest fragments: \"#{frag1}\" | \"#{frag2}\""
  end

  def refergent_junction(_span, _source)
    "lines 1–2"
  end

  def test_span_beyond_snapshot_refusal_names_actual_length
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    assert_refusal("evidence_add", "span-beyond-snapshot",
                   slots: {offsets: "offsets 0..999999", length: "length #{snapshot_text.length}",
                           src: source[:urn]},
                   planted: [snapshot_text.length.to_s]) do
      execute_tool(tool, src: "C1", span_start: 0, span_end: 999_999,
                   reading: "r")
    end
  end

  # The 2026-11-28 live catch: a model-supplied span with model-supplied
  # offsets could disagree in length and the write died on ck_evidence_
  # span_len with a raw PG DETAIL row dumped into the transcript. The tool
  # now verifies-or-derives: a disagreement refuses with teaching; offsets
  # ALONE derive the span text from the snapshot (canonical — the length
  # law can never fire).
  def test_span_offset_mismatch_refuses_with_teaching_never_a_raw_check_violation
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    span = "line three of the fixture snapshot mentions Brinson"
    start = snapshot_text.index(span)
    wrong_end = start + 60 # brackets 60, the span is 49 chars

    assert_refusal("evidence_add", "span-offset-mismatch",
                   slots: {span_length: "span is #{span.length} chars",
                           offsets: "offsets #{start}..#{wrong_end}",
                           bracket: "bracket 60",
                           src: source[:urn]},
                   planted: ["bracket the span exactly"]) do
      execute_tool(tool, src: "C1", span: span,
                   span_start: start, span_end: wrong_end, reading: "r")
    end
  end

  def test_offsets_only_derive_the_span_text_from_the_snapshot
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    span = "line three of the fixture snapshot mentions Brinson"
    start = snapshot_text.index(span)
    finish = start + span.length

    answer = execute_tool(tool, src: "C1",
                          span_start: start, span_end: finish, reading: "r")

    assert_match(/E1 created on/, answer.to_s, "offsets alone anchor canonically")
    row = conn[:evidence].where(quest_id: @quest_id).first
    assert_equal span, row[:span_text],
                 "the span text is DERIVED from the snapshot slice — never NULL, never retyped"
    assert_equal start, row[:span_start]
    assert_equal finish, row[:span_end]
  end

  # The R-003 amendment (2026-11-28): agenda sources are citable corpus
  # members — anchoring to a role-agenda source WORKS. The old law made a
  # briefing-staged document un-anchorable forever (role never updates, the
  # (user_id, urn) dedup is user-scoped) while web_fetch's answer text said
  # "anchorable now" — a trap and a lie. The breadth encouragement is owned
  # by the frontier-build phase, not by a citation-permission rule.
  def test_an_agenda_source_is_anchorable
    mint_source(snapshot: snapshot_text, role: "agenda")
    tool = build_tool("evidence_add")
    answer = execute_tool(tool, src: "C1",
                          span: "line three of the fixture snapshot mentions Brinson", reading: "r")
    assert_match(/E\d+ created on C\d+/, answer)
    evidence = conn[:evidence].order(:created_at).last
    refute_nil evidence, "the evidence row landed (role is provenance, never a permission)"
  end

  def test_fused_shape_refusal_on_garbage_supports_new
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    assert_refusal("evidence_add", "fused-shape", slots: {}) do
      execute_tool(tool, src: "C1",
                   span: "line three of the fixture snapshot mentions Brinson",
                   reading: "r", supports_new: "not-a-json-array")
    end
  end

  # The deleted union classes have no fixture section and no code path: a
  # stray unknown field on the evidence call is silently ignored (the
  # schema teaches), and the fused form creates the evidence.
  def test_stray_parameters_are_silently_ignored
    source = source_with_span("line three of the fixture snapshot mentions Brinson")
    tool = build_tool("evidence_add")
    answer = execute_tool(tool, src: "C1", label: "evidence",
                          span: "line three of the fixture snapshot mentions Brinson",
                          reading: "r", text: "a stray claim field")
    assert_match(/E\d+ created on/, answer, "the strays never refuse")
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("evidence_add", "unknown-field") }
  end
end
