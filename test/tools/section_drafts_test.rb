# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/tool_rig"
require "digest"

# THE SECTION WRITER (I61 `section-drafts`, AC2) — every "accepts" clause
# with the exact natural input, every refusal with the exact wrong input,
# EVERY CALL THROUGH THE REAL ToolHarness#invoke (the savepoint, the guards,
# the audit row — never a helper that bypasses it). The outline: chapter 1,
# the chain Q1→Q2 at 1.1 with survivor Q2, Q3 at 1.2.
#
# A refusal returns IN BAND through the harness ({error: the frozen line}),
# so the byte-match reads the outcome hash and the audit row carries the
# census-able error_class — the never-raw sweep in ToolRig#teardown holds.
class SectionDraftsWriterTest < Minitest::Test
  include ToolRig

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    @harness = harness_for(@session)
    mint_outline
    mint_source(snapshot: "the corpus holds the brinson attribution study",
                added_at: Time.now - 60)
  end

  def teardown
    return unless @user_id

    conn[:report_citations].where(user_id: @user_id).delete
    conn[:section_drafts].where(user_id: @user_id).delete
    conn[:report_versions].where(user_id: @user_id).delete
    conn[:frontier_entries].where(user_id: @user_id).delete
    Kquest::Engine::SessionSupervisor.registry_clear
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── the world ───────────────────────────────────────────────────────────

  def harness_for(session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger, config: config)
  end

  def mint_outline
    @chapter = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                              position: 1, title: "the scope")
    @q1 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the head question",
                                          chapter_id: @chapter)
    @q2 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the survivor need",
                                          parent_id: @q1, expansion_kind: "refinement",
                                          expansion_set_by: "model",
                                          expansion_reason: "the chain's child")
    @q3 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the second question",
                                          chapter_id: @chapter)
  end

  def build_tool_for(session, name, config: nil)
    Kquest::Tools.build(name, conn: conn, session: session, ledger: nil,
                        config: config || default_config, runner: nil)
  end

  def invoke(tool, **args)
    Sync { @harness.invoke(build_tool(tool), audit_name: tool, **args) }
  end

  def drafts = conn[:section_drafts].where(quest_id: @quest_id)

  def the_row = drafts.first

  def assert_refused(tool, class_id, slots: {}, planted: [])
    out = assert_refused_body(tool, class_id, slots: slots, planted: planted) { yield }
    row = conn[:tool_calls].where(user_id: @user_id, tool: tool).order(Sequel.desc(:seq)).first
    assert_equal false, row[:ok], "the audit row is a refusal (ok=false)"
    assert_equal Kquest::Tools::Texts.error_class(tool, class_id), row[:error_class],
                 "the census-able rule-id token is the error_class (DR-01)"
    out
  end

  def assert_refused_body(tool, class_id, slots: {}, planted: [])
    out = yield
    assert_instance_of Hash, out, "a refusal returns IN BAND through the harness"
    expected = Kquest::Tools::Texts.refusal(tool, class_id, **slots)
    assert_equal expected, out.fetch(:error),
                 "byte-matched against the runtime-parsed frozen fixtures/#{tool}.md line"
    slots.each_value { |v| assert_includes out.fetch(:error), v.to_s }
    planted.each { |v| assert_includes out.fetch(:error), v.to_s }
    out
  end

  # ── AC2(a): the dotted address accepts ─────────────────────────────────

  def test_a_the_dotted_address_writes_the_sections_row
    out = invoke("report_draft", section: "1.1",
                 deliverable: "Brinson, Hood and Beebower attribute the variance to policy[^1].",
                 working: "Rival reading checked — see K1")

    row = the_row
    refute_nil row, "a placed draft row stands"
    assert_equal @q2, row[:section_question_id], "the stored identity is the SURVIVOR's id"
    assert_equal 1, row[:revision]
    assert_equal "Brinson, Hood and Beebower attribute the variance to policy[^1].",
                 row[:deliverable], "the deliverable stored byte-equal"
    assert_equal "Rival reading checked — see K1", row[:working], "the container stored byte-equal"
    assert_equal @session[:id], row[:created_session_id]
    assert_nil row[:bound_version_id]
    assert_equal "section 1.1 \"the survivor need\" (Q2) — revision 1 written " \
                 "(deliverable 64 chars, working 30 chars)", out,
                 "the reply names address, title, alias, revision and both regions' counts"
    assert conn[:tool_calls].where(user_id: @user_id, tool: "report_draft")
      .order(Sequel.desc(:seq)).first[:ok], "the audit row reads ok=true"
  end

  # ── AC2(b): the alias, a chain member, the chapter, the uuid ───────────

  def test_b_the_alias_a_chain_member_the_chapter_and_a_uuid_all_resolve
    out = invoke("report_draft", section: "Q2", deliverable: "via the alias[^1]")
    assert_equal @q2, the_row[:section_question_id]
    assert_includes out, "section 1.1", "the alias lands on the section"

    invoke("report_draft", section: "Q1", deliverable: "via the chain member[^1]")
    assert_equal @q2, the_row[:section_question_id],
                 "a chain MEMBER resolves to its section's SURVIVOR (L21)"
    assert_equal 2, the_row[:revision], "ONE row for the section"

    out = invoke("report_draft", section: "1", deliverable: "the chapter's own prose")
    chapter_row = drafts.exclude(section_chapter_id: nil).first
    refute_nil chapter_row, "a chapter section IS draftable (D2)"
    assert_equal @chapter, chapter_row[:section_chapter_id]
    assert_includes out, "section 1 \"the scope\" — revision 1 written",
                    "a chapter carries no (Q<n>) alias"

    out = invoke("report_draft", section: @q3.to_s, deliverable: "via the uuid[^1]")
    row = drafts.where(section_question_id: @q3).first
    refute_nil row, "the question's uuid resolves to 1.2"
    assert_includes out, "section 1.2 \"the second question\" (Q3)"
  end

  # ── AC2(c): a revise omits a region and keeps the other, both ways ─────

  def test_c_a_revise_omits_a_region_and_keeps_the_other_both_ways
    invoke("report_draft", section: "1.1", deliverable: "the first deliverable[^1]",
           working: "the first working notes")

    invoke("report_draft", section: "1.1", working: "new notes only")
    row = the_row
    assert_equal "the first deliverable[^1]", row[:deliverable],
                 "the omitted deliverable is KEPT byte-identical"
    assert_equal "new notes only", row[:working]
    assert_equal 2, row[:revision]
    assert_equal 1, drafts.count, "ONE row for the section — never an appended twin"

    out = invoke("report_draft", section: "1.1", deliverable: "revised prose[^1]")
    row = the_row
    assert_equal "new notes only", row[:working], "the omitted working is KEPT"
    assert_equal "revised prose[^1]", row[:deliverable]
    assert_equal 3, row[:revision]
    assert_equal "section 1.1 \"the survivor need\" (Q2) — revision 3 written " \
                 "(deliverable 17 chars, working kept)", out
  end

  # ── AC2(d): too little to be a draft refuses, teaching ─────────────────

  def test_d_too_little_to_be_a_draft_refuses_teaching
    assert_refused("report_draft", "empty-draft") do
      invoke("report_draft", section: "1.1", deliverable: "  ", working: "")
    end
    assert_refused("report_draft", "empty-draft") do
      invoke("report_draft", section: "1.2")
    end
    assert_refused("report_draft", "empty-draft",
                   planted: ["a section draft is section:\"<an outline address>\""]) do
      invoke("report_draft", deliverable: "prose")
    end
    assert_equal 0, drafts.count, "nothing written behind any of the three (L9)"
  end

  # ── AC2(e): the write cap, per region ──────────────────────────────────

  def test_e_the_write_cap_refuses_per_region
    assert_refused("report_draft", "section-too-large",
                   slots: {region: "deliverable", cap: "capped at 20000 chars"},
                   planted: ["the section's deliverable"]) do
      invoke("report_draft", section: "1.1", deliverable: "x" * 20_001)
    end
    assert_refused("report_draft", "section-too-large",
                   slots: {region: "working", cap: "capped at 20000 chars"},
                   planted: ["the section's working"]) do
      invoke("report_draft", section: "1.1", working: "x" * 20_001)
    end
    assert_equal 0, drafts.count, "nothing written behind either cap refusal"
  end

  # ── AC2(f): verification never edits (L12) — on EVERY write ────────────

  def test_f_verification_never_edits_including_a_revise
    invoke("report_draft", section: "1.1", deliverable: "the placed prose[^1]")
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    phase = conn[:phases].where(id: @session[:phase_id]).first

    assert_refused("report_draft", "phase-not-synthesis",
                   slots: {phase: "verification(#{phase[:round_no]}/#{phase[:attempt_no]})"}) do
      invoke("report_draft", section: "1.2", deliverable: "a fresh write[^1]")
    end
    assert_refused("report_draft", "phase-not-synthesis",
                   slots: {phase: "verification(#{phase[:round_no]}/#{phase[:attempt_no]})"}) do
      invoke("report_draft", section: "1.1", deliverable: "a revise of an existing section")
    end
    assert_equal 1, drafts.count, "nothing written behind either refusal"
    assert_equal "the placed prose[^1]", the_row[:deliverable], "the revise never landed"
  end

  # ── AC2(g): VERSION-FROZEN guards exactly the append-only law ──────────

  def test_g_version_frozen_guards_the_bound_label_and_the_bound_section_stays_revisable
    invoke("report_draft", section: "1.1", deliverable: "the bound prose[^1]")
    invoke("report_draft", section: "1.2", deliverable: "the second bound prose[^1]")
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds — 1.2 plants an
    # ACCEPT (a direct accepted_at plant, R6's write); 1.1 stays DRAFTED, so
    # the revise leg below revises it freely (a drafted write never refuses;
    # an accepted section's revise IS refused — SECTION-ACCEPTED)
    conn[:section_drafts].where(deliverable: "the second bound prose[^1]")
                         .update(accepted_at: Time.now)
    invoke("report_bind")
    assert conn[:report_versions].where(quest_id: @quest_id, standing: true).first,
           "v1 bound standing"

    assert_refused("report_draft", "version-frozen", slots: {version: "version 1"}) do
      invoke("report_draft", version: "v1", section: "1.1", deliverable: "a frozen write[^1]")
    end
    assert_refused("report_draft", "version-not-draft", slots: {version: "7"}) do
      invoke("report_draft", version: "7", section: "1.1", deliverable: "a phantom write[^1]")
    end

    # …and a section carried by the bound version is freely revised with no
    # version, in a NEW synthesis session (G10: minted on a NEW phase row,
    # the harness built with no supervisor guard — never two LIVE rows).
    phase = conn[:phases].where(id: @session[:phase_id]).first
    phase = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis",
                                 round_no: phase[:round_no], attempt_no: phase[:attempt_no] + 1)
    session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                  phase_id: phase)
    next_session = {id: session, user_id: @user_id, quest_id: @quest_id, phase_id: phase,
                    model: "test-model", driver: "orchestrator"}
    out = Sync do
      harness_for(next_session).invoke(build_tool_for(next_session, "report_draft"),
                                       audit_name: "report_draft",
                                       section: "1.1", deliverable: "a new revision")
    end
    assert_instance_of String, out, "no refusal for the address write: #{out.inspect}"
    row = drafts.where(section_question_id: @q2).first
    assert_equal 2, row[:revision], "revision + 1"
    assert_nil row[:bound_version_id], "the new revision is unbound until a bind carries it"
    assert_equal 1, conn[:section_drafts].where(quest_id: @quest_id,
                                                section_question_id: @q2).count, "ONE row"
    assert_equal 2, conn[:section_drafts].where(quest_id: @quest_id).count,
                 "the second write: 1.1 revised in place, 1.2 untouched"
  end

  # ── AC2(h): the old shape is a coercion, not a refusal ─────────────────

  def test_h_the_old_shape_coerces_and_the_free_form_key_stages_unplaced
    out = invoke("report_draft", section: "1.1", body: "the old shape's prose[^1]")
    assert_equal "the old shape's prose[^1]", the_row[:deliverable], "body IS the deliverable"
    assert_includes out, "(body → deliverable)", "the reply notes the coercion"

    out = invoke("report_draft", section: "findings/brinson-attribution", body: "free-form prose")
    row = drafts.exclude(stage_key: nil).first
    refute_nil row, "staged UNPLACED"
    assert_equal "findings/brinson-attribution", row[:stage_key]
    assert_nil row[:section_question_id] && row[:section_chapter_id], "no section identity"
    assert_equal 1, row[:revision]
    assert_includes out, "staged UNPLACED under \"findings/brinson-attribution\" (revision 1)"
    assert_includes out, 'SECTIONS: 1 "the scope", 1.1 "the survivor need" (Q2), ' \
                        '1.2 "the second question" (Q3)',
                     "the reply lists the outline's sections — never a refusal, never a drop"
  end

  # ── AC2(i): the new shape that resolves to nothing stages the same way ─

  def test_i_an_unresolvable_address_stages_unplaced_visibly
    out = invoke("report_draft", section: "9.9", deliverable: "prose")
    assert_equal "9.9", drafts.exclude(stage_key: nil).first[:stage_key]
    assert_includes out, "staged UNPLACED under \"9.9\" (revision 1)"

    out = invoke("report_draft", section: "Q99", deliverable: "prose")
    assert_equal "Q99", drafts.exclude(stage_key: nil).order(Sequel[:stage_key]).last[:stage_key]
    assert_includes out, "staged UNPLACED under \"Q99\" (revision 1)"
    assert_includes out, "no section of the outline is addressed by it"
  end

  # ── AC2(j): an unplaced draft is keyed and consumed ────────────────────

  def test_j_an_unplaced_draft_replaces_by_key_and_is_consumed_by_a_byte_identical_place
    invoke("report_draft", section: "findings/brinson-attribution", body: "re-written")
    invoke("report_draft", section: "findings/brinson-attribution", body: "re-written")
    row = drafts.exclude(stage_key: nil).first
    assert_equal "re-written", row[:deliverable], "the re-issue REPLACES its text"
    assert_equal 2, row[:revision]
    assert_equal 1, drafts.exclude(stage_key: nil).count, "ONE row for the key"

    out = invoke("report_draft", section: "1.2", deliverable: "re-written")
    assert_nil drafts.exclude(stage_key: nil).first, "the unplaced row was DELETED (consumed)"
    assert_equal "re-written",
                 drafts.where(section_question_id: @q3).first[:deliverable],
                 "the text placed at 1.2"
    assert_includes out,
                    " — consumed the unplaced draft \"findings/brinson-attribution\"",
                    "the reply names the consumption"
  end

  # ── AC2(k): every refusal precedes any write ───────────────────────────

  def test_k_every_refusal_precedes_any_write
    invoke("report_draft", section: "1.1", deliverable: "the standing prose[^1]")
    count_before = conn[:section_drafts].where(quest_id: @quest_id).count

    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    assert_refused("report_draft", "phase-not-synthesis", slots: {phase: "verification(1/1)"}) do
      invoke("report_draft", section: "1.2", deliverable: "never lands[^1]")
    end
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    assert_refused("report_draft", "empty-draft") do
      invoke("report_draft", section: "1.2", deliverable: " ")
    end
    assert_refused("report_draft", "section-too-large",
                   slots: {region: "deliverable", cap: "capped at 20000 chars"}) do
      invoke("report_draft", section: "1.2", deliverable: "x" * 20_001)
    end
    assert_refused("report_draft", "version-not-draft", slots: {version: "9"}) do
      invoke("report_draft", version: "9", section: "1.2", deliverable: "never lands[^1]")
    end

    assert_equal count_before, conn[:section_drafts].where(quest_id: @quest_id).count,
                 "the section_drafts count is unchanged behind every refusal"
    assert_equal "the standing prose[^1]", the_row[:deliverable], "the store is unchanged"
  end
end

Minitest.after_run { puts "SECTION_WRITER_OK" }
