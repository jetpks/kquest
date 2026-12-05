# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/queries/status_snapshot"

# The `remediate` round's PROMPT (I30 `remediate` — I01 DR-32): the four-part
# assembly, nothing else — the seeded `phase_task_text.remediate` (the three
# fixes in the tools' own words, fix-what-you-find, the REPAIR SUMMARY), no
# overlay unless a quest configures one, the status surface with the DEMANDING
# zero-laws line (remediate is NOT zeros-exempt — `ZEROS_EXEMPT_KINDS` is
# byte-unchanged), and the boundary state's VIOLATIONS block naming each claim
# by K-seq per zero (cap 12 + the honest (+N more), `none` at zero) with the
# RESUMES line and the carried stop marker. No other kind's prompt changes.
# The explore_phase_test chassis (planted history, explicit created_at).
class RemediatePromptTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @seq = 0
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def config
    @config ||= Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
                                                .send(:read_config, quest_row)
  end

  def seed_prompt_rows
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
    OrchestratorFixtures.seed_preamble(conn)
  end

  def plant(kind, round_no:, at:, result: nil)
    row = {user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round_no, state: "complete",
           started_at: at, ended_at: at + 60, created_at: at}
    row[:result] = Sequel.lit("?::jsonb", JSON.generate(result)) if result
    conn[:phases].insert(**row)
    conn[:phases].where(quest_id: @quest_id, kind: kind, round_no: round_no).first[:id]
  end

  # A BARE claim (no terminal, no derivation, no open entry) — bare AND
  # unreferenced (no evidence node).
  def bare_claim
    seq = (@seq += 1)
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "a bare claim the round must close ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    seq
  end

  # A claim that is ONLY unreferenced: a typed terminal (not bare), no evidence.
  def terminal_unreferenced_claim
    seq = bare_claim
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq)
                 .update(terminal_type: "primary-empirical", terminal_basis: "a terminal, no evidence")
    seq
  end

  # A DUAL-ARM claim: a terminal AND a derives_from edge onto a parent.
  def dual_arm_claim(parent_seq:)
    seq = bare_claim
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq)
                 .update(terminal_type: "primary-empirical", terminal_basis: "a terminal beside a derivation")
    child = conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first[:id]
    parent = conn[:claims].where(quest_id: @quest_id, quest_seq: parent_seq).first[:id]
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: child,
                                    parent_claim_id: parent, position: 1)
    seq
  end

  def instructions_for(phase_id)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: config
    ).assemble_context(0).fetch(:instructions)
  end

  def remediate_phase(resumes: "decompose", at: Time.now - 100)
    plant("remediate", round_no: 1, at: at, result: {"resumes_kind" => resumes})
  end

  # ── (i) the four-part assembly ────────────────────────────────────────

  def test_the_prompt_is_the_four_part_assembly_with_the_task_text_teaching_the_three_fixes
    seed_prompt_rows
    bare_claim
    text = instructions_for(remediate_phase)

    preamble_at = text.index("TASK: THE SYSTEM (every work phase carries this preamble")
    task_at = text.index("REMEDIATE — the boundary's three-zeros sweep refused the previous phase")
    status_at = text.index("STATUS: claims=")
    violations_at = text.index("VIOLATIONS (the three zeros this round must clear")
    refute_nil preamble_at
    refute_nil task_at
    refute_nil status_at
    refute_nil violations_at
    assert_operator preamble_at, :<, task_at, "part 1: the task text after the shared preamble"
    assert_operator task_at, :<, status_at, "part 3: the status surface after the task"
    assert_operator status_at, :<, violations_at, "part 4: the boundary state last"
    refute_includes text, "OVERLAY", "no overlay unless a quest configures one (part 2 is empty here)"

    # the three fixes in the definitions' own words — VERBS (the prompt-text
    # abstraction pin: the registry teaches tool names, the prompt never does)
    assert_includes text, "(1) UNREFERENCED"
    assert_includes text, "an evidence node"
    assert_includes text, "a reading you have READ"
    assert_includes text, "NEVER attach a reading that does not support the claim", "never-a-reading-that-does-not-support"
    assert_includes text, "(2) BARE"
    assert_includes text, "a typed terminal"
    assert_includes text, "a derives_from edge"
    assert_includes text, "an open frontier entry"
    assert_includes text, "(3) DUAL-ARM"
    assert_includes text, "TERMINATES or DERIVES"
    # scoped to the TASK TEXT (the seeded row) — the shared DEFINITIONS line
    # in the status surface is the landed constant's and names claim_set itself
    task_text = text[/REMEDIATE — .*?(?=\nTOPIC:)/m]
    refute_nil task_text
    %w[claim_add evidence_add claim_set edge_add frontier_add source_read source_grep].each do |tool|
      refute_includes task_text, tool, "the task text teaches verbs — #{tool} is the registry's to teach"
    end
    # fix what you find + the closing summary
    assert_includes text, "FIX WHAT YOU FIND"
    assert_includes text, "REPAIR SUMMARY"
    assert_includes text, "claim by claim"
    # the status surface carries the counts and the definitions
    assert_match(/STATUS: claims=1 evidence=0 decompose_remaining=0 frontier_open=0 frontier_mass=0 bare_claims=1 unreferenced=1 dual_arm_claims=0/, text)
    assert_includes text, "DEFINITIONS: #{Kquest::Orchestrator::PhaseContract::THREE_ZERO_DEFINITIONS}"
  end

  def test_the_zero_laws_line_is_the_demanding_one_remediate_is_not_exempt
    seed_prompt_rows
    phase_id = remediate_phase
    text = instructions_for(phase_id)

    assert_includes text, "GRAPH ZERO LAWS: the boundary's three-zeros sweep demands bare_claims=0, " \
                          "unreferenced=0, dual_arm_claims=0 before a phase may end."
    refute_includes text, "does NOT halt this phase kind"
    refute_includes Kquest::Orchestrator::PhaseRunner::ZEROS_EXEMPT_KINDS, "remediate"
    assert_equal %w[settle corroborate explore survey], Kquest::Orchestrator::PhaseRunner::ZEROS_EXEMPT_KINDS
  end

  # ── (ii) the VIOLATIONS block ─────────────────────────────────────────

  def test_the_violations_block_names_each_claim_by_k_seq_per_zero_with_the_cap_and_the_overflow
    seed_prompt_rows
    parent = terminal_unreferenced_claim # K1: unreferenced only (a terminal)
    13.times { bare_claim }               # K2..K14: bare AND unreferenced
    dual_arm_claim(parent_seq: parent)   # K15: dual-arm (a terminal beside a derivation)
    zeros = Kquest::Queries::StatusSnapshot.new(conn: conn)
                                        .zero_violations(quest_id: @quest_id, cap: 12)
    # the dual-arm claim carries no evidence either — it is unreferenced too (the zeros overlap)
    assert_equal [13, 15, 1], zeros.values_at(:bare_claims, :unreferenced, :dual_arm_claims).map { |s| s[:count] }
    assert_equal (2..13).to_a, zeros.dig(:bare_claims, :seqs), "quest_seq order, capped at 12"

    text = instructions_for(remediate_phase)

    assert_includes text, "BARE CLAIMS (13): K2 K3 K4 K5 K6 K7 K8 K9 K10 K11 K12 K13 (+1 more)"
    assert_includes text, "UNREFERENCED CLAIMS (15): K1 K2 K3 K4 K5 K6 K7 K8 K9 K10 K11 K12 (+3 more)"
    assert_includes text, "DUAL-ARM CLAIMS (1): K15"
    refute_includes text, "K14", "the overflow is honest — the capped claims are not listed"
    # the counts ARE the status line's (the same three datasets)
    status = Kquest::Queries::StatusSnapshot.new(conn: conn).status_fields(user_id: @user_id, quest_id: @quest_id)
    assert_equal [13, 15, 1], status.values_at(:bare_claims, :unreferenced, :dual_arm_claims)
  end

  def test_the_violations_block_says_none_at_zero_and_the_resumes_line_names_the_refused_kind
    seed_prompt_rows
    refused = plant("decompose", round_no: 2, at: Time.now - 300,
                    result: {"stop" => {"rule_id" => "graph_invalid", "phase_no" => 2, "phase_kind" => "decompose",
                                        "reason" => "the three-zeros sweep refused the boundary (bare=1 unreferenced=1 dual_arm=0)",
                                        "route" => "graph-remediate"}})
    phase_id = plant("remediate", round_no: 1, at: Time.now - 100, result: {"resumes_kind" => "decompose"})

    text = instructions_for(phase_id)

    assert_includes text, "BARE CLAIMS (0): none"
    assert_includes text, "UNREFERENCED CLAIMS (0): none"
    assert_includes text, "DUAL-ARM CLAIMS (0): none"
    assert_match(/^RESUMES: decompose — when the zeros hold, the boundary returns to a NEW round of this kind/, text)
    # the carried stop marker (part 4's existing line) — the provenance of the route
    assert_includes text, "STOP MARKERS: PROCESS_STOP: graph_invalid at phase 2 (decompose) — the three-zeros sweep " \
                          "refused the boundary (bare=1 unreferenced=1 dual_arm=0) — route graph-remediate"
    refute_nil refused
  end

  def test_the_resumes_line_says_none_when_no_refused_kind_is_recorded
    seed_prompt_rows
    text = instructions_for(plant("remediate", round_no: 1, at: Time.now - 100)) # an operator-minted row

    assert_match(/^RESUMES: none — no refused kind is recorded on this row; when the zeros hold the boundary pauses loudly for the operator\./, text)
  end

  # ── (iii) zero-delta for every other kind ─────────────────────────────

  def test_no_other_kind_s_prompt_changed
    seed_prompt_rows
    bare_claim
    decompose_id = plant("decompose", round_no: 1, at: Time.now - 100)
    text = instructions_for(decompose_id)

    refute_includes text, "VIOLATIONS (the three zeros this round must clear"
    refute_includes text, "RESUMES:"
    refute_includes text, "REMEDIATE —"
    assert_includes text, "UNBUILT CHAPTERS: none", "the decompose boundary state is byte-unchanged"
  end

  # ── (iv) the seed rows ────────────────────────────────────────────────

  def test_the_two_seed_rows_carry_their_provenance
    seed_prompt_rows
    task = conn[:tool_config].where(key: "phase_task_text.remediate").first
    refute_nil task
    assert_nil task[:num_value]
    assert_match(/\AI01 DR-32 \(I30 `remediate`/, task[:provenance])
    assert_match(/fix errors that may have occurred/, task[:provenance], "the operator's words, verbatim")
    cap = conn[:tool_config].where(key: "quest.remediate_max_rounds").first
    refute_nil cap
    assert_equal 4, cap[:num_value]
    assert_match(/\AI01 DR-32 \(I30 `remediate`\) — operator ruling 2026-12-05, verbatim: "cap before stop-loud should be 4 consecutive remediate rounds"/, cap[:provenance])
    assert_equal 4, Kquest::Orchestrator::GuardValues::REMEDIATE_MAX_ROUNDS_DEFAULT, "the code fallback mirrors the row"
  end
end
