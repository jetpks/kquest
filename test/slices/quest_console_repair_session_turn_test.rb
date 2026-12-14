# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# POST /quests/:quest_id/console/repair-session/turns — the operator-turn
# enqueue door (I06 operator-repair-session, Lane B door 4): the open session
# is REQUIRED (teaching 422 naming the open-RepairSession door); the enqueue
# rides OperatorWrite.enqueue_turn! (the ONLY [:briefing_turns] writer in the
# web tree — the blank-body refusal rides the door's own error); zero-auto is
# absolute (no spawn, no publish — the row IS the turn; the WORKER consumes).
class QuestConsoleRepairSessionTurnTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, state: "paused")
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

  def post_turn(body:)
    post("/quests/#{@tenancy[:quest_id]}/console/repair-session/turns", params: {body: body})
  end

  def open_repair_session
    quest = conn[:quests].where(id: @tenancy[:quest_id]).first
    Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @tenancy[:user_id], username: "the-operator"}, quest: quest,
      purpose: "repair"
    )
  end

  def test_the_turn_enqueues_one_briefing_turns_row_the_worker_consumes_it
    open_repair_session
    status, = post_turn(body: "clear the terminal on K15 and re-derive the downstream edges")
    assert_equal 302, status
    turns = conn[:briefing_turns].where(quest_id: @tenancy[:quest_id]).to_a
    assert_equal 1, turns.size
    assert_equal "enqueued", turns.first[:state], "the row IS the turn — the worker consumes"
    assert_equal 1, turns.first[:seq]
    assert_equal @tenancy[:user_id], turns.first[:user_id]
    assert_equal "clear the terminal on K15 and re-derive the downstream edges", turns.first[:body]
  end

  def test_a_missing_session_is_a_teaching_422_naming_the_open_door
    status, _, body = post_turn(body: "repair the graph")
    assert_equal 422, status
    joined = Array(body).join
    assert_includes joined, "no open operator session"
    assert_includes joined, "repair-session", "the refusal names the open-RepairSession door"
    assert_equal 0, conn[:briefing_turns].where(quest_id: @tenancy[:quest_id]).count
  end

  def test_the_blank_body_refusal_rides_the_enqueue_doors_own_error
    open_repair_session
    status, _, body = post_turn(body: "   ")
    assert_equal 422, status
    assert_match(/the message is empty/, Array(body).join)
    assert_equal 0, conn[:briefing_turns].where(quest_id: @tenancy[:quest_id]).count
  end

  def test_non_owner_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    status, = post("/quests/#{other[:quest_id]}/console/repair-session/turns",
                   params: {body: "x"})
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_no_process_is_ever_spawned_and_nothing_publishes
    open_repair_session
    Process.stub(:spawn, ->(*_args) { flunk "the UI never spawns — the launcher owns worker boot" }) do
      post_turn(body: "repair the graph")
    end
  end
end
