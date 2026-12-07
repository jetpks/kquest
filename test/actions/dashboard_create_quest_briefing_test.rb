# frozen_string_literal: true

require_relative "action_test_helper"
require_relative "../support/orchestrator_fixtures"

# POST /quests — U18 (2026-12-06, operator ruling): ONE submit creates the
# quest AND opens the briefing session, then lands the operator in the live
# briefing. The composed half rides the LANDED launch gate
# (OperatorWrite.open_session! — mode interactive, driver operator, the
# decompose round-1 mint per I01 DR-13), never a second door.
class DashboardCreateQuestBriefingTest < Minitest::Test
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

  def create(topic: "the composed fixture")
    post("/quests", params: {topic: topic, web_call_budget: 1024,
                             token_budget: 1_000_000_000, spend_budget_usd: "5"})
  end

  def test_the_new_quest_page_routes_ahead_of_the_quest_show_door
    status, _, body = inertia_get("/quests/new")
    assert_equal 200, status, "GET /quests/new is the literal page, never /quests/:quest_id"
    assert_equal "Quests/NewQuest", parse_json(body)["component"]
  end

  def test_one_submit_opens_the_briefing_session_and_lands_in_the_briefing
    status, headers, = create
    assert_equal 302, status

    quest = conn[:quests].where(topic: "the composed fixture").first
    refute_nil quest, "the quest row exists"
    assert_equal "/quests/#{quest[:id]}/briefing", headers["location"],
                 "the operator lands in the LIVE briefing, not the read view"

    session = conn[:sessions].where(quest_id: quest[:id], driver: "operator", ended_at: nil).first
    refute_nil session, "the briefing session is open (the launch gate)"
    assert_equal "interactive", session[:mode]

    phase = conn[:phases].where(id: session[:phase_id]).first
    refute_nil phase, "the binding phase is minted"
    assert_equal %w[decompose pending], [phase[:kind], phase[:state]],
                 "the decompose round-1 mint (I01 DR-13)"
  end
end
