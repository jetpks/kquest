# frozen_string_literal: true

require_relative "../support/tool_rig"

# corroboration_args — the I20 corroborate arguments: edge_add's `kind` (the
# deriving claim's derivation kind) and evidence_add's `independence` /
# `independence_of` / `relation`. The ToolRig pattern: every new refusal
# in-band, byte-matched against the runtime-parsed fixture line, and writing
# NOTHING; the no-new-argument paths byte-identical to today's; the kind
# flow (restatement → accumulation rewrite → inherit → synthesis rewrite),
# the independence flow (independent / unknown / derives-from / forbidden /
# required / unknown-source / self, on the create path AND the attach
# path), and the relation flow (undercuts written and named; an attach
# landing beside an existing supports edge; the skip-guard reading the
# call's relation).
class CorroborationArgsTest < Minitest::Test
  # corroboration_args — concurrent attach fibers each hold their own connection (nfields/cmd_tuples for nil)
  non_transactional! "concurrent attach fibers each hold their own connection (nfields/cmd_tuples for nil)"

  include ToolRig

  def setup
    mint
    @edge_add = build_tool("edge_add")
    @evidence_add = build_tool("evidence_add")
  end

  # ── helpers ──────────────────────────────────────────────────────────

  def claim(seq, text = "claim #{seq}")
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq, text: text)
  end

  def derivations(claim_id)
    conn[:claim_derivations].where(claim_id: claim_id).order(:position).to_a
  end

  def edges
    conn[:evidence_edges].where(quest_id: @quest_id).order(:position).to_a
  end

  def assert_no_evidence_written
    assert_empty conn[:evidence].where(quest_id: @quest_id), "a refusal creates nothing"
    assert_empty conn[:evidence_edges].where(quest_id: @quest_id), "a refusal creates nothing"
  end

  SNAPSHOT = <<~TEXT
    line one of the corroboration snapshot
    line two of the corroboration snapshot
    line three of the corroboration snapshot mentions Brinson
    line four of the corroboration snapshot
    line five of the corroboration snapshot
  TEXT

  # The cited source (C1): staged first, its whole snapshot served.
  def cited_source
    source = mint_source(snapshot: SNAPSHOT, added_at: Time.at(1_700_000_000))
    mint_receipts(source, [[0, SNAPSHOT.bytesize]])
    source
  end

  # A second staged source (C2) a declaration may reference — never cited.
  def other_source
    mint_source(snapshot: "another staged source a declaration may reference\n",
                added_at: Time.at(1_700_000_001))
  end

  def range_of(span)
    start = SNAPSHOT.index(span)
    [start, start + span.bytesize]
  end

  def cited_range = range_of("line three of the corroboration snapshot mentions Brinson")

  # a distinct, non-overlapping range of the same source (a second citation)
  def second_range = range_of("line five of the corroboration snapshot")

  # One evidence_add call over `range` of the cited source.
  def cite(range, reading: "r", **args)
    execute_tool(@evidence_add, src: "C1", byte_start: range[0], byte_end: range[1],
                                    reading: reading, **args)
  end

  def source_row(source) = conn[:sources].where(id: source.fetch(:id)).first

  def assert_undeclared(source)
    row = source_row(source)
    assert_equal "unknown", row[:independence_kind], "the source row is untouched"
    assert_nil row[:independence_of], "the source row is untouched"
    assert_equal "unknown", row[:independence_set_by], "the source row is untouched"
  end

  def assert_declared(source, kind:, of: nil, set_by: "model")
    row = source_row(source)
    assert_equal kind, row[:independence_kind]
    of.nil? ? assert_nil(row[:independence_of]) : assert_equal(of, row[:independence_of])
    assert_equal set_by, row[:independence_set_by]
  end

  # ══ edge_add — the three new refusals ═══════════════════════════════

  def test_kind_unknown_refusal_byte_matched_writes_nothing
    from = claim(1)
    claim(2)
    assert_refusal("edge_add", "kind-unknown", slots: {got: "Accumulation"},
                   planted: %w[restatement accumulation synthesis]) do
      execute_tool(@edge_add, from: "K1", to: "K2", kind: "Accumulation")
    end
    assert_empty derivations(from), "the refused edge writes nothing"
  end

  # AMENDED by I60 (D2, §3.2): a first parent with kind accumulation|
  # synthesis LANDS and names the count — the batch shape's wasted
  # round-trip is gone.
  def test_a_first_parent_with_kind_accumulation_or_synthesis_lands_and_names_the_count
    from = claim(1)
    claim(2)
    claim(3)
    answer1 = execute_tool(@edge_add, from: "K1", to: "K2", kind: "accumulation")
    assert_equal "K1 derives_from K2 (position 1, kind accumulation — 1 of ≥ 2 parents wired; add the rest)",
                 answer1, "the FIRST parent names the count"
    # the batch shape: the second edge declares the kind (the landed law — a
    # re-declaration rewrites every row's kind)
    answer2 = execute_tool(@edge_add, from: "K1", to: "K3", kind: "synthesis")
    assert_equal "K1 derives_from K3 (position 2, kind synthesis)", answer2,
                 "position 2+ keeps the landed reply (the count suffix is the first parent's)"
    kinds = derivations(from).map { |r| [r[:position], r[:kind]] }
    assert_equal [[1, "synthesis"], [2, "synthesis"]], kinds,
                 "the kind rides every row (the re-declaration rewrote it)"
  end

  def test_restatement_one_parent_refusal_on_a_second_parent_without_kind_writes_nothing
    from = claim(1)
    k2 = claim(2)
    claim(3)
    execute_tool(@edge_add, from: "K1", to: "K2")

    assert_refusal("edge_add", "restatement-one-parent", slots: {from: "K1"},
                   planted: ["kind:\"accumulation\"", "kind:\"synthesis\""]) do
      execute_tool(@edge_add, from: "K1", to: "K3")
    end
    assert_equal [[k2, "restatement", "model"]],
                 derivations(from).map { |r| [r[:parent_claim_id], r[:kind], r[:kind_set_by]] },
                 "the refused second parent neither lands nor rewrites the first row"
  end

  # ══ edge_add — the default path is byte-identical ════════════════════

  def test_edge_add_without_kind_writes_restatement_by_model_with_the_unchanged_answer
    from = claim(1)
    claim(2)
    answer = execute_tool(@edge_add, from: "K1", to: "K2")
    assert_equal "K1 derives_from K2 (position 1)", answer, "the answer carries no kind segment"
    rows = derivations(from)
    assert_equal 1, rows.size
    assert_equal "restatement", rows[0][:kind], "the column default is the conservative grade"
    assert_equal "model", rows[0][:kind_set_by], "the call set it"
  end

  # ══ edge_add — the kind flow ═════════════════════════════════════════

  def test_a_second_parent_with_kind_accumulation_rewrites_the_first_row_and_writes_the_second
    from = claim(1)
    claim(2)
    claim(3)
    execute_tool(@edge_add, from: "K1", to: "K2")

    answer = execute_tool(@edge_add, from: "K1", to: "K3", kind: "accumulation")
    assert_equal "K1 derives_from K3 (position 2, kind accumulation)", answer
    rows = derivations(from)
    assert_equal %w[accumulation accumulation], rows.map { |r| r[:kind] },
                 "a re-declaration rewrites the claim's kind on EVERY row"
    assert_equal %w[model model], rows.map { |r| r[:kind_set_by] }
    assert_equal [1, 2], rows.map { |r| r[:position] }
  end

  def test_a_third_parent_inherits_the_claims_accumulation_kind
    from = claim(1)
    claim(2)
    claim(3)
    claim(4)
    execute_tool(@edge_add, from: "K1", to: "K2")
    execute_tool(@edge_add, from: "K1", to: "K3", kind: "accumulation")

    answer = execute_tool(@edge_add, from: "K1", to: "K4")
    assert_equal "K1 derives_from K4 (position 3, kind accumulation)", answer,
                 "an omitted kind IS the claim's current kind"
    assert_equal %w[accumulation accumulation accumulation], derivations(from).map { |r| r[:kind] }
  end

  def test_redeclaring_the_claim_as_synthesis_rewrites_every_row
    from = claim(1)
    claim(2)
    claim(3)
    claim(4)
    execute_tool(@edge_add, from: "K1", to: "K2")
    execute_tool(@edge_add, from: "K1", to: "K3", kind: "accumulation")

    answer = execute_tool(@edge_add, from: "K1", to: "K4", kind: "synthesis")
    assert_equal "K1 derives_from K4 (position 3, kind synthesis)", answer
    assert_equal %w[synthesis synthesis synthesis], derivations(from).map { |r| r[:kind] },
                 "one kind per claim — every row carries the re-declared kind"
    assert_equal %w[model model model], derivations(from).map { |r| r[:kind_set_by] }
  end

  # ══ evidence_add — the five new refusals + the unknown-source raise ══

  def test_independence_unknown_refusal_byte_matched_writes_nothing
    source = cited_source
    assert_refusal("evidence_add", "independence-unknown", slots: {got: "Independent"},
                   planted: ["independence:\"independent\"", "\"same-sphere\""]) do
      cite(cited_range, independence: "Independent")
    end
    assert_no_evidence_written
    assert_undeclared(source)
  end

  def test_relation_unknown_refusal_byte_matched_writes_nothing
    source = cited_source
    assert_refusal("evidence_add", "relation-unknown", slots: {got: "weakens"},
                   planted: ["relation:\"supports\"", "\"explains-away\""]) do
      cite(cited_range, relation: "weakens", supports: ["K1"])
    end
    assert_no_evidence_written
    assert_undeclared(source)
  end

  def test_independence_of_required_refusal_byte_matched_writes_nothing
    source = cited_source
    other_source
    %w[derives-from same-sphere].each do |kind|
      assert_refusal("evidence_add", "independence-of-required", slots: {kind: kind, src: "C1"},
                     planted: ["independence_of:\"<C-id>\""]) do
        cite(cited_range, independence: kind)
      end
    end
    assert_no_evidence_written
    assert_undeclared(source)
  end

  def test_independence_of_forbidden_refusal_byte_matched_writes_nothing
    source = cited_source
    other_source
    # independence ABSENT
    assert_refusal("evidence_add", "independence-of-forbidden", slots: {src: "C1"},
                   planted: ["independence:\"independent\"", "independence:\"derives-from\""]) do
      cite(cited_range, independence_of: "C2")
    end
    # the two non-referencing kinds
    %w[independent unknown].each do |kind|
      assert_refusal("evidence_add", "independence-of-forbidden", slots: {src: "C1"}) do
        cite(cited_range, independence: kind, independence_of: "C2")
      end
    end
    assert_no_evidence_written
    assert_undeclared(source)
  end

  # AMENDED by I60 (R3): independence_of is validated under
  # INDEPENDENCE-OF-INVALID ALONE — never UNKNOWN-SOURCE again (the defect
  # was independence_of, not the src lookup; §3.5).
  def test_independence_of_an_unstaged_source_is_refused_in_band_never_unknown_source
    source = cited_source
    produced = assert_raises(Kquest::Engine::Error) do
      cite(cited_range, independence: "derives-from", independence_of: "C9")
    end
    assert_equal Kquest::Tools::Texts.error_class("evidence_add", "independence-of-invalid"),
                 produced.error_class, "the renamed class, never the src lookup's UNKNOWN-SOURCE"
    assert_includes produced.message, "`C9` is not a source staged in this quest",
                    "the defect is located: the reference, not the src lookup"
    assert_no_evidence_written
    assert_undeclared(source)
  end

  # AMENDED by I60 (R3): the renamed class with its %{defect} slot — the
  # cited source named BY ITS C-id (the model's actual reading of the name).
  def test_independence_of_the_cited_source_refuses_independence_of_invalid_byte_matched_writes_nothing
    source = cited_source
    other_source
    assert_refusal("evidence_add", "independence-of-invalid",
                   slots: {src: "C1",
                           defect: "`C1` names the cited source itself — independence_of is the OTHER source"},
                   planted: ["independence:\"independent\""]) do
      cite(cited_range, independence: "derives-from", independence_of: "C1")
    end
    # the same source by urn resolves to the same self-reference — the
    # defect names the reference AS PASSED (T-LOCATE: the call's own data)
    assert_refusal("evidence_add", "independence-of-invalid",
                   slots: {src: "C1",
                           defect: "`#{source[:urn]}` names the cited source itself — " \
                                   "independence_of is the OTHER source"}) do
      cite(cited_range, independence: "same-sphere", independence_of: source[:urn])
    end
    assert_no_evidence_written
    assert_undeclared(source)
  end

  # ══ evidence_add — the default path is byte-identical ════════════════

  def test_evidence_add_without_the_new_args_leaves_the_source_untouched_and_the_answer_unchanged
    source = cited_source
    claim(1)
    answer = cite(cited_range, supports: ["K1"])
    assert_equal "E1 created on C1 supports K1", answer
    assert_equal ["supports"], edges.map { |e| e[:relation] }, "the default relation is supports"
    assert_undeclared(source) # an omitted independence never touches the source row
  end

  # ══ evidence_add — the independence flow (the create path) ═══════════

  def test_independence_independent_is_declared_on_the_cited_source_by_the_model
    source = cited_source
    answer = cite(cited_range, independence: "independent")
    assert_equal "E1 created on C1", answer, "a declaration never changes the answer"
    assert_declared(source, kind: "independent", of: nil)
  end

  def test_independence_unknown_declared_explicitly_is_written_by_the_model
    source = cited_source
    cite(cited_range, independence: "unknown")
    # an explicit unknown IS a declaration — set_by model, never the untouched default
    assert_declared(source, kind: "unknown", of: nil)
  end

  def test_independence_derives_from_names_the_referenced_source
    source = cited_source
    other = other_source
    cite(cited_range, independence: "derives-from", independence_of: "C2")
    assert_declared(source, kind: "derives-from", of: other[:id])
    assert_undeclared(other) # the referenced source's own row is never touched
  end

  def test_independence_same_sphere_resolves_the_reference_by_urn
    source = cited_source
    other = other_source
    cite(cited_range, independence: "same-sphere", independence_of: other[:urn])
    assert_declared(source, kind: "same-sphere", of: other[:id])
  end

  def test_a_redeclaration_rewrites_the_cited_source_row
    source = cited_source
    other = other_source
    cite(cited_range, independence: "independent")
    cite(second_range, independence: "derives-from", independence_of: "C2")
    assert_equal 2, conn[:evidence].where(quest_id: @quest_id).count
    assert_declared(source, kind: "derives-from", of: other[:id])
  end

  def test_an_omitted_independence_never_clobbers_a_declaration
    source = cited_source
    other = other_source
    cite(cited_range, independence: "derives-from", independence_of: "C2")
    cite(second_range)
    assert_declared(source, kind: "derives-from", of: other[:id])
  end

  # ══ evidence_add — the independence flow (the attach path) ═══════════

  def test_the_attach_path_writes_the_declaration_too
    source = cited_source
    other = other_source
    claim(1)
    claim(2)
    cite(cited_range, supports: ["K1"])
    assert_undeclared(source)

    answer = cite(cited_range, reading: "the re-issue", supports: ["K2"],
                                    independence: "derives-from", independence_of: "C2")
    assert_equal "E1 attached on C1 supports K2", answer
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count, "an attach never clones"
    assert_declared(source, kind: "derives-from", of: other[:id])
  end

  def test_an_omitted_independence_on_attach_never_clobbers_a_declaration
    source = cited_source
    claim(1)
    claim(2)
    cite(cited_range, supports: ["K1"], independence: "independent")
    cite(cited_range, supports: ["K2"])
    assert_declared(source, kind: "independent", of: nil)
  end

  # ══ evidence_add — the relation flow ═════════════════════════════════

  def test_relation_undercuts_is_written_on_every_edge_and_named_in_the_answer
    cited_source
    k1 = claim(1)
    k2 = claim(2)
    answer = cite(cited_range, relation: "undercuts", supports: ["K1", "K2"])
    assert_equal "E1 created on C1 undercuts K1,K2", answer
    assert_equal [[k1, "undercuts"], [k2, "undercuts"]],
                 edges.map { |e| [e[:claim_id], e[:relation]] },
                 "the call's relation is written on EVERY edge it lands"
  end

  def test_an_attach_call_with_relation_undercuts_lands_beside_the_existing_supports_edge
    cited_source
    k1 = claim(1)
    k2 = claim(2)
    cite(cited_range, supports: ["K1"])

    answer = cite(cited_range, reading: "the re-issue", supports: ["K2"], relation: "undercuts")
    assert_equal "E1 attached on C1 undercuts K2", answer
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count, "the undercuts edge lands on the existing node"
    assert_equal [[k1, "supports", 1], [k2, "undercuts", 2]],
                 edges.map { |e| [e[:claim_id], e[:relation], e[:position]] },
                 "beside the planted supports edge — positions max+1, the planted edge untouched"
  end

  def test_the_attach_skip_guard_reads_the_calls_relation
    cited_source
    claim(1)
    k2 = claim(2)
    cite(cited_range, supports: ["K1", "K2"], relation: "undercuts")

    # the same pair with the SAME relation is skipped and named
    skipped = cite(cited_range, supports: ["K2"], relation: "undercuts")
    assert_equal "E1 attached on C1 (already attached: K2)", skipped
    assert_equal 2, edges.size, "no re-mint"

    # the same pair with a DIFFERENT relation lands a new edge beside it
    landed = cite(cited_range, supports: ["K2"])
    assert_equal "E1 attached on C1 supports K2", landed
    assert_equal [["undercuts", 2], ["supports", 3]],
                 edges.select { |e| e[:claim_id] == k2 }.map { |e| [e[:relation], e[:position]] },
                 "the skip-guard reads the CALL's relation — a supports edge lands beside the undercuts one"
  end
end
