# frozen_string_literal: true

require_relative "action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/launcher"
require_relative "../../lib/kquest/queries/briefing_state"

# POST /quests — THE TOKEN AND THE CONSEQUENCES THAT FOLLOW FROM IT (I53
# `creation-door`, Spec §S3.1; AC1).
#
# The measured stop: the door opened its session with `purpose:
# "operator_write"` while its own comment said the operator's one submit lands
# in a LIVE briefing. Two LANDED rules then made that label a stop, not a
# delay, and both are correct:
#
#   * `Queries::BriefingState#quest_ids_with_work` (`briefing_state.rb:158-166`)
#     is the launcher's one reader and its conversation conjunct is scoped to
#     `CONVERSATIONS = %w[briefing repair]` (`:62`) — an inert session summons
#     no worker;
#   * `PhaseRunner#run_next` (`phase_runner.rb:130-137`) serves by purpose and
#     answers `:operator_hold` for anything that is not a conversation.
#
# So this file asserts the DOOR's token and then re-derives both consequences
# from the machine's own readers — never from the token itself. The negative
# control is the same quest shape with an inert session: it must NOT be
# selected, which is what stops "select everything" from passing.
class CreationDoorPurposeTest < Minitest::Test
  include ActionTestHelper

  TOPIC = "the creation door's live briefing"
  CONTROL_TOPIC = "the same shape, wrongly labelled"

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

  def state = @state ||= Kquest::Queries::BriefingState.new(conn: conn)

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def create
    post("/quests", params: {topic: TOPIC, web_call_budget: 16,
                             token_budget: 1_000_000, spend_budget_usd: "1"})
  end

  # The negative control's shape, minted the way `launcher_test.rb:158-170`
  # mints it: an ACTIVE quest whose only phase is the unstarted binding r1,
  # plus an OPEN operator session whose purpose is `operator_write`. The
  # fixture mint is the landed one (`OrchestratorFixtures.open_operator_session`
  # — it writes the row this test is about, nothing else).
  def mint_inert_control
    quest_id = OrchestratorFixtures.mint_quest(conn, user_id: @tenancy[:user_id],
                                               topic: CONTROL_TOPIC, state: "active")
    conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: quest_id, kind: "decompose",
                         round_no: 1, attempt_no: 1, state: "pending")
    OrchestratorFixtures.open_operator_session(conn, user_id: @tenancy[:user_id],
                                               quest_id: quest_id, purpose: "operator_write")
    quest_id
  end

  # `Launcher#quests_with_work`'s OWN composition, applied to the two rows this
  # test minted: `workers_to_boot` filters on `state == "active"` alone (the
  # WORK filter is `quest_ids_with_work`, launcher.rb:105-112), so a raw
  # active-list call would return every active quest and assert nothing.
  def workers_booted_for(rows)
    ids = rows.map { |q| q.fetch(:id) }
    with_work = state.quest_ids_with_work(ids)
    Kquest::Orchestrator::Launcher
      .workers_to_boot(quests: rows.select { |q| with_work.include?(q.fetch(:id)) }, live: [])
      .map { |q| q.fetch(:id) }
  end

  def test_the_creation_door_opens_a_briefing_the_launcher_selects
    status, headers, = create
    assert_equal 302, status
    quest = conn[:quests].where(topic: TOPIC).first
    refute_nil quest, "the quest row exists (the door's insert is untouched)"
    quest_id = quest.fetch(:id)
    assert_equal "/quests/#{quest_id}/briefing", headers["location"],
                 "the door's own redirect is unchanged"

    # 2. exactly ONE open operator session, and its purpose is the CONVERSATION
    sessions = conn[:sessions].where(quest_id: quest_id, driver: "operator", ended_at: nil).all
    assert_equal 1, sessions.size, "the door opens exactly one session"
    session = sessions.first
    assert_equal "briefing", session.fetch(:purpose),
                 "the door NAMES the contract the worker serves (BriefingState::CONVERSATIONS)"

    # 3. the binding phase is still the door's own mint (I01 DR-13)
    phase = conn[:phases].where(id: session.fetch(:phase_id)).first
    refute_nil phase, "the session binds to a phase"
    assert_equal %w[decompose pending], [phase.fetch(:kind), phase.fetch(:state)],
                 "the decompose round-1 mint, unchanged"
    assert_equal 1, phase.fetch(:round_no)

    # 4. the door writes no lifecycle
    assert_equal "active", conn[:quests].where(id: quest_id).get(:state)

    # 5. the machine's own readers select the quest — the stop was that they did not
    assert_includes state.quest_ids_with_work([quest_id]), quest_id,
                    "the launcher's reader selects a freshly created quest"

    # 6. …and Finalize's refusal is the EMPTY-SCOPE lesson, not the
    # "not a briefing" one (which named the session's purpose and mis-called an
    # inert session a repair). Asserted on the property, not the whole sentence.
    refusal = state.finalize_refusal(quest_id: quest_id)
    refute_nil refusal, "a fresh skeleton with nothing accepted cannot finalize"
    refute_match(/the open session is a/, refusal,
                 "the NOT_A_BRIEFING text would mean the door labelled its briefing inert again")
    assert_match(/no chapter is accepted/, refusal,
                 "a fresh skeleton gets the empty-scope lesson — the one it SHOULD get")

    # 7. THE CONTROL: the identical quest shape whose only open session is
    # `operator_write` is NOT work — so "select everything" cannot pass (5).
    control_id = mint_inert_control
    refute_includes state.quest_ids_with_work([control_id]), control_id,
                    "an inert session has no conversation for a worker to serve"

    rows = conn[:quests].where(id: [quest_id, control_id]).select(:id, :state).order(:id).to_a
    booted = workers_booted_for(rows)
    assert_includes booted, quest_id, "the launcher summons a worker for the door's quest"
    refute_includes booted, control_id, "…and not for the inert control"
  end
end
