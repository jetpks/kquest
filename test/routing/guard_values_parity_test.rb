# frozen_string_literal: true

# I68 `router-cutover` — AC9, THE BUILDER'S 64 FIELDS == GuardValues (gate
# `parity-values`): `Kquest::Routing::State.build` (the ONE builder) and the REAL
# landed `Kquest::Orchestrator::GuardValues` (phase_runner.rb's nested class — no
# Zeitwerk path of its own, so the file is REQUIRED the way the sibling rows-tests
# require it: test/db/section_loop_rows_test.rb:10) are compared identifier by
# identifier on REAL plants — fixture COPIES modelled on the dev snapshot
# (notes/note-20261211T0144Z-dev-snapshot.md, READ, never the dev database): a
# fresh configured quest, the two PAUSED quests' carriers (a scoped section-review
# round; a failed synthesis round carrying I66's section-loop detour carrier) and
# the STALE `running` row's carrier, planted in the LANE database with fresh ids.
#
# The dotted keys' State-side answer IS its member's value: the guard side reads a
# dotted key through `GuardValues#config_value` (the landed precedence) while the
# State side reads the SAME key through its inventory member (`State#value`). The
# 0 = OFF arm touches only the budget columns — proven on probe quests in its own
# test (a non-budget dotted key whose override is 0 reads 0, never nil).
#
# THE CELL CENSUS (the sentinel's accounting, frozen): `cells` counts every
# (quest, field) parity pair the file proves, over the FOUR parity plants, each
# compared at TWO boundary contexts — a kinded boundary (all 64 fields) and the
# phase-less briefing-init boundary (the 52 fields that do not read the boundary
# phase, plus no transcript watcher: a phase-less boundary carries no session
# ledger, so `transcript_growth` is vacuous nil there) — 4 × (64 + 52) = 464.
# `quests` counts the parity plants (4); `fields` is the inventory's own size.
# The precedence and 0 = OFF probes are (key, source) readings on probe quests —
# parity legs, not (quest, field) pairs — so they add no cells.
require "bigdecimal"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
require_relative "../support/pipeline_fixtures"
# the landed reader the parity arm names (the REAL GuardValues — see header)
require_relative "../../lib/kquest/orchestrator/phase_runner"

