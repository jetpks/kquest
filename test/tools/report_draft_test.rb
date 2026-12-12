# frozen_string_literal: true

require_relative "../support/tool_rig"

# report_draft — THE SECTION WRITER (I61 `section-drafts`; §G5's rewrite):
# the drafts address `1.1` (the landed free-form key is the UNPLACED
# coercion now); NO version is minted by a write (R4) — `body_sha256` is the
# BINDER's (P12: SHA-256 of the composed section body, the artifact's
# middle); the `version-frozen`/`version-not-draft` classes keep their law
# over explicit labels; the phase guard runs on EVERY write (L12 — the
# landed guard's home `draft_version(create:)` is gone with R4).
class ReportDraftTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../lib/kquest/tools/fixtures/report_draft.md", __dir__)

  def setup
    mint
    # I61: no version is minted by a write, so the phase guard runs BEFORE
    # the write on EVERY call — the session's own phase must be synthesis.
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @tool = build_tool("report_draft")
    # The outline the address resolves against (chapter 1; a filed question
    # → section 1.1).
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                     position: 1, title: "the scope")
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the filed question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
      chapter_set_by: "model"
    )
  end

  def drafts = conn[:section_drafts].where(quest_id: @quest_id)

  def test_sections_write_rows_addressed_by_the_outline
    a = execute_tool(@tool, section: "1.1", deliverable: "the first deliverable")
    b = execute_tool(@tool, section: "1.1", deliverable: "the second deliverable")

    assert_equal 1, drafts.count, "a revise REVISES the row, never an appended twin"
    row = drafts.first
    assert_equal 2, row[:revision]
    assert_equal "the second deliverable", row[:deliverable]
    assert_equal @session[:id], row[:created_session_id]
    assert_nil row[:bound_version_id]
    assert_includes a, "revision 1 written"
    assert_includes b, "revision 2 written"
    assert_empty conn[:report_versions].where(quest_id: @quest_id),
                 "no version is minted by a write (R4)"
  end

  def test_section_too_large_refusal_byte_matched
    assert_refusal("report_draft", "section-too-large",
                   slots: {region: "deliverable", cap: "capped at 20000 chars"},
                   planted: ["the section's deliverable"]) do
      execute_tool(@tool, section: "1.1", deliverable: "x" * 20_001)
    end
    assert_empty drafts, "nothing written (L5)"
  end

  def test_version_frozen_refusal_byte_matched_over_a_bound_label
    execute_tool(@tool, section: "1.1", deliverable: "the bound prose[^1]")
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds (a direct
    # accepted_at plant — the section_review accept arm's own write, R6)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    mint_source(snapshot: "a", added_at: Time.now - 60)
    execute_tool(build_tool("report_bind"))
    version = conn[:report_versions].where(quest_id: @quest_id).first
    conn[:report_versions].where(id: version[:id]).update(
      standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
    )

    assert_refusal("report_draft", "version-frozen", slots: {version: "version 1"},
                   planted: ["version 1"]) do
      execute_tool(@tool, version: "1", section: "1.1", deliverable: "the frozen write[^1]")
    end
  end

  def test_version_not_draft_refusal_byte_matched
    assert_refusal("report_draft", "version-not-draft", slots: {version: "v1"},
                   planted: ["v1"]) do
      execute_tool(@tool, version: "v1", section: "1.1", deliverable: "a phantom write")
    end
    assert_empty drafts, "no section_drafts row (L5)"
    assert_empty conn[:report_versions].where(quest_id: @quest_id), "no report_versions row (L5)"
  end

  # R4: `version: "draft"` (the landed canonical) is a NO-OP — the write
  # lands by address, no version is minted, no second call minted anything.
  def test_the_draft_label_is_a_no_op_and_the_write_lands_by_address
    execute_tool(@tool, version: "draft", section: "1.1", deliverable: "the first")
    text = execute_tool(@tool, version: "draft", section: "1.1", deliverable: "the second")

    assert_includes text, "revision 2 written"
    assert_empty conn[:report_versions].where(quest_id: @quest_id), "no version minted (R4)"
    assert_equal 1, drafts.count
    assert_equal "the second", drafts.first[:deliverable]
  end

  def test_the_v_label_on_a_bound_version_refuses_frozen
    execute_tool(@tool, section: "1.1", deliverable: "the bound prose[^1]")
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds (a direct
    # accepted_at plant — the section_review accept arm's own write, R6)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    mint_source(snapshot: "a", added_at: Time.now - 60)
    execute_tool(build_tool("report_bind"))
    version = conn[:report_versions].where(quest_id: @quest_id).first
    conn[:report_versions].where(id: version[:id]).update(
      standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
    )

    assert_refusal("report_draft", "version-frozen", slots: {version: "version 1"},
                   planted: ["version 1"]) do
      execute_tool(@tool, version: "v1", section: "1.1", deliverable: "the frozen write[^1]")
    end
  end

  def test_an_explicit_version_labels_writes_nothing
    execute_tool(@tool, section: "1.1", deliverable: "the placed prose")
    count_before = drafts.count

    assert_refusal("report_draft", "version-not-draft", slots: {version: "2"}, planted: ["2"]) do
      execute_tool(@tool, version: "2", section: "1.1", deliverable: "the phantom write")
    end
    assert_equal count_before, drafts.count, "nothing written under a phantom label"
  end

  # P12's invariant holds through the NEW shape: the version's body_sha256
  # is the composed section body's — the artifact's MIDDLE, byte-for-byte —
  # and it is the BINDER's write (the drafts mint nothing).
  def test_body_sha256_is_the_binders_middle
    require "digest"
    execute_tool(@tool, section: "1.1", deliverable: "a pinned body[^1]")
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds (a direct
    # accepted_at plant — the section_review accept arm's own write, R6);
    # body_sha256 stays SHA-256 of the composed SECTION body (the frame and
    # the frontier are never in it)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    mint_source(snapshot: "a", added_at: Time.now - 60)
    execute_tool(build_tool("report_bind"))

    version = conn[:report_versions].where(quest_id: @quest_id).first
    artifact = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version[:id])
    # the artifact's bytes after the region line: sections_body + "\n\n" + footnotes
    middle = artifact[(artifact.index("<!-- kq:outline:v1:end -->") +
                       "<!-- kq:outline:v1:end -->".length + 1)..]
    # the chapter's heading renders (its descendant section binds — D2), then
    # the section's heading + deliverable: the composed middle.
    assert_equal Digest::SHA256.hexdigest(
      "\n## 1 the scope\n\n### 1.1 the filed question\na pinned body[^1]\n"
    ), version[:body_sha256],
                 "body_sha256 is SHA-256 of the composed section body (the artifact's middle)"
    assert artifact.include?(middle), "the artifact carries the middle verbatim"
  end

  # The I17 MINOR (I20 Part 6), re-homed (I61: the guard runs on EVERY
  # write, including a revise of an existing section).
  def test_non_synthesis_binding_refuses_phase_not_synthesis_on_every_write
    execute_tool(@tool, section: "1.1", deliverable: "the placed prose")
    conn[:phases].where(id: @session[:phase_id]).update(kind: "decompose")
    phase = conn[:phases].where(id: @session[:phase_id]).first
    assert_equal "decompose", phase[:kind]

    assert_refusal("report_draft", "phase-not-synthesis",
                   slots: {phase: "#{phase[:kind]}(#{phase[:round_no]}/#{phase[:attempt_no]})"},
                   planted: ["verification never edits"]) do
      execute_tool(@tool, section: "1.1", deliverable: "the write that must never land")
    end
    assert_equal "the placed prose", drafts.first[:deliverable],
                 "even a REVISE is refused on a non-synthesis phase (L12)"
    assert_empty conn[:report_versions].where(quest_id: @quest_id)
  end

  # The THIRD REPAIR's proofs ride the REAL ToolHarness (audit + guard +
  # never-raw backstop), not a bare `execute` — the judge's probes' shape.
  def harness_call(tool, **args)
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    guard = supervisor.write_guard_for(@session)
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                              config: config, write_guard: guard)
    Sync do
      harness.invoke(Kquest::Tools.build(tool, conn: conn, session: @session,
                                         ledger: nil, config: default_config, runner: nil),
                     audit_name: tool, **args)
    end
  end

  # FINDING O (the judge's PROBE J, repaired): a chain MEMBER's uuid must
  # address the section for a REVISE — the identity ids are the WHOLE chain's
  # (the survivor's row is found through any member), so the revise takes the
  # UPDATE path under the SURVIVOR's row: `revision 2 written`, ONE row, the
  # identity the survivor's, the audit clean — never the raw
  # uq_section_drafts_quest_collision the un-repaired member branch produced
  # (it returned the member's id ALONE and inserted a colliding twin).
  def test_a_chain_members_uuid_revise_writes_revision_two_under_the_survivor
    chapter = conn[:chapters].where(quest_id: @quest_id).first
    member = conn[:frontier_entries].where(quest_id: @quest_id).first.fetch(:id)
    survivor = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the survivor need",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id),
      parent_id: member, expansion_kind: "refinement",
      expansion_set_by: "model", expansion_reason: "the chain's child"
    )

    assert_includes harness_call("report_draft", section: "1.1",
                                 deliverable: "the first deliverable[^1]"), "revision 1 written"
    row = drafts.exclude(section_question_id: nil).first
    assert_equal survivor, row[:section_question_id],
                 "the first write stores the SURVIVOR's id (the chain's deepest)"

    revise = harness_call("report_draft", section: member.to_s,
                          deliverable: "the member's revise[^1]")
    assert_includes revise, "revision 2 written",
                    "a chain MEMBER's uuid REVISES the survivor's row — got: #{revise.inspect}"
    assert_equal 1, drafts.count, "ONE row — the revise never mints a twin"
    row = drafts.first
    assert_equal survivor, row[:section_question_id], "the identity stays the SURVIVOR's (R2b)"
    assert_equal "the member's revise[^1]", row[:deliverable]
    audit = conn[:tool_calls].where(user_id: @user_id, tool: "report_draft")
                  .order(Sequel.desc(:seq)).first
    assert audit[:ok], "the revise's audit row is ok — got #{audit[:error_class].inspect}"
    assert_nil audit[:error_class], "no error class on a successful revise (never raw)"
  end

  # FINDING F (the judge's PROBE L, repaired): a region is TEXT — the house
  # coercion (`frontier_add`'s `need.to_s` is the precedent), applied after
  # the body coercion: a number renders as its string; an array of strings
  # joins as paragraphs with a blank line (NEVER Ruby's inspect form in a
  # report section); a Hash (a JSON object) is NOT text and reads the frozen
  # EMPTY-DRAFT. No raw class in the audit on any of the three calls.
  def test_a_non_string_region_coerces_to_text_and_a_json_object_refuses_empty_draft
    a = harness_call("report_draft", section: "1.1", deliverable: 12345)
    assert_includes a, "revision 1 written", "a number lands as its string — got: #{a.inspect}"
    assert_includes a, "deliverable 5 chars"
    assert_equal "12345", drafts.first[:deliverable]

    b = harness_call("report_draft", section: "1.1", deliverable: ["para one", "para two"])
    assert_includes b, "revision 2 written", "an array lands as paragraphs — got: #{b.inspect}"
    assert_equal "para one\n\npara two", drafts.first[:deliverable],
                 "the array joins as paragraphs with a blank line, never the inspect form"

    # Through the harness a refusal is an IN-BAND result (the harness
    # rescues the engine error) — byte-matched against the frozen text.
    refused = harness_call("report_draft", section: "1.1", deliverable: {"topic" => "the object"})
    assert_equal({error: Kquest::Tools::Texts.refusal("report_draft", "empty-draft")}, refused,
                 "a JSON object is not text — the frozen EMPTY-DRAFT, byte-identical")
    audit = conn[:tool_calls].where(user_id: @user_id, tool: "report_draft")
                  .order(Sequel.desc(:seq)).first
    assert_equal false, audit[:ok]
    assert_equal "EMPTY-DRAFT", audit[:error_class], "the census class, never a raw one"
    assert_equal "para one\n\npara two", drafts.first[:deliverable],
                 "the refusal wrote nothing (L9)"

    refused_rows = conn[:tool_calls].where(user_id: @user_id, tool: "report_draft", ok: false).to_a
    assert_equal ["EMPTY-DRAFT"], refused_rows.map { |r| r[:error_class] }.uniq,
                 "no raw class in the audit on any of the three calls"
  end

  # I64 `section-review` (AC8, R5/D10): an ACCEPTED section is frozen for its
  # version — the write never reaches update_placed, by address and by the
  # Q<n> alias; the landed version-frozen tests above keep their law.
  def test_an_accepted_section_refuses_the_write_with_its_accepted_revision
    execute_tool(@tool, section: "1.1", deliverable: "the accepted prose[^1]")
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)

    assert_refusal("report_draft", "section-accepted",
                   slots: {section: "1.1", title: "the filed question", revision: 1}) do
      execute_tool(@tool, section: "1.1", deliverable: "the re-opening write")
    end
    assert_equal "the accepted prose[^1]", drafts.first[:deliverable],
                 "the write never reached update_placed"

    assert_refusal("report_draft", "section-accepted",
                   slots: {section: "1.1", title: "the filed question", revision: 1}) do
      execute_tool(@tool, section: "Q1", working: "the re-opening container")
    end
    assert_empty drafts.where(deliverable: "the re-opening write").to_a
    assert_empty drafts.where(working: "the re-opening container").to_a,
                 "a working-only write refuses too — nothing written (L5/L9)"
  end
end
