# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/orchestrator/repair_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/orchestrator/event_publisher"

# I60 first-try-tools — AC3/AC10: the fourth zero `under_parented` rides the
# sweep exactly like the other three (the ONE predicate hash, the status
# line's ids, the boundary, the ladder), told to the model three ways (the
# status line, the DEFECTS block in its three homes, UNDER_PARENTED_LAW
# beside the byte-identical definitions), and repair mode opens to the list
# of the claims it was asked to fix.
class DefectsBlockTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── fixtures ────────────────────────────────────────────────────────

  def complete_phase(kind)
    round = conn[:phases].where(quest_id: @quest_id, kind: kind).count + 1
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round,
                         state: "complete", started_at: Time.now, ended_at: Time.now)
  end

  def open_phase(kind)
    round = conn[:phases].where(quest_id: @quest_id, kind: kind).count + 1
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round,
                         state: "open", started_at: Time.now)
  end

  def phase(kind)
    conn[:phases].where(quest_id: @quest_id, kind: kind).order(Sequel.desc(:round_no)).first
  end

  def preview(event: "phase_complete")
    @runner.preview_boundary(quest_id: @quest_id, event: event)
  end

  def mint_claim(seq, text, terminal: nil)
    conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: seq, text: text,
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
      terminal_type: terminal && terminal[:type], terminal_basis: terminal && terminal[:basis]
    )
  end

  def derive(from_id, to_id, position: 1, kind: "restatement")
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: from_id,
                                    parent_claim_id: to_id, position: position, kind: kind,
                                    kind_set_by: "model")
  end

  def staged_evidence(claim_ids)
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: "fixture snapshot bytes")
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source.fetch(:id), reading: "r",
                                         byte_start: 0, byte_end: 6,
                                         snapshot_byte_count: source[:text].bytesize)
    claim_ids.each_with_index do |cid, i|
      conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                   relation: "supports", claim_id: cid, position: i + 1)
    end
    [source, evidence_id]
  end

  def open_entry(claim_id, need)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: need, uncertainty: 1, relevance: 1, state: "open",
                                   spawned_by_phase_id: complete_phase("decompose"))
  end

  # THE ONE PREDICATE HASH: the fourth zero rides with the other three.

  def test_the_fourth_zero_refuses_an_otherwise_clean_boundary
    parent = mint_claim(1, "the grounding claim", terminal: {type: "definitional-mathematical", basis: "b"})
    child = mint_claim(2, "the mis-declared synthesis")
    derive(child, parent, kind: "synthesis")
    staged_evidence([parent, child])
    open_entry(child, "what the synthesis asserts")
    complete_phase("decompose")

    p = preview
    refute p.fetch(:zeros_ok), "the sweep sees the parent count (operator ruling b)"
    assert_equal 1, p.fetch(:zeros).fetch(:under_parented)
    assert_includes p.fetch(:failing).fetch(:values), "under_parented=1",
                    "the failing check carries the fourth zero's values"

    second = mint_claim(3, "the second grounded parent",
                        terminal: {type: "definitional-mathematical", basis: "b"})
    staged_evidence([second])
    derive(child, second, position: 2, kind: "synthesis")
    p2 = preview
    assert p2.fetch(:zeros_ok), "a second parent clears the zero"
    assert_equal 0, p2.fetch(:zeros).fetch(:under_parented)
  end

  def test_a_redeclare_to_restatement_clears_the_zero
    parent = mint_claim(1, "the grounding claim", terminal: {type: "definitional-mathematical", basis: "b"})
    child = mint_claim(2, "the mis-declared synthesis")
    derive(child, parent, kind: "synthesis")
    staged_evidence([parent, child])
    open_entry(child, "what the synthesis asserts")
    complete_phase("decompose")
    refute preview.fetch(:zeros_ok)

    conn[:claim_derivations].where(claim_id: child).update(kind: "restatement")
    assert preview.fetch(:zeros_ok), "re-declaring restatement on the existing edge is the lawful demote"
  end

  def test_the_fourth_zero_is_exempt_on_the_exempt_kinds
    parent = mint_claim(1, "the grounding claim", terminal: {type: "definitional-mathematical", basis: "b"})
    child = mint_claim(2, "the mis-declared synthesis")
    derive(child, parent, kind: "synthesis")
    staged_evidence([parent, child])
    open_entry(child, "what the synthesis asserts")
    complete_phase("decompose")
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                         round_no: 9,
                         state: "complete", started_at: Time.now, ended_at: Time.now)

    p = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete",
                                 session_id: nil)
    assert p.fetch(:zeros_ok), "ZEROS_EXEMPT_KINDS exempt the fourth zero unchanged"
  end

  def test_evaluate_boundary_names_under_parented_in_the_graph_invalid_reason
    parent = mint_claim(1, "the grounding claim", terminal: {type: "definitional-mathematical", basis: "b"})
    child = mint_claim(2, "the mis-declared synthesis")
    derive(child, parent, kind: "synthesis")
    staged_evidence([parent, child])
    open_entry(child, "what the synthesis asserts")
    complete_phase("decompose")
    phase_row = phase("decompose")
    quest = conn[:quests].where(id: @quest_id).first
    config = @runner.send(:read_config, quest)
    @runner.evaluate_boundary(quest: quest, phase: phase_row, config: config,
                              event: "phase_complete")
    # the fired reason rides the durable phases.result marker (fire_stop!'s
    # write) — the same text the carried-stop provenance renders
    marker = JSON.parse(conn[:phases].where(id: phase_row[:id]).get(Sequel.lit("result::text")).to_s)
    reason = marker&.fetch("stop", {})&.fetch("reason", "").to_s
    assert_includes reason, "under_parented=1",
                    "the graph_invalid reason names the fourth zero (AC3)"
    assert_includes reason, "the three-zeros sweep refused the boundary"
  end

  def test_the_ladder_smoke_gate_refuses_on_under_parented
    parent = mint_claim(1, "the grounding claim", terminal: {type: "definitional-mathematical", basis: "b"})
    child = mint_claim(2, "the mis-declared synthesis")
    derive(child, parent, kind: "synthesis")
    staged_evidence([parent, child])
    open_entry(child, "what the synthesis asserts")
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: complete_phase("decompose"), mode: "autonomous",
                                        driver: "orchestrator", model: "ladder",
                                        transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl")
    ladder = Kquest::Orchestrator::Ladder.new(conn: conn)
    assert_raises(Kquest::Orchestrator::Ladder::GateFailure) do
      ladder.gate_smoke!(@quest_id, session_id)
    end
  end

  # ── the status line lists the offending claims (D6, §S1.11) ─────────

  def test_status_lists_the_offending_claims_with_the_plus_n_more
    10.times do |i|
      mint_claim(i + 1, "bare claim #{i + 1}")
    end
    parent = mint_claim(11, "the grounding claim", terminal: {type: "definitional-mathematical", basis: "b"})
    child = mint_claim(12, "the mis-declared synthesis")
    derive(child, parent, kind: "synthesis")
    staged_evidence([parent])

    session = {id: nil, user_id: @user_id, quest_id: @quest_id, phase_id: nil, model: "t"}
    out = Sync { Kquest::Tools.build("status", conn: conn, session: session, ledger: nil,
                                     config: Kquest::Tools::DEFAULT_CONFIG).execute }
    assert_includes out, "bare_claims=10 [K1, K2, K3, K4, K5, K6, K7, K8, +2 more]",
                    "the first 8 K-names in quest_seq order, then +N more (§S1.11)"
    assert_includes out, "unreferenced=11 [K1, K2, K3, K4, K5, K6, K7, K8, +3 more]"
    assert_includes out, "under_parented=1 [K12]"
    assert_includes out, "dual_arm_claims=0"
  end

  # ── the DEFECTS block (D5, §S1.10) ──────────────────────────────────

  # A quest with ONE claim of each defect: K1 bare, K2 unreferenced,
  # K3 dual-arm, K4 under-parented — no fifth claim.
  def plant_one_of_each
    mint_claim(1, "the bare claim")
    unreferenced = mint_claim(2, "the unreferenced claim",
                              terminal: {type: "primary-empirical", basis: "b"})
    dual = mint_claim(3, "the dual-arm claim", terminal: {type: "primary-empirical", basis: "b"})
    dual_parent = mint_claim(4, "the dual parent")
    derive(dual, dual_parent)
    parent = mint_claim(5, "the grounding claim", terminal: {type: "definitional-mathematical", basis: "b"})
    child = mint_claim(6, "the mis-declared synthesis")
    derive(child, parent, kind: "synthesis")
    staged_evidence([dual_parent, parent, child])
    open_entry(child, "what the synthesis asserts")
    _ = unreferenced
    complete_phase("decompose")
  end

  def block_for(quest_id: @quest_id)
    Kquest::Queries::DefectsBlock.call(conn: conn, quest_id: quest_id)
  end

  def test_the_block_names_each_flagged_claim_under_its_label_with_its_fix
    plant_one_of_each
    block = block_for
    refute_nil block, "a red quest renders the block"
    assert block.start_with?("DEFECTS (one line per claim — fix each with the named call; " \
                             "the STATUS counts are these lines'):"),
           "the frozen header (§S1.10)"
    assert_includes block, 'BARE K1 "the bare claim" — no terminal, no derivation, no open entry — ' \
                           'fix: claim_set node:"K1" terminal:{"type":"<definitional-mathematical|primary-empirical|residual-uncertainty>","basis":"…"}, ' \
                           'or edge_add from:"K1" to:"K<parent>", or frontier_add claim:"K1" need:"…"'
    assert_includes block, 'UNREFERENCED K2 "the unreferenced claim" — no evidence anchor — ' \
                           'fix: evidence_add src:"C<n>" byte_start:… byte_end:… reading:"…" supports:["K2"] ' \
                           'with a range a serving tool served (source_read / source_grep first)'
    assert_includes block, "DUAL-ARM K3", "the dual-arm line names the claim"
    assert_includes block, "terminal primary-empirical AND derives_from K4"
    assert_includes block, 'fix: claim_set node:"K3" terminal:null (to derive)'
    assert_includes block, "UNDER-PARENTED K6", "the fourth line kind (D5)"
    assert_includes block, "kind synthesis with 1 parent(s) (K5)"
    assert_includes block, "a synthesis or accumulation asserts two or more"
    assert_includes block, 'fix: edge_add from:"K6" to:"K<n>" for each remaining parent, ' \
                           'or edge_add from:"K6" to:"K5" kind:"restatement" to re-declare'
    flagged = block.scan(/\bK\d+\b/).uniq.sort
    assert_equal %w[K1 K2 K3 K4 K5 K6], flagged,
                 "no fifth claim — every K named is flagged by the counts (AC10)"
  end

  def test_a_clean_quest_renders_no_block
    parent = mint_claim(1, "terminated", terminal: {type: "definitional-mathematical", basis: "b"})
    staged_evidence([parent])
    assert_nil block_for, "no zero red — no block (the homes render it only while a zero is red)"
  end

  # ── the three homes (the block + the law ride beside the definitions) ─

  def contract_config(process_config: {})
    {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
     process: process_config, model_config: {}, stop_rules: []}
  end

  def phase_contract(kind: "decompose")
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: phase(kind),
      session: {id: nil, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase(kind)&.fetch(:id), model: "t"},
      config: contract_config
    )
  end

  def test_the_block_and_the_law_ride_the_phase_prompt
    plant_one_of_each
    surface = phase_contract.send(:status_surface)
    assert_includes surface, "DEFECTS (one line per claim",
                    "the block rides every phase prompt while a zero is red (D5)"
    assert_includes surface, Kquest::Orchestrator::PhaseContract::UNDER_PARENTED_LAW,
                    "the parent-count law rides beside the definitions (D4)"
    assert_includes surface, "UNDER-PARENTED K6"
  end

  def test_the_law_rides_the_turn_end_remediation_message
    plant_one_of_each
    message = phase_contract(kind: "corroborate").terminal_remediation
    refute_nil message, "a red boundary teaches at the turn end"
    assert_includes message, Kquest::Orchestrator::PhaseContract::UNDER_PARENTED_LAW
    assert_includes message, "DEFECTS (one line per claim"
    assert_includes message, "under_parented=1"
  end

  def test_the_law_and_the_block_ride_the_repair_prompt
    plant_one_of_each
    conn[:quests].where(id: @quest_id).update(state: "paused")
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: phase("decompose")&.fetch(:id),
                                        mode: "interactive", driver: "operator",
                                        purpose: "repair", model: "repair")
    contract = Kquest::Orchestrator::RepairContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: phase("decompose"),
      session: {id: session_id, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase("decompose")&.fetch(:id), model: "repair"},
      config: contract_config, ledger: nil
    )
    text = contract.send(:instructions)
    assert_includes text, Kquest::Orchestrator::PhaseContract::UNDER_PARENTED_LAW,
                    "the repair prompt carries the law (the third home)"
    assert_includes text, "DEFECTS (one line per claim"
    assert_includes text, "UNDER-PARENTED K6"
    # the repair mode opens to the list of the claims it was asked to fix:
    assert_includes text, "BARE K1", "the block names the claims (AC10)"
  end

  # ── the definitions stay byte-identical; the landed VIOLATIONS too ────

  BASE_DEFINITIONS =
    "bare_claims = a claim with NO terminal, NO derives_from edge, and NO open " \
    "frontier entry — neither terminated, nor derived, nor marked open work; " \
    "unreferenced = a claim with NO evidence anchor; dual_arm_claims = a claim " \
    "carrying BOTH a terminal AND derives_from edges — a claim " \
    "TERMINATES or DERIVES, never both (clear the terminal via claim_set first)".freeze

  def test_the_definitions_are_byte_identical_to_the_base_literal
    assert_equal BASE_DEFINITIONS, Kquest::Orchestrator::PhaseContract::THREE_ZERO_DEFINITIONS,
                 "D4: the frozen constant is never re-worded — the fourth condition rides BESIDE it"
  end

  def test_the_landed_violations_lines_stay_byte_identical
    plant_one_of_each
    contract = phase_contract(kind: "decompose")
    lines = contract.send(:violations_lines)
    assert lines.grep(/\ABARE CLAIMS \(/).length == 1
    assert lines.grep(/\AUNREFERENCED CLAIMS \(/).length == 1
    assert lines.grep(/\ADUAL-ARM CLAIMS \(/).length == 1
    assert_empty lines.grep(/UNDER-PARENTED CLAIMS/),
                 "I30's VIOLATIONS block keeps its three labels byte-identical (D5) — the fourth rides the DEFECTS block"
  end
end

Minitest.after_run { puts "DEFECTS_BLOCK_OK" }
