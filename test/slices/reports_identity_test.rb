# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/identity_fixtures"

# NO UUID APPEARS IN ANY REPORT-FACING STRING (I52 `report-identity`; §AC4).
#
# Asserted on the VALUES the surfaces hand out, not on the code that produces
# them:
#   * `standing.id` is the handle (the row's primary key IS its name);
#   * `standing.uri` is the composed `kq:` form, rendered here at the API
#     boundary from the parent chain — the stored value is still the component;
#   * every stored `body_blob_key` is the quest layout and carries no uuid;
#   * the body door's `content-disposition` filename is that key's basename.
#
# THE CAVEAT, stated so it is never discovered as a failure (§AC4): the download
# URL is `/quests/<quest uuid>/report/versions/<seq>/body`, and this build does
# NOT re-route the quest routes — `quests.handle` is minted here and re-routing
# is the named follow-up. `test_the_route_strings_are_unchanged` asserts exactly
# that, so nobody can quietly claim the address bar was fixed.
class ReportsIdentityTest < Minitest::Test
  include ActionTestHelper

  UUID = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/.freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @quest_handle = IdentityFixtures.quest_handle(conn, @tenancy[:quest_id])
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    user = Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                     name: row[:name], email: row[:email], avatar_url: row[:avatar_url])
    sign_in(user)
    user
  end

  # ── the props ───────────────────────────────────────────────────────────

  def test_the_standing_id_is_the_handle_and_the_uri_is_the_composed_form
    id = mint_version(version_seq: 3, standing: true)
    props = page_props

    assert_equal id, props["standing"]["id"], "the row's primary key IS its name"
    assert_match(/\Areport-[1-9A-HJ-NP-Za-km-z]{10}\z/, props["standing"]["id"])
    assert_equal "kq:#{@quest_handle}:#{id}", props["standing"]["uri"],
                 "the composed form is rendered from the parent chain, never stored"
    refute_match UUID, props["standing"]["id"]
    refute_match UUID, props["standing"]["uri"]
  end

  def test_no_uuid_appears_in_any_report_facing_string
    mint_version(version_seq: 1)
    mint_version(version_seq: 2, standing: true)
    props = page_props

    # Every version row the page hands out.
    props["versions"]["rows"].each do |row|
      assert_match(/\Areport-[1-9A-HJ-NP-Za-km-z]{10}\z/, row["id"])
      refute_match UUID, row["id"]
    end

    # Every stored body key in the database (not only this quest's): the CHECK
    # shape is the schema's, but a uuid substring inside a well-formed key would
    # still be the old address wearing the new clothes.
    keys = conn[:report_versions].select_map(:body_blob_key)
    refute_empty keys
    keys.each do |key|
      assert_match(%r{\Areports/quest-[1-9A-HJ-NP-Za-km-z]{10}/v[0-9]{3,}-report-[1-9A-HJ-NP-Za-km-z]{10}\.md\z},
                   key)
      refute_match UUID, key, "no uuid substring anywhere in a body key"
    end
  end

  # ── the body door ──────────────────────────────────────────────────────

  def test_the_download_filename_is_the_body_keys_basename_and_carries_no_uuid
    id = mint_version(version_seq: 3, standing: true)
    key = conn[:report_versions].where(id: id).get(:body_blob_key)

    status, headers, body = get("/quests/#{@tenancy[:quest_id]}/report/versions/3/body")
    assert_equal 200, status
    assert_equal "attachment; filename=\"#{File.basename(key)}\"", headers["content-disposition"]
    refute_match UUID, headers["content-disposition"]
    assert_match(/\Av003-report-[1-9A-HJ-NP-Za-km-z]{10}\.md\z/, File.basename(key))
    assert_equal "# the body v3\n[^1]", Array(body).join
  end

  # ── the named follow-up, asserted so it cannot be claimed ──────────────

  def test_the_route_strings_are_unchanged_and_the_quest_uuid_stays_in_the_url
    mint_version(version_seq: 2, standing: true)
    props = page_props

    assert_equal "/quests/#{@tenancy[:quest_id]}/report/versions/2/body",
                 props["standing"]["body_url"],
                 "quest routing is the named follow-up — this entry mints names, it does not re-route"
    assert_match UUID, props["standing"]["body_url"],
                 "and the address bar still carries the quest's uuid, by design (§AC4's caveat)"
  end

  private

  def page_props
    status, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/report")
    assert_equal 200, status
    parse_json(body)["props"]
  end

  def mint_version(version_seq:, standing: false)
    phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    kind: "synthesis", round_no: version_seq)
    session_id = PipelineFixtures.mint_session(conn, user_id: @tenancy[:user_id],
                                               quest_id: @tenancy[:quest_id], phase_id: phase_id)
    id = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: id, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
      version_seq: version_seq, synthesis_phase_id: phase_id,
      created_session_id: session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id],
                                                     report_handle: id, version_seq: version_seq),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64, standing: standing
    )
    Kquest::BlobUploader.store(StringIO.new("# the body v#{version_seq}\n[^1]"), kind: :report,
                                                                              quest_handle: @quest_handle,
                                                                              report_handle: id,
                                                                              version_seq: version_seq)
    id
  end
end

Minitest.after_run { puts "NO_UUID_IN_REPORT_STRINGS_OK" }
