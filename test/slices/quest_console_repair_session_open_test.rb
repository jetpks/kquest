# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# POST /quests/:quest_id/console/repair-session — the RepairSession OPEN door
# (I06 operator-repair-session, Lane B door 1): paused/stopped → open_session!
# directly (NO lifecycle row — the session row is its own audit); active →
# the COMPOSED pause+open in ONE transaction, BOTH ledgered rows; the
# mid-flight shape lands the pause + the held-gate flash (NOT a 422, Grounds
# ruling 7); complete → the teaching 422; the owner gate 404s non-owners;
# no spawn.
class QuestConsoleRepairSessionOpenTest < Minitest::Test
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

  def post_open = post("/quests/#{@tenancy[:quest_id]}/console/repair-session", params: {})

  def set_state(state) = conn[:quests].where(id: @tenancy[:quest_id]).update(state: state)

  def test_paused_opens_the_repair_session_directly_with_no_lifecycle_row
    status, headers, = post_open
    assert_equal 302, status
    sessions = conn[:sessions].where(quest_id: @tenancy[:quest_id],
                                     driver: "operator").to_a
    assert_equal 1, sessions.size
    assert_equal "interactive", sessions.first[:mode]
    assert_nil sessions.first[:ended_at], "the session is LIVE"
    lifecycle = conn[:quest_lifecycle_events].where(quest_id: @tenancy[:quest_id]).count
    assert_equal 0, lifecycle, "NO lifecycle row — the session row is its own audit " \
                               "(the open_session! precedent)"
    flash = flash_from_redirect(headers)
    assert_match(/RepairSession open/, flash["notice"])
  end

  def test_stopped_opens_the_repair_session_directly_too
    set_state("stopped")
    status, = post_open
    assert_equal 302, status
    assert_equal 1, conn[:sessions].where(quest_id: @tenancy[:quest_id],
                                          driver: "operator", ended_at: nil).count
  end

  def test_active_composes_the_pause_and_the_open_landing_BOTH_ledgered_rows
    set_state("active")
    status, = post_open
    assert_equal 302, status
    quest = conn[:quests].where(id: @tenancy[:quest_id]).first
    assert_equal "paused", quest[:state], "the composed pause landed"
    lifecycle = conn[:quest_lifecycle_events].where(quest_id: @tenancy[:quest_id]).to_a
    assert_equal 1, lifecycle.size, "ONE lifecycle row — the pause half of the composition"
    row = lifecycle.first
    assert_equal "active", row[:from_state]
    assert_equal "paused", row[:to_state]
    assert_equal "operator", row[:actor]
    assert_includes row[:note], "RepairSession open door", "the note names the composed door"
    assert_equal 1, conn[:sessions].where(quest_id: @tenancy[:quest_id],
                                          driver: "operator", ended_at: nil).count,
                 "the open half landed too"
  end

  def test_active_mid_flight_commits_the_pause_and_flashes_the_held_gate_not_a_422
    set_state("active")
    phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    kind: "decompose")
    holder = conn[:sessions].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    phase_id: phase_id, mode: "autonomous",
                                    driver: "orchestrator", model: "test-model")
    Kquest::Engine::SessionSupervisor.registry << holder
    status, headers, = post_open
    assert_equal 302, status, "the composed action did the thing it could — NOT a 422"
    quest = conn[:quests].where(id: @tenancy[:quest_id]).first
    assert_equal "paused", quest[:state], "the pause is COMMITTED"
    assert_equal 1, conn[:quest_lifecycle_events].where(quest_id: @tenancy[:quest_id]).count
    assert_equal 1, conn[:sessions].where(quest_id: @tenancy[:quest_id]).count,
                 "no operator session was minted — the gate is held"
    flash = flash_from_redirect(headers)
    text = flash["notice"].to_s + flash["alert"].to_s
    assert_match(/paused/i, text)
    assert_match(/held/i, text)
    assert_match(/re-open/i, text,
                 "the flash names the pause, the held gate, and the re-open path")
  end

  def test_active_with_an_already_open_session_reuses_it_and_still_pauses
    set_state("active")
    first_status, = post_open
    assert_equal 302, first_status
    # The quest is now paused with a session open — back to active with the
    # SAME open session row, then open again: the reuse is claimed, the pause
    # still lands.
    conn[:quests].where(id: @tenancy[:quest_id]).update(state: "active")
    Kquest::Engine::SessionSupervisor.registry_clear
    before = conn[:sessions].where(quest_id: @tenancy[:quest_id]).count
    status, = post_open
    assert_equal 302, status
    assert_equal "paused", conn[:quests].where(id: @tenancy[:quest_id]).first[:state]
    assert_equal before, conn[:sessions].where(quest_id: @tenancy[:quest_id]).count,
                 "REUSED — never a second session"
  end

  def test_a_complete_quest_refuses_with_the_teaching_422
    set_state("complete")
    status, _, body = post_open
    assert_equal 422, status
    assert_match(/nothing to repair/, Array(body).join)
    assert_equal 0, conn[:sessions].where(quest_id: @tenancy[:quest_id]).count
  end

  def test_non_owner_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, state: "paused", topic: "not yours")
    status, = post("/quests/#{other[:quest_id]}/console/repair-session", params: {})
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_no_process_is_ever_spawned
    Process.stub(:spawn, ->(*_args) { flunk "the UI never spawns — the launcher owns worker boot" }) do
      post_open
    end
  end
end
