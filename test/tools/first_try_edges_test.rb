# frozen_string_literal: true

require_relative "../support/tool_rig"

# I60 first-try-tools — AC2 (edge_add accepts kind on a first parent; the
# re-declare route R2; LINES-REQUIRED retires) and AC4 (a mechanism closure
# carries its optional note, ruling (a)). Every refusal byte-matched through
# the runtime-parsed fixture; every acceptance with the exact natural-shape
# input; the audit rows ride the harness (never_raw sweeps them).
class FirstTryEdgesTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @edge = build_tool("edge_add")
    @close = build_tool("frontier_close")
  end

  # ── helpers ─────────────────────────────────────────────────────────

  def claim(seq, text = "claim #{seq}", terminal: nil)
    row = {user_id: @user_id, quest_id: @quest_id, quest_seq: seq, text: text,
           urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]}
    row[:terminal_type], row[:terminal_basis] = terminal if terminal
    conn[:claims].insert(**row)
  end

  def derivations(claim_id)
    conn[:claim_derivations].where(claim_id: claim_id).order(:position).to_a
  end

  def open_entry(claim_id, need: "n", spawned_by: @session.fetch(:phase_id))
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: need, uncertainty: 1, relevance: 1, state: "open",
                                   spawned_by_phase_id: spawned_by)
  end

  # ── AC2: the first parent carries its kind and names the count ──────

  def test_a_first_parent_with_kind_synthesis_lands_and_names_the_count
    claim(3, "the synthesis")
    claim(1, "parent one")
    answer = execute_tool(@edge, from: "K3", to: "K1", kind: "synthesis")
    assert_equal "K3 derives_from K1 (position 1, kind synthesis — 1 of ≥ 2 parents wired; add the rest)",
                 answer, "the first-parent reply names the count (D2's exact frozen shape)"
    rows = derivations(conn[:claims].where(quest_id: @quest_id, quest_seq: 3).first[:id])
    assert_equal 1, rows.size
    assert_equal "synthesis", rows.first.fetch(:kind)
  end

  def test_a_first_parent_with_kind_accumulation_lands_the_same_way
    claim(3, "the accumulation")
    claim(1, "line one")
    answer = execute_tool(@edge, from: "K3", to: "K1", kind: "accumulation")
    assert_equal "K3 derives_from K1 (position 1, kind accumulation — 1 of ≥ 2 parents wired; add the rest)",
                 answer
  end

  def test_the_second_parent_keeps_the_landed_reply
    claim(3, "the synthesis")
    claim(1, "parent one")
    claim(2, "parent two")
    execute_tool(@edge, from: "K3", to: "K1", kind: "synthesis")
    answer = execute_tool(@edge, from: "K3", to: "K2", kind: "synthesis")
    assert_equal "K3 derives_from K2 (position 2, kind synthesis)",
                 answer, "position 2+ keeps the landed reply (§S1.1)"
    kinds = derivations(conn[:claims].where(quest_id: @quest_id, quest_seq: 3).first[:id]).map { |r| r[:kind] }
    assert_equal %w[synthesis synthesis], kinds
  end

  def test_a_first_parent_without_kind_stays_the_landed_position_1_reply
    claim(3, "the restatement")
    claim(1, "parent")
    answer = execute_tool(@edge, from: "K3", to: "K1")
    assert_equal "K3 derives_from K1 (position 1)", answer
  end

  # ── AC2 / R2: the re-declare route ──────────────────────────────────

  def test_a_duplicate_pair_re_issued_with_a_different_kind_redeclares
    claim(3, "mis-declared synthesis")
    claim(1, "parent")
    execute_tool(@edge, from: "K3", to: "K1", kind: "synthesis")
    child = conn[:claims].where(quest_id: @quest_id, quest_seq: 3).first[:id]

    answer = execute_tool(@edge, from: "K3", to: "K1", kind: "restatement")
    assert_equal "K3 derives_from K1 (position 1, kind restatement — re-declared from synthesis)",
                 answer, "R2's re-declare reply names the change"
    rows = derivations(child)
    assert_equal 1, rows.size, "a re-declare inserts nothing"
    assert_equal "restatement", rows.first.fetch(:kind)
    assert_equal "model", rows.first.fetch(:kind_set_by)
    assert_nil conn[:claims].where(id: child).first[:terminal_type]
  end

  def test_a_duplicate_with_no_kind_keeps_duplicate_edge_byte_for_byte
    claim(3, "the claim")
    claim(1, "parent")
    execute_tool(@edge, from: "K3", to: "K1")
    assert_refusal("edge_add", "duplicate-edge", slots: {from: "K3", to: "K1"},
                   planted: ["K3 derives_from K1"]) do
      execute_tool(@edge, from: "K3", to: "K1")
    end
  end

  def test_a_duplicate_with_the_same_kind_keeps_duplicate_edge_byte_for_byte
    claim(3, "the synthesis")
    claim(1, "parent")
    execute_tool(@edge, from: "K3", to: "K1", kind: "synthesis")
    assert_refusal("edge_add", "duplicate-edge", slots: {from: "K3", to: "K1"},
                   planted: ["K3 derives_from K1"]) do
      execute_tool(@edge, from: "K3", to: "K1", kind: "synthesis")
    end
    rows = derivations(conn[:claims].where(quest_id: @quest_id, quest_seq: 3).first[:id])
    assert_equal %w[synthesis], rows.map { |r| r[:kind] }, "the refusal rewrote nothing"
  end

  def test_a_redeclare_to_restatement_on_a_two_parent_claim_refuses
    claim(3, "two parents")
    claim(1, "parent one")
    claim(2, "parent two")
    execute_tool(@edge, from: "K3", to: "K1", kind: "synthesis")
    execute_tool(@edge, from: "K3", to: "K2")
    assert_refusal("edge_add", "restatement-one-parent", slots: {from: "K3"},
                   planted: ["K3"]) do
      execute_tool(@edge, from: "K3", to: "K1", kind: "restatement")
    end
    rows = derivations(conn[:claims].where(quest_id: @quest_id, quest_seq: 3).first[:id])
    assert_equal %w[synthesis synthesis], rows.map { |r| r[:kind] },
                 "the refused re-declare rewrites nothing (the second parent inherited synthesis)"
  end

  def test_lines_required_is_gone_from_the_census
    assert_raises(KeyError, "LINES-REQUIRED retired (R3): the branch that raised it is deleted") do
      Kquest::Tools::Texts.error_class("edge_add", "lines-required")
    end
  end

  def test_duplicate_edge_refusal_teaches_the_redeclare_route
    line = Kquest::Tools::Texts.refusal("edge_add", "duplicate-edge", from: "K1", to: "K2")
    assert_includes line, %q{to change the claim's kind, re-issue this edge WITH kind:"<restatement|accumulation|synthesis>"},
                    "the duplicate-edge refusal gains the re-declare route before its closing backtick (§S1.1)"
  end

  # ── AC4: the mechanism closure carries its optional note ────────────

  def terminated_claim(seq)
    c = claim(seq, "terminated claim #{seq}", terminal: ["definitional-mathematical", "b"])
    open_entry(c)
    c
  end

  def test_a_mechanism_closure_with_a_note_closes_and_stores_it
    terminated_claim(1)
    answer = execute_tool(@close, claim: "K1", closure_type: "fetch",
                          closure_note: "Answered from TRL's grpo_trainer.py: prediction_step is overridden")
    assert_equal "K1 frontier entry closed (fetch) — note: Answered from TRL's grpo_trainer.py: prediction_step is overridden",
                 answer, "the reply carries — note: when one is stored (§S1.2)"
    row = conn[:frontier_entries].where(quest_id: @quest_id).first
    assert_equal "closed", row.fetch(:state)
    assert_equal "Answered from TRL's grpo_trainer.py: prediction_step is overridden",
                 row.fetch(:closure_note), "the note is STORED on the mechanism closure (ruling a)"
  end

  def test_a_mechanism_closure_without_a_note_stores_null_and_keeps_the_landed_reply
    terminated_claim(1)
    answer = execute_tool(@close, claim: "K1", closure_type: "fetch")
    assert_equal "K1 frontier entry closed (fetch)", answer
    assert_nil conn[:frontier_entries].where(quest_id: @quest_id).first[:closure_note]
  end

  def test_a_mechanism_closure_with_a_blank_note_stores_null
    terminated_claim(1)
    answer = execute_tool(@close, claim: "K1", closure_type: "internal", closure_note: "   ")
    assert_equal "K1 frontier entry closed (internal)", answer,
                 "a blank note stores NULL (the blank-but-non-null shape stays unrepresentable)"
    assert_nil conn[:frontier_entries].where(quest_id: @quest_id).first[:closure_note]
  end

  def test_the_question_arm_stores_the_note_the_same_way
    c = terminated_claim(4)
    execute_tool(@close, claim: "K4", closure_type: "undetermined", closure_note: "to be re-filed")
    # a second open entry on the same claim (the question arm's target)
    open_entry(c, need: "the re-posed question")
    answer = execute_tool(@close, question: "Q2", closure_type: "fetch",
                          closure_note: "Answered from the study's own table")
    assert_equal "Q2 (K4) frontier entry closed (fetch) — note: Answered from the study's own table",
                 answer, "the question arm's reply carries the note (§S1.2)"
    row = conn[:frontier_entries].where(quest_id: @quest_id, need: "the re-posed question").first
    assert_equal "closed", row.fetch(:state)
    assert_equal "Answered from the study's own table", row.fetch(:closure_note)
  end

  def test_undetermined_without_a_note_still_refuses_closure_note_required
    terminated_claim(1)
    assert_refusal("frontier_close", "closure-note-required", slots: {type: "undetermined", alias: "K1"},
                   planted: ["a verdict closure IS its note"]) do
      execute_tool(@close, claim: "K1", closure_type: "undetermined")
    end
    assert_equal "open", conn[:frontier_entries].where(quest_id: @quest_id).first.fetch(:state)
  end

  def test_closure_note_forbidden_is_gone_from_the_census
    assert_raises(KeyError, "CLOSURE-NOTE-FORBIDDEN retired by ruling (a)") do
      Kquest::Tools::Texts.error_class("frontier_close", "closure-note-forbidden")
    end
  end
end

Minitest.after_run { puts "FIRST_TRY_EDGES_OK" }
