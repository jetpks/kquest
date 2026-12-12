# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/orchestrator/briefing_contract"
require_relative "../../lib/kquest/orchestrator/repair_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# The context wall's law (I31 `turn-cap-and-wall` — ENTRY 3 of the
# suite-remediate-wall plan; I04 DR-14): on a WORK phase the hard wall
# ENDS the session at the turn boundary and the boundary ROUTES — the round
# is `complete` (the turn cap's own classification), `result` records the
# wall as provenance, NO pause, and the transition table decides (loop,
# hand-off, or graph_invalid → remediate — I01 DR-32's kind included); on a
# FINISHER (synthesis, verification) the wall keeps pause-and-present
# byte-identically. The SR-16 stop-rule sweep — the wall's boundary half —
# is kind-conditional the same way: reported and signaled on a work phase,
# routed (`transcript_ceiling → paused`) on a finisher. The turn cap itself
# is a backstop at 128 for every kind. The REAL PhaseRunner drives the CODE
# routing law: the verdict's source is a drive_session seam-double
# returning the RAW loop verdict with the driver's hard-band note (the
# shape test/engine/loop_driver_test.rb pins on the real driver); the
# classification, the completion write, the provenance write and the
# boundary are always the real methods. The explore_phase_test chassis:
# planted history is the sanctioned direct-insert pattern, phases carry
# explicit staggered created_at (under the transactional default `now()` is
# transaction-START time — `latest_phase` reads the sequence order). All
# keyless; runs under the transactional default.
class ContextWallTest < Minitest::Test
  WORK_KINDS = %w[decompose frontier-build descent descent-drain settle corroborate explore survey remediate].freeze
  FINISHERS = %w[synthesis verification].freeze
  PAUSE_NOTE = "the session ended at the engine's turn boundary (ceiling_ended) — " \
               "the quest is paused for the operator (pause-and-present)"
  # The driver's hard-band note (LoopDriver#boundary_checks! — the record the
  # runner writes to the work phase's result verbatim): the measured tokens,
  # the usable window, the percent, the ceiling menu record.
  WALL = {ceiling: "hard", context_tokens: 950, window_tokens: 900, percent: 106,
          menu: {ceiling: "hard", context_tokens: 950, window_tokens: 900,
                 options: ["A swap-at-the-wall", "B compact-and-continue"],
                 rule: "DR-06: the RUNTIME OPERATOR DECIDES — never truncate a live context mid-flight"}}.freeze

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    # The provider every session rides (resolve_provider falls back to the
    # first row): a 1000-token window with 100 reserved → 900 usable, so a
    # session peak of 950 is the hard band and crosses SR-16 at the boundary.
    conn[:llm_providers].insert(name: "wall-rig-provider", base_url: "http://localhost:9",
                                api_key_ref: nil, model_id: "wall-rig-model",
                                context_window: 1000, max_tokens: 100, reasoning: false)
    @drive_calls = []
    fresh_runner
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end

  def read_config = @runner.send(:read_config, quest_row)

  def result_of(phase_id)
    result = conn[:phases].where(id: phase_id).first[:result]
    (result.is_a?(String) ? JSON.parse(result) : result) || {}
  end

  def phase_row(phase_id) = conn[:phases].where(id: phase_id).first

  def lifecycle_notes = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(:occurred_at).select_map(:note)

  def stop_line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }

  def event_payloads(type)
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h }
        .select { |h| h["type"] == type }
        .map { |h| JSON.parse(h["data"].to_s.empty? ? "{}" : h["data"]) }
    end
  end

  # ── the planted history (explicit staggered created_at — the I29 law) ──

  def plant(kind, round_no:, state: "complete", result: nil, at: Time.now - 600)
    row = {user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round_no,
           attempt_no: 1, state: state, created_at: at}
    if state == "complete"
      row.merge!(started_at: at, ended_at: at + 60)
    end
    row[:result] = Sequel.lit("?::jsonb", JSON.generate(result)) if result
    conn[:phases].insert(**row)
    conn[:phases].where(quest_id: @quest_id, kind: kind, round_no: round_no).first[:id]
  end

  # A BARE claim (no terminal, no derivation, no open entry) — the sweep's
  # first zero; bare claims are unreferenced too (no evidence). Returns the
  # claim row's id.
  def bare_claim(text: "a bare claim the sweep refuses")
    seq = conn[:claims].where(quest_id: @quest_id).count + 1
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first[:id]
  end

  # The verdict source: a singleton-method double on the runner instance for
  # drive_session, returning the RAW loop verdict WITH the driver's hard-band
  # note — and recording what the real driver would have recorded before it
  # returned :ceiling_ended (the session's observed peak — SR-16's measure at
  # the boundary). The law the runner stated to the driver (`pause_at_ceiling:`,
  # the caller's one statement of it) is captured for the assertions.
  def script_wall(peak: 950)
    wall = WALL.merge(context_tokens: peak)
    # define_singleton_method rebinds self to the runner — the rig is
    # captured lexically.
    calls = @drive_calls
    c = conn
    @runner.define_singleton_method(:drive_session) do |session:, **kwargs|
      calls << [kwargs[:pause_at_ceiling], session[:phase_id]]
      c[:sessions].where(id: session[:id]).update(context_tokens_peak: peak)
      [nil, :ceiling_ended, [wall]]
    end
  end

  def session_of(phase_id) = conn[:sessions].where(phase_id: phase_id).order(:started_at).last

  def assert_wall_provenance(phase_id)
    record = result_of(phase_id)
    assert_equal JSON.parse(JSON.generate(WALL.merge(context_tokens: 950))), record["ceiling"],
                 "result.ceiling is the driver's hard-band note VERBATIM (tokens, window, percent, the menu record)"
    assert_match(/\Athe session ended at the context wall \(ceiling_ended\) — 950 of 900 usable tokens \(106%\) at the turn boundary — the round is complete and the boundary routes \(end-and-route; the quest is not paused\)\z/,
                 record["note"], "result.note names the wall and the law")
  end

  # ── (i) the wall on a WORK phase: complete + provenance, the boundary routes ──

  def test_the_wall_on_decompose_completes_the_round_and_the_boundary_routes_to_remediate
    # The kg quest's shape (the measured grounds): a decompose round the cap
    # once cut mid-anchoring leaves a bare claim; the wall now ends the
    # session, the round completes, and the zeros-refused boundary routes
    # THROUGH THE TABLE to a fresh remediate round — the quest never pauses.
    bare_claim
    refused_id = plant("decompose", round_no: 2, state: "pending", at: Time.now - 300)
    script_wall

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict, "a route, never a pause"
    assert_equal [[false, refused_id]], @drive_calls, "the runner stated end-and-route to the driver for the work phase"
    refused = phase_row(refused_id)
    assert_equal "complete", refused[:state], "the wall is the turn cap's own classification — COMPLETE"
    assert_equal 1, refused[:attempt_no], "a completed round burns no attempt"
    refute_nil refused[:ended_at]
    assert_wall_provenance(refused_id)
    marker = result_of(refused_id)["stop"]
    refute_nil marker, "the loud-but-routed marker on the completed row"
    assert_equal "graph_invalid", marker["rule_id"]
    assert_equal "graph-remediate", marker["route"]
    assert_equal 2, marker["phase_no"]
    remediate = conn[:phases].where(quest_id: @quest_id, kind: "remediate").to_a
    assert_equal 1, remediate.size, "exactly one remediate round"
    assert_equal ["pending", 1], [remediate.first[:state], remediate.first[:round_no]]
    assert_equal "decompose", result_of(remediate.first[:id])["resumes_kind"], "the refused kind rides the mint"
    assert_equal "active", quest_row[:state], "NO pause — the quest stays active"
    assert_empty lifecycle_notes, "no lifecycle row — nothing stopped or paused"
    refute_nil session_of(refused_id)[:ended_at], "the session is banked at the boundary"
    assert_equal 950, session_of(refused_id)[:context_tokens_peak], "the observed peak (SR-16's measure) is over the window"
    assert_match(/\APROCESS_STOP: graph_invalid at phase 2 \(decompose\) — the three-zeros sweep refused the boundary \(bare=1 unreferenced=1 dual_arm=0 under_parented=0\) — /,
                 stop_line, "the loud line is the boundary's own route, never a wall pause")
    assert_match(/ — graph-remediate: the three-zeros sweep refused the boundary and the remediate streak is under the cap: .* — route: graph-remediate/,
                 stop_line, "the fired rule's own name+sentence rides between the zeros and the route")
    sr16_stops = event_payloads("quest.stop").select { |s| s["rule_id"] == "SR-16" }
    assert_empty sr16_stops, "SR-16 never routes on a work phase — no wall stop event"
    assert_equal "wall-rig-model", session_of(refused_id)[:model], "the rig's provider (a 900-token usable window)"
  end

  def test_the_wall_on_settle_loops_to_the_next_round_when_work_is_owed
    # The LOOP: settle is zeros-exempt; one filed need keeps the queue owed
    # (v_settle_queue = 1) and the boundary's settle-repeat row mints r2.
    claim_id = bare_claim(text: "the need's claim")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                           title: "the chapter", state: "active", source: "test")
    chapter_id = conn[:chapters].where(quest_id: @quest_id, position: 1).first[:id]
    first_id = plant("settle", round_no: 1, state: "pending", at: Time.now - 300)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: "an owed question", uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: first_id, chapter_id: chapter_id, chapter_set_by: "operator")
    script_wall

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict
    assert_equal "complete", phase_row(first_id)[:state]
    assert_wall_provenance(first_id)
    next_round = conn[:phases].where(quest_id: @quest_id, kind: "settle", state: "pending").first
    refute_nil next_round, "settle-repeat minted the next round"
    assert_equal 2, next_round[:round_no], "a fresh round cold-boots a fresh context"
    assert_equal "active", quest_row[:state]
    assert_empty lifecycle_notes
  end

  def test_the_wall_on_settle_hands_off_when_the_queue_is_empty
    # The HAND-OFF: nothing owed → the queue-drained-exit row hands off to synthesis.
    first_id = plant("settle", round_no: 1, state: "pending", at: Time.now - 300)
    script_wall

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict
    assert_equal "complete", phase_row(first_id)[:state]
    assert_wall_provenance(first_id)
    minted = conn[:phases].where(quest_id: @quest_id, kind: "synthesis", state: "pending").first
    refute_nil minted, "queue-drained-exit: the report is owed"
    assert_equal "active", quest_row[:state]
    assert_empty lifecycle_notes
    # The zeros held, so the boundary's stop-rule sweep RAN: SR-16 is crossed
    # (the session's peak is over the window) and — on a work phase — REPORTED
    # through the boundary-crossing signal, never routed.
    assert event_payloads("assurance_alert").any? { |a| a["rule_id"] == "SR-16" && a["mode"] == "advisory" },
           "the SR-16 crossing signals — the backstop that once paused here is reported, not routed"
    assert_empty event_payloads("quest.stop").select { |s| s["rule_id"] == "SR-16" }, "no wall stop event"
  end

  def test_the_wall_on_a_remediate_round_returns_to_the_refused_kind_and_keeps_its_record
    # remediate IS a work phase (I01 DR-32 — it rides both work lists): the
    # wall completes the round and the boundary's return row mints a NEW
    # decompose round (count + 1 over the two history rows); the mint's
    # `resumes_kind` survives the provenance write (every writer of
    # phases.result merges).
    plant("decompose", round_no: 1, at: Time.now - 500)
    plant("decompose", round_no: 2, at: Time.now - 400)
    remediate_id = plant("remediate", round_no: 1, state: "pending", at: Time.now - 300,
                         result: {"resumes_kind" => "decompose"})
    script_wall

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict
    assert_equal "complete", phase_row(remediate_id)[:state]
    record = result_of(remediate_id)
    assert_equal "decompose", record["resumes_kind"], "the mint's key survives the wall's write"
    assert_equal JSON.parse(JSON.generate(WALL.merge(context_tokens: 950))), record["ceiling"]
    assert_includes record["note"], "the round is complete and the boundary routes"
    returned = conn[:phases].where(quest_id: @quest_id, kind: "decompose").order(Sequel.desc(:round_no)).first
    assert_equal [3, "pending"], [returned[:round_no], returned[:state]], "count + 1 — a NEW round of the refused kind"
    assert_equal "active", quest_row[:state]
    assert_empty lifecycle_notes
    assert_nil stop_line, "the return is silent"
  end

  # ── (ii) the wall on a FINISHER: pause-and-present, byte-identically ──

  def test_the_wall_on_a_finisher_keeps_pause_and_present
    # The runner states the FINISHER law to the driver (pause_at_ceiling:
    # true — the driver's own DR-06 menu record + pause are the engine's,
    # pinned on the real driver by test_FM02_the_hard_wall_ends_with_a_real_
    # pause_not_a_churn_loop); the runner's arm writes the failed row with the
    # landed pause-and-present note and never a completion.
    %w[synthesis verification].each_with_index do |kind, index|
      @drive_calls.clear
      phase_id = plant(kind, round_no: 1, state: "pending", at: Time.now - 300 + index)
      fresh_runner
      script_wall

      verdict = @runner.run_next(@quest_id)

      assert_equal :paused, verdict, "#{kind}: the ledgered pause is the outcome"
      assert_equal [[true, phase_id]], @drive_calls, "#{kind}: the runner stated pause-and-present to the driver"
      row = phase_row(phase_id)
      assert_equal "failed", row[:state], "#{kind}: the attempt is FAILED, never complete"
      assert_equal 1, row[:attempt_no], "#{kind}: the pause arm burns no attempt"
      assert_equal PAUSE_NOTE, result_of(phase_id)["note"], "#{kind}: the landed note, byte-identical"
      refute result_of(phase_id).key?("ceiling"),
             "#{kind}: the runner writes NO provenance record — the DR-06 menu record is the driver's own write"
      refute_includes @stderr.string, "PROCESS_STOP:", "#{kind}: the pause is the engine's ledgered pause, not a boundary stop"
    end
  end

  def test_the_wall_on_verification_never_runs_the_machinery
    phase_id = plant("verification", round_no: 1, state: "pending", at: Time.now - 300)
    script_wall

    verdict = @runner.run_next(@quest_id)

    assert_equal :paused, verdict
    assert_equal "failed", phase_row(phase_id)[:state]
    refute result_of(phase_id).key?("verification"), "the machinery NEVER ran — no verification key landed"
    assert_equal PAUSE_NOTE, result_of(phase_id)["note"]
  end

  # ── (iii) the classifier table, through the real method ─────────────

  def test_the_classifier_maps_the_wall_by_phase_kind
    WORK_KINDS.each do |kind|
      assert_equal :completed, @runner.send(:classify_verdict, :ceiling_ended, kind: kind),
                   "classify_verdict(:ceiling_ended, kind: #{kind.inspect}) — end-and-route"
    end
    FINISHERS.each do |kind|
      assert_equal :ceiling_ended, @runner.send(:classify_verdict, :ceiling_ended, kind: kind),
                   "classify_verdict(:ceiling_ended, kind: #{kind.inspect}) — pause-and-present"
      assert_equal :failed, @runner.send(:classify_verdict, :turn_cap, kind: kind),
                   "the I13 finisher cap classification is unchanged"
    end
    assert_equal :completed, @runner.send(:classify_verdict, :turn_cap, kind: "decompose"), "the E-zero-delta law"
    assert_equal :completed, @runner.send(:classify_verdict, :terminal, kind: "synthesis")
    assert_equal :budget_paused, @runner.send(:classify_verdict, :budget_paused, kind: "synthesis")
    assert_equal :paused, @runner.send(:classify_verdict, :paused, kind: "decompose")
    assert_equal :completed, @runner.send(:classify_verdict, :tools_ran, kind: "remediate")
    # The work kinds ARE the wildcard's own vocabulary — never a second list.
    work = Kquest::Routing::WILDCARDS.fetch("any-work-phase")
    assert_equal work, WORK_KINDS, "the test's work list is the code's any-work-phase expansion (remediate included)"
    assert_equal FINISHERS, Kquest::Routing::WILDCARDS.fetch("any-finisher-phase")
    assert_equal true, @runner.send(:wall_pauses?, nil), "a phase-less boundary keeps the landed route"
  end

  # ── (iv) SR-16's boundary half: reported on a work phase, routed on a finisher ──

  # I57: an owed question whose claim reads zeros-clean at a DECOMPOSE
  # boundary — anchored and typed-terminal (the walker's §S3.1 constraint).
  def file_owed_need(phase_id:)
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
    chapter_id = conn[:chapters].where(quest_id: @quest_id, position: 1).get(:id)
    chapter_id ||= conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                          title: "the wall rig's chapter", state: "active",
                                          source: "test")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: cid,
                                   need: "an owed question ##{cid[-8..]}", uncertainty: 3,
                                   relevance: 3, state: "open", spawned_by_phase_id: phase_id,
                                   chapter_id: chapter_id, chapter_set_by: "operator")
    cid
  end

  def a_session_over_the_band(phase_id, peak: 950)
    conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: phase_id,
                           mode: "autonomous", driver: "orchestrator", model: "wall-rig-model",
                           context_tokens_peak: peak)
  end

  def test_the_boundary_reports_sr16_on_a_work_phase_and_never_routes_it
    phase_id = plant("decompose", round_no: 1)
    # I57: the decompose θ hand-off carries `v_settle_queue > 0` — the owed
    # plant (zeros-clean: anchored, typed-terminal) is what keeps the hand-off
    # the matched row and the minted round a settle round
    file_owed_need(phase_id: phase_id)
    session_id = a_session_over_the_band(phase_id)
    fresh_runner

    dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete", session_id: session_id)
    sr16 = dry[:crossed_rules].find { |c| c[:rule_id] == "SR-16" }
    refute_nil sr16, "SR-16 IS crossed (the session ended over the band)"
    assert_in_delta 950 / 900r.to_f, sr16[:value], 0.001, "the fraction is the session's peak over the usable window"
    assert_equal false, sr16[:routeable], "reported, never routed, on a work phase"
    assert_nil sr16[:event]
    assert_nil dry[:firing_rule], "the wall already ended the session — no rule fires at this boundary"
    assert_equal :green, dry[:verdict]
    assert_equal "settle", dry[:transition][:to_phase], "the phase_complete row decides (the report hand-off)"

    verdict = @runner.evaluate_boundary(quest: quest_row, phase: phase_row(phase_id), config: read_config,
                                        event: "phase_complete", session_id: session_id)

    assert_equal :entered, verdict, "the boundary evaluates normally — the quest does not pause"
    assert_equal "active", quest_row[:state]
    assert_equal "pending", conn[:phases].where(quest_id: @quest_id, kind: "settle").first[:state]
    assert_empty lifecycle_notes
    assert_nil stop_line, "no PROCESS_STOP — the crossing signaled, nothing stopped"
    alerts = event_payloads("assurance_alert").select { |a| a["rule_id"] == "SR-16" }
    assert_equal 1, alerts.size, "the advisory boundary-crossing signal fires once"
    assert_equal "advisory", alerts.first["mode"]
  end

  def test_the_boundary_routes_sr16_on_a_finisher_to_the_landed_pause
    phase_id = plant("synthesis", round_no: 1)
    session_id = a_session_over_the_band(phase_id)
    fresh_runner

    dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete", session_id: session_id)
    assert_equal "SR-16", dry[:firing_rule][:rule_id], "routeable on a finisher — exactly as before"
    assert_equal "transcript_ceiling", dry[:firing_rule][:event]

    verdict = @runner.evaluate_boundary(quest: quest_row, phase: phase_row(phase_id), config: read_config,
                                        event: "phase_complete", session_id: session_id)

    assert_equal :paused, verdict
    assert_equal "paused", quest_row[:state]
    lifecycle = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(Sequel.desc(:occurred_at)).first
    assert_equal %w[active paused], [lifecycle[:from_state], lifecycle[:to_state]]
    assert_match(/\APROCESS_STOP: SR-16 at phase 1 \(synthesis\) — SR-16 crossed llm_providers\.ceiling_hard_tokens: .* — route: pause-and-present/, stop_line)
    assert_equal "SR-16", result_of(phase_id)["stop"]["rule_id"], "the marker on the finisher's row"
    assert_equal "pause-and-present", result_of(phase_id)["stop"]["route"]
    row = Kquest::Routing::RULES.find { |r| r.event == "transcript_ceiling" }
    assert_equal %w[any-phase paused pause-and-present], [row.from, row.to, row.exit],
                 "the byte-unchanged transition row owns the finisher's route"
  end

  def test_an_unmeasured_or_under_band_session_crosses_nothing_at_a_work_boundary
    phase_id = plant("settle", round_no: 1)
    under = a_session_over_the_band(phase_id, peak: 800)
    fresh_runner

    dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete", session_id: under)
    assert dry[:crossed_rules].none? { |c| c[:rule_id] == "SR-16" }, "800 of 900 is under the band"

    none = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete", session_id: nil)
    assert none[:crossed_rules].none? { |c| c[:rule_id] == "SR-16" }, "no session → no fraction → no crossing (DR-07 honesty)"
  end

  def test_the_phase_less_boundary_keeps_the_landed_routeability_and_crosses_nothing
    # A quest with no phases row (the briefing-init state): the boundary reader
    # runs phase-less, there is no session and so no fraction (DR-07 honesty) —
    # and the sweep's law for that boundary is the landed one (routeable, so
    # nothing changes there). One predicate: the nil phase keeps the route.
    assert_empty conn[:phases].where(quest_id: @quest_id).to_a
    fresh_runner

    dry = @runner.preview_boundary(quest_id: @quest_id)

    assert dry[:crossed_rules].none? { |c| c[:rule_id] == "SR-16" }, "no session → no fraction → no crossing"
    assert_nil dry[:firing_rule]
    assert_equal true, @runner.send(:wall_pauses?, nil), "phase-less: the landed routeability (never a work phase)"
  end

  # ── (v) the turn cap: a backstop at 128 for every kind ───────────────

  def test_the_turn_cap_default_is_128_for_every_kind_and_the_override_keeps_its_shape
    assert_equal 128, Kquest::Orchestrator::PhaseContract::DEFAULT_MAX_TURNS,
                 "operator ruling 2026-12-05: \"we should raise the turn cap to 128 as well\" / \"finishers cap riding to 128 yes\""
    # The contract reads no kind for its cap — ONE contract over a planted
    # phase IS every kind's contract (the finishers ride by construction).
    phase_id = plant("synthesis", round_no: 1)
    phase = phase_row(phase_id)
    session = {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
               phase_id: phase_id, model: "wall-rig-model"}
    contract = Kquest::Orchestrator::PhaseContract.new(conn: conn, quest: quest_row, phase: phase,
                                                       session: session, config: read_config)
    assert_equal 128, contract.max_turns, "the default — no phase.max_turns on the quest"
    override = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: phase, session: session,
      config: read_config.merge(process: read_config.fetch(:process).merge("phase.max_turns" => 12))
    )
    assert_equal 12, override.max_turns, "the quest-local phase.max_turns override keeps its shape"
  end

  def test_the_interactive_briefing_and_repair_caps_stay_at_64
    # I04 DR-14 decision 1's scope boundary (the driver's PHASE 0 ruling,
    # 2026-12-05): the cap law covers the AUTONOMOUS phase kinds; the
    # operator's interactive briefing and repair exchanges are not phase
    # kinds — a wall there is pause-and-present with the operator present.
    # The negative is pinned: ONE constant each rides if the operator asks.
    assert_equal 64, Kquest::Orchestrator::BriefingContract::DEFAULT_MAX_TURNS,
                 "the briefing exchange's cap is outside this entry's law"
    assert_equal 64, Kquest::Orchestrator::RepairContract::DEFAULT_MAX_TURNS,
                 "RepairContract inherits the briefing shape — untouched"
    refute_equal Kquest::Orchestrator::PhaseContract::DEFAULT_MAX_TURNS,
                 Kquest::Orchestrator::BriefingContract::DEFAULT_MAX_TURNS,
                 "two constants, two laws — never conflated"
  end
end
