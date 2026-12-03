# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# GET /quests/:quest_id — the quest page's `mode` prop (quest restructure
# stage 2, I21 `explore-survey`; I01 DR-26): the server names the question
# the quest asks (quests.mode) in the quest props — a server prop, never a
# client guess — for every mode. The quest_show_test chassis.
class QuestShowModeTest < Minitest::Test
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

  def test_a_fresh_quest_props_carry_the_default_mode_report
    assert_equal "report", quest_props["mode"]
  end

  def test_every_mode_is_a_server_prop_verbatim
    %w[depth breadth library].each do |mode|
      conn[:quests].where(id: @tenancy[:quest_id]).update(mode: mode)
      assert_equal mode, quest_props["mode"]
    end
  end
end
