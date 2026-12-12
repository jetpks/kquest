# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require "digest"
require "stringio"

# POST /quests/:quest_id/report/draft — the operator's section draft (I17
# Part 5 / I61 `section-drafts`) through the LANDED report_draft tool via
# OperatorWrite.write! — the door params are `section`, `deliverable`,
# `working` (+ the accepted `body` alias): the section writes a
# `section_drafts` row (NO version is minted — versions are minted at the
# bind, R4); a re-issue REVISES the row; the bound-version refusal stays
# verbatim, audited both sides. The operator session binds the quest's
# LATEST phase (a kind-synthesis phase).
class ReportsReportDraftTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                     kind: "synthesis")
    mint_outline
    sign_in_as_owner
  end

  # The outline the door's address resolves against (chapter 1; a filed
  # question → section 1.1).
  def mint_outline
    chapter = conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                     position: 1, title: "the scope")
    conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], need: "the filed question",
      uncertainty: 3, relevance: 3, state: "open", spawned_by_phase_id: @phase_id,
      chapter_id: chapter, chapter_set_by: "model"
    )
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def post_draft(overrides = {})
    post("/quests/#{@tenancy[:quest_id]}/report/draft", params: {
      section: "1.1", deliverable: "the body of the section"
    }.merge(overrides))
  end

  def test_the_section_draft_creates_the_sections_draft_row
    status, = post_draft
    assert_equal 302, status
    drafts = conn[:section_drafts].where(quest_id: @tenancy[:quest_id]).to_a
    assert_equal 1, drafts.size, "ONE section row"
    draft = drafts.first
    assert_equal 1, draft[:revision]
    assert_nil draft[:bound_version_id], "unbound — versions are minted at the bind (R4)"
    session = Kquest::Ui::OperatorWrite.current_session(conn, quest_id: @tenancy[:quest_id])
    assert_equal session[:id], draft[:created_session_id],
                 "the draft belongs to the operator session"
    audit = conn[:tool_calls].where(session_id: session[:id], tool: "report_draft").first
    refute_nil audit, "audited on the success side too"
    assert_equal true, audit[:ok]
  end

  def test_a_re_issue_revises_the_sections_row
    post_draft
    post_draft(deliverable: "more body")
    assert_empty conn[:report_versions].where(quest_id: @tenancy[:quest_id]),
                 "no version is minted by a draft (R4)"
    draft = conn[:section_drafts].where(quest_id: @tenancy[:quest_id]).first
    assert_equal 2, draft[:revision], "the re-issue REVISES the row, never an appended twin"
    assert_equal "more body", draft[:deliverable]
    assert_equal 1, conn[:section_drafts].where(quest_id: @tenancy[:quest_id]).count
  end

  def test_a_bound_versions_frozen_refusal_applies_verbatim_and_is_audited
    session_id = Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @tenancy[:user_id], username: "op"},
      quest: conn[:quests].where(id: @tenancy[:quest_id]).first, purpose: "operator_write"
    ).fetch(:id)
    fingerprint = conn[:v_quest_graph_fingerprint].where(quest_id: @tenancy[:quest_id])
                                                  .get(:graph_fingerprint) || ("f" * 64)
    bound = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: bound,
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], version_seq: 7,
      synthesis_phase_id: conn[:sessions].where(id: session_id).first[:phase_id],
      created_session_id: session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id], report_handle: bound, version_seq: 7),
      body_sha256: Digest::SHA256.hexdigest("bound"),
      quest_fingerprint: fingerprint, standing: true, bound_at: Time.now,
      binding_pass: "i02-9/i14"
    )
    status, _, body = post_draft(version: "7", deliverable: "b")
    assert_equal 422, status
    assert_includes Array(body).join, "REFUSAL", "version-frozen verbatim"
    refusal = conn[:tool_calls].where(session_id: session_id, tool: "report_draft", ok: false).first
    refute_nil refusal, "audited ok=false"
  end

  def test_an_unknown_version_target_is_a_teaching_422_never_a_500
    status, _, body = post_draft(version: "99", deliverable: "b")
    assert_equal 422, status
    assert_match(/no version 99/, Array(body).join)
    status, _, body = post_draft(version: "abc", deliverable: "b")
    assert_equal 422, status
    assert_match(/version names a version_seq/, Array(body).join)
    assert_empty conn[:tool_calls], "the refusal precedes any tool call"
  end

  def test_non_owner_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    status, = post("/quests/#{other[:quest_id]}/report/draft",
                   params: {section: "s", body: "b"})
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_anonymous_redirects_to_sign_in
    sign_out
    status, headers, = post_draft
    assert_equal 302, status
    assert_equal "/", headers["location"]
  end
end
