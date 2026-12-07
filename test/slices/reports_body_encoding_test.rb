# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require "tmpdir"
require "fileutils"
require "shrine/storage/file_system"

# The report_body door's encoding pin (I13, contract item C3's rig half —
# the F-text-rig gate's ReportBody case, in its own census unit): through the
# REAL Shrine::Storage::FileSystem store (the suite's Memory store masks the
# BINARY read — the uploader hands back the stored string's encoding), the
# door serves a UTF-8-tagged markdown body whose bytes equal the stored
# blob's, with the unchanged charset=utf-8 header. The read goes through the
# ONE canonical reader (Kquest::Pipeline::ReadReport). No skip marking.
class ReportsBodyEncodingTest < Minitest::Test
  include ActionTestHelper

  BODY = "# le corps — l'originale ✓\n\nthe staged bytes\n"

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    sign_in_as_owner
    @previous_store = Kquest::BlobUploader.storages[:store]
    @store_dir = Dir.mktmpdir("kquest-report-body-rig")
    Kquest::BlobUploader.storages[:store] = Shrine::Storage::FileSystem.new(@store_dir)
  end

  def teardown
    Kquest::BlobUploader.storages[:store] = @previous_store if @previous_store
    FileUtils.remove_entry(@store_dir) if @store_dir && Dir.exist?(@store_dir)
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
      id: vid, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
      version_seq: version_seq, synthesis_phase_id: phase_id,
      created_session_id: session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id], report_handle: vid, version_seq: version_seq),
      body_sha256: Digest::SHA256.hexdigest(BODY), quest_fingerprint: "a" * 64
    )
    # The STORE address is the uploader's; the write goes through the REAL
    # FileSystem store, so the bytes on disk are served back BINARY — the
    # mis-tagged read the canonical reader heals.
    Kquest::BlobUploader.store(StringIO.new(BODY), kind: :report,
                                                  quest_handle: IdentityFixtures.quest_handle(conn, @tenancy[:quest_id]),
                                                  report_handle: vid, version_seq: version_seq)
    vid
  end

  def test_the_door_serves_a_utf8_tagged_body_with_the_blob_bytes
    vid = mint_version(version_seq: 3)

    status, headers, body = get("/quests/#{@tenancy[:quest_id]}/report/versions/3/body")

    assert_equal 200, status
    assert_match "text/markdown", headers["content-type"]
    assert_match(/charset=utf-8/, headers["content-type"],
                 "the charset header is unchanged")
    served = Array(body).join
    assert_equal Encoding::UTF_8, served.encoding,
                 "the door serves a UTF-8-TAGGED body (the canonical reader's retag)"
    assert_equal BODY.b, served.b,
                 "the served bytes equal the stored blob's bytes"
    # The defect IS live at the raw layer: the same blob read straight off
    # the FileSystem store is BINARY — the UTF-8 tag comes from the
    # canonical reader, not from the store.
    raw = Kquest::BlobUploader.uploaded_file(
      JSON.generate({"id" => Kquest::Pipeline::ReadReport.location(
        conn: conn, report_version_id: vid
      ), "storage" => "store"})
    ).read
    assert_equal Encoding::ASCII_8BIT, raw.encoding
    _ = vid
  end
end
