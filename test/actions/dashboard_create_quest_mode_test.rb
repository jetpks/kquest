# frozen_string_literal: true

require_relative "action_test_helper"
require_relative "../support/orchestrator_fixtures"

# POST /quests — the `mode` field (quest restructure stage 2, I21
# `explore-survey`; I01 DR-26): the create door accepts the question the
# quest asks (report | depth | breadth | library), validated against the
# LIVE `ck_quests_mode` catalog (OperatorWrite.quest_modes — the
# phase_kinds twin, never a Ruby list); a blank is the column's own default
# (`report`); an unknown mode is the 422's teaching line, never a DB CHECK
# 500 — and no row. The dashboard_create_quest_test chassis.
class DashboardCreateQuestModeTest < Minitest::Test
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

  def create(mode: :omit, topic: "the mode fixture")
    params = {topic: topic, web_call_budget: 16, token_budget: 1_000_000, spend_budget_usd: "1.50"}
    params[:mode] = mode unless mode == :omit
    post("/quests", params: params)
  end

  def test_each_admitted_mode_is_stored_on_the_row
    %w[report depth breadth library].each do |mode|
      status, = create(mode: mode, topic: "the mode fixture #{mode}")
      assert_equal 302, status, mode
      assert_equal mode, conn[:quests].where(topic: "the mode fixture #{mode}").get(:mode)
    end
  end

  def test_an_omitted_or_blank_mode_is_the_columns_default_report
    create(mode: :omit, topic: "the mode fixture omitted")
    create(mode: "", topic: "the mode fixture empty")
    create(mode: "   ", topic: "the mode fixture blank")
    assert_equal %w[report report report],
                 conn[:quests].where(Sequel.like(:topic, "the mode fixture %"))
                              .where { topic !~ "mining" }.order(:topic).select_map(:mode)
  end

  def test_an_unknown_mode_is_a_422_teaching_the_admitted_modes_with_no_row
    status, _, body = create(mode: "mining", topic: "the mode fixture mining")
    assert_equal 422, status
    errors = JSON.parse(Array(body).join).fetch("errors")
    assert_equal ["mode must be one of report, depth, breadth, library — the question this quest asks " \
                  "(its work kind); got \"mining\""], errors, "the one teaching line, verbatim"
    assert_nil conn[:quests].where(topic: "the mode fixture mining").first, "the refusal created no row"
  end

  def test_the_admitted_list_is_read_from_the_live_catalog
    admitted = Kquest::Ui::OperatorWrite.quest_modes(conn)
    defn = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = 'ck_quests_mode' AND conrelid = 'quests'::regclass").first.fetch(:def)
    assert_equal defn.scan(/'([a-z]+)'::text/).flatten, admitted
    assert_equal %w[report depth breadth library], admitted
  end
end
