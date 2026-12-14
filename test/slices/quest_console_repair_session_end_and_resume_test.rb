# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/repair_preview_stub"

# POST /quests/:quest_id/console/repair-session/end-and-resume — the
# AUDIT-GUARDED end-and-resume door (I06 operator-repair-session, Lane B
# door 2): the audit (Lane A's ONE dry-run reader, consumed through the
# frozen contract shape) is a GUARD — red → ZERO writes and the session
# STAYS OPEN with the failing check rendered with its values; green → the
# composed flip (paused → active resume semantics / stopped → active restart
# semantics) + only-raise budgets + reset_phase_counters! + ONE lifecycle
# row; a plain session end NEVER resumes. The reader itself is Lane A's —
# stubbed per-test here against the frozen A3 shape (process-safe).
class QuestConsoleRepairSessionEndAndResumeTest < Minitest::Test
  include ActionTestHelper
  include RepairPreviewStub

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

  def post_end(params = {})
    post("/quests/#{@tenancy[:quest_id]}/console/repair-session/end-and-resume", params: params)
  end

  def open_repair_session
    quest = conn[:quests].where(id: @tenancy[:quest_id]).first
    Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @tenancy[:user_id], username: "the-operator"}, quest: quest,
      purpose: "repair"
    )
  end

  def set_state(state) = conn[:quests].where(id: @tenancy[:quest_id]).update(state: state)

  def test_red_audit_writes_nothing_and_the_session_stays_open
    open_repair_session
    before_sessions = conn[:sessions].where(quest_id: @tenancy[:quest_id]).first
    before_lifecycle = conn[:quest_lifecycle_events].count
    status, _, body = with_repair_preview(red_preview) { post_end }
    assert_equal 422, status
    joined = Array(body).join
    assert_includes joined, "RED", "the failing check renders"
    assert_includes joined, "three_zeros"
    assert_includes joined, "dual_arm=2", "the failing check renders WITH ITS VALUES"
    session = conn[:sessions].where(id: before_sessions[:id]).first
    assert_nil session[:ended_at], "the session STAYS OPEN — zero writes"
    assert_equal "paused", conn[:quests].where(id: @tenancy[:quest_id]).first[:state],
                 "no state change"
    assert_equal before_lifecycle, conn[:quest_lifecycle_events].count, "no lifecycle row"
    assert_equal 16, conn[:quests].where(id: @tenancy[:quest_id]).first[:web_call_budget],
                 "no budget change"
  end

  def test_green_audit_resumes_a_paused_quest_with_the_ledgered_flip
    open_repair_session
    status, = with_repair_preview(green_preview) { post_end }
    assert_equal 302, status
    quest = conn[:quests].where(id: @tenancy[:quest_id]).first
    assert_equal "active", quest[:state]
    row = conn[:quest_lifecycle_events].where(quest_id: @tenancy[:quest_id]).first
    assert_equal "paused", row[:from_state], "resume semantics — the ACTUAL prior state"
    assert_equal "active", row[:to_state]
    assert_equal "operator", row[:actor]
    assert_includes row[:note], "RepairSession end-and-resume door"
    assert_includes row[:note], "audit green"
    session = conn[:sessions].where(quest_id: @tenancy[:quest_id], driver: "operator").first
    refute_nil session[:ended_at], "the session ENDED (the bank + dead-letter mark)"
  end

  def test_green_audit_restarts_a_stopped_quest_with_restart_semantics
    set_state("stopped")
    open_repair_session
    set_state("stopped")
    status, = with_repair_preview(green_preview) { post_end }
    assert_equal 302, status
    row = conn[:quest_lifecycle_events].where(quest_id: @tenancy[:quest_id]).first
    assert_equal "stopped", row[:from_state], "restart semantics — the ACTUAL prior state"
    assert_equal "active", row[:to_state]
    assert_equal "active", conn[:quests].where(id: @tenancy[:quest_id]).first[:state]
  end

  def test_the_flip_resets_the_phase_retry_counters_and_clears_stop_directives
    set_state("paused")
    phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    kind: "descent", round_no: 2, attempt_no: 3,
                                    state: "failed",
                                    result: Sequel.lit("?::jsonb",
                                                       JSON.generate(
                                                         "stop" => {"rule_id" => "SR-08"}
                                                       )))
    open_repair_session
    status, = with_repair_preview(green_preview) { post_end }
    assert_equal 302, status
    phase = conn[:phases].where(id: phase_id).first
    assert_equal 1, phase[:attempt_no], "the 2026-11-28 law — the operator resuming IS the " \
                                        "decision to try again"
    result = phase[:result]
    result = JSON.parse(result) if result.is_a?(String)
    assert_nil result["stop"], "the active stop directive is cleared"
  end

  def test_the_only_raise_law_refuses_with_no_write_at_all_session_included
    open_repair_session
    before = conn[:quest_lifecycle_events].count
    status, _, body = with_repair_preview(green_preview) do
      post_end(web_call_budget: 8, note: "why")
    end
    assert_equal 422, status
    assert_match(/a cap may only RAISE on resume \(I06 §6\.2\)/, Array(body).join)
    assert_equal before, conn[:quest_lifecycle_events].count, "no lifecycle row"
    session = conn[:sessions].where(quest_id: @tenancy[:quest_id], driver: "operator").first
    assert_nil session[:ended_at], "a refused flip ends NOTHING — the session stays open"
    assert_equal "paused", conn[:quests].where(id: @tenancy[:quest_id]).first[:state]
    assert_equal 16, conn[:quests].where(id: @tenancy[:quest_id]).first[:web_call_budget]
  end

  def test_a_note_is_required_whenever_an_override_is_present
    open_repair_session
    status, _, body = with_repair_preview(green_preview) do
      post_end(web_call_budget: 64)
    end
    assert_equal 422, status
    assert_match(/a note is required/, Array(body).join)
  end

  def test_a_missing_session_is_a_teaching_422
    status, _, body = post_end
    assert_equal 422, status
    assert_match(/no open operator session/, Array(body).join)
    assert_includes Array(body).join, "repair-session", "the refusal names the open door"
  end

  def test_a_plain_session_end_never_resumes
    # The contrast case: the EXISTING console_session_end door ends the
    # session and writes NOTHING else — the quest stays paused.
    open_repair_session
    status, = post("/quests/#{@tenancy[:quest_id]}/console/session/end", params: {})
    assert_equal 302, status
    assert_equal "paused", conn[:quests].where(id: @tenancy[:quest_id]).first[:state],
                 "a plain session end NEVER resumes"
    assert_equal 0, conn[:quest_lifecycle_events].where(quest_id: @tenancy[:quest_id]).count
  end

  def test_non_owner_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, state: "paused", topic: "not yours")
    status, = post("/quests/#{other[:quest_id]}/console/repair-session/end-and-resume",
                   params: {})
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_no_process_is_ever_spawned
    open_repair_session
    Process.stub(:spawn, ->(*_args) { flunk "the UI never spawns — the launcher owns worker boot" }) do
      with_repair_preview(green_preview) { post_end }
    end
  end
end
