# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"

# GET /quests/:quest_id/report/versions/:version_seq/body — the ONE read-only
# report action (I16 Part 7): the body blob streamed as an attachment THROUGH
# THE UPLOADER SEAM (location_for(:report, report_version_id:) is the store
# address; body_blob_key is CHECK-law bookkeeping only).
class ReportsBodyTest < Minitest::Test
  include ActionTestHelper

  BODY = "# the body\n\n[^1] the citation\n"

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    user = Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                     name: row[:name], email: row[:email], avatar_url: row[:avatar_url])
    sign_in(user)
    user
  end

  def mint_version(version_seq: 1)
    phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    kind: "synthesis", round_no: version_seq)
    session_id = PipelineFixtures.mint_session(conn, user_id: @tenancy[:user_id],
                                               quest_id: @tenancy[:quest_id], phase_id: phase_id)
    vid = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: vid,
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], version_seq: version_seq,
      synthesis_phase_id: phase_id, created_session_id: session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id], report_handle: vid, version_seq: version_seq),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64, standing: version_seq == 1
    )
    # The STORE address is the uploader's (I52 §AC3): the row's body_blob_key
    # is CHECK-law bookkeeping and the READ goes through `ReadReport.location`,
    # which resolves the same `location_for` call.
    Kquest::BlobUploader.store(StringIO.new(BODY), kind: :report,
                                                  quest_handle: IdentityFixtures.quest_handle(conn, @tenancy[:quest_id]),
                                                  report_handle: vid, version_seq: version_seq)
    vid
  end

  def test_body_streams_from_the_uploader_seam_as_an_attachment
    @vid = mint_version(version_seq: 3)
    status, headers, body = get("/quests/#{@tenancy[:quest_id]}/report/versions/3/body")
    assert_equal 200, status
    assert_match "text/markdown", headers["content-type"]
    # §G4 D9: the download filename IS the stored object's basename — the last
    # operator-visible report string that carried a uuid is now the object's own
    # name, so the artifact and the object agree.
    assert_match(/attachment; filename="#{Regexp.escape(File.basename(IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id], report_handle: @vid, version_seq: 3)))}"/,
                 headers["content-disposition"])
    refute_match(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/,
                 headers["content-disposition"], "no uuid in the operator-visible filename")
    assert_equal BODY, Array(body).join
  end

  def test_absent_version_is_404
    status, = get("/quests/#{@tenancy[:quest_id]}/report/versions/9/body")
    assert_equal 404, status
  end

  def test_non_numeric_version_seq_is_404
    status, = get("/quests/#{@tenancy[:quest_id]}/report/versions/abc/body")
    assert_equal 404, status
  end

  def test_invisible_quest_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    status, = get("/quests/#{other[:quest_id]}/report/versions/1/body")
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end
end
