# frozen_string_literal: true

require_relative "../test_helper"

# The seed contract (I11 Part 3 / AC4), RE-POINTED AT THE I68 CUTOVER: the
# routing seeds (the transition TSV and the stop-rules TSV) are RETIRED with
# their tables — the routing law is `Kquest::Routing` CODE, and no seed
# re-creates the retired tables. The remaining seeds' contract stays: the D4
# first registration with the law values, the para-800 day-one strategy, the
# seeded tool_config/subagent_profiles rows, and the stop rules AS CODE
# (`Kquest::Routing::StopRules`, 19 rows with the landed ids) — plus the
# insert-heal idempotency (a second seed run leaves the counts unchanged and
# heals any drift).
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

  # THE STOP RULES AS CODE (the I68 cutover): the retired `stop_rules` TABLE
  # and its seed are gone — the nineteen landed rules live in
  # `Kquest::Routing::StopRules` with their landed ids, and the decider's
  # vocabulary closes over them.
  def test_the_19_stop_rules_are_code_with_the_landed_ids
    assert_equal(19, Kquest::Routing::StopRules::ROWS.size,
                 "the nineteen landed stop rules, as code")
    assert_equal(("SR-01".."SR-19").to_a, Kquest::Routing::StopRules::IDS,
                 "the landed rule ids, in rule_id order")
    assert_equal(Kquest::Routing::StopRules::IDS,
                 Kquest::Routing::Vocabulary::STOP_RULE_IDS,
                 "the vocabulary closes over the stop rules")
  end

  # The retired routing tables are GONE — and no seed re-run re-creates them
  # (the routing law is Ruby; the retire migration's down refuses). The table
  # NAMES are read from the retire migration's own drop_table lines — the
  # migration is the one place the names still live.
  def test_the_retired_routing_tables_do_not_exist
    retired = File.read(File.expand_path("../../config/db/migrate/20261219090000_retire_routing_tables.rb", __dir__))
                  .scan(/drop_table :(\w+)/).flatten
    assert_equal 2, retired.size, "the migration retires exactly the two routing tables"
    retired.each do |table|
      refute(conn.table_exists?(table.to_sym), "#{table} is retired (the law is Kquest::Routing)")
    end
    assert retired.include?("stop_rules"), "the stop-rule table is retired with its seed"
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

  # The two day-one subagent profiles (I05 §8 verbatim): config data — the
  # registration IS the restriction. The survey profile reads and never
  # writes and never touches the web; the operator profile disposes
  # (subagent_spawn, report_bind) and cites its authoring iteration.
  def test_the_two_subagent_profiles_are_seeded_verbatim
    survey = conn[:subagent_profiles].where(name: "survey").first
    refute_nil survey, "the survey profile is missing"
    assert_equal(
      %w[status mass node_get neighbors search list paths
         source_read source_grep source_list retrieve],
      survey[:tools], "the survey profile's ten tools, I05 §8 verbatim"
    )
    refute_includes(survey[:tools], "web_search",
                    "the survey profile never touches the web")
    operator = conn[:subagent_profiles].where(name: "operator").first
    refute_nil operator, "the operator profile is missing"
    assert_includes(operator[:tools], "subagent_spawn", "the operator spawns subagents")
    assert_includes(operator[:tools], "report_bind", "the operator binds the report")
    assert_includes(operator[:tools], "web_fetch",
                    "the operator reads the web (the survey profile never does)")
    assert_includes(survey[:provenance], "I05 §8", "the provenance names its author")
  end

  # The stop rule rows carry the retired table's eight columns, as a Data —
  # the sweep reads them in rule_id order and the defaults are BigDecimals
  # (the numeric column's type, so every rendering is the landed one).
  def test_the_stop_rule_rows_carry_the_retired_tables_eight_columns
    assert_equal(%i[rule_id scope metric default operator action provenance config_key],
                 Kquest::Routing::StopRuleRow.members, "the eight columns, as the Data's members")
    first = Kquest::Routing::StopRules::ROWS.first
    assert_equal("SR-01", first.rule_id, "the rows open at SR-01")
    assert_equal("quest.max_phases", first.config_key, "SR-01 reads the phase cap")
    assert_equal(BigDecimal("200"), first.default, "the landed default, a BigDecimal")
    assert_equal("route-to-synthesis", first.action, "SR-01 routes to synthesis (never a reportless exit)")
    assert_equal(Kquest::Routing::StopRules::IDS, Kquest::Routing::StopRules::ROWS.map(&:rule_id),
                 "IDS is the rows' own rule_id order")
  end

  # The surviving seeds' exact row census (the contract's shape): one model
  # registration, one para-800 strategy, two day-one profiles, and the
  # tool_config rows (the I05 caps + the claim-model ref + the UI listing
  # caps + the two loop caps).
  def test_the_surviving_seeds_row_counts
    assert_equal(1, conn[:embedding_models].count, "one model registration")
    assert_equal(1, conn[:chunk_strategies].where(name: "para-800").count, "one para-800 strategy")
    assert_equal(2, conn[:subagent_profiles].count, "two day-one profiles")
    assert_equal(41, conn[:tool_config].count, "the tool_config rows the seeds ship")
  end

  # Idempotency/self-healing: the seed re-run leaves the counts of the
  # SURVIVING seeds unchanged (the retired routing seeds are gone with their
  # tables) — and heals a drifted value (the seed-contract gate's mutation
  # bites at the next prepare).
  def test_seed_re_run_is_idempotent
    census = {
      models:            conn[:embedding_models].count,
      para_800:          conn[:chunk_strategies].where(name: "para-800", version: 1).count,
      tool_config:       conn[:tool_config].count,
      subagent_profiles: conn[:subagent_profiles].count
    }
    load_seeds!
    assert_equal(census,
                 {
                   models:            conn[:embedding_models].count,
                   para_800:          conn[:chunk_strategies].where(name: "para-800", version: 1).count,
                   tool_config:       conn[:tool_config].count,
                   subagent_profiles: conn[:subagent_profiles].count
                 },
                 "the seed re-run leaves every surviving count unchanged")
  end
end
