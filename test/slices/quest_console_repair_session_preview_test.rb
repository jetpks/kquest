# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/repair_preview_stub"

# GET /quests/:quest_id/console/repair-session/preview — the JSON
# resumeability preview (I06 operator-repair-session, Lane B door 3): Lane
# A's frozen preview shape rendered verbatim for the panel's end-and-resume
# area; owner-gated; ZERO writes by the reader's own law. The reader itself
# is Lane A's — stubbed per-test here against the frozen A3 shape
# (process-safe).
class QuestConsoleRepairSessionPreviewTest < Minitest::Test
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

  def get_preview
    get("/quests/#{@tenancy[:quest_id]}/console/repair-session/preview")
  end

  def test_renders_the_frozen_preview_shape_as_json
    status, _, body = with_repair_preview(red_preview) { get_preview }
    assert_equal 200, status
    data = JSON.parse(Array(body).join)
    # The A3 REQUIRED-KEY set — the doors and the guard consume exactly these.
    assert_equal %w[crossed_rules failing firing_rule transition verdict zeros zeros_ok],
                 data.keys.sort
    assert_equal "red", data["verdict"]
    assert_equal({"bare_claims" => 0, "unreferenced" => 0, "dual_arm_claims" => 2},
                 data["zeros"])
    assert_equal false, data["zeros_ok"]
    assert_equal "three_zeros", data.dig("failing", "check")
    assert_equal "bare=0 unreferenced=0 dual_arm=2", data.dig("failing", "values")
  end

  def test_green_shape_rides_through_unchanged
    status, _, body = with_repair_preview(green_preview) { get_preview }
    assert_equal 200, status
    data = JSON.parse(Array(body).join)
    assert_equal "green", data["verdict"]
    assert_nil data["failing"]
    assert_equal 1, data.dig("transition", "ordinal")
    assert_equal "frontier-build", data.dig("transition", "to_phase")
  end

  def test_non_owner_is_404_before_any_reader_call
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    called = false
    fake = Object.new
    fake.define_singleton_method(:preview_boundary) { |**_kw| called = true; {} }
    status = Kquest::Orchestrator::PhaseRunner.stub(
      :new, ->(conn:, supervisor:) { fake }
    ) do
      get("/quests/#{other[:quest_id]}/console/repair-session/preview").first
    end
    assert_equal 404, status, "existence is never leaked — the reader never runs"
    refute called, "the dry-run reader never ran behind the 404"
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_no_process_is_ever_spawned
    Process.stub(:spawn, ->(*_args) { flunk "the UI never spawns — the launcher owns worker boot" }) do
      with_repair_preview(green_preview) { get_preview }
    end
  end
end
