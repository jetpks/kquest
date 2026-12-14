# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# The re-open control's server props (I47 `theta-replaces-mode`; BRIEF §6 L5,
# §4.1): GET /quests/:quest_id/console passes `reopen` = the quest's θ and the
# work kind its BAND re-opens onto (OperatorWrite.reopen_kind_for, reading
# Kquest::Queries::Theta::BAND — the ONE place a θ becomes a kind, so the door
# and the boundary hand-off cannot disagree). A θ outside the dial still
# yields nil — the control says so; the page never picks.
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

  def test_a_balanced_quest_consoles_the_control_with_the_settle_kind
    status, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/console")
    assert_equal 200, status
    assert_equal({"theta" => "balanced", "kind" => "settle"},
                 parse_json(body)["props"]["reopen"],
                 "the server names the kind — the balanced band re-opens onto settle")
  end

  def test_a_depth_quest_consoles_the_control_with_the_corroborate_kind
    conn[:quests].where(id: @tenancy[:quest_id]).update(theta: "depth")
    assert_equal({"theta" => "depth", "kind" => "corroborate"}, console_reopen_props,
                 "the depth band re-opens onto corroborate (I01 DR-25)")
  end

  # Every admitted θ has its band, so the nil-kind console state is reachable
  # by no stored value (the unit table still yields nil for a value outside
  # the dial — the frontend's empty-state rendering keeps that path).
  def test_a_breadth_quest_consoles_the_control_with_the_explore_kind
    conn[:quests].where(id: @tenancy[:quest_id]).update(theta: "breadth")
    assert_equal({"theta" => "breadth", "kind" => "explore"}, console_reopen_props,
                 "the breadth band re-opens onto explore")
  end

  # The console's quest props carry the dial and the terminus axis (never a
  # mode): the re-open copy names θ AND what `stop` means.
  def test_the_console_quest_props_carry_theta_and_stop
    conn[:quests].where(id: @tenancy[:quest_id]).update(theta: "depth", stop: "churn")
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/console")
    quest = parse_json(body)["props"]["quest"]
    assert_equal "depth", quest["theta"]
    assert_equal "churn", quest["stop"]
    refute quest.key?("mode"), "the retired prop is gone from the console wire"
  end

  def test_reopen_kind_for_is_the_one_table
    assert_equal "settle", Kquest::Ui::OperatorWrite.reopen_kind_for("balanced")
    assert_equal "corroborate", Kquest::Ui::OperatorWrite.reopen_kind_for("depth")
    assert_equal "explore", Kquest::Ui::OperatorWrite.reopen_kind_for("breadth")
    assert_equal Kquest::Queries::Theta::BAND.transform_values { |b| b.fetch(:kind) },
                 Kquest::Queries::Theta::THETAS.to_h { |t| [t, Kquest::Ui::OperatorWrite.reopen_kind_for(t)] },
                 "the door reads the ONE band table — never a second mapping"
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for("no-such-theta")
  end
end
