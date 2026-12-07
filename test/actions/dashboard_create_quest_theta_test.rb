# frozen_string_literal: true

require_relative "action_test_helper"
require_relative "../support/orchestrator_fixtures"

# POST /quests — the θ and `stop` fields (I47 `theta-replaces-mode`; BRIEF §6
# L5/L6, §4.1 — θ is selected at the door that opens the briefing): the create
# door accepts the quest's shape of attention (depth | balanced | breadth) and
# what ends it (scope-complete | churn), each validated against the LIVE
# `ck_quests_theta` / `ck_quests_stop` catalog (OperatorWrite.thetas /
# OperatorWrite.stops — the phase_kinds twin, never a Ruby list); a blank is
# the column's own default (`balanced` / `scope-complete`) with
# `theta_set_by = operator`; an unknown value is the 422's teaching line,
# never a DB CHECK 500 — and no row. The dashboard_create_quest_test chassis.
class DashboardCreateQuestThetaTest < Minitest::Test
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

  def create(theta: :omit, stop: :omit, topic: "the theta fixture")
    params = {topic: topic, web_call_budget: 16, token_budget: 1_000_000, spend_budget_usd: "1.50"}
    params[:theta] = theta unless theta == :omit
    params[:stop] = stop unless stop == :omit
    post("/quests", params: params)
  end

  def test_each_admitted_theta_and_stop_is_stored_on_the_row
    Kquest::Queries::Theta::THETAS.each do |theta|
      status, = create(theta: theta, topic: "the theta fixture #{theta}")
      assert_equal 302, status, theta
      row = conn[:quests].where(topic: "the theta fixture #{theta}").first
      assert_equal theta, row[:theta]
      assert_equal "operator", row[:theta_set_by], "the door records who set it (BRIEF §6 L5)"
      assert_nil row[:theta_reason], "the door writes no invented why"
    end
    Kquest::Queries::Theta::STOPS.each do |stop|
      status, = create(stop: stop, topic: "the stop fixture #{stop}")
      assert_equal 302, status, stop
      assert_equal stop, conn[:quests].where(topic: "the stop fixture #{stop}").get(:stop)
    end
  end

  def test_an_omitted_or_blank_theta_and_stop_are_the_columns_defaults
    create(theta: :omit, stop: :omit, topic: "the theta fixture omitted")
    create(theta: "", stop: "", topic: "the theta fixture empty")
    create(theta: "   ", stop: "   ", topic: "the theta fixture blank")
    rows = conn[:quests].where(Sequel.like(:topic, "the theta fixture %")).order(:topic)
    assert_equal %w[balanced balanced balanced], rows.select_map(:theta)
    assert_equal %w[scope-complete scope-complete scope-complete], rows.select_map(:stop)
  end

  def test_an_unknown_theta_is_a_422_teaching_the_admitted_values_with_no_row
    status, _, body = create(theta: "mining", topic: "the theta fixture mining")
    assert_equal 422, status
    errors = JSON.parse(Array(body).join).fetch("errors")
    assert_equal ["theta must be one of depth, balanced, breadth — the shape of attention, how wide " \
                  "a round works (depth: one direction, worked all the way; balanced: the skeleton's " \
                  "owed set; breadth: fan out and grade); got \"mining\""], errors,
                 "the one teaching line, verbatim"
    assert_nil conn[:quests].where(topic: "the theta fixture mining").first, "the refusal created no row"
  end

  def test_an_unknown_stop_is_a_422_teaching_the_admitted_values_with_no_row
    status, _, body = create(stop: "whenever", topic: "the theta fixture whenever")
    assert_equal 422, status
    errors = JSON.parse(Array(body).join).fetch("errors")
    assert_equal ["stop must be one of scope-complete, churn — what ends the quest when nothing is " \
                  "owed (scope-complete: the owed set empties; churn: keep promoting from the map " \
                  "until it is empty); got \"whenever\""], errors,
                 "the one teaching line, verbatim"
    assert_nil conn[:quests].where(topic: "the theta fixture whenever").first, "the refusal created no row"
  end

  def test_the_admitted_lists_are_read_from_the_live_catalogs
    %w[theta stop].each do |field|
      admitted = field == "theta" ? Kquest::Ui::OperatorWrite.thetas(conn) : Kquest::Ui::OperatorWrite.stops(conn)
      defn = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                        "WHERE conname = 'ck_quests_#{field}' AND conrelid = 'quests'::regclass")
                 .first.fetch(:def)
      assert_equal defn.scan(/'([a-z0-9-]+)'::text/).flatten, admitted, "#{field}: the live CHECK is the catalog"
    end
    assert_equal %w[depth balanced breadth], Kquest::Ui::OperatorWrite.thetas(conn)
    assert_equal %w[scope-complete churn], Kquest::Ui::OperatorWrite.stops(conn)
  end
end

Minitest.after_run { puts "CREATE_THETA_OK" }
