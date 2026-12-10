# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/identity_fixtures"

# The quest slice: the fourteen pinned relation keys (tenancy chain, the I06
# CONFIG TABLES, ladder_passes, and the lineage/visibility views).
class SlicesQuestTest < Minitest::Test
  def conn
    @conn ||= Kquest::App["db.gateway"].connection
  end

  def slice
    @slice ||= Kquest::App.slices.to_a.find { |s| s.slice_name.to_s == "quest" }
  end

  def rom
    @rom ||= slice["db.rom"]
  end

  def test_slice_boots
    refute_nil slice
  end

  def test_pinned_relations_resolve_and_count
    %w[quests phases sessions tool_calls usage_events quest_lifecycle_events
       quest_lineage workspaces workspace_members resource_grants
       resource_visibility phase_transitions stop_rules ladder_passes].each do |key|
      count = rom.relations[key].count
      assert count >= 0, "relation #{key} did not resolve"
    end
  end

  def test_quests_repo_round_trip
    user_id = SecureRandom.uuid
    conn[:users].insert(
      id: user_id, handle: "gh-quest-test", github_uid: "quest-test-uid",
      username: "quest-test", created_at: Time.now, updated_at: Time.now
    )
    quest_id = SecureRandom.uuid
    conn[:quests].insert(
      handle: IdentityFixtures.handle(:quest),
      id: quest_id, user_id: user_id, topic: "quest slice round-trip",
      web_call_budget: 1, token_budget: 1, spend_budget_usd: 0
    )
    found = slice["repos.quests_repo"].by_pk(quest_id)
    refute_nil found, "QuestsRepo#by_pk did not find the row"
    assert_equal "active", found.state
  ensure
    conn[:quests].where(id: quest_id).delete
    conn[:users].where(id: user_id).delete
  end

  # PhaseTransitionsRepo: the ENTRY 4 phase runner's ordered config read —
  # the seeded rows come back in file order (I21 moved every any-* row below
  # every specific row, so the wildcard block is last; I47
  # `theta-replaces-mode` made the table 69 rows: the θ entry/hand-off rows,
  # the band re-routes and the map-promote rows, with the build loop θ-free;
  # I56 `stop-dial-conformance` makes it 77: each band's drained row becomes
  # three (staged-wait → scope-complete drained → churn map-empty), the
  # three checkpoint rows re-guard on quest_stop = scope-complete; I57
  # `build-yields-to-owed` makes it 88: each band gains one build-return row
  # and the decompose block grows the θ-free owed rows, the churn map-promote
  # and the three termini, the loop rows moving below the hand-offs).
  def test_phase_transitions_repo_reads_seeded_rows_in_file_order
    rows = slice["repos.phase_transitions_repo"]
             .phase_transitions.order(:ordinal).to_a
    # I01 DR-32 (I30 remediate): the six return rows; ENTRY 4b
    # `budget-enforcement` (R-13) puts the build's budget-pause row below the
    # θ hand-offs. I56's +8 shift moved them to 64..69 and 41; I57's +11
    # decompose shift moves them again: the return rows to 75..80 (rows[74]
    # is the first), the budget-pause row to 52 (rows[51], its leading
    # quest_stop conjunct unchanged), and the zeros-refusal route row to 81,
    # above the byte-unchanged stop-loud row at 82.
    # I64 section-review re-aims: 88 → 95 (the seven loop rows join at
    # ordinals 72–78, above the landed finisher rows); the wildcard rows
    # shift +7 (rows[87] is the first, rows[88] the stop).
    # I65 ladder-assembly §G6 re-aims: 95 → 102 (the seven ladder rows join
    # at ordinals 79–85); the wildcard rows shift +7 again (rows[94] the
    # first, rows[95] the stop; the remediate return rows[88]).
    # I66 continuous-acceptance §G6 re-aims: 102 → 108 (+7 rows / −1 row: five
    # band-entry rows at the top of each band block, the return row above the
    # landed section-review-recheck, the crossing split above the landed
    # pause row; old 45 — I57's θ-free explore hand-off — deleted, R0/R2/R7/R9);
    # the wildcard rows shift +6 (rows[99] the first, rows[100] the stop;
    # the remediate return rows[93]).
    assert_equal 108, rows.size
    assert_equal 1, rows.first.ordinal
    assert_equal "briefing-init", rows.first.from_phase
    # I64 section-review re-aim: the remediate returns shift +7 (the loop
    # rows join at ordinals 72–78) — rows[74] → rows[81]; I65 §G6: the
    # ladder rows join at 79–85 — rows[81] → rows[88]; I66 §G6: the seven
    # section-loop rows join and old 45 leaves — rows[88] → rows[93]
    assert_equal "remediated-return", rows[93].phase_kind_exit
    # I66 §G6: old live 52 (the decompose budget-pause row) shifts +4 → 56
    assert_equal "decompose", rows[55].from_phase
    assert_equal "paused", rows[55].to_phase
    assert_equal "graph_invalid", rows[99].event
    assert_equal "remediate", rows[99].to_phase
    assert_equal "stopped", rows[100].to_phase
    assert_equal 108, rows.last.ordinal
  end
end
