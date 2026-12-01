# frozen_string_literal: true

require_relative "../tools/texts_test"

# The neighborhood query object's own guard + builder law (BACKLOG H4 /
# I14 G2): `hood` raises ArgumentError for an empty or unknown relation
# list (terminal for a non-tool caller — H16), and the two evidence-edge
# arms are built ONLY when an evidence relation is requested — a
# derive-only filter emits NO evidence_edges arm and the walk succeeds.
# The SQL sweep captures the SQL handed to the connection for EVERY
# non-empty subset of the three types and proves the builder's shape.
class NeighborhoodTypesTest < Minitest::Test
  include ToolRig

  TYPES = %w[derives_from supports contradicts].freeze

  def setup
    mint
    @k1 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                              seq: 1, text: "center claim")
    @k2 = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                              seq: 2, text: "parent claim")
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: @k1,
                                    parent_claim_id: @k2, position: 1)
    @query = Kquest::Queries::Neighborhood.new(conn: conn)
  end

  # The SQL-capture double: Neighborhood calls `@conn.fetch(sql, params)`
  # exactly once — record the SQL text and delegate to the REAL connection
  # (the walk still executes; the sweep doubles as the behavior proof).
  def hood_sql(types)
    recorded = []
    real = conn
    recorder = Object.new
    recorder.define_singleton_method(:fetch) do |sql, params|
      recorded << sql
      real.fetch(sql, params)
    end
    Kquest::Queries::Neighborhood.new(conn: recorder)
                                 .hood(@k1, user_id: @user_id, quest_id: @quest_id,
                                       types: types)
    recorded.join("\n")
  end

  # The live shape: a derive-only hood returns the derivation parent.
  def test_derive_only_hood_returns_the_derivation_parent
    rows = @query.hood(@k1, user_id: @user_id, quest_id: @quest_id,
                       types: ["derives_from"])
    assert rows.any? { |r| r[:node_id] == @k2 && r[:node_kind] == "claim" },
           "the parent is in the derive-only hood"
  end

  # The query object's own guard: empty and unknown lists raise the
  # dispatch-boundary class (unreachable through the tool after the
  # boundary refusal; H16 for any future non-tool caller) — never a raw
  # Sequel::DatabaseError from a built `IN ()`.
  def test_empty_and_unknown_types_raise_argument_error
    assert_raises(ArgumentError) do
      @query.hood(@k1, user_id: @user_id, quest_id: @quest_id, types: [])
    end
    assert_raises(ArgumentError) do
      @query.hood(@k1, user_id: @user_id, quest_id: @quest_id, types: ["bogus"])
    end
  end

  # THE SWEEP: for EVERY non-empty subset of the three types the handed
  # SQL carries NO `IN ()`, carries `IN (` exactly when an evidence
  # relation is in the subset, and contains no `evidence_edges` arm for
  # the derive-only subset.
  def test_sql_sweep_over_every_non_empty_subset
    subsets = (1..TYPES.size).flat_map { |n| TYPES.combination(n).to_a }
    assert_equal 7, subsets.size, "every non-empty subset of the three types"
    subsets.each do |subset|
      sql = hood_sql(subset)
      refute_includes sql, "IN ()", "#{subset.inspect}: the builder never emits an empty IN-list"
      wants_evidence_arm = (subset & %w[supports contradicts]).any?
      assert_equal wants_evidence_arm, sql.include?("IN ("),
                   "#{subset.inspect}: IN ( present exactly when an evidence relation is asked"
      if subset == ["derives_from"]
        refute_includes sql, "evidence_edges",
                        "the derive-only subset emits NO evidence_edges arm"
      end
    end
  end
end
