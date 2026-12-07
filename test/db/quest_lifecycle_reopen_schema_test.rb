# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# The re-open law amendment's DB rig (I18 `reopen`; I02 DR-18 — migration
# 20261202070000_add_complete_to_active_lifecycle): the live
# ck_quest_lifecycle_transition is EXACTLY the ten pairs in the amended
# order (design DDL, migration and database carry the same law); a bare
# operator `complete → active` row is accepted with NULL archive fields;
# what the amendment does NOT open stays closed; the archive pairs still
# bind archive targets only (a re-open row carrying a verification phase,
# archive counts or a fingerprint is refused) while a REAL archive row
# still inserts; the migration is recorded and the committed dump carries it.
class QuestLifecycleReopenSchemaTest < Minitest::Test
  PAIRS = %w[
    active>paused paused>active active>complete paused>complete
    active>stopped paused>stopped stopped>active complete>active
    complete>archived stopped>archived
  ].freeze

  def setup
    t = OrchestratorFixtures.mint_tenancy(conn, state: "complete")
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # The live law, read from the catalog as the pair arrows in order.
  def live_pairs
    row = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                     "WHERE conname = 'ck_quest_lifecycle_transition'").first
    row.fetch(:def).scan(/\(from_state = '([a-z]+)'::text\) AND \(to_state = '([a-z]+)'::text\)/)
        .map { |from, to| "#{from}>#{to}" }
  end

  # A real completed verification phase (the archive pair's lawful target).
  def verification_phase_id
    @verification_phase_id ||= conn[:phases].insert(
      user_id: @user_id, quest_id: @quest_id, kind: "verification", round_no: 1,
      state: "complete", started_at: Time.now - 60, ended_at: Time.now - 30,
      created_at: Time.now - 120
    )
  end

  def lifecycle_row_count
    conn[:quest_lifecycle_events].where(quest_id: @quest_id).count
  end

  def test_the_law_is_exactly_the_ten_pairs_in_the_amended_order
    assert_equal PAIRS, live_pairs,
                 "complete > active sits with the resumable edges, before the archive pairs"
  end

  def test_complete_to_active_is_accepted_as_a_bare_operator_row
    conn[:quest_lifecycle_events].insert(
      user_id: @user_id, quest_id: @quest_id,
      from_state: "complete", to_state: "active", actor: "operator",
      occurred_at: Time.now, note: "the rig's bare re-open row"
    )
    row = conn[:quest_lifecycle_events].where(quest_id: @quest_id).first
    assert_nil row[:verification_phase_id]
    assert_nil row[:claims_at_archive]
    assert_nil row[:evidence_at_archive]
    assert_nil row[:frontier_open_at_archive]
    assert_nil row[:graph_fingerprint]
  end

  def test_what_the_amendment_does_not_open_stays_closed
    [["archived", "active"], ["complete", "paused"],
     ["complete", "stopped"], ["archived", "paused"]].each do |from, to|
      assert_raises(Sequel::CheckConstraintViolation) do
        conn.transaction do
          conn[:quest_lifecycle_events].insert(user_id: @user_id, quest_id: @quest_id,
                                               from_state: from, to_state: to,
                                               actor: "operator", occurred_at: Time.now)
        end
      end
    end
    assert_equal 0, lifecycle_row_count, "nothing was recorded"
  end

  def test_the_archive_pairs_refuse_a_reopen_row_that_carries_archive_fields
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        conn[:quest_lifecycle_events].insert(user_id: @user_id, quest_id: @quest_id,
                                             from_state: "complete", to_state: "active",
                                             actor: "operator",
                                             verification_phase_id: verification_phase_id,
                                             occurred_at: Time.now)
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        conn[:quest_lifecycle_events].insert(user_id: @user_id, quest_id: @quest_id,
                                             from_state: "complete", to_state: "active",
                                             actor: "operator", claims_at_archive: 0,
                                             evidence_at_archive: 0,
                                             frontier_open_at_archive: 0, occurred_at: Time.now)
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        conn[:quest_lifecycle_events].insert(user_id: @user_id, quest_id: @quest_id,
                                             from_state: "complete", to_state: "active",
                                             actor: "operator",
                                             graph_fingerprint: "a" * 64, occurred_at: Time.now)
      end
    end
    assert_equal 0, lifecycle_row_count, "no row survives"
  end

  def test_the_archive_pair_still_admits_a_real_archive_row
    conn[:quest_lifecycle_events].insert(
      user_id: @user_id, quest_id: @quest_id,
      from_state: "complete", to_state: "archived", actor: "operator",
      verification_phase_id: verification_phase_id,
      claims_at_archive: 0, evidence_at_archive: 0, frontier_open_at_archive: 0,
      graph_fingerprint: "a" * 64, occurred_at: Time.now
    )
    assert_equal 1, lifecycle_row_count
  end

  def test_the_migration_is_recorded_and_the_committed_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations " \
                   "WHERE filename = '20261202070000_add_complete_to_active_lifecycle.rb'")
           .first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('20261202070000_add_complete_to_active_lifecycle.rb'),"
    assert_includes dump, "((from_state = 'complete'::text) AND (to_state = 'active'::text))"
  end
end
