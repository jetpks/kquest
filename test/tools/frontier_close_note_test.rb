# frozen_string_literal: true

require_relative "../support/tool_rig"

# frontier_close — the FILED NOTE (quest restructure stage 2, I21
# `explore-survey`; I05 DR-13): the two VERDICT closures (`undetermined`,
# `not-checkable`) carry a note and the three MECHANISM closures (fetch,
# internal, refusal) do not — the biconditional ck_frontier_closure_note
# kept on its lawful side by two in-band refusals, never a DB CHECK 500. The
# frontier_close chassis (ToolRig + the real harness): every refusal
# precedes the write and writes NOTHING; the default path is byte-identical
# to the landed behavior; the closure-violation law (the claim must satisfy
# something) applies to a verdict close exactly as to a mechanism close.
class FrontierCloseNoteTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                         seq: 1, text: "a posed question's claim")
    @tool = build_tool("frontier_close")
  end

  def open_entry(need: "a posed question")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: @claim,
                                   need: need, uncertainty: 4, relevance: 5, state: "open",
                                   spawned_by_phase_id: @session[:phase_id])
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: @claim, state: "open").first
  end

  # The claim satisfies something (a terminal) — the close itself is lawful.
  def anchored_claim
    conn[:claims].where(id: @claim).update(terminal_type: "primary-empirical", terminal_basis: "b")
  end

  def entry_row = conn[:frontier_entries].where(claim_id: @claim).first

  def calls = conn[:tool_calls].where(session_id: @session[:id]).to_a

  # ── the two verdict closures ──────────────────────────────────────────

  def test_undetermined_with_a_note_closes_and_stores_the_stripped_note
    anchored_claim
    open_entry

    answer = execute_tool(@tool, claim: "K1", closure_type: "undetermined",
                          closure_note: "  possible: Smith bears on it; Jones silent  ")

    row = entry_row
    assert_equal "closed", row[:state]
    assert_equal "undetermined", row[:closure_type]
    assert_equal "possible: Smith bears on it; Jones silent", row[:closure_note], "stripped, stored verbatim"
    refute_nil row[:closed_at]
    assert_includes answer, "closed (undetermined)"
  end

  def test_not_checkable_with_a_note_closes_and_stores_it
    anchored_claim
    open_entry

    execute_tool(@tool, claim: "K1", closure_type: "not-checkable",
                 closure_note: "not-diagnostic: checked the corpus and one search; nothing bears on it")

    row = entry_row
    assert_equal "not-checkable", row[:closure_type]
    assert_includes row[:closure_note], "not-diagnostic"
  end

  def test_the_note_is_addressable_by_urn_too
    anchored_claim
    open_entry
    urn = conn[:claims].where(id: @claim).first[:urn]

    execute_tool(@tool, claim: urn, closure_type: "undetermined", closure_note: "likely: a source bears on it")

    assert_equal "undetermined", entry_row[:closure_type]
  end

  # ── closure-note-required ─────────────────────────────────────────────

  def test_a_verdict_closure_without_a_note_is_refused_and_writes_nothing
    anchored_claim
    open_entry

    assert_refusal("frontier_close", "closure-note-required", slots: {alias: "K1", type: "undetermined"},
                   planted: ["closure_note=", "likely | possible | not-diagnostic"]) do
      execute_tool(@tool, claim: "K1", closure_type: "undetermined")
    end
    assert_equal "open", entry_row[:state]
    assert_nil entry_row[:closure_note]
    assert_empty calls, "a refusal precedes the write — no audit row for a refused close"
  end

  def test_a_blank_note_is_no_note_for_either_verdict_closure
    anchored_claim
    open_entry
    note = entry_row[:id]

    assert_refusal("frontier_close", "closure-note-required", slots: {alias: "K1", type: "not-checkable"}) do
      execute_tool(@tool, claim: "K1", closure_type: "not-checkable", closure_note: "   ")
    end
    assert_refusal("frontier_close", "closure-note-required", slots: {alias: "K1", type: "undetermined"}) do
      execute_tool(@tool, claim: "K1", closure_type: "undetermined", closure_note: "\t\n")
    end
    assert_equal "open", conn[:frontier_entries].where(id: note).first[:state]
  end

  # ── closure-note-forbidden ────────────────────────────────────────────

  # FLIPPED by I60 (ruling (a) — D7: a mechanism closure MAY carry its
  # optional note; the refusal class retires). One open entry per type.
  def test_a_mechanism_closure_with_a_note_closes_and_stores_it
    anchored_claim

    open_entry
    answer = execute_tool(@tool, claim: "K1", closure_type: "fetch", closure_note: "fetched and read")
    assert_equal "K1 frontier entry closed (fetch) — note: fetched and read", answer
    assert_equal "fetched and read", entry_row[:closure_note]
    %w[internal refusal].each_with_index do |type, i|
      open_entry(need: "the re-posed question #{i}")
      execute_tool(@tool, claim: "K1", closure_type: type, closure_note: "a note")
      row = conn[:frontier_entries].where(claim_id: @claim, closure_type: type).first
      assert_equal "closed", row[:state]
      assert_equal "a note", row[:closure_note]
    end
  end

  def test_a_blank_note_on_a_mechanism_closure_is_no_note_and_the_close_stands
    anchored_claim
    open_entry

    execute_tool(@tool, claim: "K1", closure_type: "fetch", closure_note: "  ")

    assert_equal "fetch", entry_row[:closure_type]
    assert_nil entry_row[:closure_note], "a blank note is dropped — the mechanism closure carries none"
  end

  # ── the three mechanism closures are unchanged ────────────────────────

  def test_the_mechanism_closures_are_byte_identical_to_the_landed_behavior
    anchored_claim
    open_entry(need: "the default closure")
    answer = execute_tool(@tool, claim: "K1")
    assert_equal "internal", entry_row[:closure_type], "the omitted type still defaults to internal"
    assert_nil entry_row[:closure_note]
    assert_equal "K1 frontier entry closed (internal)", answer

    open_entry(need: "the fetch closure")
    answer = execute_tool(@tool, claim: "K1", closure_type: "fetch")
    assert_equal "K1 frontier entry closed (fetch)", answer
    assert_nil entry_row[:closure_note]

    open_entry(need: "the refusal closure")
    answer = execute_tool(@tool, claim: "K1", closure_type: "refusal")
    assert_equal "K1 frontier entry closed (refusal)", answer
    assert_nil entry_row[:closure_note]
  end

  def test_an_unknown_closure_type_is_refused_in_band_never_the_db_check
    # The harness validates no enum (I20's relation-unknown precedent): the
    # tool is the gate between a bogus type and ck_frontier_closure_type.
    anchored_claim
    open_entry
    assert_refusal("frontier_close", "closure-type-unknown", slots: {alias: "K1", type: "probably"},
                   planted: ["fetch | internal | refusal", "undetermined | not-checkable"]) do
      execute_tool(@tool, claim: "K1", closure_type: "probably", closure_note: "x")
    end
    assert_equal "open", entry_row[:state]
    assert_empty calls
  end

  # ── the closure-violation law applies to a verdict close too ─────────

  def test_a_verdict_close_that_would_orphan_the_claim_is_refused_closure_violation
    open_entry # terminal-less, derivation-less claim

    assert_refusal("frontier_close", "closure-violation", slots: {alias: "K1"}, planted: ["K1"]) do
      execute_tool(@tool, claim: "K1", closure_type: "not-checkable",
                   closure_note: "not-diagnostic: nothing readily available bears on it")
    end
    assert_equal "open", entry_row[:state], "the claim still satisfies its open entry"
    assert_nil entry_row[:closure_note]
  end

  def test_the_no_open_entry_refusal_still_fires_for_a_well_formed_verdict_close
    # the node lookup and the open-entry check are unchanged
    assert_refusal("frontier_close", "no-open-entry", slots: {alias: "K1"}) do
      execute_tool(@tool, claim: "K1", closure_type: "undetermined", closure_note: "a note")
    end
  end

  # I60 (ruling (a)): ONE refusal class in the fixture — the
  # closure-note-forbidden class retired with its branch.
  def test_the_refusal_classes_are_in_the_census
    assert_includes Kquest::Tools::Texts.refusal_classes("frontier_close"), "closure-note-required"
    assert_includes Kquest::Tools::Texts.refusal_classes("frontier_close"), "closure-type-unknown"
    assert_equal "CLOSURE-NOTE-REQUIRED", Kquest::Tools::Texts.error_class("frontier_close", "closure-note-required")
  end
end
