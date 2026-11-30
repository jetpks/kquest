# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# The shell's dynamic Quests rail (2026-11-27 UI revamp): the operator's
# non-archived quests, state-grouped (active → paused → complete/stopped),
# most recent lifecycle activity first within a group, capped via the
# ui.listing_cap.sidebar row (config is the only cap source), emitting the
# navigation shape {quests:, total:} — the total carries the "N of M" law to
# navigation surfaces.
class SidebarQuestsTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    # A cap the ordering test can't hit (it mints five quests); the cap
    # test retightens it to 3 for itself.
    conn[:tool_config].where(key: "ui.listing_cap.sidebar").delete
    conn[:tool_config].insert(key: "ui.listing_cap.sidebar", num_value: 10,
                              text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  # A quest for THIS operator with legal lifecycle events pinning its
  # recency. The transition CHECK (ck_quest_lifecycle_transition) admits
  # only the diagram's pairs — an ACTIVE quest earns its occurred_at via a
  # legal pause/resume round-trip, never an active→active fiction.
  def event(quest_id, from_state, to_state, at)
    conn[:quest_lifecycle_events].insert(
      user_id: @tenancy[:user_id], quest_id: quest_id,
      from_state: from_state, to_state: to_state, actor: "operator",
      occurred_at: at
    )
  end

  def mint_quest(state:, activity:)
    quest_id = OrchestratorFixtures.mint_quest(conn, user_id: @tenancy[:user_id],
                                               state: state)
    case state
    when "active"
      event(quest_id, "active", "paused", activity - 1)
      event(quest_id, "paused", "active", activity)
    when "paused", "stopped", "complete"
      event(quest_id, "active", state, activity)
    when "archived"
      # No event: the archive transition is gated on a verification-phase
      # pin (ck_quest_lifecycle_archive_counts_pair) that this fixture
      # doesn't need — the rail excludes by quests.state, and the ordering
      # never sees an excluded row.
    end
    quest_id
  end

  def test_orders_state_groups_then_recency_and_excludes_archived
    paused_old   = mint_quest(state: "paused",   activity: Time.now - 500)
    active_old   = mint_quest(state: "active",   activity: Time.now - 100)
    stopped_new  = mint_quest(state: "stopped",  activity: Time.now)
    active_new   = mint_quest(state: "active",   activity: Time.now - 1)
    mint_quest(state: "archived", activity: Time.now - 2) # excluded entirely

    result = Kquest::Ui::SidebarQuests.call(conn, user_id: @tenancy[:user_id])

    # The tenancy fixture's own quest (active, no events) rides along: Postgres
    # DESC puts NULLs FIRST, so the eventless quest leads the actives (the
    # same law the dashboard's quest cards already live under), then recency.
    assert_equal [@tenancy[:quest_id], active_new, active_old],
                 result[:quests].first(3).map { |q| q[:id] },
                 "actives by newest activity first (NULLs lead, the shared law)"
    rail = result[:quests].map { |q| q[:id] }
    assert rail.index(active_new) < rail.index(paused_old),
           "the rail groups: active before paused"
    assert rail.index(paused_old) < rail.index(stopped_new),
           "the rail groups: paused before stopped"
    assert_equal 5, result[:total],
                 "archived excluded from the count; the cap bounds rows only"
    assert(result[:quests].none? { |q| q[:state] == "archived" },
           "archived never rides the rail")
    assert_equal %i[id topic state awaiting_inference_since].sort,
                 result[:quests].first.keys.sort,
                 "the navigation shape: exactly id/topic/state + the I11 standby marker"
    assert result[:quests].all? { |q| q.key?(:awaiting_inference_since) },
           "every rail quest carries the marker key (nil when not parked)"
  end

  def test_the_cap_bounds_the_rail
    conn[:tool_config].where(key: "ui.listing_cap.sidebar").update(num_value: 3)
    5.times { |i| mint_quest(state: "active", activity: Time.now - i) }
    result = Kquest::Ui::SidebarQuests.call(conn, user_id: @tenancy[:user_id])
    assert_equal 3, result[:quests].size, "the sidebar cap bounds the rail"
    assert_equal 6, result[:total], "five minted + the tenancy fixture's own quest"
  end

  def test_other_operators_quests_do_not_leak
    other = OrchestratorFixtures.mint_tenancy(conn)
    mine = mint_quest(state: "active", activity: Time.now)
    result = Kquest::Ui::SidebarQuests.call(conn, user_id: other[:user_id])
    # The other operator sees ONLY their own tenancy fixture quest — never
    # this operator's quest.
    assert_equal 1, result[:quests].size
    assert_equal [other[:quest_id]], result[:quests].map { |q| q[:id] },
                 "the rail is tenancy-scoped: only the operator's quests"
    assert_equal 2, Kquest::Ui::SidebarQuests.call(conn, user_id: @tenancy[:user_id])[:total]
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id])
  end
end
