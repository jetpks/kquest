# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# THE DOORS' PURPOSE AND COPY (I51 `briefing-pen`; AC6/AC1's door half, Spec
# §S3.1–§S3.5). Three properties, each proved through the HTTP doors (never
# through the module):
#
#   1. the BRIEFING door opens on `active`, `paused` and `stopped` and refuses
#      only `complete`/`archived` — the reported bug's own door, which had NO
#      state gate and flashed "the operator holds the write gate" on any state
#      (note §2.10's ruling 7.25);
#   2. the session it opens records `purpose='briefing'`, the REPAIR door's
#      records `'repair'`, and NO door writes the quest's lifecycle;
#   3. the doors whose purpose is a CONVERSATION refuse to turn a live one into
#      the other (the WriteGuard refusal, rendered 422 verbatim), and an inert
#      `operator_write` session is ADOPTED rather than refused.
class QuestBriefingDoorsTest < Minitest::Test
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
  def user = {id: @tenancy[:user_id], username: "the-operator"}

  def set_state(state)
    conn[:quests].where(id: quest_id).update(state: state)
  end

  def post_open = post("/quests/#{quest_id}/briefing/session", params: {})
  def post_repair = post("/quests/#{quest_id}/console/repair-session", params: {})

  def session_rows = conn[:sessions].where(quest_id: quest_id).order(:started_at).to_a
  def open_session_row = conn[:sessions].where(quest_id: quest_id, ended_at: nil).first

  # ── 1. the briefing door's three opening states, two refusals ──────────

  def test_the_briefing_door_opens_on_active_paused_and_stopped
    %w[active paused stopped].each do |state|
      OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
      @tenancy = OrchestratorFixtures.mint_tenancy(conn, state: state)
      sign_in_as_owner

      status, = post_open

      assert_equal 302, status, "a briefing opens on a #{state} quest"
      session = open_session_row
      refute_nil session, "the session is open on #{state}"
      assert_equal "briefing", session.fetch(:purpose),
                   "the DOOR names the contract (note §2.10)"
      assert_equal state, conn[:quests].where(id: quest_id).get(:state),
                   "and NO lifecycle write happens on any branch"
    end
  end

  def test_the_briefing_door_refuses_complete_and_archived_with_a_teaching_422
    %w[complete archived].each do |state|
      OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
      @tenancy = OrchestratorFixtures.mint_tenancy(conn, state: state)
      sign_in_as_owner

      status, _, body = post_open
      joined = Array(body).join

      assert_equal 422, status
      assert_includes joined, "a briefing opens on an active, paused or stopped quest"
      assert_includes joined, "state \\"#{state}\\"", "the refusal names the state it found"
      assert_empty session_rows, "and nothing was opened"
      assert_equal state, conn[:quests].where(id: quest_id).get(:state)
    end
  end

  def test_the_briefing_door_on_a_paused_quest_writes_no_lifecycle_row
    set_state("paused")
    before = conn[:quests].where(id: quest_id).first
    events = conn[:quest_lifecycle_events].where(quest_id: quest_id).count

    status, = post_open

    assert_equal 302, status
    assert_equal before, conn[:quests].where(id: quest_id).first,
                 "the quests row is byte-identical — opening a briefing is not a resume"
    assert_equal events, conn[:quest_lifecycle_events].where(quest_id: quest_id).count
  end

  # ── 2. the repair door keeps its law, and its purpose ─────────────────

  def test_the_repair_door_still_pauses_and_opens_an_operator_session_with_repair_purpose
    status, = post_repair

    assert_equal 302, status
    assert_equal "paused", conn[:quests].where(id: quest_id).get(:state),
                 "the composed pause landed"
    assert_equal "repair", open_session_row.fetch(:purpose)
  end

  def test_a_paused_quests_repair_door_opens_directly_with_repair_purpose
    set_state("paused")

    status, = post_repair

    assert_equal 302, status
    assert_equal "paused", conn[:quests].where(id: quest_id).get(:state), "no lifecycle write"
    assert_equal "repair", open_session_row.fetch(:purpose)
  end

  # ── 3. the reuse table, through the doors ────────────────────────────

  def test_a_live_repair_session_is_not_turned_into_a_briefing
    set_state("paused")
    post_repair
    repair_session = open_session_row
    assert_equal "repair", repair_session.fetch(:purpose)

    status, _, body = post_open
    joined = Array(body).join

    assert_equal 422, status, "a live conversation is never re-purposed"
    assert_includes joined, "WRITE-GUARD", "the supervisor's frozen text, verbatim"
    assert_includes joined, repair_session.fetch(:id).to_s, "naming the holder"
    assert_equal "repair", open_session_row.fetch(:purpose), "the row did not move"
    assert_equal 1, session_rows.size, "and no second session was minted"
  end

  def test_an_inert_operator_write_session_is_adopted_by_the_briefing_door
    # The graph doors open an `operator_write` session and never end it — the
    # operator then clicks "open the briefing" (D2's adoption arm).
    Kquest::Ui::OperatorWrite.open_session!(conn, user: user,
                                            quest: conn[:quests].where(id: quest_id).first,
                                            purpose: "operator_write")
    inert = open_session_row
    assert_equal "operator_write", inert.fetch(:purpose)

    status, = post_open

    assert_equal 302, status
    assert_equal 1, session_rows.size, "the inert row was ADOPTED — no second session"
    assert_equal inert.fetch(:id), open_session_row.fetch(:id)
    assert_equal "briefing", open_session_row.fetch(:purpose),
                 "it takes the door's contract (the row had none to reinterpret)"
  end

  def test_the_same_conversational_purpose_is_reused
    post_open
    first = open_session_row

    status, = post_open

    assert_equal 302, status
    assert_equal 1, session_rows.size
    assert_equal first.fetch(:id), open_session_row.fetch(:id)
  end
end

Minitest.after_run { puts "DOORS_OK" }
