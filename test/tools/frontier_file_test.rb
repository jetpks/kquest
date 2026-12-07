# frozen_string_literal: true

require_relative "../support/tool_rig"

# frontier_file — file an OPEN frontier question BESIDE the chapter whose
# answer hinges on it (quest restructure stage 2, I19; I05 DR-11). The
# frontier_add chassis (ToolRig + the REAL harness): the canonical call
# writes EXACTLY the three columns (chapter_id, chapter_set_by='model',
# chapter_reason stripped); every refusal precedes the write and writes
# NOTHING; a MOVE rewrites the filing; unknown-node is the ONE node-address
# seam's eighth byte-identical copy; the tool rides the registered surface.
class FrontierFileTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                         seq: 1, text: "a posed claim")
    @tool = build_tool("frontier_file")
  end

  # ── fixtures ──────────────────────────────────────────────────────────

  def chapter(position:, state: "active", title: nil)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title || "chapter #{position}", state: state,
                           source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  def open_entry
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                   claim_id: @claim, need: "an open question",
                                   uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: @session.fetch(:phase_id))
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: @claim, state: "open").first
  end

  def entry_row
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: @claim).first
  end

  # ── the canonical call ────────────────────────────────────────────────

  def test_files_an_open_entry_beside_the_chapter
    chapter(position: 2, title: "the hinge chapter")
    entry = open_entry

    answer = execute_tool(@tool, claim: "K1", chapter_position: 2,
                          reason: "  the chapter's answer hinges on this study  ")

    row = entry_row
    assert_equal entry.fetch(:id), row[:id], "no second entry — the filing is an update"
    assert_equal conn[:chapters].where(quest_id: @quest_id, position: 2).first[:id],
                 row[:chapter_id]
    assert_equal "model", row[:chapter_set_by]
    assert_equal "the chapter's answer hinges on this study", row[:chapter_reason],
                 "the reason is stripped — it is the filing's audit trail"
    assert_equal "open", row[:state], "the entry is never closed by a filing"
    assert_includes answer, "beside chapter 2"
    assert_includes answer, "the hinge chapter"
    assert_includes answer, "chapter_set_by=model"
  end

  # ── the six refusals (each in-band, each writing NOTHING) ─────────────

  def test_reason_empty_refusal_byte_matched
    open_entry
    assert_refusal("frontier_file", "reason-empty", slots: {}, planted: []) do
      execute_tool(@tool, claim: "K1", chapter_position: 2, reason: "   ")
    end
    assert_nil entry_row[:chapter_id], "nothing written"
  end

  def test_unknown_node_refusal_byte_matched
    assert_refusal("frontier_file", "unknown-node", slots: {id: "K42"}, planted: ["K42"]) do
      execute_tool(@tool, claim: "K42", chapter_position: 2, reason: "a reason")
    end
    assert_nil entry_row, "no rows touched"
  end

  def test_entry_closed_refusal_byte_matched
    chapter(position: 2)
    open_entry
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: @claim)
                           .update(state: "closed", closed_at: Time.now,
                                   closure_type: "fetch")
    assert_refusal("frontier_file", "entry-closed", slots: {alias: "K1"}, planted: ["K1"]) do
      execute_tool(@tool, claim: "K1", chapter_position: 2, reason: "a reason")
    end
    assert_nil entry_row[:chapter_id], "a closed entry is history — nothing filed"
  end

  def test_the_chapter_is_resolved_before_the_entry
    # I01 DR-28 (the stage-2 live observation, compounding cause ii): a
    # closed entry AND a chapter that does not exist used to refuse
    # ENTRY-CLOSED — sending the model to re-pose a question that had
    # nowhere to file. The chapter is the structural referent; its refusals
    # come first.
    open_entry
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: @claim)
                           .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    assert_refusal("frontier_file", "unknown-chapter", slots: {chapter: "9"}, planted: ["9"]) do
      execute_tool(@tool, claim: "K1", chapter_position: 9, reason: "a reason")
    end
    assert_nil entry_row[:chapter_id], "nothing filed"
  end

  def test_the_fields_are_named_for_what_they_accept
    # I05 DR-14: `entry` → `claim` (a claim alias — the tool finds its open
    # entry), `beside` → `chapter_position` (a chapter position).
    props = @tool.parameters.fetch("properties")
    assert_equal %w[question reason], props.keys - %w[claim chapter_position],
                 "I48 adds `question` beside `claim` — the same address, by the question's alias"
    assert_equal %w[chapter_position reason], @tool.parameters.fetch("required").sort,
                 "the address is exactly one of claim/question, enforced in-band (anchor-required)"
  end

  def test_unknown_chapter_refusal_byte_matched
    open_entry
    assert_refusal("frontier_file", "unknown-chapter", slots: {chapter: "9"},
                   planted: ["9"]) do
      execute_tool(@tool, claim: "K1", chapter_position: 9, reason: "a reason")
    end
    assert_nil entry_row[:chapter_id]
  end

  def test_chapter_retired_refusal_byte_matched
    chapter(position: 4, state: "retired", title: "the retired chapter")
    open_entry
    assert_refusal("frontier_file", "chapter-retired",
                   slots: {position: 4, title: "the retired chapter", state: "retired"},
                   planted: ["retired"]) do
      execute_tool(@tool, claim: "K1", chapter_position: 4, reason: "a reason")
    end
    assert_nil entry_row[:chapter_id],
               "a retired chapter's question is not being asked — nothing files beside it"
  end

  def test_already_beside_refusal_byte_matched
    ch = chapter(position: 2, title: "the hinge chapter")
    open_entry
    execute_tool(@tool, claim: "K1", chapter_position: 2, reason: "the first reason")
    assert_refusal("frontier_file", "already-beside",
                   slots: {alias: "K1", position: 2, title: "the hinge chapter"},
                   planted: ["already beside chapter 2"]) do
      execute_tool(@tool, claim: "K1", chapter_position: 2, reason: "a second reason")
    end
    assert_equal "the first reason", entry_row[:chapter_reason],
                 "the same chapter refuses — the filing is not rewritten"
    assert_equal ch.fetch(:id), entry_row[:chapter_id]
  end

  # ── the MOVE ──────────────────────────────────────────────────────────

  def test_a_move_rewrites_the_filing
    chapter(position: 2, title: "the first home")
    chapter(position: 3, title: "the better home")
    open_entry
    execute_tool(@tool, claim: "K1", chapter_position: 2, reason: "the first reason")
    execute_tool(@tool, claim: "K1", chapter_position: 3, reason: "the better reason")

    row = entry_row
    assert_equal conn[:chapters].where(quest_id: @quest_id, position: 3).first[:id],
                 row[:chapter_id]
    assert_equal "model", row[:chapter_set_by]
    assert_equal "the better reason", row[:chapter_reason],
                 "the rewrite IS the move — one verb, one audit trail"
  end

  # ── the seam and the registration ─────────────────────────────────────

  def test_unknown_node_is_the_node_address_seams_own_copy
    slots = {id: "K9"}
    assert_equal Kquest::Tools::Texts.refusal("frontier_close", "unknown-node", **slots),
                 Kquest::Tools::Texts.refusal("frontier_file", "unknown-node", **slots),
                 "the eighth byte-identical copy of the ONE node-address law"
  end

  def test_the_tool_mutates_and_rides_the_operator_surface
    assert_equal true, @tool.mutates?
    assert_includes Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE, "frontier_file",
                    "a tool absent from the phase surface is not callable in a phase"
  end
end
