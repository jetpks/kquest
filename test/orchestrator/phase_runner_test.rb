# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# The phase runner (I06 consumed exactly; I08 §2.1): it EVALUATES the landed
# routing law (`Kquest::Routing` — RULES in ordinal order = priority, first
# match, wildcards) and the stop rules as LIVE config re-read at EVERY
# boundary; advisory crossings signal and never route, hard crossings fire
# the rule; every stop firing emits all four loud parts; the boundary sweep
# reads ONLY the I05 parity fields. All keyless (the law is code, the
# retired tables' seeds re-heal nothing).
class PhaseRunnerTest < Minitest::Test
  # phase_runner — the boundary reads a phase row the runner wrote from another connection
  non_transactional! "the boundary reads a phase row the runner wrote from another connection"

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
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

  def complete_phase(kind, process_config: nil)
    if process_config
      conn[:quests].where(id: @quest_id)
                   .update(process_config: Sequel.lit("?::jsonb", JSON.generate(process_config)))
    end
    round = conn[:phases].where(quest_id: @quest_id, kind: kind).count + 1
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round,
                         state: "complete", started_at: Time.now, ended_at: Time.now)
  end

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase,
                              config: @runner.send(:read_config, quest_row), event: event)
  end

  # I57: an owed question whose claim reads zeros-clean at a DECOMPOSE
  # boundary — anchored and typed-terminal (the walker's §S3.1 constraint);
  # it makes settle (and corroborate ⊇ settle) owed.
  def file_owed_need(phase_id:, chapter_id:)
    seq = conn[:claims].where(quest_id: @quest_id).max(:quest_seq).to_i + 1
    cid = conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                               text: "an owed need's claim ##{seq}",
                               urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    snapshot = "an owed need's anchored source".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source[:id], reading: "a reading",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: cid, position: 1)
    conn[:claims].where(id: cid).update(terminal_type: "primary-empirical",
                                        terminal_basis: "fixture")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: cid,
                                   need: "an owed question ##{cid[-8..]}", uncertainty: 3,
                                   relevance: 3, state: "open", spawned_by_phase_id: phase_id,
                                   chapter_id: chapter_id, chapter_set_by: "operator",
                                   chapter_reason: "filed by the fixture")
    cid
  end

  # find-or-create the chapter a filed need stands beside (a filed need is
  # also the chapter's coverage signal — the build stays done)
  def chapter_id_for_filing
    existing = conn[:chapters].where(quest_id: @quest_id, position: 1).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                           title: "the filed chapter", state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: 1).first[:id]
  end

  def event_types
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h["type"] }
    end
  end

  # ── the routing law is CODE (P-PRIO: ordinal order = priority) ──

  # The mutated-table law's surviving half: RULES are stored in ORDINAL order
  # and the landed ordinals replay exactly (57–60 retired, their numbers
  # KEEP their places) — ordinal order is the priority law, first match wins.
  def test_rules_ordinal_order_is_the_priority_law
    ordinals = Kquest::Routing::RULES.map(&:ordinal)
    assert_equal ordinals, ordinals.sort, "RULES are stored in ordinal order"
    assert_equal (1..56).to_a + (61..108).to_a, ordinals,
                 "the landed ordinals replay (108 rows minus the four shadowed 57–60)"
    refute_includes ordinals, 57
    refute_includes ordinals, 58
    refute_includes ordinals, 59
    refute_includes ordinals, 60
    assert_equal 104, Kquest::Routing::RULES.size
    # the decompose family's frozen exit order replays from the frozen record:
    # the loop row FIRST (ordinal 44), then the θ hand-offs and the owed-band
    # rows (autonomy-handoff), the map promote, the build-loop counters, the
    # staged wait and the two termini LAST.
    family = Kquest::Routing::RULES.select { |r| r.from == "decompose" && r.event == "phase_complete" }
    assert_equal [44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55], family.map(&:ordinal)
    assert_equal ["section-loop", "autonomy-handoff", "autonomy-handoff", "autonomy-handoff",
                  "autonomy-handoff", "autonomy-handoff", "map-promote", "counter-exit",
                  "counter-exit", "staged-wait", "queue-drained-exit", "map-empty-exit"],
                 family.map(&:exit)
  end

  # The plant-to-route arm of the same law through the REAL runner: a
  # draftable, zeros-clean decompose boundary routes by the FIRST match —
  # the loop row (ordinal 44, `v_sections_to_draft > 0` + zeros) — AHEAD of
  # the θ hand-offs, the owed-band rows and the termini that share the
  # boundary's world.
  def test_decompose_boundary_first_match_follows_rule_ordinal_order
    phase_id = complete_phase("decompose")
    chapter_id = chapter_id_for_filing
    q_id = file_owed_need(phase_id: phase_id, chapter_id: chapter_id)
    # close the filed question (file_owed_need returns the CLAIM id): a closed
    # question under the ACTIVE chapter is a DRAFTABLE section (I66 §G6 R0) —
    # and declare the chapter built so the termini's own arms are ALSO
    # satisfied (44 must outrank them)
    conn[:frontier_entries].where(claim_id: q_id)
                           .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 phase_id: phase_id, note: "worked it")

    read = @runner.send(:boundary_read, quest: quest_row,
                                         phase: conn[:phases].where(id: phase_id).first,
                                         config: @runner.send(:read_config, quest_row),
                                         event: "phase_complete", session_id: nil)
    matched = Kquest::Routing::Decider.table_only(read.fetch(:state)).rule
    assert_equal 44, matched.ordinal, "the FIRST match is the loop row"
    assert_equal "section-loop", matched.exit
    assert_equal "synthesis", matched.to

    verdict = boundary(phase_id)
    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first
    assert_equal "synthesis", next_phase[:kind],
                 "the runner followed the FIRST match in ordinal order"
    review = (next_phase[:result].is_a?(String) ? JSON.parse(next_phase[:result]) : next_phase[:result])
             .fetch("section_review")
    assert_equal "1.1", review["section"], "the loop's draft section rides the mint"
    assert_equal phase_id, review["entered_from_phase_id"], "the interrupted boundary is on the carrier"
    assert_includes @stderr.string, "SECTION_LOOP: decompose boundary yields to section 1.1",
                    "the loop entry is loud (I66 §S2)"
  end

  # ── the per-phase-boundary gates (the I06 §3 vocabulary, by name) ─────

  # I21 explore-survey: the post-agenda hand-off covers EVERY mode, so the
  # legacy `decompose → frontier-build` row is unreachable from any quest's
  # agenda round. The mass-floor gate's LOUD entry (enter_phase!'s
  # FRONTIER_BUILD line — the machinery this test pins) is still live from a
  # DESCENT phase (row `descent → frontier-build`, the same exit label; a
  # re-open onto descent reaches it), so the proof moved there. The legacy
  # decompose row itself stays in the table (stage 4 retires the old rows).
  def test_a_descent_boundary_exits_to_frontier_build_through_the_mass_floor_gate
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: "an anchored claim's source")
    claim_id = conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: 1,
                                    text: "a frontiered, referenced claim",
                                    urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source[:id], reading: "a reading",
                                         byte_start: 0, byte_end: 8,
                                         snapshot_byte_count: "an anchored claim's source".bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: claim_id, position: 1)
    phase_id = complete_phase("descent")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: "an open need — v_frontier_open > 0", uncertainty: 3,
                                   relevance: 3, state: "open", spawned_by_phase_id: phase_id)
    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first
    assert_equal "frontier-build", next_phase[:kind], "the mass-floor gate opened from descent"
    assert_match(/FRONTIER_BUILD/, @stderr.string, "the entry event is loud (I06 §2.2)")
  end

  # I21 explore-survey: the hand-off covers every mode. I01 DR-29
  # (2026-12-04 — the second fresh quest's premature synthesis,
  # note-20261204T0855Z §3.3/§9(d)): in REPORT mode the hand-off is reached
  # only at v_decompose_remaining = 0 — while any staged source is unmined
  # the decompose round REPEATS (the build loops before `settle`; one
  # "one or two directions" round cannot build a six-question skeleton).
  # The counter-exit's own machinery is still proven from the drain
  # (drain_phase_test (6)).
  def test_decompose_boundary_repeats_while_sources_remain_unmined_and_hands_off_at_zero
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: "unmined fixture text")
    phase_id = complete_phase("decompose")
    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first
    assert_equal "decompose", next_phase[:kind],
                 "the report quest BUILDS first — the DR-29 repeat row re-entered decompose"
    assert_equal "pending", next_phase[:state]
    assert_equal 2, conn[:phases].where(quest_id: @quest_id, kind: "decompose").count,
                 "r1 complete + the minted r2 pending"

    # Mine the staged source: the counter reads 0 — with nothing owed and the
    # build done, I57's decompose terminus is the scope-complete drained route
    # (the same terminus the base reached one empty band round later, one
    # boundary sooner).
    conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                           source_id: source[:id], reading: "a reading",
                           byte_start: 0, byte_end: 8,
                           snapshot_byte_count: "unmined fixture text".bytesize)
    phase_id = complete_phase("decompose")
    dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
    assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase),
                 "mined AND built, nothing owed → the decompose terminus"
    assert_equal "queue-drained-exit",
                 Kquest::Routing::RULES.find { |r| r.ordinal == dry.fetch(:transition).fetch(:ordinal) }.exit,
                 "the decompose queue-drained terminus row"
    verdict = boundary(phase_id)
    assert_equal :entered, verdict
    assert_equal "synthesis", conn[:phases].where(quest_id: @quest_id)
                               .order(Sequel.desc(:created_at)).first[:kind]

    # with an owed question the mined-and-built boundary hands off (I57: the
    # hand-off carries `v_settle_queue > 0`)
    file_owed_need(phase_id: phase_id, chapter_id: chapter_id_for_filing)
    conn[:phases].where(quest_id: @quest_id, kind: "synthesis").delete
    dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
    assert_equal "settle", dry.fetch(:transition).fetch(:to_phase),
                 "mined AND built AND owed → the hand-off"
    verdict = boundary(phase_id)
    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first
    assert_equal "settle", next_phase[:kind],
                 "the owed band is entered; the counter-exit never re-entered decompose"
  end

  def test_descent_boundary_exits_through_mass_decay_primary
    # Ten completed descent boundaries with mass decayed to <= cut × peak
    # (the I06 §4.1 rule: 0.25 × peak at EACH of the last window=10).
    peak = 100
    10.times do |i|
      conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "descent",
                           round_no: i + 1, state: "complete", started_at: Time.now,
                           ended_at: Time.now, frontier_open: 4,
                           frontier_mass: i.zero? ? peak : 20)
    end
    phase_id = complete_phase("descent")
    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first
    assert_equal "synthesis", next_phase[:kind], "mass-decay-primary routes to synthesis"
  end

  def test_three_zeros_violation_routes_to_a_fresh_remediate_round_loud_but_routed
    # A bare claim (no terminal, no derivation, no open frontier entry)
    # refuses the boundary: graph_invalid — and since I30 (I01 DR-32) the
    # table routes the refusal to a fresh `remediate` round LOUDLY (the four
    # parts of the stop shape fire; the quest stays active; the refused kind
    # rides the mint). The stop-loud `stopped` outcome is the cap's (four
    # consecutive remediate rounds) — remediate_phase_test owns that proof.
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: 1,
                         text: "a bare fixture claim",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(
                           SecureRandom.bytes(12))[0, 10])
    phase_id = complete_phase("decompose")
    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
    minted = conn[:phases].where(quest_id: @quest_id, kind: "remediate").first
    refute_nil minted, "the remediate round"
    assert_equal "pending", minted[:state]
    assert_equal "decompose", (minted[:result].is_a?(String) ? JSON.parse(minted[:result]) : minted[:result])["resumes_kind"]
    assert_empty conn[:quest_lifecycle_events].where(quest_id: @quest_id), "nothing stopped or paused"
    assert_includes @stderr.string, "PROCESS_STOP:", "the loud line is on the stderr channel"
    assert_includes @stderr.string, "route: graph-remediate"
    refused = conn[:phases].where(id: phase_id).first
    assert_equal "complete", refused[:state]
    marker = (refused[:result].is_a?(String) ? JSON.parse(refused[:result]) : refused[:result])["stop"]
    assert_equal "graph-remediate", marker["route"]
  end

  # ── the stop-rule sweep: modes, signals, routes ───────────────────────

  def web_calls(n)
    round = conn[:phases].where(quest_id: @quest_id, kind: "descent").count + 1
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: conn[:phases].insert(
                                          user_id: @user_id, quest_id: @quest_id,
                                          kind: "descent", round_no: round
                                        ), mode: "autonomous", driver: "orchestrator",
                                        model: "test-model")
    n.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                               seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
  end

  # ENTRY 4b `budget-enforcement`: the three budget lines are HARD by default
  # (BRIEF §6 L14, R-13); the per-quest `process_config["modes"]` opt-out is
  # the operator's escape hatch and is the ONLY way back to the advisory
  # shape. This test used to carry the shipped default; it now carries the
  # explicit opt-out — every assertion is byte-unchanged.
  def test_advisory_crossing_signals_never_routes
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2) # 2 ok web calls > the 1-call budget line
    phase_id = complete_phase("descent", process_config:
      {"modes" => {"quest.web_call_budget" => "advisory"}})

    verdict = boundary(phase_id)

    # The ADVISORY crossing: the loud boundary event + the assurance signal —
    # NEVER a route (DR-09); the boundary continues to the transition table.
    alerts = event_types.select { |t| t == "assurance_alert" }
    assert_operator alerts.size, :>=, 1, "the crossing signalled"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "an advisory crossing never routes"
    refute_includes @stderr.string, "PROCESS_STOP:",
                    "the loud PROCESS_STOP line is the STOP's shape, not the advisory echo"
  end

  def test_hard_crossing_fires_the_transition_row
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2)
    phase_id = complete_phase("descent", process_config:
      {"modes" => {"quest.web_call_budget" => "hard"}})

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    next_phase = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first
    assert_equal "synthesis", next_phase[:kind],
                 "the HARD crossing fired the any-work-phase budget_exhausted row " \
                 "(route-to-synthesis — the never-reportless law)"
    assert_includes event_types, "quest.stop", "the stop surfaces as an alert-class event"
  end

  def test_stop_firing_is_loud_all_four_parts
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2)
    phase_id = complete_phase("descent", process_config:
      {"modes" => {"quest.web_call_budget" => "hard"}})

    boundary(phase_id)

    # Part 1: the composed stderr line.
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line, "part 1: the composed PROCESS_STOP line"
    assert_match(/PROCESS_STOP: SR-02 at phase \d+ \(descent\) — .+ — route: route-to-synthesis/, line)

    # Part 2: the phases row result marker.
    raw = conn[:phases].where(id: phase_id).get(:result)
    form = raw.is_a?(Hash) ? JSON.generate(raw) : raw.to_s
    assert_includes form, '"stop"', "part 2: the phases-row result marker"
    assert_includes form, "SR-02", "the marker names the fired rule"

    # Part 3: the quest.stop SSE event (alert-class).
    stops = Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h }
        .select { |e| e["type"] == "quest.stop" }
    end
    assert_equal 1, stops.size, "part 3: the quest.stop event"
    stop_data = JSON.parse(stops.first["data"])
    assert_equal "SR-02", stop_data["rule_id"]
    assert_includes stop_data["reason"], "quest.web_call_budget",
                    "the crossed line's config key names the stop (the marker's key)"

    # Part 4: the stop marker carried into the synthesis prompt as provenance.
    # (The phase task text rows are config data the cleanup sweep empties —
    # this test mints its own, the standing law.)
    conn[:tool_config].where(key: "phase_task_text.synthesis").delete
    conn[:tool_config].insert(key: "phase_task_text.synthesis",
                              text_value: "Write the report FROM THE GRAPH.",
                              provenance: "I06 §9.4 (test-minted)")
    # The shared preamble row (I19) — every kind's text carries it.
    OrchestratorFixtures.seed_preamble(conn)
    synthesis = conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: synthesis,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: synthesis[:id], model: "test-model"},
      config: @runner.send(:read_config, quest_row)
    )
    instructions = contract.assemble_context(0)[:instructions]
    assert_includes instructions, "PROCESS_STOP: SR-02",
                   "part 4: the synthesis prompt carries the stop marker as provenance"
  end

  def test_pause_route_ledgers_the_transition
    # SR-16's hard wall → transcript_ceiling → paused (pause-and-present):
    # the route is a lifecycle target → the ledgered active→paused event.
    # The guard is the WINDOW FRACTION (the 2026-11-28 token ruling): the
    # session's observed peak context tokens (the driver's real gigatoken
    # count, persisted on the row) over the provider's usable window
    # (context_window − max_tokens). 950 of (1000 − 100) = 1.058 ≥ 1.0.
    phase_id = complete_phase("decompose")
    conn[:llm_providers].insert(name: "fraction-provider", base_url: "http://localhost:9",
                                api_key_ref: nil, model_id: "fraction-model",
                                context_window: 1000, max_tokens: 100, reasoning: false)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: phase_id, model: "fraction-model",
                                        driver: "orchestrator", mode: "autonomous",
                                        context_tokens_peak: 950)
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase,
                              config: @runner.send(:read_config, quest_row),
                              event: "transcript_ceiling", session_id: session_id)

    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state)
    lifecycle = conn[:quest_lifecycle_events].where(quest_id: @quest_id)
                                             .order(Sequel.desc(:occurred_at)).first
    assert_equal %w[active paused], [lifecycle[:from_state], lifecycle[:to_state]]
    assert_equal "orchestrator", lifecycle[:actor]
  end

  # The fraction's honesty (DR-07): an unmeasured session (no recorded
  # peak, or no provider row for the model) has NO fraction — a nil value
  # never crosses a stop rule and never holds a transition guard. Firing
  # requires measurement; no ratio is guessed from bytes.
  def test_unmeasured_context_never_fires_the_ceiling_route
    phase_id = complete_phase("decompose")
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: phase_id, model: "no-such-model",
                                        driver: "orchestrator", mode: "autonomous")
    phase = conn[:phases].where(id: phase_id).first
    fresh_values = lambda do
      Kquest::Orchestrator::GuardValues.new(
        conn: conn, quest: quest_row, phase: phase,
        config: {engine: {}, tools: {}, process: {}, stop_rules: Kquest::Routing::StopRules.rows},
        session_id: session_id, watcher: nil
      )
    end

    assert_nil fresh_values.call.value("context_window_fraction"),
               "no provider row → no window → no fraction"

    conn[:llm_providers].insert(name: "unmeasured-provider", base_url: "http://localhost:9",
                                api_key_ref: nil, model_id: "unmeasured-model",
                                context_window: 1000, max_tokens: 100, reasoning: false)
    conn[:sessions].where(id: session_id).update(model: "unmeasured-model")
    assert_nil fresh_values.call.value("context_window_fraction"),
               "a provider row without a recorded peak still has no fraction"

    conn[:sessions].where(id: session_id).update(context_tokens_peak: 950)
    assert_in_delta 950 / 900r.to_f, fresh_values.call.value("context_window_fraction"), 0.001,
                     "measured: peak 950 over window (1000 − 100) = the fraction"
  end

  # ── P-REREAD: the config is re-read at EVERY boundary ─────────────────

  def test_config_is_reread_at_every_boundary
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2)
    phase_id = complete_phase("descent") # advisory (no modes in process_config)

    first = boundary(phase_id)
    assert_equal :entered, first, "advisory crossing: the boundary continues"
    advisory_alerts = event_types.count { |t| t == "assurance_alert" }

    # The operator edits the config AT PAUSE (the only door, D5): the web
    # line flips to hard. The NEXT boundary re-reads the FULL live config —
    # the same numbers now route.
    phase2 = complete_phase("descent", process_config:
      {"modes" => {"quest.web_call_budget" => "hard"}})
    second = boundary(phase2)

    assert_equal :entered, second
    next_phase = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first
    assert_equal "synthesis", next_phase[:kind],
                 "the re-read config's HARD mode fired the transition row"
    assert_operator event_types.count { |t| t == "quest.stop" }, :>=, 1
    _ = advisory_alerts
  end

  # ── the §8 amendment's runner branch (AC12) ─────────────────────────

  # A fake executor for the branch tests (the branch's own law is the
  # DELEGATION + the verdict mapping; the exchange's internals are the
  # BriefingExecutorTest's and the integration test's subject).
  class FakeExecutor
    attr_reader :served, :exchanged, :session

    def initialize(rows:, error: nil)
      @rows = rows
      @error = error
      @served = 0
      @exchanged = []
    end

    def consume_next!(quest:, session:)
      @served += 1
      @quest = quest
      @session = session
      @rows.shift
    end

    def exchange!(quest:, session:, row:)
      @exchanged << row
      raise @error if @error

      :completed
    end
  end

  def open_operator_session
    phase = conn[:phases].where(quest_id: @quest_id, kind: "decompose", round_no: 1).first ||
            conn[:phases].where(id: conn[:phases].insert(
              user_id: @user_id, quest_id: @quest_id, kind: "decompose",
              round_no: 1, state: "pending"
            )).first
    conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: phase.fetch(:id),
                           mode: "interactive", driver: "operator", model: "test-provider",
                           purpose: "briefing")
  end

  def stub_executor(fake)
    @runner.instance_variable_set(:@briefing_executor, fake)
  end

  def test_open_operator_session_branches_first_and_serves_the_queue
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                    round_no: 1, state: "pending")
    session_id = open_operator_session
    row = {id: "row-1", body: "the operator's turn"}
    fake = FakeExecutor.new(rows: [row])
    stub_executor(fake)

    verdict = @runner.run_next(@quest_id)

    assert_equal :briefing_ran, verdict
    assert_equal 1, fake.exchanged.size
    assert_equal row, fake.exchanged.first
    assert_equal session_id, fake.session.fetch(:id)
    assert_equal 1, conn[:sessions].where(quest_id: @quest_id).count,
                 "the exchange serves the OPERATOR session — no second session"
    _ = phase_id
  end

  def test_open_operator_session_with_nothing_enqueued_holds
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                         round_no: 1, state: "pending")
    open_operator_session
    stub_executor(FakeExecutor.new(rows: []))

    assert_equal :briefing_hold, @runner.run_next(@quest_id)
  end

  def test_engine_error_from_the_exchange_is_loud_and_still_briefing_ran
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                         round_no: 1, state: "pending")
    open_operator_session
    fake = FakeExecutor.new(rows: [{id: "row-1", body: "x"}],
                            error: Kquest::Engine::Error.new("the governor banked the session"))
    stub_executor(fake)

    verdict = @runner.run_next(@quest_id)

    assert_equal :briefing_ran, verdict,
                 "the turn WAS consumed and executed; the engine's own law owned the failure"
    assert_includes @stderr.string, "BRIEFING_EXCHANGE_FAILED:", "never silent"
    assert_includes @stderr.string, "the governor banked the session"
  end

  def test_never_started_decompose_r1_with_no_session_and_no_agenda_awaits
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                    round_no: 1, state: "pending", started_at: nil)

    assert_equal :awaiting_briefing, @runner.run_next(@quest_id)
    assert_empty conn[:sessions].where(quest_id: @quest_id).to_a,
                 "no session launched — the gate honest (the launcher re-spawns on cadence)"
    _ = phase_id
  end

  # The rule, re-cut by I51 (`briefing-pen`, Spec §S1.5/D4): the gate is the
  # DERIVED state (`Queries::BriefingState#awaiting?`), and the release is
  # Finalize — `agenda_staged` stops being the hand-off (it keeps its job in the
  # transition table). The PHASE-SHAPE half of the rule is unchanged: only the
  # unstarted decompose round-1 row is the briefing's phase.
  def test_awaiting_briefing_rule_is_r1_only_and_finalize_gated
    r1_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                 round_no: 1, state: "pending", started_at: nil)
    quest = quest_row

    # never-started decompose ROUND 2 is not the briefing's phase: runs on
    r2_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                 round_no: 2, state: "pending", started_at: nil)
    refute @runner.send(:awaiting_briefing?, conn[:phases].where(id: r2_id).first, quest),
           "round_no == 1 is the rule's own condition"

    # never-STARTED is the rule's other condition: a started pending r1 runs
    conn[:phases].where(id: r1_id).update(started_at: Time.now)
    refute @runner.send(:awaiting_briefing?, conn[:phases].where(id: r1_id).first, quest)

    # A STAGED AGENDA NO LONGER RELEASES THE BUILD: the quest still awaits.
    conn[:phases].where(id: r1_id).update(started_at: nil)
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "agenda bytes", role: "agenda")
    assert @runner.send(:awaiting_briefing?, conn[:phases].where(id: r1_id).first, quest),
           "agenda_staged stops being the hand-off — Finalize is (D4)"

    # FINALIZE releases it: one accepted briefing session, no quests write.
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: r1_id, mode: "interactive", driver: "operator",
                                        model: "test-provider", purpose: "briefing",
                                        started_at: Sequel.lit("now()"))
    # ONE transaction, like the door's: `now()` is the transaction's start, so
    # the two stamps cannot invert (`ck_sessions_finalized`) — this file is
    # non-transactional, where `now()` advances per statement.
    conn.transaction do
      conn[:sessions].where(id: session_id).update(ended_at: Sequel.lit("now()"))
      conn[:sessions].where(id: session_id).update(finalized_at: Sequel.lit("now()"))
    end
    refute @runner.send(:awaiting_briefing?, conn[:phases].where(id: r1_id).first, quest),
           "the terminus releases the pen — the build may start"
    assert_equal quest.fetch(:state), conn[:quests].where(id: @quest_id).get(:state),
                 "and no quests state was written to say so"
  end

  def test_sr02_web_call_counting_includes_agenda_stage_rows
    # The extended predicate at the BOUNDARY (Grounds §4.5/§5.7, PHASE 0
    # note 1): staging-only web spend crosses the quest's web line and fires
    # the SR-02 row — the evasion the extension kills. One web_search + one
    # agenda_stage (ok) vs a 1-call budget, HARD: used=2 > 1.
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(1)
    conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id,
                             session_id: conn[:sessions].insert(
                               user_id: @user_id, quest_id: @quest_id,
                               phase_id: conn[:phases].insert(
                                 user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                 round_no: 9
                               ), mode: "autonomous", driver: "orchestrator",
                               model: "test-model"
                             ), seq: 1, tool: "agenda_stage",
                             args: Sequel.lit("'{}'::jsonb"), result: Sequel.lit("'{}'::jsonb"),
                             ok: true)
    phase_id = complete_phase("descent", process_config:
      {"modes" => {"quest.web_call_budget" => "hard"}})

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    assert_includes @stderr.string, "PROCESS_STOP: SR-02",
                    "the staged fetch counts at the boundary (the extended predicate)"
  end

