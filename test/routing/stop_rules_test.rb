# frozen_string_literal: true

require_relative "../test_helper"
require "bigdecimal"
require_relative "../support/orchestrator_fixtures"

# THE STOP RULES AS CODE (I68 `router-cutover`, plan ruling 4) — the seeded table and its
# seed TSV are retired; the 19 rows live in `Kquest::Routing::StopRules` with CONSTANT
# defaults. This file proves BOTH halves:
#   1. THE FROZEN RECORD — the 19 rows' (rule_id, config_key, operator, default) EQUAL the
#      retired seed's rows byte-for-byte, EMBEDDED below as literal data (extracted from the
#      deleted seed file at the base via `git show f78f7b4:config/db/seeds/`; the file is
#      gone at the tip and is NEVER read at run time), asserted against
#      `StopRules::RAW` / `ROWS`.
#   2. THE EFFECTIVE-VALUE PRECEDENCE — the landed one, through `State.build` on planted
#      quests: the process override → the quest budget COLUMN → 0 = OFF → the constant
#      default → the engine line; the hard/advisory modes as landed.
class RoutingStopRulesTest < Minitest::Test
  RUN_RESULTS = []
  ROWS = {}

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    # the engine_config line this file rewrites must land back at the seeded mode (the
    # defaults are the other files' law)
    conn[:engine_config].where(key: "engine.slow_stall_bytes")
                        .update(mode: "advisory") if @touched_engine_line
  end

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && ROWS[:n]
      puts "STOP_RULES_OK rows=#{ROWS[:n]}"
      $stdout.flush
    end
  end

  # ── THE FROZEN RECORD (embedded, never read from disk at run time) ──────────────
  # one literal per retired TSV row: [rule_id, config_key, operator, default]
  FROZEN_RECORD = [
    ["SR-01", "quest.max_phases",              ">=", "200"],
    ["SR-02", "quest.web_call_budget",         ">",  "1400"],
    ["SR-03", "quest.token_budget",            ">",  "0"],
    ["SR-04", "quest.spend_budget_usd",        ">",  "0"],
    ["SR-05", "phase.wall_timeout_s",          ">=", "2700"],
    ["SR-06", "phase.timeout_s",               ">=", "7200"],
    ["SR-07", "phase.activity_timeout_s",      ">=", "1800"],
    ["SR-08", "phase.retry_cap",               ">",  "3"],
    ["SR-09", "descent.mass_decay_cut_fraction", "<=", "0.25"],
    ["SR-10", "descent.mass_decay_window",     ">=", "10"],
    ["SR-11", "descent.plateau_range_max",     "<=", "2"],
    ["SR-12", "descent.plateau_window",        ">=", "10"],
    ["SR-13", "quest.frontier_floor_mass",     "<",  "200"],
    ["SR-14", "quest.frontier_build_max",      "<",  "3"],
    ["SR-15", "llm_providers.ceiling_warn_tokens", ">=", "0.9"],
    ["SR-16", "llm_providers.ceiling_hard_tokens", ">=", "1.0"],
    ["SR-17", "engine.slow_stall_bytes",       "<",  "100"],
    ["SR-18", "engine.slow_stall_window_s",    ">=", "1200"],
    ["SR-19", "engine.unattended_pause_s",     ">=", "3600"]
  ].freeze

  def test_the_nineteen_rows_equal_the_frozen_record
    raw = Kquest::Routing::StopRules::RAW
    assert_equal 19, raw.size, "19 rows, as landed"
    assert_equal FROZEN_RECORD.map(&:first), raw.map { |r| r[0] },
                 "the rule ids, in the retired TSV's order"
    mismatches = FROZEN_RECORD.zip(raw).filter_map do |(id, key, operator, default), row|
      next nil if row[0] == id && row[7] == key && row[4] == operator && BigDecimal(row[3]) == BigDecimal(default)

      "#{id}: the code carries (#{[row[0], row[7], row[4], row[3]].join(', ')}), " \
        "the frozen record says (#{[id, key, operator, default].join(', ')})"
    end
    assert_empty mismatches, "every row equals the frozen record:\n#{mismatches.join("\n")}"
    # `ROWS` (the Data values) carry the same quadruple, defaults as BigDecimal
    rows = Kquest::Routing::StopRules::ROWS
    assert_equal FROZEN_RECORD.map(&:first), rows.map(&:rule_id), "ROWS is in rule_id order"
    FROZEN_RECORD.zip(rows).each do |(id, key, operator, default), r|
      assert_equal [id, key, operator, BigDecimal(default)],
                   [r.rule_id, r.config_key, r.operator, r.default],
                   "#{id}'s quadruple is the frozen record's, the default a BigDecimal"
    end
    # `rows` (the landed config shape) is the same data, symbol-keyed
    Kquest::Routing::StopRules.rows.zip(FROZEN_RECORD).each do |h, (id, key, operator, default)|
      assert_equal [id, key, operator, BigDecimal(default)],
                   [h.fetch(:rule_id), h.fetch(:config_key), h.fetch(:operator),
                    h.fetch(:default)],
                   "StopRules.rows carries the frozen quadruple for #{id}"
    end
    ROWS[:n] = raw.size
  end

  # ── the effective-value precedence (the landed one, through the ONE builder) ─────

  def sr(state, id) = state.stop_rules.find { |r| r.rule_id == id }

  def test_the_effective_values_read_the_landed_precedence
    # the PROCESS OVERRIDE beats everything for quest.max_phases (SR-01's threshold)
    t = OrchestratorFixtures.mint_tenancy(conn, process_config: { "quest.max_phases" => "7" })
    state = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first)
    assert_equal BigDecimal(7), sr(state, "SR-01").threshold,
                 "quest.max_phases: the process override 7 beats the constant default 200"
    assert_equal 7, state.quest_max_phases, "the field answers the same override"

    # the quest budget COLUMNS for SR-03/SR-04 (no override)
    columned = OrchestratorFixtures.mint_quest(conn, user_id: t[:user_id],
                                               token_budget: 500_000, spend_budget_usd: 0.5)
    state_c = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: columned).first)
    assert_equal BigDecimal(500_000), sr(state_c, "SR-03").threshold,
                 "quest.token_budget: the quest COLUMN"
    assert_equal BigDecimal("0.5"), sr(state_c, "SR-04").threshold,
                 "quest.spend_budget_usd: the quest COLUMN"

    # 0 = OFF for the budget columns: no threshold, the line cannot cross (R7)
    off = OrchestratorFixtures.mint_quest(conn, user_id: t[:user_id], web_call_budget: 0)
    state_off = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: off).first)
    assert_nil sr(state_off, "SR-02").threshold, "quest.web_call_budget: 0 = OFF (no threshold)"
    assert_nil state_off.quest_web_call_budget,
               "the FIELD is OFF too (the 0 = OFF arm is applied after resolution, whichever source)"
    assert_includes sr(state_off, "SR-02").metric, "web calls used",
                 "the metric still reads (only the THRESHOLD is OFF)"

    # the CONSTANT DEFAULTS on a plain quest: SR-13's floor mass and SR-05's wall
    plain = OrchestratorFixtures.mint_quest(conn, user_id: t[:user_id])
    state_p = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: plain).first)
    assert_equal BigDecimal(200), sr(state_p, "SR-13").threshold,
                 "quest.frontier_floor_mass: the constant default"
    assert_equal BigDecimal(2700), sr(state_p, "SR-05").threshold,
                 "phase.wall_timeout_s: the constant default"

    # THE ENGINE LINE for SR-17: the engine_config line is SR-17's OWN line — its MODE is
    # what reads (rule_mode reads engine.* keys' mode); the VALUE line sits BEHIND the
    # stop-rule constant default in the landed precedence (resolved_config_value's order,
    # phase_runner.rb), so the threshold stays the constant default 100
    state_e = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: plain).first)
    assert_equal BigDecimal(100), sr(state_e, "SR-17").threshold,
                 "engine.slow_stall_bytes: the constant default (the engine line's value sits behind it, as landed)"
    assert_equal "advisory", sr(state_e, "SR-17").mode, "SR-17 rides the engine line's mode (advisory as seeded)"
    conn[:engine_config].where(key: "engine.slow_stall_bytes").update(mode: "hard")
    @touched_engine_line = true
    state_hard = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: plain).first)
    assert_equal "hard", sr(state_hard, "SR-17").mode, "SR-17: the engine line's OWN mode reads"

    # the modes as landed: the three BUDGET-COLUMN lines hard, everything else advisory
    # (quest.max_phases is not a budget COLUMN — SR-01's routeability comes from the
    # decider's HARD_BY_NATURE, never from the mode); the engine line's OWN mode; a process
    # "modes" opt-out flips a non-budget line to hard
    assert_equal "advisory", sr(state_p, "SR-01").mode,
                 "SR-01: quest.max_phases is no budget column, so the mode is advisory as landed"
    assert_equal "hard", sr(state_c, "SR-02").mode, "SR-02 (a budget line) is hard as landed"
    assert_equal "hard", sr(state_c, "SR-03").mode, "SR-03 (a budget line) is hard as landed"
    assert_equal "hard", sr(state_c, "SR-04").mode, "SR-04 (a budget line) is hard as landed"
    assert_equal "advisory", sr(state_p, "SR-05").mode, "SR-05 is advisory as landed"
    modes = OrchestratorFixtures.mint_quest(conn, user_id: t[:user_id],
                                            process_config: { "modes" => { "phase.wall_timeout_s" => "hard" } })
    state_m = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: modes).first)
    assert_equal "hard", sr(state_m, "SR-05").mode,
                 "the process modes opt-out: SR-05 flips advisory → hard"
    assert_equal "advisory", sr(state_m, "SR-06").mode,
                 "the opt-out is per key (SR-06 stays advisory)"
  end
end