class RoutingGuardValuesParityTest < Minitest::Test
  F = SectionLoopFixtures

  # The three clock fields: the builder stamps one `now` per build, GuardValues
  # reads the clock per resolve — equal within seconds, never bit-equal.
  TIME_FIELDS = %w[phase_elapsed_s session_inactivity_s operator_absent].freeze

  # The fields whose GuardValues resolution READS the boundary phase (its kind,
  # its attempt_no/started_at, its result carriers): nil/false/0 on the phase-less
  # briefing-init boundary, whatever the plant carries on a kinded one.
  PHASE_CARRIED = %w[resumes_kind phase_attempts phase_elapsed_s section_review_scope
                     section_review_verdict section_review_stale section_review_level
                     v_section_defect_rounds section_loop_detour v_level_defect_rounds
                     verification_clean].freeze

  # The phase-less skip: the phase-carried fields plus the vacuous growth read.
  PHASELESS_SKIP = (PHASE_CARRIED + %w[transcript_growth]).freeze

  # The dotted keys whose GUARD door is `value(n)` — GuardValues#resolve names
  # them, and its arms carry the ruled code fallbacks (the caps survive an
  # unseeded config); the remaining dotted keys are THRESHOLDS, read through
  # `config_value` (GuardValues#value raises on them). The judge probe's door
  # distinction, as code.
  GUARD_NAMED_DOTTED = %w[quest.remediate_max_rounds descent.drain_rounds_max
                          quest.section_review_max_rounds].freeze

  BUDGET_KEYS = %w[quest.web_call_budget quest.token_budget quest.spend_budget_usd].freeze

  @@cells = 0
  @@parity_quests = 0
  RUN_RESULTS = []

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def runner
    @runner ||= Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, publisher: nil, stderr: StringIO.new,
      supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn)
    )
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "PARITY_OK fields=#{Kquest::Routing::Identifiers::INVENTORY.size} " \
           "quests=#{@@parity_quests} cells=#{@@cells}"
      $stdout.flush
    end
  end

  # ── the comparison (ONE cell per (quest, field) pair) ────────────────

  # Numeric readings agree by VALUE (BigDecimal vs Float vs Integer spellings of
  # one number are one reading); everything else by ==; the clock fields within
  # the build's own seconds.
  def agree?(a, b)
    return true if a.nil? && b.nil?
    return false if a.nil? || b.nil?
    return (BigDecimal(a.to_s) - BigDecimal(b.to_s)).abs <= BigDecimal("1e-9") if a.is_a?(Numeric) && b.is_a?(Numeric)

    a == b
  end

  # ONE parity build: the ONE builder and the REAL GuardValues over the SAME
  # plant, the SAME config (the landed reader's own — `read_config`), the SAME
  # session and watcher. Returns the number of (quest, field) cells compared.
  def compare!(label, quest_row, phase, session_id:, watcher:, skip:)
    config = F.config(conn, runner, {user_id: quest_row.fetch(:user_id), quest_id: quest_row.fetch(:id)})
    state = Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: phase,
                                         session_id: session_id, watcher: watcher)
    guard = Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row, phase: phase,
                                                  config: config, session_id: session_id,
                                                  watcher: watcher)
    compared = 0
    Kquest::Routing::Identifiers::INVENTORY.each_key do |name|
      next if skip.include?(name)

      want = state.value(name) # the dotted keys' State-side answer IS its member's value
      got = if name.include?(".") && !GUARD_NAMED_DOTTED.include?(name)
              guard.config_value(name)
            else
              guard.value(name)
            end
      if TIME_FIELDS.include?(name) && want.is_a?(Numeric) && got.is_a?(Numeric)
        assert_operator (BigDecimal(want.to_s) - BigDecimal(got.to_s)).abs, :<=, 3,
                       "#{label} #{name}: the clock fields agree within the build's seconds " \
                       "(state=#{want.inspect} guard=#{got.inspect})"
      else
        assert agree?(want, got), "#{label} #{name}: state=#{want.inspect} guard=#{got.inspect}"
      end
      compared += 1
      @@cells += 1
    end
    assert_empty state.type_errors, "#{label}: every field's class is its declared kind"
    compared
  end

  def watcher_with_growth(value)
    w = Object.new
    seen = []
    w.define_singleton_method(:growth_for) { |_session_id, window| seen << window; value }
    w.define_singleton_method(:windows) { seen }
    w
  end

  # ── plant 1: the FRESH CONFIGURED quest ──────────────────────────────
  # The budgets are the quest COLUMNS (L9); a process override rides beside
  # them; a plain decompose boundary with no carriers; a session and a watcher.

  def plant_fresh_configured
    t = OrchestratorFixtures.mint_tenancy(conn, process_config: {"quest.remediate_max_rounds" => 6})
    @user_id = t[:user_id]
    tenancy = {user_id: t[:user_id], quest_id: t[:quest_id]}
    PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 1,
                                text: "the fresh quest's one bare claim")
    phase = F.phase(conn, tenancy, "decompose", at: Time.now - 120)
    session_id = OrchestratorFixtures.open_operator_session(conn, user_id: t[:user_id],
                                                            quest_id: t[:quest_id],
                                                            purpose: "operator_write",
                                                            phase_id: phase[:id])
    conn[:sessions].where(id: session_id).update(context_tokens_peak: 4_000)
    conn[:llm_providers].insert(name: "parity-provider", base_url: "https://parity.example.test",
                                api_key_ref: nil, model_id: "test-provider",
                                context_window: 10_000, max_tokens: 2_000, reasoning: false,
                                max_retries: 0)
    conn[:tool_calls].insert(user_id: t[:user_id], quest_id: t[:quest_id], session_id: session_id,
                             seq: 1, tool: "web_search", args: "{}", result: "{}", ok: true,
                             created_at: Time.now - 30)
    conn[:usage_events].insert(user_id: t[:user_id], quest_id: t[:quest_id], phase_id: phase[:id],
                               session_id: session_id, kind: "llm", model: "test-model",
                               input_tokens: 900, output_tokens: 100, cost_usd: 0.1)
    conn[:quest_lifecycle_events].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                         from_state: "active", to_state: "paused",
                                         actor: "operator", occurred_at: Time.now - 900)
    watcher = watcher_with_growth(0.375)
    {quest: conn[:quests].where(id: t[:quest_id]).first, phase: phase,
     session_id: session_id, watcher: watcher, tenancy: tenancy}
  end

  # ── plant 2: the PAUSED quest's section-REVIEW carrier (the dev snapshot's
  # paused quest 01a2582a's shape): a paused quest whose newest round is a
  # completed verification round carrying a SCOPED section_review carrier; the
  # scoped draft MOVED (revision 2 vs the carrier's 1) — the stale arm.

  def plant_review_carrier
    t = F.quest(conn, theta: "depth", stop: "churn", web: 16)
    @user_id = t[:user_id]
    now = Time.now
    conn[:quests].where(id: t[:quest_id]).update(state: "paused")

    c1 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 1, text: "a bare claim")
    c2 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 2, text: "a terminal claim")
    c3 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 3, text: "a restated claim")
    c4 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 4, text: "a synthesized claim")
    [c2, c3, c4].each do |cid|
      conn[:claims].where(id: cid).update(terminal_type: "primary-empirical", terminal_basis: "parity")
    end
    conn[:claim_derivations].insert(user_id: t[:user_id], quest_id: t[:quest_id], claim_id: c3,
                                    parent_claim_id: c1, position: 1, kind: "restatement")
    conn[:claim_derivations].insert(user_id: t[:user_id], quest_id: t[:quest_id], claim_id: c4,
                                    parent_claim_id: c2, position: 1, kind: "synthesis")

    q1 = F.question(conn, t, at: now - 54)
    q2 = F.question(conn, t, at: now - 53)
    q3 = F.question(conn, t, at: now - 52)
    q4 = F.question(conn, t, at: now - 51)
    F.close!(conn, q4)
    d1 = F.draft(conn, t, q1, deliverable: "drafted prose for 1.1")
    d2 = F.draft(conn, t, q2, deliverable: "drafted prose for 1.2")
    F.draft(conn, t, q3, deliverable: "accepted prose for 1.3", accepted: true)
    conn[:section_drafts].where(id: d2[:id]).update(revision: 2)
    defects_phase = F.phase(conn, t, "verification",
                            result: {"section_review" => {"section" => "1.2",
                                                          "verdicts" => {"1.2" => "defects"},
                                                          "verdict" => "defects"}},
                            at: now - 200)
    conn[:section_defects].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                  section_draft_id: d2[:id], draft_revision: 2, kind: "prose",
                                  text: "the prose wanders", raised_by_phase_id: defects_phase[:id],
                                  raised_by: "model")
    2.times do |i|
      F.phase(conn, t, "verification",
              result: {"section_review" => {"level" => "report", "verdict" => "defects"}},
              at: now - 190 + i)
    end
    ([400, 200] + Array.new(10, 80)).each_with_index do |mass, i|
      at = now - 5_000 + (i * 10)
      conn[:phases].insert(user_id: t[:user_id], quest_id: t[:quest_id], kind: "descent",
                           round_no: i + 1, attempt_no: 1, state: "complete",
                           started_at: at, ended_at: at + 5, created_at: at,
                           frontier_open: 50, frontier_mass: mass)
    end
    F.phase(conn, t, "frontier-build", at: now - 3_000)
    F.phase(conn, t, "frontier-build", at: now - 2_900)
    F.phase(conn, t, "descent-drain", at: now - 2_800)
    F.phase(conn, t, "remediate", at: now - 7)
    F.phase(conn, t, "remediate", at: now - 6)
    OrchestratorFixtures.mint_source(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                     snapshot: "agenda bytes".ljust(64, "."), role: "agenda")
    conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 2,
                           title: "a proposed chapter", state: "proposed", source: "loop")
    conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 3,
                           title: "an unbuilt chapter", state: "active", source: "loop")

    # the PAUSED quest's carrier: the newest round, a completed verification
    # round scoped to 1.2 whose draft row has SINCE MOVED to revision 2
    boundary = F.phase(
      conn, t, "verification",
      result: {"section_review" => {
        "section" => "1.2", "draft_row_id" => d2[:id], "draft_revision" => 1,
        "verdict" => "defects", "verdict_section" => nil, "level" => nil,
        "chapter" => nil, "return_to" => "settle", "entered_from_phase_id" => nil,
        "resumes_scope" => {"section" => "1.2"}
      }},
      at: now - 5
    )
    conn[:phases].where(id: boundary[:id]).update(attempt_no: 2, started_at: now - 300)
    session_id = OrchestratorFixtures.open_operator_session(conn, user_id: t[:user_id],
                                                            quest_id: t[:quest_id],
                                                            purpose: "operator_write",
                                                            phase_id: boundary[:id])
    conn[:sessions].where(id: session_id).update(context_tokens_peak: 5_000)
    conn[:llm_providers].insert(name: "parity-provider-2", base_url: "https://parity.example.test",
                                api_key_ref: nil, model_id: "test-provider",
                                context_window: 10_000, max_tokens: 2_000, reasoning: false,
                                max_retries: 0)
    conn[:tool_calls].insert(user_id: t[:user_id], quest_id: t[:quest_id], session_id: session_id,
                             seq: 1, tool: "web_fetch", args: "{}", result: "{}", ok: true,
                             created_at: now - 100)
    conn[:usage_events].insert(user_id: t[:user_id], quest_id: t[:quest_id], phase_id: boundary[:id],
                               session_id: session_id, kind: "llm", model: "test-model",
                               input_tokens: 1_500, output_tokens: 500, cost_usd: 0.25)
    conn[:quest_lifecycle_events].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                         from_state: "active", to_state: "paused",
                                         actor: "operator", occurred_at: now - 500)
    {quest: conn[:quests].where(id: t[:quest_id]).first,
     phase: conn[:phases].where(id: boundary[:id]).first, session_id: session_id, watcher: nil}
  end

  # ── plant 3: the PAUSED quest's section-LOOP carrier (the dev snapshot's
  # paused quest 01a25829's shape): a FAILED synthesis round carrying I66's
  # detour carrier, its interrupted band round beside it; no session behind.

  def plant_loop_carrier
    t = F.quest(conn, theta: "balanced", stop: "scope-complete", web: 16)
    @user_id = t[:user_id]
    now = Time.now
    conn[:quests].where(id: t[:quest_id]).update(state: "paused")
    q1 = F.question(conn, t, state: "closed", at: now - 60) # closed, undrafted → draftable

    ([400, 200] + Array.new(10, 80)).each_with_index do |mass, i|
      at = now - 5_000 + (i * 10)
      conn[:phases].insert(user_id: t[:user_id], quest_id: t[:quest_id], kind: "descent",
                           round_no: i + 1, attempt_no: 1, state: "complete",
                           started_at: at, ended_at: at + 5, created_at: at,
                           frontier_open: 50, frontier_mass: mass)
    end
    F.phase(conn, t, "frontier-build", at: now - 3_000)
    F.phase(conn, t, "descent-drain", at: now - 2_800)
    F.phase(conn, t, "remediate", at: now - 9)
    OrchestratorFixtures.mint_source(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                     snapshot: "loop agenda bytes".ljust(64, "."), role: "agenda")
    conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 2,
                           title: "an unbuilt chapter", state: "active", source: "loop")

    # the interrupted band round the detour resumes (the carrier's resume target)
    interrupted = F.phase(conn, t, "settle", at: now - 500)
    # the FAILED synthesis round carrying the I66 detour carrier
    boundary = F.phase(
      conn, t, "synthesis", state: "failed",
      result: {"section_loop" => {
        "detour" => true, "resume" => {"phase_id" => interrupted[:id], "kind" => "settle"},
        "return_to" => "settle", "rule_id" => "SR-01",
        "returned_from" => {"phase_id" => interrupted[:id]}
      }},
      at: now - 400
    )
    conn[:quest_lifecycle_events].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                         from_state: "active", to_state: "paused",
                                         actor: "operator", occurred_at: now - 2_000)
    {quest: conn[:quests].where(id: t[:quest_id]).first, phase: boundary,
     session_id: nil, watcher: nil}
  end

  # ── plant 4: the STALE `running` row (the dev snapshot's 2026-12-07 rows'
  # shape): a synthesis round RUNNING for days with NO session behind it; the
  # budget columns are 0 (the 0 = OFF arm through the COLUMN source) and a
  # NON-budget dotted key's override is 0 too (the arm must not touch it).

  def plant_stale_running
    t = OrchestratorFixtures.mint_tenancy(conn, web_call_budget: 0, token_budget: 0,
                                          spend_budget_usd: 0,
                                          process_config: {"quest.max_phases" => 0})
    @user_id = t[:user_id]
    tenancy = {user_id: t[:user_id], quest_id: t[:quest_id]}
    boundary = F.phase(conn, tenancy, "synthesis", state: "running", at: Time.now - 345_600)
    conn[:quest_lifecycle_events].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                         from_state: "active", to_state: "paused",
                                         actor: "operator", occurred_at: Time.now - 100_000)
    {quest: conn[:quests].where(id: t[:quest_id]).first, phase: boundary,
     session_id: nil, watcher: nil}
  end

  # ── the four parity plants, two boundary contexts each ───────────────

  def parity_run(label, planted)
    @@parity_quests += 1
    kinded = compare!("#{label}[kinded]", planted[:quest], planted[:phase],
                      session_id: planted[:session_id], watcher: planted[:watcher], skip: [])
    assert_equal 64, kinded, "#{label}: the kinded boundary compares every field"
    phaseless = compare!("#{label}[phase-less]", planted[:quest], nil,
                         session_id: planted[:session_id], watcher: nil, skip: PHASELESS_SKIP)
    assert_equal 52, phaseless, "#{label}: the phase-less boundary compares the " \
                                "#{Kquest::Routing::Identifiers::INVENTORY.size - PHASELESS_SKIP.size} " \
                                "fields that do not read the boundary phase"
    puts "PARITY quest=#{planted[:quest].fetch(:handle)} kinded=#{kinded} phase-less=#{phaseless}"
    # the stop-rule tuples ride the same build: rule order, and the value reads
    # its metric through the SAME GuardValues the sweep would read
    config = F.config(conn, runner, {user_id: planted[:quest].fetch(:user_id),
                                     quest_id: planted[:quest].fetch(:id)})
    guard = Kquest::Orchestrator::GuardValues.new(conn: conn, quest: planted[:quest],
                                                  phase: planted[:phase], config: config,
                                                  session_id: planted[:session_id],
                                                  watcher: planted[:watcher])
    state = Kquest::Routing::State.build(conn: conn, quest: planted[:quest], phase: planted[:phase],
                                         session_id: planted[:session_id], watcher: planted[:watcher])
    assert_equal 19, state.stop_rules.size, "#{label}: 19 tuples"
    assert_equal Kquest::Routing::StopRules::IDS, state.stop_rules.map(&:rule_id),
                 "#{label}: rule order"
    sr01 = state.stop_rules.first
    assert_equal state.phases_launched, sr01.value, "#{label}: SR-01 reads its metric"
    assert agree?(guard.config_value("quest.max_phases"), sr01.threshold),
           "#{label}: SR-01's threshold is the landed config value"
    assert_equal state.value("stall_window_s"),
                 state.stop_rules.find { |r| r.rule_id == "SR-18" }.value,
                 "#{label}: SR-18 reads the stall window"
  end

  def test_the_fresh_configured_quest_parity
    parity_run("fresh", plant_fresh_configured)
  end

  def test_the_paused_section_review_carrier_parity
    parity_run("review", plant_review_carrier)
  end

  def test_the_paused_section_loop_carrier_parity
    parity_run("loop", plant_loop_carrier)
  end

  def test_the_stale_running_row_parity
    parity_run("stale", plant_stale_running)
  end

  # ── the config precedence through BOTH readers ───────────────────────
  # (probe quests — parity legs, not (quest, field) cells)

  def test_the_config_precedence_through_both_readers
    assert_equal 64, Kquest::Routing::Identifiers::INVENTORY.size,
                 "the inventory the parity compares is the 64-field one"
    user = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = user[:user_id]
    keys = Kquest::Routing::Identifiers::INVENTORY.keys.select { |k| k.include?(".") }
    override = OrchestratorFixtures.mint_quest(conn, user_id: user[:user_id],
                                               process_config: {
                                                 "quest.max_phases" => 777,
                                                 "quest.web_call_budget" => 7,
                                                 "quest.token_budget" => 7000,
                                                 "quest.spend_budget_usd" => "0.75",
                                                 "quest.remediate_max_rounds" => 6,
                                                 "descent.drain_rounds_max" => 8,
                                                 "quest.section_review_max_rounds" => 2,
                                                 "phase.retry_cap" => 9,
                                                 "engine.slow_stall_bytes" => 55,
                                                 "engine.unattended_pause_s" => 99
                                               })
    column = OrchestratorFixtures.mint_quest(conn, user_id: user[:user_id],
                                             web_call_budget: 24, token_budget: 2_000_000,
                                             spend_budget_usd: 5.0)
    neither = OrchestratorFixtures.mint_quest(conn, user_id: user[:user_id])
    shapes = {override: override, column: column, neither: neither}
    keys.each do |key|
      shapes.each do |label, qid|
        quest_row = conn[:quests].where(id: qid).first
        state = Kquest::Routing::State.build(conn: conn, quest: quest_row)
        guard = Kquest::Orchestrator::GuardValues.new(
          conn: conn, quest: quest_row, phase: nil,
          config: F.config(conn, runner, {user_id: user[:user_id], quest_id: qid}),
          session_id: nil, watcher: nil
        )
        want = state.value(key) # the member IS the State-side answer
        got = GUARD_NAMED_DOTTED.include?(key) ? guard.value(key) : guard.config_value(key)
        assert agree?(want, got), "precedence #{key}/#{label}: state=#{want.inspect} guard=#{got.inspect}"
      end
    end

    # the code fallbacks (the ruled caps survive an unseeded config — I01 DR-32
    # and the descent-drain law's 3): the seeded lines deleted, both readers
    # still carry the cap
    conn[:tool_config].where(key: %w[quest.remediate_max_rounds descent.drain_rounds_max]).delete
    bare = OrchestratorFixtures.mint_quest(conn, user_id: user[:user_id])
    quest_row = conn[:quests].where(id: bare).first
    state = Kquest::Routing::State.build(conn: conn, quest: quest_row)
    guard = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: nil,
      config: F.config(conn, runner, {user_id: user[:user_id], quest_id: bare}),
      session_id: nil, watcher: nil
    )
    # the fallback lives in GuardValues#resolve — the guards' own door (value),
    # never the threshold door (config_value) — so the comparison reads the
    # guard through value(n) exactly as a guard clause would
    assert_equal 4, state.value("quest.remediate_max_rounds"), "the ruled cap 4 (State)"
    assert_equal 4, guard.value("quest.remediate_max_rounds"), "the ruled cap 4 (GuardValues)"
    assert_equal 3, state.value("descent.drain_rounds_max"), "the drain law's 3 (State)"
    assert_equal 3, guard.value("descent.drain_rounds_max"), "the drain law's 3 (GuardValues)"
  end

  # ── the 0 = OFF arm: ONLY the budget columns ─────────────────────────

  def test_the_zero_is_off_arm_touches_only_the_budget_columns
    user = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = user[:user_id]
    column0 = OrchestratorFixtures.mint_quest(conn, user_id: user[:user_id],
                                              web_call_budget: 0, token_budget: 0,
                                              spend_budget_usd: 0)
    override0 = OrchestratorFixtures.mint_quest(conn, user_id: user[:user_id],
                                                web_call_budget: 16, token_budget: 1_000_000,
                                                spend_budget_usd: 1.0,
                                                process_config: {
                                                  "quest.web_call_budget" => 0,
                                                  "quest.token_budget" => 0,
                                                  "quest.spend_budget_usd" => 0,
                                                  "quest.max_phases" => 0
                                                })
    {column0: column0, override0: override0}.each do |label, qid|
      quest_row = conn[:quests].where(id: qid).first
      state = Kquest::Routing::State.build(conn: conn, quest: quest_row)
      guard = Kquest::Orchestrator::GuardValues.new(
        conn: conn, quest: quest_row, phase: nil,
        config: F.config(conn, runner, {user_id: user[:user_id], quest_id: qid}),
        session_id: nil, watcher: nil
      )
      BUDGET_KEYS.each do |key|
        assert_nil state.value(key), "0 = OFF #{key}/#{label}: the State carries no cap"
        assert_nil guard.config_value(key), "0 = OFF #{key}/#{label}: GuardValues carries no cap"
      end
      # the arm lives in config_value alone: the SR-02/03/04 tuples' thresholds
      # are nil too, and a NON-budget dotted key whose override is 0 reads 0 —
      # never nil — through BOTH readers
      %w[SR-02 SR-03 SR-04].zip(BUDGET_KEYS).each do |rule_id, key|
        assert_nil state.stop_rules.find { |r| r.rule_id == rule_id }.threshold,
                   "0 = OFF #{rule_id}/#{label}: no threshold"
        assert_nil guard.config_value(key), "0 = OFF #{rule_id}/#{label}: no guard cap"
      end
    end
    # the arm touches ONLY the budget columns: a NON-budget dotted key whose
    # override is 0 reads 0 — never nil — through BOTH readers (the override0
    # quest carries it; the column0 quest's quest.max_phases is SR-01's default)
    override0_row = conn[:quests].where(id: override0).first
    state = Kquest::Routing::State.build(conn: conn, quest: override0_row)
    guard = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: override0_row, phase: nil,
      config: F.config(conn, runner, {user_id: user[:user_id], quest_id: override0}),
      session_id: nil, watcher: nil
    )
    assert agree?(BigDecimal(0), state.value("quest.max_phases")),
           "0 = OFF touches only the budget columns: quest.max_phases override 0 reads 0 (State)"
    assert agree?(BigDecimal(0), guard.config_value("quest.max_phases")),
           "0 = OFF touches only the budget columns: quest.max_phases override 0 reads 0 (GuardValues)"
  end
end
