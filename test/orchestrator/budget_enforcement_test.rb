# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE BUDGET LINES ENFORCE (ENTRY 4b `budget-enforcement`; BRIEF §6 L14, the
# operator's ruling R-13 2026-12-06). The three `quest.*` budget lines are HARD
# by default — every quest, every θ — and the per-quest
# `process_config["modes"]` toggle is the operator's opt-out to advisory.
# What this file proves, item by item:
#
#   1. the mode default flips for exactly the three budget keys and no other
#      quest.* line (and the engine.* reader is untouched);
#   2. a hard crossing routes as the landed table says, kind by kind, and I47's
#      law holds over all of it (BRIEF §6 L14): `decompose` → paused, and
#      `settle`/`corroborate`/`explore`/`survey`/`remediate` → synthesis — the
#      `budget-done` rows are RETIRED, so no crossing can produce a reportless
#      quest and `quest-done` is reachable only through a clean verification;
#      a finisher → paused;
#   3. the new `decompose` row is the matched row — the loud line names the
#      rule and `route: pause-and-present`, and the note is NOT the unmatched
#      fallback's (P-NOREPORT's shape reads like a defect; this is not one);
#   4. the opt-out still works: an advisory line signals and never routes;
#   5. the structural backstops are hard by nature and unchanged;
#   6. 0 = OFF for the three lines (an accepted 0 budget is no cap) and 1 is
#      a live cap.
#
# The rig is the I21 budget-exit chassis (`explore_phase_test.rb`): the REAL
# PhaseRunner over the CODE routing law (`Kquest::Routing.decide` through
# `evaluate_boundary`), planted history as direct inserts, one fresh tenancy
# per case. All keyless.
class BudgetEnforcementTest < Minitest::Test
  SNAPSHOT = "a staged snapshot for the budget-enforcement fixtures"

  def setup
    @user_ids = []
    @quest_ids = []
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @seq = 0
    fresh_runner
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    @user_ids.uniq.each { |uid| OrchestratorFixtures.cleanup(conn, user_id: uid) }
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end

  # One fresh quest per case (the budgets are the quest columns — L9).
  def subject(theta: "balanced", stop: "scope-complete", web_call_budget: 1,
              token_budget: 1_000_000, spend_budget_usd: 1.0, process_config: {})
    tenancy = OrchestratorFixtures.mint_tenancy(conn,
                                                web_call_budget: web_call_budget,
                                                token_budget: token_budget,
                                                spend_budget_usd: spend_budget_usd,
                                                process_config: process_config,
                                                theta: theta, stop: stop)
    @user_ids << tenancy[:user_id]
    @quest_ids << tenancy[:quest_id]
    tenancy.merge(quest: conn[:quests].where(id: tenancy[:quest_id]).first)
  end

  def quest_row(quest_id) = conn[:quests].where(id: quest_id).first
  def read_config(quest) = @runner.send(:read_config, quest)
  def lifecycle_notes(quest_id) = conn[:quest_lifecycle_events].where(quest_id: quest_id).order(:occurred_at).select_map(:note)

  def plant(quest, kind, round_no: 1)
    conn[:phases].insert(user_id: quest[:user_id], quest_id: quest[:quest_id], kind: kind,
                         round_no: round_no, attempt_no: 1, state: "complete",
                         started_at: Time.now - 120, ended_at: Time.now - 60,
                         created_at: Time.now - 120)
  end

  # Two ok web calls against the quest (the SR-02 counter: web_search,
  # web_fetch, agenda_stage with ok = true).
  def web_calls(quest, n, phase_id)
    session_id = conn[:sessions].insert(user_id: quest[:user_id], quest_id: quest[:quest_id],
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    n.times do |i|
      conn[:tool_calls].insert(user_id: quest[:user_id], quest_id: quest[:quest_id],
                               session_id: session_id, seq: i + 1, tool: "web_search",
                               args: Sequel.lit("'{}'::jsonb"), result: Sequel.lit("'{}'::jsonb"),
                               ok: true)
    end
  end

  # One ledger row the boundary's rollups read (T1.4: the rollup sums EVERY
  # usage_events row of the quest — embedding spend included).
  def usage(quest, phase_id, tokens: 0, cost: nil, kind: "llm")
    session_id = conn[:sessions].insert(user_id: quest[:user_id], quest_id: quest[:quest_id],
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    conn[:usage_events].insert(user_id: quest[:user_id], quest_id: quest[:quest_id],
                               phase_id: phase_id, session_id: session_id, kind: kind,
                               model: "test-model", input_tokens: tokens, output_tokens: 0,
                               cache_read_tokens: 0, cache_write_tokens: 0, cost_usd: cost)
  end

  def boundary(quest, phase_id, event: "budget_exhausted")
    @runner.evaluate_boundary(quest: quest_row(quest[:quest_id]),
                              phase: conn[:phases].where(id: phase_id).first,
                              config: read_config(quest_row(quest[:quest_id])), event: event)
  end

  def crossed_ids(quest, event: "budget_exhausted")
    @runner.preview_boundary(quest_id: quest[:quest_id], event: event)
           .fetch(:crossed_rules).map { |c| c.fetch(:rule_id) }
  end

  # The State carries each row's EFFECTIVE mode — the builder's landed
  # precedence: process override → the budget-column hard default.
  def modes_by_key(quest)
    Kquest::Routing::State.build(conn: conn, quest: quest_row(quest[:quest_id]),
                                 phase: nil, event: "phase_complete")
                         .stop_rules.to_h { |r| [r.config_key, r.mode] }
  end

  # ── (1) the default flips for exactly the three budget keys ───────────

  def test_the_three_budget_lines_enforce_by_default_and_every_other_line_keeps_its_mode
    quest = subject
    modes = modes_by_key(quest)

    %w[quest.web_call_budget quest.token_budget quest.spend_budget_usd].each do |key|
      assert_equal "hard", modes.fetch(key), "#{key} enforces by default (BRIEF §6 L14)"
    end
    # every other quest.* line keeps the landed advisory default — the flip is
    # exactly the three QUEST_BUDGET_COLUMNS keys, one naming.
    %w[quest.max_phases quest.frontier_floor_mass quest.frontier_build_max].each do |key|
      assert_equal "advisory", modes.fetch(key), "#{key} is unchanged"
    end
    assert_equal Kquest::Orchestrator::GuardValues::QUEST_BUDGET_COLUMNS.keys.sort,
                 modes.select { |_k, v| v == "hard" }.keys.sort,
                 "the hard-by-default set IS the three budget columns, and nothing else"
  end

  # (5) the engine.* reader is untouched: it still reads the engine_config
  # row's own mode, never the quest's.
  def test_the_engine_lines_still_read_their_own_config_row
    quest = subject
    assert_equal "advisory", modes_by_key(quest).fetch("engine.slow_stall_bytes"),
                 "the seeded engine line ships advisory"
    conn[:engine_config].where(key: "engine.slow_stall_bytes").update(mode: "hard")
    assert_equal "hard", modes_by_key(quest).fetch("engine.slow_stall_bytes"),
                 "an engine.* line's mode is its engine_config row, untouched by the flip"
  ensure
    conn[:engine_config].where(key: "engine.slow_stall_bytes").update(mode: "advisory")
  end

  # ── (2)+(3) each kind's crossing routes as the table wires it ─────────

  def test_a_decompose_budget_crossing_pauses_for_the_operator_via_its_own_row
    quest = subject
    phase_id = plant(quest, "decompose")
    web_calls(quest, 2, phase_id)

    verdict = boundary(quest, phase_id)

    assert_equal :paused, verdict
    assert_equal "paused", quest_row(quest[:quest_id])[:state]
    note = lifecycle_notes(quest[:quest_id]).last
    assert_match(/\APROCESS_STOP: SR-02 at phase 1 \(decompose\) — /, note,
                 "the loud line names the rule and the kind")
    assert_match(/route: pause-and-present\z/, note, "the new row's route")
    refute_match(/no transition row matched/, note,
                 "the DECLARED row fired — never the unmatched fallback (P-NOREPORT's shape)")
    assert_empty conn[:phases].where(quest_id: quest[:quest_id], kind: "synthesis").to_a,
                 "the build does not route to synthesis — the operator disposes"
  end

  { "settle" => "balanced", "corroborate" => "depth", "remediate" => "balanced" }.each do |kind, theta|
    define_method("test_a_#{kind}_budget_crossing_routes_to_synthesis_never_reportless") do
      quest = subject(theta: theta)
      phase_id = plant(quest, kind)
      web_calls(quest, 2, phase_id)

      verdict = boundary(quest, phase_id)

      assert_equal :entered, verdict
      assert_equal "active", quest_row(quest[:quest_id])[:state], "the quest stays active"
      assert_equal ["synthesis"], conn[:phases].where(quest_id: quest[:quest_id], kind: "synthesis")
                                                 .select_map(:kind), "a synthesis round is owed the report"
      assert_match(/route: route-to-synthesis/,
                   @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }.to_s)
    end
  end

  # The retired rows: `explore` / `survey` used to complete `done (budget)`.
  # BRIEF §6 L14 (applied) retires that terminus — a crossing routes to
  # synthesis, because every quest owes a report.
  { "explore" => "breadth", "survey" => "breadth" }.each do |kind, theta|
    define_method("test_a_#{kind}_budget_crossing_routes_to_synthesis_never_done_budget") do
      quest = subject(theta: theta, stop: "churn")
      phase_id = plant(quest, kind)
      web_calls(quest, 2, phase_id)

      verdict = boundary(quest, phase_id)

      assert_equal :entered, verdict
      assert_equal "active", quest_row(quest[:quest_id])[:state], "never complete — `done (budget)` is retired"
      assert_equal ["synthesis"], conn[:phases].where(quest_id: quest[:quest_id], kind: "synthesis")
                                                 .select_map(:kind), "the report every quest owes"
      assert_match(/route: route-to-synthesis/,
                   @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }.to_s)
      refute_includes Kquest::Routing::RULES.map(&:exit), "budget-done",
                      "no row carries the retired exit label"
    end
  end

  { "synthesis" => "balanced", "verification" => "balanced" }.each do |kind, _|
    define_method("test_a_#{kind}_finisher_budget_crossing_pauses_for_the_operator") do
      quest = subject
      phase_id = plant(quest, kind)
      web_calls(quest, 2, phase_id)

      # I66 continuous-acceptance §G6 re-aim (R4/R12 — the crossing split):
      # with NO standing bound version the finisher crossing routes to the
      # round that binds the ACCEPTED set (row 106) — never an unbound pause.
      # The operator is presented AFTER the bind: a version stands and the
      # LANDED pause row (byte-identical, now 107) fires with ZERO pending.
      verdict = boundary(quest, phase_id)
      assert_equal :entered, verdict, "#{kind}: the crossing binds the accepted set first (R4)"
      bind = conn[:phases].where(quest_id: quest[:quest_id]).order(Sequel.desc(:id)).first
      assert_equal "synthesis", bind[:kind], "#{kind}: the bind round"
      session_id = conn[:sessions].insert(user_id: quest[:user_id], quest_id: quest[:quest_id],
                                          phase_id: bind[:id], mode: "autonomous",
                                          driver: "orchestrator", model: "m")
      handle = IdentityFixtures.handle(:report)
      conn[:report_versions].insert(
        id: handle || SecureRandom.uuid, user_id: quest[:user_id], quest_id: quest[:quest_id],
        version_seq: 1, standing: true, synthesis_phase_id: bind[:id],
        synthesis_phase_kind: "synthesis", created_session_id: session_id, model: "m",
        body_blob_key: IdentityFixtures.body_key(conn, quest_id: quest[:quest_id], report_handle: handle, version_seq: 1),
        body_sha256: Digest::SHA256.hexdigest("the crossing's bound middle"),
        quest_fingerprint: Digest::SHA256.hexdigest("the crossing's graph"),
        bound_at: Time.now, binding_pass: "budget-crossing"
      )
      conn[:phases].where(id: bind[:id]).update(state: "complete", started_at: Time.now - 5,
                                                ended_at: Time.now - 1)
      verdict2 = boundary(quest, bind[:id])

      assert_equal :paused, verdict2
      assert_equal "paused", quest_row(quest[:quest_id])[:state]
      assert_match(/route: pause-and-present/,
                   lifecycle_notes(quest[:quest_id]).last, "a half-written report is preserved")
      assert_empty conn[:phases].where(quest_id: quest[:quest_id], state: "pending").to_a,
                   "R12: no pre-mint at the sweep-fired pause"
    end
  end

  # The `briefing-init` budget row: proven at the TABLE HALF. The sweep half
  # has no reachable state — every budget's counter (tool_calls, usage_events)
  # requires a phase row, and a quest with a phase row always evaluates with
  # that phase's kind. The row is defensive law; this proves the first-match
  # walk selects it for the phase-less `from_phase` and routes pause-and-
  # present.
  def test_the_phase_less_budget_row_routes_to_paused
    quest = subject
    phase_id = plant(quest, "decompose")
    web_calls(quest, 2, phase_id)

    # A REAL boundary event is the FULL decide — `decide_and_apply`, never the
    # table-only resume shape; the phase-less State derives briefing-init.
    verdict = @runner.decide_and_apply(quest: quest_row(quest[:quest_id]), phase: nil,
                                       config: read_config(quest_row(quest[:quest_id])),
                                       event: "budget_exhausted")

    assert_equal :paused, verdict
    assert_equal "paused", quest_row(quest[:quest_id])[:state]
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }.to_s
    assert_match(/\APROCESS_STOP: SR-02 at phase 0 \(briefing-init\) — /, line,
                 "the phase-less loud line names briefing-init and the FIRING STOP RULE")
    assert_match(/ — route: pause-and-present\n\z/, line, "the phase-less row's own exit label")
  end

  # ── (4) the opt-out still works ───────────────────────────────────────

  def test_the_advisory_opt_out_signals_and_never_routes
    quest = subject(process_config: {"modes" => {"quest.web_call_budget" => "advisory",
                                                 "quest.token_budget" => "advisory",
                                                 "quest.spend_budget_usd" => "advisory"}})
    phase_id = plant(quest, "decompose")
    web_calls(quest, 2, phase_id)
    fresh_runner

    preview = @runner.preview_boundary(quest_id: quest[:quest_id], event: "phase_complete")
    crossing = preview.fetch(:crossed_rules).find { |c| c.fetch(:rule_id) == "SR-02" }
    refute_nil crossing, "the crossing is still COLLECTED — advisory is a signal, not a silence"
    assert_equal "advisory", crossing.fetch(:mode)
    assert_equal false, crossing.fetch(:routeable), "an advisory crossing is never routeable"

    verdict = boundary(quest, phase_id, event: "phase_complete")

    assert_equal :entered, verdict, "the boundary proceeds to the transition table"
    assert_equal "active", quest_row(quest[:quest_id])[:state]
    refute_includes @stderr.string, "PROCESS_STOP:",
                    "the loud PROCESS_STOP line is the STOP's shape, never the advisory echo"
  end

  # ── (5) the structural backstops are unchanged ────────────────────────

  def test_the_structural_backstops_still_route
    quest = subject(token_budget: 0)
    phase_id = plant(quest, "decompose")
    conn[:quests].where(id: quest[:quest_id]).update(process_config: Sequel.lit("?::jsonb",
      JSON.generate("quest.max_phases" => 1)))
    conn[:phases].where(id: phase_id).update(attempt_no: 4)
    fresh_runner

    preview = @runner.preview_boundary(quest_id: quest[:quest_id], event: "phase_complete")
    crossed = preview.fetch(:crossed_rules)
    cap = crossed.find { |c| c.fetch(:rule_id) == "SR-01" }
    retry_cross = crossed.find { |c| c.fetch(:rule_id) == "SR-08" }
    refute_nil cap, "SR-01 is hard by nature — a crossed phase cap still routes"
    assert_equal true, cap.fetch(:routeable)
    assert_equal "phase_cap", cap.fetch(:event)
    refute_nil retry_cross, "SR-08 is hard by nature — a crossed retry cap still routes"
    assert_equal true, retry_cross.fetch(:routeable)
    assert_equal "retry_cap_exhausted", retry_cross.fetch(:event)
    refute(crossed.any? { |c| c.fetch(:rule_id).start_with?("SR-0") && %w[SR-02 SR-03 SR-04].include?(c.fetch(:rule_id)) },
           "a 0 token budget crosses nothing — the backstops are the only crossings here")
  end

  # ── (6) 0 = OFF, 1 is a live cap ──────────────────────────────────────

  def test_a_zero_budget_never_crosses_and_a_one_budget_crosses
    quest = subject(web_call_budget: 0, token_budget: 0, spend_budget_usd: 0)
    phase_id = plant(quest, "decompose")
    usage(quest, phase_id, tokens: 5, cost: BigDecimal("2.0"))
    web_calls(quest, 2, phase_id)
    fresh_runner

    assert_empty crossed_ids(quest), "0 = OFF: no budget line crosses, however much was spent"

    conn[:quests].where(id: quest[:quest_id]).update(web_call_budget: 1, token_budget: 1,
                                                     spend_budget_usd: BigDecimal("1.0"))
    fresh_runner
    crossed = crossed_ids(quest)
    %w[SR-02 SR-03 SR-04].each do |rule_id|
      assert_includes crossed, rule_id, "#{rule_id}: a real cap (1) crosses on any spend past it"
    end
  end
end