# The 2026-11-28 overnight law: phase_attempts is the attempt_no one-writer
  # ledger (honestly failed attempts), NEVER the session-mint count. The
  # overnight run paused a healthy quest at 14 mints / 0 honest failures —
  # rollovers, banks, and pre-resume history all mint sessions, and the churn
  # term buried the resume's counter reset.
  def test_phase_attempts_ignores_session_churn
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                    round_no: 1, attempt_no: 1, state: "failed",
                                    started_at: Time.now)
    14.times do
      conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: phase_id,
                             mode: "autonomous", driver: "orchestrator", model: "m",
                             started_at: Time.now, ended_at: Time.now)
    end
    values = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      config: {engine: {}, tools: {}, process: {}, stop_rules: Kquest::Routing::StopRules.rows},
      session_id: nil, watcher: nil
    )
    assert_equal 1, values.value("phase_attempts"),
                 "14 churned sessions with 0 honest failures must not count as attempts"
  end

  # The RUNNING mark (the 2026-11-28 reconciliation fix): phase state was only
  # ever marked at attempt END — a re-launched attempt on a previously-failed
  # row displayed "failed" in every console until the attempt finished. The
  # launch mark flips it running and clears the stale ended_at; the ledger
  # projector publishes phase.state(running) from the same write.
  def test_launching_an_attempt_marks_the_phase_running_and_clears_a_stale_end
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                    round_no: 2, attempt_no: 3, state: "failed",
                                    started_at: Time.now - 600, ended_at: Time.now - 60)
    @runner.send(:mark_phase_running!, conn[:phases].where(id: phase_id).first)

    row = conn[:phases].where(id: phase_id).first
    assert_equal "running", row.fetch(:state),
                 "the launch mark flips the terminal 'failed' to 'running'"
    assert_nil row.fetch(:ended_at), "a re-launched phase is not ended"
  end

  # The 2026-11-29 resume crash: a FAILED attempt carries its boundary parity
  # snapshot (snapshot_parity! writes frontier_open/frontier_mass before the
  # retry_cap boundary), and ck_phases_snapshots_only_after_start forbids a
  # snapshot on a non-terminal row — re-launching that row without clearing
  # the pair blew PG::CheckViolation out of the worker loop, and the wedged
  # quest crash-cycled on every resume. The launch mark clears the pair.
  def test_launching_an_attempt_clears_a_stale_frontier_snapshot_from_a_failed_row
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id,
                                    kind: "frontier-build",
                                    round_no: 1, attempt_no: 1, state: "failed",
                                    started_at: Time.now - 600, ended_at: Time.now - 60,
                                    frontier_open: 8, frontier_mass: 153)
    @runner.send(:mark_phase_running!, conn[:phases].where(id: phase_id).first)

    row = conn[:phases].where(id: phase_id).first
    assert_equal "running", row.fetch(:state),
                 "the launch mark flips the terminal 'failed' to 'running'"
    assert_nil row.fetch(:frontier_open),
               "the stale parity snapshot is cleared on re-launch " \
               "(ck_phases_snapshots_only_after_start)"
    assert_nil row.fetch(:frontier_mass),
               "the snapshot pair clears together (ck_phases_mass_pair)"
    assert_nil row.fetch(:ended_at), "a re-launched phase is not ended"
  end
end
