# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# GET /quests/:quest_id — the quest page's θ and `stop` props (I47
# `theta-replaces-mode`; BRIEF §6 L5/L6, §4.1). The server names the shape of
# attention WITH its provenance (`theta_set_by` / `theta_reason`) and the
# terminus axis in the quest props — server props, never a client guess — for
# every admitted value, and an unset reason crosses the wire as null rather
# than as an empty string the page would have to interpret. The
# quest_show_test chassis.
class QuestShowThetaTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    seed_listing_cap("quest", 50)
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

  # the quest_show_test helper (the capped listings need the cap row)
  def seed_listing_cap(surface, cap)
    key = "ui.listing_cap.#{surface}"
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: cap, text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  def quest_props
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}")
    parse_json(body)["props"]["quest"]
  end

  def test_a_fresh_quests_props_carry_the_column_defaults
    props = quest_props
    assert_equal "balanced", props["theta"], "the dial's column default"
    assert_equal "scope-complete", props["stop"], "the terminus axis's column default"
    assert_equal "operator", props["theta_set_by"], "who set it rides the prop (BRIEF §6 L5)"
    assert_nil props["theta_reason"], "a default carries no why — null, never an invented sentence"
    refute props.key?("mode"), "the retired prop is gone from the wire"
  end

  def test_every_theta_and_stop_is_a_server_prop_verbatim
    Kquest::Queries::Theta::THETAS.each do |theta|
      conn[:quests].where(id: @tenancy[:quest_id])
                   .update(theta: theta, theta_set_by: "model",
                           theta_reason: "the operator went #{theta} on this one")
      props = quest_props
      assert_equal theta, props["theta"]
      assert_equal "model", props["theta_set_by"]
      assert_equal "the operator went #{theta} on this one", props["theta_reason"]
    end
    Kquest::Queries::Theta::STOPS.each do |stop|
      conn[:quests].where(id: @tenancy[:quest_id]).update(stop: stop)
      assert_equal stop, quest_props["stop"], "#{stop}: the page renders the server's value"
    end
  end
end

Minitest.after_run { puts "SHOW_THETA_OK" }
