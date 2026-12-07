# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# The token_budget widening's DB rig (I01 DR-27 — operator ruling 2026-12-03,
# verbatim: *"i used almost 500m tokens on the ruby quest alone. 2 billion is
# not nearly enough for a limit"*; migration
# 20261204020000_widen_quests_token_budget_to_bigint): the live column IS
# bigint and web_call_budget STAYS integer (the asymmetry is the decision,
# not an omission); a budget past the int4 ceiling round-trips unchanged;
# the int8 ceiling still binds AT THE DATABASE (the type is the upper bound —
# the CHECK is >= 0); the action layer's cap reads the same catalog; the
# migration is recorded and the committed dump carries it.
class TokenBudgetBigintSchemaTest < Minitest::Test
  MIGRATION = "20261204020000_widen_quests_token_budget_to_bigint.rb"

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, token_budget: 5_000_000_000)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def column_type(name)
    conn.fetch("SELECT data_type FROM information_schema.columns " \
               "WHERE table_schema = 'public' AND table_name = 'quests' " \
               "AND column_name = ?", name).first.fetch(:data_type)
  end

  def test_the_live_column_is_bigint_and_web_calls_stay_integer
    assert_equal "bigint", column_type("token_budget")
    assert_equal "integer", column_type("web_call_budget"),
                 "DR-27 (2): the SR-02 default is 1,400 calls — widening web calls would be symmetry, not need"
  end

  def test_a_budget_past_the_int4_ceiling_round_trips_unchanged
    assert_equal 5_000_000_000, conn[:quests].where(id: @quest_id).first[:token_budget]
  end

  # Raw SQL on purpose: a Sequel dataset refuses an out-of-bigint-range
  # integer at literal-rendering time (Sequel::Postgres::IntegerOutsideBigintRange,
  # before any wire round-trip) — this probe is the DATABASE's own wall.
  def test_the_int8_ceiling_still_binds_at_the_database
    assert_raises(Sequel::DatabaseError, "the TYPE is the upper bound") do
      conn.transaction do
        conn.execute("UPDATE quests SET token_budget = 9223372036854775808 WHERE id = '#{ @quest_id }'")
      end
    end
    assert_equal 5_000_000_000, conn[:quests].where(id: @quest_id).first[:token_budget],
                 "the refused UPDATE wrote nothing"
  end

  def test_the_action_layer_cap_reads_this_catalog
    assert_equal 9_223_372_036_854_775_807, Kquest::Ui::BudgetCap.ceiling(conn, "token_budget")
    assert_equal 2_147_483_647, Kquest::Ui::BudgetCap.ceiling(conn, "web_call_budget")
  end

  def test_the_migration_is_recorded_and_the_committed_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('#{MIGRATION}')", "the dump's schema_migrations"
    assert_includes dump, "token_budget bigint NOT NULL", "the dump's CREATE TABLE quests"
  end
end
