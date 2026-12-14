# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/tool_rig"

# THE CONTRACT'S SECTIONS BLOCK (I61 `section-drafts`, AC6/R10/D11): the
# synthesis prompt lists the report's outline from the ONE section reader —
# address · title · (Q<n>) · state · the regions' presence — with the honest
# cap and the UNPLACED line beneath. It renders ONLY in synthesis-phase
# prompts and is ABSENT — no heading, no blank line — when the quest has no
# sections and no unplaced drafts (I60's finding E).
class SectionsBlockTest < Minitest::Test
  include ToolRig

  CAP = Kquest::Orchestrator::PhaseContract::SECTIONS_CAP

  def setup
    OrchestratorFixtures.sweep_all(conn)
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
    @session_id = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                      phase_id: @phase_id)
    conn[:tool_config].where(key: "phase_task_text.synthesis").delete
    conn[:tool_config].insert(key: "phase_task_text.synthesis", num_value: nil,
                              text_value: "Write the report.", provenance: "test")
    OrchestratorFixtures.seed_preamble(conn)
    @session = {id: @session_id, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                model: "test-model", driver: "orchestrator"}
    mint_outline
    mint_source(snapshot: "the corpus holds the brinson attribution study",
                added_at: Time.now - 60)
  end

  def teardown
    conn[:report_citations].where(user_id: @user_id).delete
    conn[:section_drafts].where(user_id: @user_id).delete
    conn[:report_versions].where(user_id: @user_id).delete
    conn[:frontier_entries].where(user_id: @user_id).delete
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def mint_outline
    @chapter = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                              position: 1, title: "the scope")
    @q1 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @phase_id, need: "the head question",
                                          chapter_id: @chapter)
    @q2 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @phase_id, need: "the survivor need",
                                          parent_id: @q1, expansion_kind: "refinement",
                                          expansion_set_by: "model",
                                          expansion_reason: "the chain's child")
    @q3 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @phase_id, need: "the second question",
                                          chapter_id: @chapter)
  end

  def contract(kind: "synthesis")
    conn[:phases].where(id: @phase_id).update(kind: kind)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: @session,
      config: {engine: Kquest::Engine.config(conn), tools: {}, process: {},
               model_config: {}, stop_rules: Kquest::Routing::StopRules.rows}
    )
  end

  def block = contract.send(:sections_block)

  def invoke(tool, **args)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                              config: config)
    Sync do
      harness.invoke(Kquest::Tools.build(tool, conn: conn, session: @session, ledger: nil,
                                               config: Kquest::Tools::DEFAULT_CONFIG, runner: nil),
                     audit_name: tool, **args)
    end
  end

  # ── the three states render verbatim ────────────────────────────────────

  def test_the_listing_renders_undrafted_then_drafted_then_bound
    lines = block.split("\n")
    assert_equal "SECTIONS (the report's outline — draft each by address: " \
                 "report_draft section:\"<address>\" deliverable:… working:…; " \
                 "only the deliverable binds):", lines.first,
                 "the header line byte-exact"
    assert_includes lines[1], "1 \"the scope\" — undrafted"
    assert_includes lines[2], "1.1 \"the survivor need\" (Q2) — undrafted"
    assert_includes lines[3], "1.2 \"the second question\" (Q3) — undrafted"

    invoke("report_draft", section: "1.1", deliverable: "the placed prose[^1]",
           working: "the container notes")
    lines = block.split("\n")
    assert_includes lines[2], "1.1 \"the survivor need\" (Q2) — drafted r1 (deliverable, working)",
                 "the regions' presence renders"

    invoke("report_draft", section: "1.2", deliverable: "the second prose[^1]")
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds — both rows plant
    # an ACCEPT first (a direct accepted_at plant, R6's write); an accepted
    # row reads `accepted` (the reader's landed precedence)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    invoke("report_bind")
    lines = block.split("\n")
    assert_includes lines[2], "1.1 \"the survivor need\" (Q2) — accepted"
    assert_includes lines[3], "1.2 \"the second question\" (Q3) — accepted"
    # the landed `bound v<seq>` render: the bound-but-unaccepted shape
    # (cleared acceptance, the pointer kept — the loop never writes it, the
    # R6 re-open clears both fields together)
    conn[:section_drafts].where(deliverable: "the second prose[^1]")
                         .update(accepted_at: nil)
    lines = block.split("\n")
    assert_includes lines[3], "1.2 \"the second question\" (Q3) — bound v1"
  end

  # ── the UNPLACED line beneath, with its keys ────────────────────────────

  def test_the_unplaced_line_renders_beneath_with_its_keys
    invoke("report_draft", section: "9.9", deliverable: "unplaced prose")
    invoke("report_draft", section: "Q99", deliverable: "more unplaced")
    lines = block.split("\n")
    unplaced = lines.find { |l| l.start_with?("UNPLACED ") }
    refute_nil unplaced, "the UNPLACED line renders when unplaced rows exist"
    assert_equal "UNPLACED (staged under a key that is no section — re-issue by address): " \
                 "\"9.9\" r1, \"Q99\" r1", unplaced
  end

  # ── synthesis only; absent with no sections and no unplaced ────────────

  def test_the_block_is_absent_for_other_kinds_and_for_an_empty_outline
    assert_nil contract(kind: "verification").send(:sections_block),
               "a verification prompt carries no SECTIONS line"
    assert_nil contract(kind: "decompose").send(:sections_block)

    # An outline with no sections and no unplaced drafts: ABSENT — no
    # heading, no blank line (I60's finding E).
    conn[:frontier_entries].where(quest_id: @quest_id).delete
    conn[:chapters].where(quest_id: @quest_id).delete
    assert_nil block, "nil, never an empty heading"
    refute_includes contract.send(:instructions), "SECTIONS",
                    "the assembled prompt carries no SECTIONS line at all"
  end

  # ── the cap: a 30-section outline renders the cap and (+N more) ────────

  def test_a_30_section_outline_renders_exactly_the_cap_and_the_overflow
    30.times do |i|
      ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                      phase_id: @phase_id,
                                      need: "the filed question number #{i + 1}",
                                      chapter_id: @chapter)
    end
    lines = block.split("\n")
    section_lines = lines.grep(/\A\d/)
    assert_equal CAP, section_lines.size, "exactly the cap renders (SECTIONS_CAP = #{CAP})"
    overflow = lines.grep(/\A\(\+/).first
    assert_equal "(+#{33 - CAP} more)", overflow,
                 "the honest overflow over the 33 outline cells (the chapter, 1.1, 1.2, + 30 filed)"
  end

  # ── the prompt's byte growth (R10(c)) — a measurement, recorded ────────

  def test_the_prompt_byte_growth_is_measured
    # One question section: the chapter plus ONE filed unary-chain question.
    conn[:frontier_entries].where(quest_id: @quest_id, id: @q3).delete
    one_section = contract.send(:instructions).bytesize

    30.times do |i|
      ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                      phase_id: @phase_id,
                                      need: "the filed question number #{i + 1}",
                                      chapter_id: @chapter)
    end
    thirty_sections = contract.send(:instructions).bytesize

    p one_section_bytes: one_section, thirty_section_bytes: thirty_sections
    assert_operator one_section, :>, 0
    assert_operator thirty_sections, :>, one_section
  end
end

Minitest.after_run { puts "SECTIONS_BLOCK_OK" }
