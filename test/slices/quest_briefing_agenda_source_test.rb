# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# GET /quests/:quest_id/briefing/agenda/:source_id (the 2026-11-27 UI revamp):
# ONE staged agenda source's snapshot text for the briefing page's
# expand-under rows. The contract: owner-gated (the briefing's own law), the
# quest's MEMBERSHIP in the source required (a source this quest never
# staged is a 404 even for the owner — never a leak between quests), the
# snapshot read through the landed BlobUploader reconstitution, JSON not a
# page.
class QuestBriefingAgendaSourceTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    sign_in_as_owner
    @source = stage_agenda_source
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:name] && row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  AGENDA_BODY = "The staged agenda body: a synthetic page about green threads."

  def stage_agenda_source
    result = Kquest::Pipeline::FetchBody.call(
      user_id: @tenancy[:user_id],
      url: "https://fixture.example/green-threads-primer",
      title: "Green threads primer (synthetic)", role: "agenda",
      snapshot_text: AGENDA_BODY, raw_body: "raw-envelope:#{AGENDA_BODY}",
      quest_id: @tenancy[:quest_id], conn: conn
    )
    {id: result.fetch(:source_id), urn: result.fetch(:urn)}
  end

  # The 2026-11-27 shakedown 500: the web wire's JSON sometimes lacks a
  # charset, so staged pages carry VALID UTF-8 BYTES tagged ASCII-8BIT (a
  # wiki page's middot \xC2\xB7). JSON.generate refused the transcode and
  # the door 500'd. The door retags + scrubs: it serves text, never a 500.
  def test_a_binary_tagged_snapshot_serves_as_utf8_never_a_500
    binary_body = String.new("FAQ \xC2\xB7 stackless wiki", encoding: Encoding::ASCII_8BIT)
    result = Kquest::Pipeline::FetchBody.call(
      user_id: @tenancy[:user_id], url: "https://fixture.example/binary-tagged-page",
      title: "Binary-tagged page", role: "agenda",
      snapshot_text: binary_body, raw_body: "raw-b",
      quest_id: @tenancy[:quest_id], conn: conn
    )
    status, _headers, body = get_source(result.fetch(:source_id))
    assert_equal 200, status, "binary-tagged bytes with valid UTF-8 content never 500"
    data = parse_json(body)
    assert_equal String.new("FAQ \xC2\xB7 stackless wiki", encoding: Encoding::UTF_8),
                 data["snapshot_text"]
  end

  def get_source(source_id, quest_id = @tenancy[:quest_id])
    get("/quests/#{quest_id}/briefing/agenda/#{source_id}")
  end

  def test_renders_the_staged_snapshot_as_json
    status, headers, body = get_source(@source[:id])
    assert_equal 200, status
    assert_match "application/json", headers["content-type"]
    data = parse_json(body)
    assert_equal AGENDA_BODY, data["snapshot_text"]
    assert_equal @source[:urn], data["urn"]
    assert_equal "agenda", data["role"]
    assert_equal AGENDA_BODY.bytesize, data["byte_count"]
  end

  def test_a_source_the_quest_never_staged_is_404_even_for_the_owner
    # Stage through a SECOND quest of the SAME user: the source exists and
    # the owner is the owner — but THIS quest's membership is absent, and
    # the door refuses (cross-quest leak law).
    other = OrchestratorFixtures.mint_quest(conn, user_id: @tenancy[:user_id], topic: "the other quest")
    result = Kquest::Pipeline::FetchBody.call(
      user_id: @tenancy[:user_id], url: "https://fixture.example/other-quest-source",
      title: "Other quest's source", role: "agenda",
      snapshot_text: "other quest body", raw_body: "raw-other",
      quest_id: other, conn: conn
    )
    status, = get_source(result.fetch(:source_id))
    assert_equal 404, status, "no membership → no peek, even for the owner"
  end

  def test_another_operator_is_404
    other = OrchestratorFixtures.mint_tenancy(conn)
    row = conn[:users].where(id: other[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
    status, = get_source(@source[:id])
    assert_equal 404, status
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id])
  end

  def test_anonymous_is_401_or_redirect_never_content
    @session_cookie = nil # the setup signed the owner in — anonymity is explicit
    status, = get("/quests/#{@tenancy[:quest_id]}/briefing/agenda/#{@source[:id]}")
    assert [401, 302].include?(status), "anonymous never reads a snapshot (got #{status})"
  end
end
