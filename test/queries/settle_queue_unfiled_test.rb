# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/queries/settle_queue"

# I24 `map-visibility` (I05 DR-16) — SettleQueue#unfiled: the SAME reader's
# complement. `needs` (the queue's needs side) is the OPEN frontier FILED
# beside a chapter; `unfiled` is the same view filtered `chapter_id IS
# NULL` — together the whole open frontier, never overlapping — in the one
# order, capped with the honest overflow. The unfiled are NOT owed:
# `count` (the guard's number) never reads this side.
class SettleQueueUnfiledTest < Minitest::Test
  def setup
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @quest_id = tenancy[:quest_id]
    @phase_id = tenancy[:phase_id]
    @queue = Kquest::Queries::SettleQueue.new(conn: conn)
    chapter(position: 1)
    chapter(position: 2)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def chapter(position:)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "chapter #{position}", state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def need(seq:, u:, r:, position: nil, state: "open")
    claim_id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                           seq: seq, text: "a claim #{seq}")
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
           need: "question #{seq}", uncertainty: u, relevance: r, state: state,
           spawned_by_phase_id: @phase_id}
    if position
      row.merge!(chapter_id: conn[:chapters].where(quest_id: @quest_id, position: position).first[:id],
                 chapter_set_by: "operator")
    end
    row.merge!(closed_at: Time.now, closure_type: "internal") if state == "closed"
    conn[:frontier_entries].insert(row)
  end

  # filed: K2 (mass 20, ch.1), K4 (mass 12, ch.2); unfiled: K3 (mass 25), K1 (mass 9)
  def plant
    need(seq: 1, u: 3, r: 3)
    need(seq: 2, u: 4, r: 5, position: 1)
    need(seq: 3, u: 5, r: 5)
    need(seq: 4, u: 3, r: 4, position: 2)
    need(seq: 9, u: 5, r: 5, state: "closed")
  end

  def test_unfiled_is_the_complement_of_needs_under_one_reader
    plant

    unfiled = @queue.unfiled(quest_id: @quest_id, cap: 50)
    filed = @queue.list(quest_id: @quest_id, cap: 50).fetch(:needs)

    assert_equal 2, unfiled.fetch(:count)
    assert_equal [3, 1], unfiled.fetch(:entries).map { |r| r.fetch(:claim_seq) },
                 "mass order — the v_frontier_open order the needs side uses"
    assert_equal [2, 4], filed.map { |r| r.fetch(:claim_seq) }
    assert_equal [1, 2, 3, 4], (unfiled.fetch(:entries).map { |r| r.fetch(:claim_seq) } +
                                filed.map { |r| r.fetch(:claim_seq) }).sort,
                 "filed ∪ unfiled is the whole OPEN frontier"
    assert_empty unfiled.fetch(:entries).map { |r| r.fetch(:claim_seq) } &
                 filed.map { |r| r.fetch(:claim_seq) },
                 "and the two never overlap"
    assert_equal 4, conn[:v_frontier_open].where(quest_id: @quest_id).count
  end

  def test_count_never_reads_the_unfiled_side
    plant

    assert_equal 2, @queue.count(quest_id: @quest_id),
                 "the guard's number — the filed needs only (no claims linked here)"
    assert_equal 2, @queue.list(quest_id: @quest_id, cap: 50).fetch(:count)
  end

  def test_the_cap_and_the_honest_overflow
    plant

    unfiled = @queue.unfiled(quest_id: @quest_id, cap: 1)
    assert_equal 2, unfiled.fetch(:count), "the count is the whole unfiled set"
    assert_equal [3], unfiled.fetch(:entries).map { |r| r.fetch(:claim_seq) }
    assert_equal 1, unfiled.fetch(:more)
    assert_equal 0, @queue.unfiled(quest_id: @quest_id, cap: 50).fetch(:more)
  end

  def test_the_entries_carry_the_scores_the_map_line_renders
    plant

    row = @queue.unfiled(quest_id: @quest_id, cap: 50).fetch(:entries).first
    assert_equal "question 3", row.fetch(:need)
    assert_equal 5, row.fetch(:uncertainty)
    assert_equal 5, row.fetch(:relevance)
    assert_equal 25, row.fetch(:mass)
  end

  def test_none_unfiled_and_none_open
    need(seq: 2, u: 4, r: 5, position: 1)
    assert_equal({count: 0, entries: [], more: 0}, @queue.unfiled(quest_id: @quest_id, cap: 50))

    conn[:frontier_entries].where(quest_id: @quest_id).delete
    assert_equal 0, @queue.unfiled(quest_id: @quest_id, cap: 50).fetch(:count)
    assert_equal 0, @queue.count(quest_id: @quest_id)
  end
end
