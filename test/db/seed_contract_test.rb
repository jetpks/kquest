# frozen_string_literal: true

require_relative "../test_helper"

# The seed contract (I11 Part 3 / AC4): the D4 first registration with the
# law values, the para-800 day-one strategy, the 27/19 config rows in file
# order — and the delete+insert idempotency (a second seed run leaves the
# counts unchanged and heals any drift).
class SeedContractTest < Minitest::Test
  # Order-proof by construction: the suite's fixture cleanups sweep the
  # config tables mid-run (the I12/I13/I16 sweeps), and this contract
  # asserts what the SEEDS ship — so every test re-loads them (the
  # delete+insert law is self-healing; the idempotency test below proves
  # a re-run leaves counts unchanged). Caught live as an order-dependent
  # gate-context failure on the integrated branch (ui cap rows swept to
  # [] before this read) — the I15 flake's class, closed here.
  def setup
    load_seeds!
  end

  def conn
    @conn ||= Kquest::App["db.gateway"].connection
  end

  def load_seeds!
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def test_bge_m3_registered_with_d4_law_values
    row = conn[:embedding_models]
            .where(id: "92000000-0000-4000-8000-000000000001").first
    refute_nil row, "the D4 first registration is missing"
    assert_equal "bge-m3-1024", row[:slug]
    assert_equal "bge-m3", row[:wire_name]
    assert_equal "openrouter", row[:provider]
    assert_equal "https://openrouter.ai/api/v1/embeddings", row[:endpoint]
    # a credential REFERENCE, never key material
    assert_equal "env:OPENROUTER_API_KEY", row[:api_key_ref]
    assert_equal 1024, row[:dimensions]
    assert_equal "cosine", row[:metric]
    assert_equal 64, row[:batch_max_texts]
    assert_equal 8192, row[:input_max_chars]
    assert_equal "active", row[:status]
    assert_equal "emb_bge_m3_1024", row[:table_name]
  end

  def test_para_800_day_one_chunk_strategy
    row = conn[:chunk_strategies].where(name: "para-800", version: 1).first
    refute_nil row, "the para-800 day-one chunk strategy is missing"
    assert_equal 800, row[:target_bytes]
    assert_equal 0, row[:overlap_bytes]
    assert_equal true, row[:paragraph_aligned]
  end

  # The chunk-chain wiring's config leg (plan-20261129T052210Z-chunk-chain
  # ENTRY 1 §4): the chunk-embed mint's model is CONFIG data — the seeded
  # tool_config row (the claim-key row's shape: text-value uuid + provenance
  # naming the plan and G-REG), delete+insert self-healing. The value is the
  # bge-m3 registry row — the same default the claim key carries; no model
  # name or uuid literal appears in the pipeline (G-REG).
  def test_chunk_embedding_model_row_is_pinned
    row = conn[:tool_config].where(key: "tools.chunk_embedding_model").first
    refute_nil row, "the tools.chunk_embedding_model seeded row is missing"
    assert_nil row[:num_value]
    assert_equal "92000000-0000-4000-8000-000000000001", row[:text_value]
    assert_includes row[:provenance], "plan-20261129T052210Z-chunk-chain ENTRY 1",
                    "the provenance names its authoring plan"
    assert_includes row[:provenance], "G-REG",
                    "the provenance names the registry-only model path law"
  end

  # 34 → 39 (I20 corroborate) → 47 (quest restructure stage 2, I21
  # `explore-survey`): the eight explore/survey rows — and every any-* row
  # now sits BELOW every specific row (the reorder law, I01 DR-26; the
  # transition_reorder_census_test proves the move behavior-preserving) →
  # 48 (I01 DR-29, 2026-12-04): the report-mode decompose repeat row above
  # the report hand-off — the build loops while staged sources remain unmined
  # → 50 (I01 DR-31, 2026-12-05, I26 coverage-gate): the coverage repeat rows
  # above the report and the depth hand-offs — the build loops while an
  # ACTIVE chapter is unbuilt (none of the four coverage signals stands)
  # → 57 (I01 DR-32, 2026-12-05, I30 `remediate`): the six return rows close the
  # specific block (ordinals 44..49) and the zeros-refusal ROUTE row leads the
  # wildcard block (ordinal 50), directly above the stop-loud row (now 51,
  # byte-unchanged).
  # → 58 (ENTRY 4b `budget-enforcement`, 2026-12-06, R-13/BRIEF §6 L14): the
  # build's budget-pause row joins the specific block at ordinal 50 (above the
  # any-* block by the reorder law), so the block runs 51..58 and the route
  # row leads it at 51.
  # → 69 (I47 `theta-replaces-mode`, 2026-12-07): the mode dies. The θ entry
  # and hand-off rows replace the mode-guarded ones, each band gains its θ
  # re-route rows and a churn promote row, the library entry and the depth
  # coverage twin merge away, and the four map-build / budget-done rows leave
  # with `done (budget)`. The specific block runs 1..61 and the wildcard block
  # 62..69 (the route row still leads it at 62).
  # → 77 (I56 `stop-dial-conformance`, 2026-12-08): θ orders, `stop` alone
  # terminates. Each band's drained row becomes three (staged-wait →
  # scope-complete drained → churn map-empty, directly below the churn
  # divert) and the three checkpoint rows re-guard on
  # `quest_stop = scope-complete`. The specific block runs 1..69 and the
  # wildcard block 70..77 (the route row still leads it at 70).
  # → 88 (I57 `build-yields-to-owed`, 2026-12-08): the build yields to the
  # owed bands before it loops, and a drained band returns to the build. Each
  # band gains one build-return row (below the churn divert; survey: below
  # its last hand-off), the three decompose θ hand-offs gain
  # `v_<band>_queue > 0`, three θ-free owed-band rows and churn's map-promote
  # follow them, the two loop rows move below, and three termini in I56's
  # form close the fall-through. The specific block runs 1..80 and the
  # wildcard block 81..88 (the route row still leads it at 81).
  # → 108 (I66 `continuous-acceptance`, 2026-12-10): the section loop yields
  # at every band boundary BEFORE the repeat. Five band-entry rows join at
  # the TOP of each band block (4/14/24/34/44), the return row joins above
  # the landed section-review-recheck row (80), the crossing split joins
  # above the landed pause row (106), and I64's θ-free explore hand-off
  # leaves (R7). The specific block runs 1..99 and the wildcard block
  # 100..108 (the route row still leads it at 100).
  def test_88_transition_rows_in_file_order
    rows = conn[:phase_transitions].order(:ordinal).to_a
    # I66 §G6 re-aim: 102 → 108 (the seven section-loop rows join, R7's row leaves)
    assert_equal 108, rows.size
    rows.each_with_index do |row, i|
        assert_equal i + 1, row[:ordinal], "ordinal is not the file order at row #{i}"
    end
    # I64 section-review re-aims: the specific block 80 → 87, the wildcard
    # block 81..88 → 88..95 (the seven loop rows join at ordinals 72–78).
    # I65 ladder-assembly §G6 re-aims: the specific block 87 → 94, the
    # wildcard block 88..95 → 95..102 (the seven ladder rows join at 79–85).
    # I66 continuous-acceptance §G6 re-aims: the specific block 94 → 99, the
    # wildcard block 95..102 → 100..108 (the section-loop rows join and the
    # crossing split is a wildcard row).
    assert_equal 99, rows.first(99).count { |r| !r[:from_phase].start_with?("any-") },
                "ordinals 1..99 are specific rows"
    assert rows.last(9).all? { |r| r[:from_phase].start_with?("any-") },
           "ordinals 100..108 are the wildcard block"
  end

  def test_the_graph_invalid_pair_leads_the_wildcard_block
    # I21: the wildcard rows moved to the bottom of the table (first
    # applicable row fires — a kind-specific budget row must sit above the
    # wildcard it competes with). I30 (I01 DR-32): the zeros-refusal route
    # row now leads the block and graph_invalid still leads it — the route
    # sits directly ABOVE the byte-unchanged stop-loud row. I47
    # (2026-12-07) puts the θ rows above it, and I56's +8 band insertions
    # moved the block to 70..77; I57's +11 decompose insertions move it to
    # 81..88; I64's +7 accept-loop insertions move it to 88..95; I65 §G6's
    # +7 ladder insertions move it to 95..102; I66 §G6's +6/−1 (the seven
    # section-loop rows join, R7's row leaves) moves it to 100..108.
    route = conn[:phase_transitions].where(ordinal: 100).first # I64: 81 → 88; I65 §G6: 88 → 95; I66 §G6: 95 → 100
    refute_nil route
    assert_equal %w[any-phase graph_invalid remediate graph-remediate],
                 [route[:from_phase], route[:event], route[:to_phase], route[:phase_kind_exit]]
    stop = conn[:phase_transitions].where(ordinal: 101).first # I64: 82 → 89; I65 §G6: 89 → 96; I66 §G6: 96 → 101
    refute_nil stop
    assert_equal "any-phase", stop[:from_phase]
    assert_equal "graph_invalid", stop[:event]
    assert_equal "stopped", stop[:to_phase]
