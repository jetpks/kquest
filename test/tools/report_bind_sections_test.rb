# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require "digest"
require "stringio"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../support/tool_rig"

# THE MECHANICAL BINDING GATE (I61 `section-drafts`, AC4) — every clause
# through the REAL ToolHarness#invoke, with the standing pointer released
# between binds where a second bind is needed (D41 — the landed
# `release_standing_pointer` shape). The bind composes from DELIVERABLES
# plus the frozen outline, in outline order; the working container NEVER
# binds; the citation pass runs per deliverable; versions are MINTED here.
class ReportBindSectionsTest < Minitest::Test
  include ToolRig

  DELIVERABLE_1 = "Brinson attributes the variance to policy[^1]."
  DELIVERABLE_2 = "Net of costs the premium persists[^1]."
  # D15's hostile need: a forged heading line, a citation and a hash — all
  # inside the TITLE, never in a deliverable.
  HOSTILE_NEED = "the second question\n## a-forged-heading\n[^1] and kb:src:abc"

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    @harness = harness_for(@session)
    mint_outline
    @source = mint_source(snapshot: "the corpus holds the brinson attribution study",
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

  # ── the world (AC4's outline: chapter 1; 1.1 survivor Q2; 1.2) ─────────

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
                                          phase_id: @session[:phase_id], need: HOSTILE_NEED,
                                          chapter_id: @chapter)
  end

  def invoke(tool, **args)
    Sync { @harness.invoke(build_tool(tool), audit_name: tool, **args) }
  end

  def drafts = conn[:section_drafts].where(quest_id: @quest_id)

  def versions = conn[:report_versions].where(quest_id: @quest_id)

  def draft_two_sections
    invoke("report_draft", section: "1.1", deliverable: DELIVERABLE_1,
           working: "CONTAINER-MARKER-4C rival reading notes")
    invoke("report_draft", section: "1.2", deliverable: DELIVERABLE_2)
  end

  def assert_refused(tool, class_id, slots: {}, planted: [])
    out = yield
    assert_instance_of Hash, out, "a refusal returns IN BAND through the harness"
    expected = Kquest::Tools::Texts.refusal(tool, class_id, **slots)
    assert_equal expected, out.fetch(:error),
                 "byte-matched against the runtime-parsed frozen fixtures/#{tool}.md line"
    slots.each_value { |v| assert_includes out.fetch(:error), v.to_s }
    planted.each { |v| assert_includes out.fetch(:error), v.to_s }
    row = conn[:tool_calls].where(user_id: @user_id, tool: tool).order(Sequel.desc(:seq)).first
    assert_equal false, row[:ok], "the audit row is a refusal (ok=false)"
    assert_equal Kquest::Tools::Texts.error_class(tool, class_id), row[:error_class],
                 "the census-able rule-id token is the error_class"
    out
  end

  def release_standing_pointer
    conn.transaction do
      conn[:report_versions].where(quest_id: @quest_id, standing: true).update(standing: false)
    end
  end

  # I65 §S2.5 §G6 re-aim — the bind's set is the ACCEPTED set only: a case
  # that bound DRAFTED prose plants an ACCEPT first (a direct accepted_at
  # plant under the fixture transaction — the section_review accept arm's
  # own write, R6). The unaccepted section stays ABSENT from the artifact
  # and named in the frontier, never stubbed.
  def accept_section(prose)
    drafts.where(deliverable: prose).update(accepted_at: Time.now)
  end

  # ── AC4(a): the bind composes deliverables + the frozen outline ────────

  def test_a_binds_from_deliverables_in_outline_order_with_the_frozen_region
    draft_two_sections
    # I65 §G6 re-aim: both sections are ACCEPTED first — the bind's set is
    # the accepted set (§S2.5); the artifact's composition is unchanged
    accept_section(DELIVERABLE_1)
    accept_section(DELIVERABLE_2)
    out = invoke("report_bind")

    version = versions.order(Sequel.desc(:version_seq)).first
    refute_nil version, "the version was MINTED at the bind (R4)"
    assert_equal 1, version[:version_seq]
    assert_equal @session[:id], version[:created_session_id]
    assert version[:standing]
    assert version[:bound_at]
    assert_equal "i02-9/i14", version[:binding_pass]

    artifact = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version[:id])
    expected_middle = "\n## 1 the scope\n\n### 1.1 the survivor need\n#{DELIVERABLE_1}\n\n" \
                      "### 1.2 the second question ## a-forged-heading [^1] and kb:src:abc\n" \
                      "#{DELIVERABLE_2}\n"
    body = artifact[(artifact.index(Kquest::Queries::OutlineRegion::END_MARKER) + Kquest::Queries::OutlineRegion::END_MARKER.length + 1)..]
    assert body.start_with?(expected_middle),
           "outline order: the chapter heading, then 1.1, then 1.2 — got #{body[0, 200].inspect}"
    assert_equal 5, artifact.scan(/^\#{2,4} /).count,
                 "a heading is ONE line (D15): the hostile need forged nothing — the frame's heading, " \
                 "the chapter heading, the two section headings and the machine's frontier heading " \
                 "(I65 §G6: the frame precedes the scans; the frontier joins the bound body)"
    refute_includes artifact, "a-forged-heading\n", "no forged heading line stands alone"

    region = Kquest::Queries::OutlineRegion.render(
      Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @quest_id)
    )
    # I65 §G6 re-aim: the machine-written FRAME precedes the region (the frame
    # is composed before the scans and never scanned; the region's own bytes
    # are unchanged and still ride whole, never cut)
    assert artifact.start_with?("<!-- kq:frame:v1:begin -->"), "the frame is the artifact's head"
    region_at = artifact.index(region)
    refute_nil region_at, "the frozen outline region rides whole (never cut by the frame)"
    assert region_at.positive?, "the region rides after the frame (the composition order)"
    refute_nil Kquest::Queries::OutlineRegion.parse(artifact),
               "the region parses (v1 keys unchanged)"
    assert_equal Digest::SHA256.hexdigest(expected_middle), version[:body_sha256],
                 "body_sha256 is the artifact's MIDDLE (P12's invariant, byte-for-byte)"

    assert_equal [version[:id]],
                 drafts.where { bound_version_id !~ nil }.select(:bound_version_id)
                       .map { |r| r[:bound_version_id] }.uniq,
                 "bound_version_id set on exactly the two bound rows"
    assert_equal 1, conn[:report_citations].where(quest_id: @quest_id).count,
                 "citation rows exactly once (the ordinals are dense)"
    assert_equal "report_bind: version 1 bound — citations=1 ordinals dense footnote " \
                 "block rendered standing=true — sections=2 bound of 3 in the outline; " \
                 "unplaced drafts not bound: 0", out,
                 "the landed prefix byte-identical, then the sections clause"
  end

  # ── AC4(b): a SUBSET binds — the rest absent, not stubbed ──────────────

  def test_b_a_subset_binds_and_the_rest_are_absent_never_stubbed
    invoke("report_draft", section: "1.1", deliverable: DELIVERABLE_1)
    # 1.2 drafted with NO deliverable (working only) and chapter 1 undrafted.
    invoke("report_draft", section: "1.2", working: "notes that never bind")
    # I65 §G6 re-aim: the ACCEPTED 1.1 is what binds (§S2.5) — the undelivered
    # 1.2 stays absent, never stubbed
    accept_section(DELIVERABLE_1)
    # A chapter with NOTHING bound under it: an empty second chapter joins
    # the outline for this arm alone (AC4(b)'s no-heading case).
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                   position: 2, title: "the empty scope")
    out = invoke("report_bind")

    version = versions.first
    artifact = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version[:id])
    body = artifact[(artifact.index(Kquest::Queries::OutlineRegion::END_MARKER) + Kquest::Queries::OutlineRegion::END_MARKER.length + 1)..]
    assert_includes body, "## 1 the scope",
                    "the chapter heading renders when a descendant section is bound (D2)"
    assert_includes body, "### 1.1 the survivor need"
    refute_includes body, "### 1.2", "a section with no deliverable renders NO section block — absent, never stubbed (I65 §G6: the frontier's line names it beside)"
    assert_includes body, "- 1.2 \"the second question", "the unaccepted section is NAMED in the frontier (§S2.5)"
    refute_includes body, "## 2 ", "a chapter with nothing bound under it renders no heading"
    assert_equal "report_bind: version 1 bound — citations=1 ordinals dense footnote " \
                 "block rendered standing=true — sections=1 bound of 4 in the outline; " \
                 "unplaced drafts not bound: 0", out
  end

  # ── AC4(c): never from `working` (both arms of R8a) ────────────────────

  def test_c_the_container_never_binds_and_a_container_handle_refuses_nothing
    invoke("report_draft", section: "1.1", deliverable: DELIVERABLE_1,
           working: "CONTAINER-MARKER-4C [^kq:quest-AbCdEfGh12:claim-AbCdEfGh12] rival notes")
    invoke("report_draft", section: "1.2", deliverable: DELIVERABLE_2)
    # I65 §G6 re-aim: both ACCEPTED — the bind's set is the accepted set
    accept_section(DELIVERABLE_1)
    accept_section(DELIVERABLE_2)
    out = invoke("report_bind")
    assert_instance_of String, out, "the bind SUCCEEDS: #{out.inspect}"

    version = versions.first
    artifact = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version[:id])
    refute_includes artifact, "CONTAINER-MARKER-4C", "the container never binds"
    refute_includes artifact, "kq:quest-AbCdEfGh12",
                    "a container handle is ABSENT from the bound body (R8a)"
  end

  # ── AC4(d): the pass runs per deliverable and names THAT section ───────

  def test_d_an_unresolved_ordinal_refuses_naming_its_own_section_only
    invoke("report_draft", section: "1.1", deliverable: DELIVERABLE_1)
    invoke("report_draft", section: "1.2", deliverable: "beyond the corpus[^9]")
    # I65 §G6 re-aim: both ACCEPTED — the pass runs over the accepted set's
    # deliverables, so the [^9] refusal still names ITS section only
    accept_section(DELIVERABLE_1)
    accept_section("beyond the corpus[^9]")

    assert_refused("report_bind", "ordinal-unbound",
                   slots: {ordinal: "[^9]",
                           section: "in section 1.2 \"the second question ## a-forged-heading [^1] and kb:src:abc\"",
                           corpus: "holds 1 sources (ordinals 1..1)", imports: "holds 0 more"},
                   planted: ["first appears in section 1.2", "cite inside that range"]) do
      invoke("report_bind")
    end
    assert_empty versions, "no version row behind the refusal"
    assert_equal 0, conn[:report_citations].where(quest_id: @quest_id).count
    assert_nil drafts.where(section_question_id: @q2).first[:bound_version_id],
                 "the drafts' bound_version_id still NULL"

    # …the same for the kq: arm (D8) — a handle in citation position. The
    # accepted 1.2 is frozen for its version (the draft tool refuses the
    # revise), so the LOOP's own shape re-opens it (R6's write), the revise
    # lands, and the re-accept freezes the new revision — the handle rides
    # into the accepted set
    conn[:section_drafts].where(deliverable: "beyond the corpus[^9]")
                         .update(accepted_at: nil)
    invoke("report_draft", section: "1.2",
           deliverable: "cited by handle [^kq:quest-AbCdEfGh12:claim-AbCdEfGh12]")
    conn[:section_drafts].where(deliverable: "cited by handle [^kq:quest-AbCdEfGh12:claim-AbCdEfGh12]")
                         .update(accepted_at: Time.now)
    assert_refused("report_bind", "ordinal-unbound",
                   slots: {ordinal: "[^kq:quest-AbCdEfGh12:claim-AbCdEfGh12]",
                           section: "in section 1.2 \"the second question ## a-forged-heading [^1] and kb:src:abc\"",
                           corpus: "holds 1 sources (ordinals 1..1)", imports: "holds 0 more"}) do
      invoke("report_bind")
    end
  end

  def test_d_import_unmarked_and_hash_transcription_keep_their_landed_laws
    # The user's tenancy stages a source in ANOTHER quest — the condition
    # that makes the import-unmarked heuristic's premise true (a NON-EMPTY
    # index, the ordinal beyond it, no manifest entry, an other-quest source).
    other_quest = conn[:quests].insert(
      user_id: @user_id, topic: "another quest of this user",
      handle: IdentityFixtures.handle(:quest),
      web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0
    )
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(urn)
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}",
      canonical_url: "https://example.test/#{urn}", urn: urn,
      title: "Out-of-corpus source", role: "citable", fetched_at: Time.now,
      snapshot_sha256: sha, raw_sha256: sha, snapshot_byte_count: 1
    )
    conn[:quest_sources].insert(quest_id: other_quest, source_id: source_id, user_id: @user_id)

    invoke("report_draft", section: "1.1", deliverable: "out of corpus[^2]")
    # I65 §G6 re-aim: the ACCEPTED deliverable is what the pass scans (§S2.5)
    accept_section("out of corpus[^2]")
    assert_refused("report_bind", "import-unmarked",
                   slots: {ordinal: "[^2]",
                           section: "in section 1.1 \"the survivor need\""}) do
      invoke("report_bind")
    end

    # the accepted 1.1 is frozen for its version (the draft tool refuses the
    # revise), so the LOOP's own shape re-opens it (R6's write), the revise
    # lands, and the re-accept freezes the new revision
    conn[:section_drafts].where(deliverable: "out of corpus[^2]").update(accepted_at: nil)
    invoke("report_draft", section: "1.1",
           deliverable: "transcribed kb:abc123 straight into the prose")
    conn[:section_drafts].where(deliverable: "transcribed kb:abc123 straight into the prose")
                         .update(accepted_at: Time.now)
    assert_refused("report_bind", "hash-transcription") do
      invoke("report_bind")
    end
    assert_empty versions
  end

  # ── AC4(e): NOTHING-TO-BIND (R5 — the superseded byte-pin) ─────────────

  def test_e_nothing_to_bind_before_any_draft_and_after_a_completed_bind
    assert_refused("report_bind", "nothing-to-bind",
                   planted: ["draft at least one section by its address",
                             "a container alone never binds and an unplaced draft never binds"]) do
      invoke("report_bind")
    end
    assert_empty versions, "nothing created"

    draft_two_sections
    # I65 §G6 re-aim: the first bind plants an ACCEPT (1.2) — the accepted
    # set is what binds (§S2.5); the drafted 1.1 stays on the frontier
    accept_section(DELIVERABLE_2)
    invoke("report_bind")
    release_standing_pointer
    # I65 §G6 re-aim — the refusal ORDER: the accepted section's acceptance
    # AND its bound pointer are cleared (R6's re-open write — one update), so
    # a DRAFTED section stands with a deliverable and nothing is accepted:
    # NOTHING-ACCEPTED fires BEFORE nothing-to-bind (§S2.5); nothing-to-bind
    # stays first when nothing is drafted at all (the first arm above, unchanged)
    conn[:section_drafts].where(deliverable: DELIVERABLE_2)
                         .update(accepted_at: nil, bound_version_id: nil)
    assert_refused("report_bind", "nothing-accepted") do
      invoke("report_bind")
    end
    row = conn[:tool_calls].where(user_id: @user_id, tool: "report_bind")
                          .order(Sequel.desc(:seq)).first
    refute_match(/ArgumentError|NoMethodError|Tool-FAILURE/i, row[:error_class].to_s,
                 "no raw class in the audit row (R5)")
  end

  # ── AC4(f): VERSION-STANDING in front of the unique index (R6) ─────────

  def test_f_a_bind_while_a_version_stands_refuses_and_touches_nothing
    draft_two_sections
    # I65 §G6 re-aim: both ACCEPTED — the bind's set is the accepted set; the
    # standing version is CURRENT (every accepted placed section is bound in
    # it) and the refused re-bind touches nothing (D41's pointer)
    accept_section(DELIVERABLE_1)
    accept_section(DELIVERABLE_2)
    invoke("report_bind")
    assert_equal 1, versions.where(standing: true).count, "v1 stands (D41's pointer)"

    invoke("report_draft", section: "1.1", deliverable: "a new revision[^1]")
    assert_refused("report_bind", "version-standing", slots: {version: "version 1"}) do
      invoke("report_bind")
    end
    assert_equal 1, versions.count, "nothing created behind the refusal"
    assert_equal 1, versions.where(standing: true).count,
                 "D41's pointer untouched — v1 still the only standing row"
    pointer = drafts.where(section_question_id: @q2).first[:bound_version_id]
    assert_equal versions.first[:id], pointer,
                 "the first bind marked the accepted set (§S2.5)"
    assert_equal pointer, drafts.where(section_question_id: @q2).first[:bound_version_id],
                 "the refused bind marks nothing — the pointer is byte-stable"
  end

  # ── AC4(g): the phase guard mints nothing ──────────────────────────────

  def test_g_a_verification_session_refuses_the_bind
    draft_two_sections
    # I65 §G6 re-aim: the accepts planted — the phase guard fires in front of
    # the set computation, exactly as landed
    accept_section(DELIVERABLE_1)
    accept_section(DELIVERABLE_2)
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    phase = conn[:phases].where(id: @session[:phase_id]).first
    assert_refused("report_bind", "phase-not-synthesis",
                   slots: {phase: "verification(#{phase[:round_no]}/#{phase[:attempt_no]})"}) do
      invoke("report_bind")
    end
    assert_empty versions, "nothing minted"
  end

  # ── AC4(h): the unplaced count is a signal, never a block (R3c) ────────

  def test_h_an_unplaced_draft_is_counted_and_never_binds
    draft_two_sections
    # I65 §G6 re-aim: both ACCEPTED — the unplaced row is still counted and
    # still never binds
    accept_section(DELIVERABLE_1)
    accept_section(DELIVERABLE_2)
    invoke("report_draft", section: "findings/free-form", deliverable: "unplaced prose")
    out = invoke("report_bind")
    assert_instance_of String, out, "the bind succeeds beside the unplaced row"
    assert out.end_with?("unplaced drafts not bound: 1"),
           "the reply ends with the signal: #{out.inspect}"
    row = drafts.exclude(stage_key: nil).first
    assert_equal "unplaced prose", row[:deliverable], "the unplaced row is unchanged"
    artifact = Kquest::Pipeline::ReadReport.call(
      conn: conn, report_version_id: versions.first[:id]
    )
    refute_includes artifact, "unplaced prose", "and absent from the body"
  end

  # ── AC4(i): `version:` on report_bind is a no-op coercion ──────────────

  def test_i_the_version_argument_is_accepted_and_ignored
    draft_two_sections
    # I65 §G6 re-aim: both ACCEPTED — the landed canonical binds the accepted set
    accept_section(DELIVERABLE_1)
    accept_section(DELIVERABLE_2)
    out = invoke("report_bind", version: "draft")
    assert_instance_of String, out, "the landed canonical binds: #{out.inspect}"
    assert_includes out, "report_bind: version 1 bound", "the reply names the MINTED version"
  end

  # ── I65 `ladder-assembly` (§S2.5/§G6 — the I64 R10/D10 shape, re-aimed):
  # the ACCEPTED section binds; a DRAFTED one binds NEVER — ABSENT from the
  # artifact and NAMED in the frontier, never stubbed.
  def test_an_accepted_section_still_binds_and_a_drafted_one_binds_as_landed
    draft_two_sections
    # the ACCEPT: 1.1's row is frozen for its version (the loop accepted it)
    accepted = drafts.where(deliverable: DELIVERABLE_1).first
    conn[:section_drafts].where(id: accepted[:id]).update(accepted_at: Time.now)

    out = invoke("report_bind")
    assert_instance_of String, out, "the bind succeeds with an accepted section in the set"
    assert_includes out, "sections=1 bound of", "the reply counts the ACCEPTED section (the set is the accepted set)"

    version = versions.order(Sequel.desc(:version_seq)).first
    artifact = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version[:id])
    assert_includes artifact, DELIVERABLE_1, "the ACCEPTED section binds (R10 — never dropped)"
    refute_includes artifact, DELIVERABLE_2, "the DRAFTED section binds never — absent, never stubbed (§S2.5)"
    assert_includes artifact, "## Open frontier — not accepted", "the frontier is labelled in the bound body"
    assert_includes artifact, "- 1.2 ", "the drafted section is NAMED in the frontier (§S2.5)"

    reader = Kquest::Queries::SectionDrafts.new(conn: conn).call(quest_id: @quest_id,
                                                                 user_id: @user_id)
    states = reader[:sections].to_h { |c| [c[:address], c[:state]] }
    assert_equal "accepted", states["1.1"], "the reader's state stays accepted — precedence unchanged"
    assert_equal "drafted", states["1.2"], "the drafted section reads drafted (§S2.5)"
    bound_seq = reader[:sections].find { |c| c[:address] == "1.1" }&.dig(:bound_version_seq)
    assert_equal 1, bound_seq, "the accepted section carries the version it binds into"
  end
end

Minitest.after_run { puts "SECTION_BINDER_OK" }
