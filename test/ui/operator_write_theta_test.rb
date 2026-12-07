# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# THE RE-OPEN DOOR, BY θ (I47 `theta-replaces-mode`; BRIEF §6 L5, §4.1;
# AC3/AC4/AC10). The kind a completed quest re-opens onto is the work kind the
# resolved θ's BAND enters — read from `Kquest::Queries::Theta::BAND`, the ONE
# place a θ becomes a kind, so the door and the boundary hand-off cannot
# disagree. The two catalogs the create door validates against are read from
# the LIVE `ck_quests_theta` / `ck_quests_stop` definitions — the CHECK is the
# one source of truth, never a Ruby list a later migration would have to
# chase. An unknown θ yields nil: the console says so, it never picks.
class OperatorWriteThetaTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, state: "complete")
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @user = conn[:users].where(id: @user_id).first
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def constraint_def(name, table)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
               "WHERE conname = ? AND conrelid = ?::regclass", name, table).first[:def]
  end

  # ── reopen_kind_for: the one band table ───────────────────────────────

  def test_every_theta_reopens_onto_its_bands_kind
    assert_equal "settle", Kquest::Ui::OperatorWrite.reopen_kind_for("balanced")
    assert_equal "corroborate", Kquest::Ui::OperatorWrite.reopen_kind_for("depth")
    assert_equal "explore", Kquest::Ui::OperatorWrite.reopen_kind_for("breadth")
  end

  def test_the_door_reads_the_one_band_table
    Kquest::Queries::Theta::THETAS.each do |value|
      assert_equal Kquest::Queries::Theta::BAND.fetch(value).fetch(:kind),
                   Kquest::Ui::OperatorWrite.reopen_kind_for(value),
                   "#{value}: the door IS the band table, never a second mapping"
    end
  end

  def test_an_unknown_theta_picks_no_kind
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for("library")
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for("report")
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for("")
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for(nil)
  end

  # ── the live catalogs the create door validates against ───────────────

  def test_the_two_catalogs_are_read_from_the_live_checks
    %w[theta stop].each do |field|
      live = constraint_def("ck_quests_#{field}", "quests").scan(/'([a-z0-9-]+)'::text/).flatten
      read = field == "theta" ? Kquest::Ui::OperatorWrite.thetas(conn) : Kquest::Ui::OperatorWrite.stops(conn)
      assert_equal live, read, "#{field}: the catalog IS the CHECK's label list"
    end
    assert_equal Kquest::Queries::Theta::THETAS, Kquest::Ui::OperatorWrite.thetas(conn)
    assert_equal Kquest::Queries::Theta::STOPS, Kquest::Ui::OperatorWrite.stops(conn)
  end

  # ── the door MINTS the band's kind ────────────────────────────────────

  def test_reopen_mints_the_bands_kind_for_each_theta
    Kquest::Queries::Theta::THETAS.each do |value|
      conn[:quests].where(id: @quest_id).update(theta: value, state: "complete")
      conn[:phases].where(quest_id: @quest_id).delete

      kind = Kquest::Ui::OperatorWrite.reopen_kind_for(conn[:quests].where(id: @quest_id).get(:theta))
      phase = Kquest::Ui::OperatorWrite.reopen!(conn, user: {id: @user[:id], username: @user[:username]},
                                                quest_id: @quest_id, kind: kind,
                                                note: "re-open onto the #{value} band")
      assert_equal kind, phase[:kind], "#{value}: the minted round is the band's kind"
      assert_equal "pending", phase[:state]
      assert_equal "active", conn[:quests].where(id: @quest_id).get(:state), "the ledgered complete → active pair"
      lifecycle = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(:occurred_at).last
      assert_equal %w[complete active operator], [lifecycle[:from_state], lifecycle[:to_state], lifecycle[:actor]]
      assert_includes lifecycle[:note], value, "the ledger names the disposition it minted onto"
    end
  end

  def test_reopen_still_refuses_a_kind_the_schema_does_not_admit
    assert_raises(Kquest::Engine::Error) do
      Kquest::Ui::OperatorWrite.reopen!(conn, user: {id: @user[:id], username: @user[:username]},
                                        quest_id: @quest_id, kind: "map-promote")
    end
    assert_equal "complete", conn[:quests].where(id: @quest_id).get(:state), "no state flip"
  end
end

Minitest.after_run { puts "REOPEN_THETA_OK" }