end

  def test_19_stop_rule_rows
    assert_equal 19, conn[:stop_rules].count
    assert_equal ("SR-01".."SR-19").to_a,
                 conn[:stop_rules].order(:rule_id).select_map(:rule_id)
  end

  # The I16 UI listing caps (L15): one `ui.listing_cap.<surface>` row per
  # capped read surface — config is the ONLY cap source
  # (Kquest::Ui::CappedListing raises without it). The F1 dead rows
  # (tools.web_search_cap / tools.report_section_chars_cap) are GONE. The
  # I17 surfaces (console, briefing) and the shell's Quests rail (sidebar,
  # 2026-11-27 UI revamp) ride the same discipline — the provenance
  # names the iteration that authored the cap (the F1-class law: the
  # provenance names its own spec part, never a false one). The I18 chat
  # transcript tail row rides the same law (the driver-ruled bounds
  # exception: the frozen I18 spec mandates the row; this pinned list tracks
  # it — the I16→I17 surface-list growth precedent).
  def test_ui_listing_cap_rows_carry_provenance_and_the_f1_rows_are_gone
    rows = conn[:tool_config].where(Sequel.like(:key, "ui.listing_cap.%"))
    surfaces = rows.select_map(:key).map { |k| k.delete_prefix("ui.listing_cap.") }
    assert_equal %w[alerts briefing briefing_transcript console console_agent costs dashboard
                    frontier graph quest reports sidebar workspace_admin].sort,
                 surfaces.sort
    rows.each do |row|
      assert row[:num_value] && row[:num_value].positive?, "#{row[:key]} carries a numeric cap"
      expected = if row[:key].end_with?(".console")
                   "I17 Part 1"
                 elsif row[:key].end_with?(".briefing_transcript")
                   "I18 (the chat transcript tail; L15)"
                 elsif row[:key].end_with?(".briefing")
                   "I17 Part 3"
                 elsif row[:key].end_with?(".workspace_admin")
                   "I19 (the dashboard's workspace-admin"
                 elsif row[:key].end_with?(".sidebar") || row[:key].end_with?(".console_agent")
                   "2026-11-27 UI revamp"
                 else
                   "I16 Part 0.2"
                 end
      assert_match expected, row[:provenance], "the cap row's provenance names its authoring part"
    end
    assert_empty conn[:tool_config].where(key: %w[tools.web_search_cap
                                                 tools.report_section_chars_cap]),
                 "F1 (I15 judgment): the two dead rows are dropped"
  end

  # Idempotency/self-healing: the delete+insert seed re-run leaves the
  # counts unchanged (and would heal a drifted value — the seed-contract
  # gate's mutation bites at the next prepare).
  def test_seed_re_run_is_idempotent
    before = {
      transitions: conn[:phase_transitions].count,
      stop_rules:  conn[:stop_rules].count,
      models:      conn[:embedding_models].count,
      para_800:    conn[:chunk_strategies].where(name: "para-800", version: 1).count
    }
    load_seeds!
    after = {
      transitions: conn[:phase_transitions].count,
      stop_rules:  conn[:stop_rules].count,
      models:      conn[:embedding_models].count,
      para_800:    conn[:chunk_strategies].where(name: "para-800", version: 1).count
    }
    assert_equal before, after
  end
end
