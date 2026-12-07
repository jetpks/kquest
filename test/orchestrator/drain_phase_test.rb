# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "securerandom"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../slices/quest/actions/console_override_params"

# The ENDGAME DRAIN rig (I06 §4.3, R-064, I12): the first-class `descent-drain`
# phase kind wired through the REAL machinery — the boundary drives the live
# seeded `phase_transitions` via `evaluate_boundary` (snapshot → zeros → stop
# rules → table), every `descent-drain` row is MINTED by the transition
# machinery (enter_phase!) and completed IN PLACE (mirroring mark_phase!) to
# reach its own boundary — the rig never inserts a drain row itself. The
# planted history is the sanctioned direct-insert pattern (the phase_runner
# mass-decay rig's law): completed descent rows carrying flat frontier
# snapshots, plus the claim/evidence/frontier corpus the zeros and the open
# queue read. All keyless (the shared test db; the cleanup sweep + seeds
# re-heal own the config tables).
class DrainPhaseTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    fresh_runner
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row
    conn[:quests].where(id: @quest_id).first
  end

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase,
                              config: @runner.send(:read_config, quest_row), event: event)
  end

  def read_config
    @runner.send(:read_config, quest_row)
  end

  def event_types
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h["type"] }
    end
  end

  # ── the planted history (the sanctioned direct-insert pattern) ───────

  # A completed descent boundary row carrying its parity snapshot. The flat
  # window value MUST equal the live open-entry count at the boundary moment
  # (snapshot_parity! rewrites the boundary row from the law views — a
  # mismatch would break plateau_flat and route elsewhere).
  def complete_descent(round_no:, frontier_open:, frontier_mass:, at: Time.now)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "descent",
                         round_no: round_no, state: "complete",
                         started_at: at, ended_at: at + 30, created_at: at,
                         frontier_open: frontier_open, frontier_mass: frontier_mass)
  end

  # Ten completed descent rows with a FLAT frontier_open window and EQUAL
  # masses: plateau_flat holds, mass-decay does NOT (a high-mass plateau
  # pins the ordering — mass-decay-primary's guard stays false). The LAST
  # row returned is the rig's own boundary descent row (round 11).
  def plant_plateau(open:, mass:, boundary_at: Time.now - 500)
    10.times do |i|
      complete_descent(round_no: i + 1, frontier_open: open, frontier_mass: mass,
                       at: Time.now - 1200 + i * 60)
    end
    complete_descent(round_no: 11, frontier_open: nil, frontier_mass: nil,
                     at: boundary_at)
  end

  # One open frontier entry with its full corpus legs — the claim is
  # evidence-anchored (never unreferenced) and queue-marked (never bare), so
  # the three zeros hold while v_frontier_open > 0.
  def plant_entry(need:, u:, r:, opened_at: Time.now)
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id,
                                              quest_id: @quest_id,
                                              snapshot: "drain fixture bytes for #{need}")
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source.fetch(:id),
                                         reading: "a drain fixture reading",
                                         byte_start: 0, byte_end: 1,
                                         snapshot_byte_count: source.fetch(:text).bytesize)
    seq = (conn[:claims].where(quest_id: @quest_id).max(:quest_seq) || 0) + 1
    claim_id = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
      text: "the claim behind #{need}",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    )
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id,
                                 evidence_id: evidence_id, relation: "supports",
                                 claim_id: claim_id, position: 1)
    spawned = conn[:phases].where(quest_id: @quest_id, kind: "descent")
                           .order(Sequel.desc(:round_no)).first&.fetch(:id)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                   claim_id: claim_id, need: need,
                                   uncertainty: u, relevance: r, state: "open",
                                   spawned_by_phase_id: spawned, opened_at: opened_at)
  end

  def close_all_entries
    # The drain's refusal floor in miniature: a closed entry's claim is typed
    # a residual-uncertainty terminal (terminal ∨ open-entry is the bare law
    # — a closed entry alone would leave the claim bare and refuse the
    # boundary graph-invalid).
    open_claims = conn[:frontier_entries].where(quest_id: @quest_id, state: "open")
                                         .select_map(:claim_id)
    conn[:frontier_entries].where(quest_id: @quest_id, state: "open")
                           .update(state: "closed", closed_at: Time.now,
                                   closure_type: "fetch")
    conn[:claims].where(quest_id: @quest_id, id: open_claims)
                 .update(terminal_type: "residual-uncertainty",
                         terminal_basis: "the primary refused retrieval (drain fixture)")
  end

  # Complete a MINTED drain row IN PLACE (the mark_phase! mirror) so the rig
  # can reach the row's own boundary through the real machinery.
  def complete_drain_round(phase_id)
    conn[:phases].where(id: phase_id)
                  .update(state: "complete", started_at: Time.now - 60,
                          ended_at: Time.now)
    conn[:phases].where(id: phase_id).first
  end

  def drain_round(n)
    conn[:phases].where(quest_id: @quest_id, kind: "descent-drain", round_no: n).first
  end

  def descent_round(n)
    conn[:phases].where(quest_id: @quest_id, kind: "descent", round_no: n).first
  end

  def stop_markers_on(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    text ? JSON.parse(text).fetch("stop", nil) : nil
  rescue JSON::ParserError
    nil
  end

  # The three planted entries every drain arc starts from (mass order:
  # 25 > 16 > 9; the flat window value matches the live open count).
  def plant_drain_arc_corpus(opened_at: Time.now)
    plant_entry(need: "queue head need", u: 5, r: 5, opened_at: opened_at)
    plant_entry(need: "queue middle need", u: 4, r: 4, opened_at: opened_at)
    plant_entry(need: "queue tail need", u: 3, r: 3, opened_at: opened_at)
  end

  # ── (1) plateau → drain-entry: the loud first firing ──────────────────

  def test_plateau_routes_into_the_loud_drain_entry
    plant_plateau(open: 3, mass: 100)
    plant_drain_arc_corpus
    boundary_id = descent_round(11).fetch(:id)

    verdict = boundary(boundary_id)

    assert_equal :entered, verdict
    round1 = drain_round(1)
    refute_nil round1, "the MACHINERY minted the drain row"
    assert_equal "descent-drain", round1.fetch(:kind)
    assert_equal 1, round1.fetch(:round_no)
    assert_equal "pending", round1.fetch(:state)
    # The four-part loud shape, SR-11 as the trigger (table-data rule_id).
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line, "drain-entry is loud"
    assert_match(
      /PROCESS_STOP: SR-11 at phase 11 \(descent\) — plateau at 3 open frontier entries — entering bounded drain round 1 of 3 \(ENDGAME DRAIN, I06 §4\.3\) — route: drain-entry/,
      line
    )
    # The marker lands on the completed DESCENT row.
    marker = stop_markers_on(boundary_id)
    assert_equal "SR-11", marker && marker["rule_id"]
    assert_equal "descent", marker && marker["phase_kind"]
    assert_equal "drain-entry", marker && marker["route"]
    assert_includes event_types, "quest.stop", "the quest.stop alert-class event"
    assert_equal "active", quest_row.fetch(:state),
                 "no drain firing changes quest state"
    assert_empty conn[:quest_lifecycle_events].where(quest_id: @quest_id).to_a,
                 "no lifecycle row is minted"
    # mass-decay did NOT pre-empt (the equal-mass plateau): the minted target
    # is the drain row, not synthesis.
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "synthesis").to_a,
                 "mass-decay-primary's guard stays false — drain-entry fires first"
  end

  # ── (2) drain-repeat is a route, not a stop ────────────────────────────

  def test_drain_repeat_is_a_route_not_a_stop
    plant_plateau(open: 3, mass: 100)
    plant_drain_arc_corpus
    boundary(descent_round(11).fetch(:id))
    round1 = complete_drain_round(drain_round(1).fetch(:id))
    fresh_runner
    stops_before = event_types.count { |t| t == "quest.stop" }

    verdict = boundary(round1.fetch(:id))

    assert_equal :entered, verdict
    round2 = drain_round(2)
    refute_nil round2, "the machinery minted drain round 2"
    assert_equal "pending", round2.fetch(:state)
    refute_includes @stderr.string, "PROCESS_STOP",
                    "a route is not a stop: drain-repeat is silent"
    assert_nil stop_markers_on(round1.fetch(:id)),
               "no marker lands on a drain-repeat boundary"
    assert_equal stops_before, event_types.count { |t| t == "quest.stop" },
                 "no NEW quest.stop: the entry's firing was the only one"
  end

  # ── (3) drained-exit: the designed loud happy ending ──────────────────

  def test_drained_exit_is_the_designed_loud_exit
    plant_plateau(open: 3, mass: 100)
    plant_drain_arc_corpus
    boundary(descent_round(11).fetch(:id))
    round1 = complete_drain_round(drain_round(1).fetch(:id))
    close_all_entries
    fresh_runner

    verdict = boundary(round1.fetch(:id))

    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first
    refute_nil next_phase, "the drained-exit row routes to synthesis"
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line
    assert_match(/route: drained-exit/, line)
    assert_includes line, "the drain emptied the frontier (open=0) — the designed drained exit"
    marker = stop_markers_on(round1.fetch(:id))
    assert_equal "descent-drain", marker && marker["phase_kind"],
                 "the marker lands on the completed descent-drain row"
    assert_equal "drained-exit", marker && marker["route"]
    assert_includes event_types, "quest.stop"
  end

  # ── (4) rounds-exhausted drain-cut: the full arc ───────────────────────

  def test_rounds_exhausted_drain_cut_routes_to_synthesis
    plant_plateau(open: 3, mass: 100)
    plant_drain_arc_corpus
    boundary(descent_round(11).fetch(:id))
    r1 = complete_drain_round(drain_round(1).fetch(:id))
    boundary(r1.fetch(:id)) # drain-repeat → round 2
    r2 = complete_drain_round(drain_round(2).fetch(:id))
    boundary(r2.fetch(:id)) # drain-repeat → round 3
    r3 = complete_drain_round(drain_round(3).fetch(:id))
    fresh_runner

    verdict = boundary(r3.fetch(:id))

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
               "the exhausted boundary cuts to synthesis"
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line
    assert_match(/route: plateau-cut-backstop/, line)
    assert_includes line,
                    "drain rounds exhausted (3 of 3) with 3 open frontier entries " \
                    "remaining — cutting to synthesis"
    marker = stop_markers_on(r3.fetch(:id))
    assert_equal "descent-drain", marker && marker["phase_kind"],
                 "the cut's marker reads descent-drain — DRAINED-THEN-CUT is " \
                 "distinguishable from a plain descent plateau-cut forever"
    assert_equal "plateau-cut-backstop", marker && marker["route"]
    # drain_rounds_used resolved (the case-4 arc pins the count).
    values = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: nil, config: read_config,
      session_id: nil, watcher: nil
    )
    assert_equal 3, values.value("drain_rounds_used")
    assert_equal 3, values.value("descent.drain_rounds_max"),
                 "the reader-side || 3 default"
  end

  # ── (5) the per-quest override: descent.drain_rounds_max = 1 ──────────

  def test_per_quest_override_cuts_after_one_round
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("descent.drain_rounds_max" => 1)))
    plant_plateau(open: 3, mass: 100)
    plant_drain_arc_corpus
    boundary(descent_round(11).fetch(:id))
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    assert_includes line, "entering bounded drain round 1 of 1",
                    "the override reaches the loud reason through GuardValues"
    r1 = complete_drain_round(drain_round(1).fetch(:id))
    fresh_runner

    verdict = boundary(r1.fetch(:id))

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
               "1 of 1: the next exhausted boundary cuts immediately"
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    assert_includes line, "drain rounds exhausted (1 of 1)"
    assert_match(/route: plateau-cut-backstop/, line)
  end

  # ── (6) the decompose counter-exit is preserved ────────────────────────

  def test_counter_exit_preserved_at_a_drained_boundary
    plant_plateau(open: 3, mass: 100)
    plant_drain_arc_corpus
    boundary(descent_round(11).fetch(:id))
    r1 = complete_drain_round(drain_round(1).fetch(:id))
    close_all_entries
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "unmined citable bytes")
    fresh_runner
    stops_before = event_types.count { |t| t == "quest.stop" }

    verdict = boundary(r1.fetch(:id))

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "decompose").first,
               "the counter-exit re-enters decompose"
    refute_includes @stderr.string, "PROCESS_STOP",
                    "the counter-exit is a route, not a stop"
    assert_nil stop_markers_on(r1.fetch(:id))
    assert_equal stops_before, event_types.count { |t| t == "quest.stop" },
                 "the counter-exit fired no new quest.stop"
  end

  # ── (7) wildcard expansion: budget protection fires from descent-drain ─

  def web_calls(n, phase_id)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    n.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id,
                               session_id: session_id, seq: i + 1, tool: "web_search",
                               args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
  end

  def test_hard_budget_crossing_fires_from_descent_drain
    plant_plateau(open: 3, mass: 100)
    plant_drain_arc_corpus
    boundary(descent_round(11).fetch(:id))
    r1 = complete_drain_round(drain_round(1).fetch(:id))
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2, r1.fetch(:id))
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("modes" => { "quest.web_call_budget" => "hard" })))
    fresh_runner

    verdict = boundary(r1.fetch(:id))

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
               "the any-work-phase budget_exhausted row fires (route-to-synthesis)"
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line, "the SR-02 stop event is loud"
    assert_match(/PROCESS_STOP: SR-02 at phase \d+ \(descent-drain\)/, line)
    assert_match(/route: route-to-synthesis/, line)
    assert_includes event_types, "quest.stop"
  end

  # ── (8) the kind is first-class ────────────────────────────────────────

  # The config_rows law: the rows are SEED DATA; other suites' cleanup sweeps
  # empty the config tables — re-run the seed load so the rows mirror the
  # seeds file (the constants are removed first so the reload is silent).
  def reload_seeds
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def test_the_kind_is_first_class
    reload_seeds
    conn[:tool_config].where(key: "ui.listing_cap.frontier").update(num_value: 2)
    # The boundary descent row ends BEFORE the old entry opens, so the age
    # count reads the ten planted boundaries exactly (age 10).
    plant_plateau(open: 4, mass: 100, boundary_at: Time.now - 2000)
    base = Time.now - 1200
    # One OLD entry (opened before every descent boundary → age 10) and one
    # NEW entry (opened after all of them → age 0), plus two lower-mass
    # entries that fall past the cap (mass order 25 > 16 > 9 > 4).
    plant_entry(need: "old queue head", u: 5, r: 5, opened_at: base - 100)
    plant_entry(need: "new queue tail", u: 4, r: 4, opened_at: Time.now)
    plant_entry(need: "third entry", u: 3, r: 3, opened_at: Time.now)
    plant_entry(need: "fourth entry", u: 2, r: 2, opened_at: Time.now)
    boundary(descent_round(11).fetch(:id))
    round1 = drain_round(1)
    refute_nil round1

    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: round1,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: round1.fetch(:id), model: "test-model"},
      config: read_config
    )
    instructions = contract.assemble_context(0)[:instructions]

    # The kind-keyed task text (a drain phase's prompt carries the frozen
    # drain line behind the SHARED PREAMBLE every kind's TASK: carries first
    # since I19; the preamble-first order is pinned in settle_phase_test).
    assert_includes instructions,
                    "ENDGAME DRAIN — the frontier plateaued with open entries " \
                    "remaining: this phase closes the queue, it does not grow it."
    assert_includes instructions,
                    "Reseed restraint: frontier_add ONLY for a load-bearing need " \
                    "discovered mid-drain with uncertainty ≥ 4 AND relevance ≥ 5"
    # The boundary render: the full mass-ordered queue capped at
    # ui.listing_cap.frontier with per-item ages and the honest overflow.
    assert_includes instructions,
                    "FRONTIER QUEUE (mass order): K1 old queue head (u5r5 age 10); " \
                    "K2 new queue tail (u4r4 age 0) (+2 more)"

    # The steering door accepts the kind; an unknown key still refuses.
    holder = Class.new { include Quest::Actions::ConsoleOverrideParams }.new
    assert_nil holder.validate_model_config({ "descent-drain" => "x" })
    refusal = holder.validate_model_config({ "no-such-kind" => "x" })
    assert_match(/model_config keys are phase kinds/, refusal)

    # resolve_provider: the sole-row fallback for a drain phase, and the
    # named-row routing when model_config['descent-drain'] is set (neither
    # modified — the standing law, pinned here).
    conn[:llm_providers].insert(name: "drain-prov", base_url: "http://localhost:9",
                                api_key_ref: nil, model_id: "drain-model",
                                context_window: 1000, max_tokens: 100, reasoning: false)
    provider = @runner.send(:resolve_provider, quest_row, round1, read_config)
    assert_equal "drain-model", provider.fetch(:model_id),
                 "no model_config entry → the sole provider row"
    conn[:llm_providers].insert(name: "named-prov", base_url: "http://localhost:9",
                                api_key_ref: nil, model_id: "named-drain-model",
                                context_window: 1000, max_tokens: 100, reasoning: false)
    conn[:quests].where(id: @quest_id)
                 .update(model_config: Sequel.lit("?::jsonb",
                                                  JSON.generate("descent-drain" => "named-prov")))
    provider = @runner.send(:resolve_provider, quest_row, round1, read_config)
    assert_equal "named-drain-model", provider.fetch(:model_id),
                 "model_config['descent-drain'] routes the named row"
    # drain_rounds_used resolves (the count of minted drain rows, any state).
    values = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: nil, config: read_config,
      session_id: nil, watcher: nil
    )
    assert_equal 1, values.value("drain_rounds_used")
  end

  # ── (9) drain-snapshot-free statistics ─────────────────────────────────

  def test_drain_snapshots_never_pollute_the_descent_windows
    plant_plateau(open: 2, mass: 100)
    plant_entry(need: "entry one", u: 5, r: 5)
    plant_entry(need: "entry two", u: 5, r: 5)
    boundary(descent_round(11).fetch(:id)) # drain-entry: r1 minted
    6.times { |i| plant_entry(need: "drain spawn #{i}", u: 5, r: 5) }
    r1 = complete_drain_round(drain_round(1).fetch(:id))
    boundary(r1.fetch(:id)) # drain-repeat: r1 carries its snapshot (open 8, mass 200)

    values = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: nil, config: read_config,
      session_id: nil, watcher: nil
    )
    # The drain row's snapshot (mass 200, open 8) must NOT join the descent
    # windows: peak stays the descent-only 100 (polluted: 200), and the
    # plateau window stays the flat descent 2s (polluted: the drain 8
    # spreads the range to 6 → plateau_flat would flip).
    assert_equal 100, values.value("running_peak_mass")
    assert_equal 0, values.value("plateau_range")
    assert_equal 100, values.send(:completed_descent_masses).max,
                 "completed_descent_masses stays kind='descent' only"
    assert_equal 2, values.send(:plateau_samples).max,
                 "plateau_samples stays kind='descent' only"
  end

  # ── (10) zero behavior delta outside the drain path ────────────────────

  def test_a_moving_descent_boundary_never_mints_a_drain_row
    # The open count still moving (no plateau): the planted window spreads
    # 60..78 and the boundary row snapshots the live 9 → range far over 2.
    # Masses 500 keep mass-decay false AND the mass-floor gate closed
    # (live mass 225 ≥ the SR-13 floor 200 → fb_eligible false).
    10.times do |i|
      complete_descent(round_no: i + 1, frontier_open: 60 + i * 2, frontier_mass: 500,
                       at: Time.now - 1200 + i * 60)
    end
    boundary_id = complete_descent(round_no: 11, frontier_open: nil,
                                   frontier_mass: nil, at: Time.now - 500)
    9.times { |i| plant_entry(need: "moving queue #{i}", u: 5, r: 5) }
    fresh_runner

    verdict = boundary(boundary_id)

    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id, kind: "descent", round_no: 12).first
    refute_nil next_phase, "descent-repeat routes exactly as today"
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "descent-drain").to_a,
                 "no drain row is minted"
    refute_includes @stderr.string, "PROCESS_STOP"
  end

  def test_a_drained_at_descent_boundary_routes_the_existing_row_with_no_stop
    10.times do |i|
      complete_descent(round_no: i + 1, frontier_open: 60 + i * 2, frontier_mass: 500,
                       at: Time.now - 1200 + i * 60)
    end
    boundary_id = complete_descent(round_no: 11, frontier_open: nil,
                                   frontier_mass: nil, at: Time.now - 500)
    3.times { |i| plant_entry(need: "closing queue #{i}", u: 5, r: 5) }
    close_all_entries
    fresh_runner

    verdict = boundary(boundary_id)

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
               "the EXISTING descent drained-exit row routes to synthesis"
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "descent-drain").to_a
    refute_includes @stderr.string, "PROCESS_STOP",
                   "the plain descent cuts stay byte-preserved: no stop line"
    assert_nil stop_markers_on(boundary_id), "no marker on a plain descent cut"
  end
end
