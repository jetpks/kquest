# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"

# MECHANICAL BEFORE JUDGMENT, AT THE BOUNDARY (I64 `section-review`, AC3):
# the scoped round's prompt carries the machine's typed list BEFORE the first
# turn — the SECTION UNDER REVIEW block with INTENT, the DELIVERABLE, the
# WORKING CONTAINER, WARRANTING CLAIMS, MECHANICAL CHECKS and YOUR VERDICT,
# in that order; the scoped synthesis prompt lists the OPEN DEFECTS; an
# unscoped prompt carries NEITHER block (byte-identical behaviour); the
# SECTIONS block renders the open list and the accepted state; the
# verification instrument is the frozen §S1 text with its logged amendment
# and the synthesis instrument is untouched (D14).
class SectionReviewPromptTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id,
                                     kind: "verification", round_no: 2)
    @session_id = PipelineFixtures.mint_session(conn, user_id: @user_id,
                                                      quest_id: @quest_id,
                                                      phase_id: @phase_id)
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                     position: 1, title: "the prompt chapter")
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the prompt question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @phase_id, chapter_id: chapter,
      chapter_set_by: "model"
    )
    @draft = conn[:section_drafts].insert(
      user_id: @user_id, quest_id: @quest_id,
      section_question_id: conn[:frontier_entries].where(quest_id: @quest_id).first[:id],
      deliverable: "the drafted prose of the section.", revision: 2
    )
    @row = conn[:section_drafts].where(id: @draft).first
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def scope_state(mechanical:, verdicts: {}, verdict: nil)
    state = {section: "1.1", draft_row_id: @row[:id], draft_revision: @row[:revision],
             mechanical: mechanical, verdicts: verdicts}
    state[:verdict] = verdict if verdict
    state[:verdict_section] = "1.1" if verdict
    conn[:phases].where(id: @phase_id).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state))
    )
  end

  def instructions_for(phase_kind)
    conn[:phases].where(id: @phase_id).update(kind: phase_kind)
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: {id: @session_id, user_id: @user_id, quest_id: @quest_id,
                phase_id: @phase_id, model: "test-model", driver: "orchestrator"},
      config: {process: {}}
    )
    contract.assemble_context(0).fetch(:instructions)
  end

  def test_a_scoped_verification_prompt_carries_the_machine_list_before_the_first_turn
    scope_state(mechanical: [
                  {kind: "citation", text: "[^7] does not resolve — the corpus holds 1 sources"},
                  {kind: "citation", text: "[^9] does not resolve — the corpus holds 1 sources"},
                  {kind: "warrant", text: "assertion 1 carries no citation"}
                ])
    prompt = instructions_for("verification")

    assert_includes prompt, "SECTION UNDER REVIEW: 1.1 \"the prompt question\" (Q1) — " \
                            "draft revision 2; review round 1 of at most 3."
    assert_includes prompt, "INTENT: the prompt question"
    assert_includes prompt, "DELIVERABLE (revision 2):"
    assert_includes prompt, "the drafted prose of the section."
    assert_includes prompt, "WORKING CONTAINER (provenance — where the rivals-addressed " \
                            "reading lives; never bound): none"
    assert_includes prompt, "WARRANTING CLAIMS: none"
    assert_includes prompt,
                    "MECHANICAL CHECKS (the machine's — never re-derive them): 2 citation, 1 warrant"
    assert_includes prompt, "   - citation: [^7] does not resolve"
    assert_includes prompt, "   - citation: [^9] does not resolve"
    assert_operator prompt.index("MECHANICAL CHECKS"), :<, prompt.index("YOUR VERDICT"),
                   "the machine's list stands BEFORE the verdict line (L8)"
    assert_includes prompt,
                    'YOUR VERDICT: section_review section:"1.1" verdict:"accept", or ' \
                    'verdict:"defects" with defects:[{kind, text}] — kinds rival, intent, ' \
                    "prose, consistency (citation and warrant are the machine's)"
  end

  def test_the_machine_listing_is_capped_with_the_honest_overflow
    scope_state(mechanical: Array.new(24) { |i| {kind: "warrant", text: "defect #{i + 1}"} })
    prompt = instructions_for("verification")

    assert_equal 20, prompt.scan(/   - warrant: defect /).size,
                 "the listing is capped at 20 lines (L17)"
    assert_includes prompt, "(+4 more)"
  end

  def test_a_scoped_synthesis_prompt_lists_the_open_defects
    scope_state(mechanical: []) # the scoped revise mint carries the scope (D12)
    conn[:section_defects].insert(
      user_id: @user_id, quest_id: @quest_id, section_draft_id: @row[:id],
      draft_revision: 2, kind: "rival", text: "the rival stands unaddressed",
      raised_by_phase_id: @phase_id, raised_by: "model"
    )
    conn[:section_defects].insert(
      user_id: @user_id, quest_id: @quest_id, section_draft_id: @row[:id],
      draft_revision: 2, kind: "intent", text: "the intent drifts",
      raised_by_phase_id: @phase_id, raised_by: "model"
    )
    prompt = instructions_for("synthesis")

    assert_includes prompt, 'SECTION TO REVISE: 1.1 "the prompt question" (Q1) — ' \
                           "draft revision 2; revise exactly this section " \
                           '(report_draft section:"1.1" deliverable:… working:…), ' \
                           "answering each open defect — OPEN DEFECTS (2):"
    assert_includes prompt, "[rival] the rival stands unaddressed"
    assert_includes prompt, "[intent] the intent drifts"
    assert_includes prompt, "DELIVERABLE (revision 2):"
    refute_includes prompt, "YOUR VERDICT", "the revise prompt asks no verdict"
  end

  def test_an_unscoped_prompt_carries_neither_block
    conn[:phases].where(id: @phase_id).update(result: nil)
    %w[verification synthesis].each do |kind|
      prompt = instructions_for(kind)
      refute_includes prompt, "SECTION UNDER REVIEW:", "#{kind}: no scoped block"
      # I66 continuous-acceptance §G6 re-aim (R8): the synthesis instrument's
      # standing section-round clause NAMES the section blocks ("SECTION TO
      # DRAFT or SECTION TO REVISE block") — the law an unscoped prompt
      # carries neither BLOCK is held by the block HEADERS (the colon forms).
      refute_includes prompt, "SECTION TO REVISE:", "#{kind}: no scoped block"
      refute_includes prompt, "SECTION TO DRAFT:", "#{kind}: no scoped block"
      refute_includes prompt, "YOUR VERDICT", "#{kind}: no verdict line"
    end
  end

  def test_the_sections_block_renders_the_open_list_and_the_accepted_state
    # a drafted cell with an open list + an accepted cell
    scope_state(mechanical: [])
    conn[:section_defects].insert(
      user_id: @user_id, quest_id: @quest_id, section_draft_id: @row[:id],
      draft_revision: 2, kind: "prose", text: "tighten",
      raised_by_phase_id: @phase_id, raised_by: "model"
    )
    # a second question drafted and ACCEPTED (its own section cell)
    chapter = conn[:chapters].where(quest_id: @quest_id).first
    second = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the accepted question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @phase_id, chapter_id: chapter[:id],
      chapter_set_by: "model", opened_at: Time.now + 10
    )
    conn[:section_drafts].insert(
      user_id: @user_id, quest_id: @quest_id, section_question_id: second,
      deliverable: "the accepted prose", revision: 3, accepted_at: Time.now
    )
    prompt = instructions_for("synthesis")

    assert_includes prompt, "1.1 \"the prompt question\" (Q1) — drafted r2 (deliverable)" \
                            " — 1 open defects (0 rounds)"
    assert_includes prompt, "1.2 \"the accepted question\" (Q2) — accepted"
  end

  def test_the_verification_instrument_is_the_frozen_text_and_the_synthesis_one_is_untouched
    # I65 §G6 re-aim: the §S1 amendment joins the LEVEL ASSEMBLY sentence and
    # the machine-judged closing-audit sentence (the model-judged audit
    # sentence is deleted) — the frozen instrument, byte for byte, as amended.
    # I66 continuous-acceptance §G6 re-aim (R8): the LEVEL ASSEMBLY sentence
    # gains the levels' ordering clause — sections are accepted in the build,
    # at band boundaries, in their own rounds, never mid-build; every other
    # clause byte-identical.
    frozen = <<~TEXT.strip
      SECTION REVIEW when the prompt carries a SECTION UNDER REVIEW block: this round judges exactly that section's draft and edits nothing — read the deliverable, the working container (where the rivals-addressed reading lives), the intent and the WARRANTING CLAIMS line; the MECHANICAL CHECKS line is the machine's typed list (citations resolve; every assertion carries a warranting claim) — never re-derive it and never list a citation or warrant defect; then record ONE verdict: section_review section:"<address>" verdict:"accept", or verdict:"defects" with defects:[{kind, text}] over rival, intent, prose, consistency — a defects verdict with an empty list stands when the machine's list stands. LEVEL ASSEMBLY when the prompt carries a CHAPTER ASSEMBLY or REPORT ASSEMBLY block: the levels assemble at the quest's terminus — sections are accepted in the build, at band boundaries, in their own rounds, never mid-build; this round judges the level and edits nothing — the mechanical checks over the accepted set are the machine's (never re-derive them); judge whether the sections cohere and none contradicts another (consistency) and whether the chapter's question — the quest's, at the report level — is actually answered (intent); record ONE verdict: section_review level:"chapter" verdict:"accept" (or level:"report"), or verdict:"defects" with defects:[{kind, text, section}] — section: names the accepted section a defect re-opens; omit it for a gap no accepted section owns. A round with NO SECTION UNDER REVIEW and NO LEVEL block is the quest's closing audit: its checks are the machine's (run at the round's end and written to the phase) — end with a short text summary; never re-derive them.
    TEXT
    row = conn[:tool_config].where(key: "phase_task_text.verification").first
    assert_equal frozen, row[:text_value].strip,
                 "the §S1 frozen instrument, byte for byte"
    assert_includes row[:provenance],
                    "amended 2026-12-09 by I64 section-review, a logged instrument change"
    assert_includes row[:provenance],
                    "the quest-level audit clauses are byte-identical"
    assert_includes row[:provenance],
                    "amended 2026-12-09 by I65 ladder-assembly, a logged instrument change"
    assert_includes row[:provenance],
                    "amended 2026-12-10 by I66 continuous-acceptance, a logged instrument change",
                    "the I66 §G4 R8 amendment is logged on the verification instrument"

    synthesis = conn[:tool_config].where(key: "phase_task_text.synthesis").first
    assert_includes synthesis[:text_value],
                    "Write the report FROM THE GRAPH",
                    "the synthesis instrument's D14 span stays open (its seeds.rb span is " \
                    "compared cell to cell by the boundary-state gate)"
    refute_includes synthesis[:provenance], "I64",
                    "no I64 amendment rides the synthesis instrument"
    assert_includes synthesis[:provenance],
                    "amended 2026-12-10 by I66 continuous-acceptance, a logged instrument change",
                    "the I66 §G4 R8 amendment rides the synthesis instrument (the section-round clause + the UNSCOPED round's FINISH CONDITION)"
  end
end
