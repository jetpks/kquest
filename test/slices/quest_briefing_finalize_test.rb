# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"

# POST /quests/:quest_id/briefing/finalize — THE TERMINUS THROUGH THE DOOR (I51
# `briefing-pen`; AC4, Spec §S3.3). The owner gate 404s before anything, the
# success is a PRG with the terminus notice, and every refusal is the module's
# own teaching text rendered 422 with the flash set (the `briefing_session`
# shape). Nothing here calls a provider: the door is a row and a redirect
# (BRIEF §3 zero-auto).
class QuestBriefingFinalizeTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    sign_in_as_owner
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

  def quest_id = @tenancy[:quest_id]

  def post_finalize = post("/quests/#{quest_id}/briefing/finalize", params: {})

  def open_session(purpose: "briefing")
    Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @tenancy[:user_id], username: "the-operator"},
      quest: conn[:quests].where(id: quest_id).first, purpose: purpose
    )
  end

  def chapter(position:, state: "active")
    ProposalFixtures.chapter(conn, user_id: @tenancy[:user_id], quest_id: quest_id,
                                   position: position, title: "chapter #{position}", state: state)
  end

  def session_row = conn[:sessions].where(quest_id: quest_id).order(:started_at).last

  def test_the_door_finalizes_and_redirects_with_the_terminus_notice
    chapter(position: 1)
    open_session

    status, headers, = post_finalize

    assert_equal 302, status
    assert_equal "/quests/#{quest_id}/briefing", headers["location"]
    row = session_row
    refute_nil row.fetch(:ended_at)
    refute_nil row.fetch(:finalized_at)
    assert_equal "active", conn[:quests].where(id: quest_id).get(:state),
                 "no lifecycle write — the terminus is a session fact"
  end

  def test_no_open_session_refuses_422_with_the_teaching_text_and_sets_the_flash
    chapter(position: 1)

    status, _, body = post_finalize
    joined = Array(body).join

    assert_equal 422, status
    assert_includes joined, "no open briefing session"
    assert_includes joined, "/briefing/session"
    assert_includes joined, "never opens one"
  end

  def test_an_open_repair_session_is_refused_at_the_door
    chapter(position: 1)
    open_session(purpose: "repair")

    status, _, body = post_finalize
    joined = Array(body).join

    assert_equal 422, status
    assert_includes joined, "repair session"
    assert_includes joined, "finalize from the briefing door"
    assert_nil session_row.fetch(:finalized_at)
  end

  def test_a_complete_quest_is_refused
    conn[:quests].where(id: quest_id).update(state: "complete")
    chapter(position: 1)
    open_session

    status, _, body = post_finalize

    assert_equal 422, status
    assert_includes Array(body).join, "complete/archived quest has nothing to brief"
  end

  def test_an_empty_accepted_set_is_refused
    chapter(position: 1, state: "proposed")
    open_session

    status, _, body = post_finalize

    assert_equal 422, status
    assert_includes Array(body).join, "no chapter is accepted"
  end

  def test_another_users_quest_is_404_before_anything
    chapter(position: 1)
    open_session
    # A SECOND owner's quest: the door selects by (id, user_id), so the signed-in
    # operator's request finds nothing and 404s BEFORE any mutation.
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "someone else's quest")

    status, = post("/quests/#{other[:quest_id]}/briefing/finalize", params: {})

    assert_equal 404, status
    assert_empty conn[:sessions].where(quest_id: other[:quest_id]).to_a
    assert_nil session_row.fetch(:finalized_at), "this owner's session is untouched"
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end
end

Minitest.after_run { puts "FINALIZE_DOOR_OK" }
