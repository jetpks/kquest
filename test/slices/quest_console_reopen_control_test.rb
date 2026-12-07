# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# The re-open control's server props (quest restructure stage 2, I19; AC8):
# GET /quests/:quest_id/console passes `reopen` = the quest's mode and the
# work kind that mode re-opens onto (OperatorWrite.reopen_kind_for — the
# mode → entry-kind table, I01 DR-24). Since I21 every mode has its kind
# (breadth → explore, library → survey); a value outside the four modes
# still yields nil — the control says so; the page never picks.
class QuestConsoleReopenControlTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    seed_listing_cap("console", 2)
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def seed_listing_cap(surface, cap)
    key = "ui.listing_cap.#{surface}"
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: cap, text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  def console_reopen_props
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/console")
    parse_json(body)["props"]["reopen"]
  end

  def test_a_report_quest_consoles_the_control_with_the_settle_kind
    status, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/console")
    assert_equal 200, status
    assert_equal({"mode" => "report", "kind" => "settle"},
                 parse_json(body)["props"]["reopen"],
                 "the server names the kind — report re-opens onto settle")
  end

  def test_a_depth_quest_consoles_the_control_with_the_corroborate_kind
    conn[:quests].where(id: @tenancy[:quest_id]).update(mode: "depth")
    assert_equal({"mode" => "depth", "kind" => "corroborate"}, console_reopen_props,
                 "depth re-opens onto corroborate — the I20 line (I01 DR-25)")
  end

  # I21 explore-survey: breadth and library gained their kinds, so the nil-kind
  # console state is reachable by no mode (the unit table still yields nil for
  # a value outside the four — the frontend's empty-state rendering keeps that
  # path); the server names each mode's kind.
  def test_a_breadth_quest_consoles_the_control_with_the_explore_kind
    conn[:quests].where(id: @tenancy[:quest_id]).update(mode: "breadth")
    assert_equal({"mode" => "breadth", "kind" => "explore"}, console_reopen_props,
                 "breadth re-opens onto explore — the I21 line (I01 DR-26)")
  end

  def test_a_library_quest_consoles_the_control_with_the_survey_kind
    conn[:quests].where(id: @tenancy[:quest_id]).update(mode: "library")
    assert_equal({"mode" => "library", "kind" => "survey"}, console_reopen_props,
                 "library re-opens onto survey — the I21 line (I01 DR-26)")
  end

  def test_reopen_kind_for_is_the_one_table
    assert_equal "settle", Kquest::Ui::OperatorWrite.reopen_kind_for("report")
    assert_equal "corroborate", Kquest::Ui::OperatorWrite.reopen_kind_for("depth")
    assert_equal "explore", Kquest::Ui::OperatorWrite.reopen_kind_for("breadth")
    assert_equal "survey", Kquest::Ui::OperatorWrite.reopen_kind_for("library")
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for("no-such-mode")
  end
end
