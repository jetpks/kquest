# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/ui/console_menus"

# The `remediate` phase kind's machine (I30 `remediate` — ENTRY 2 of the
# suite-remediate-wall plan; I01 DR-32): the REAL PhaseRunner drives the live
# seeded `phase_transitions` — a non-exempt kind's boundary with the three
# zeros red routes THROUGH THE TABLE to a fresh `remediate` round (loud-but-
# routed: the marker, the `quest.stop` publish and the `assurance_alert`
# fire, the quest stays `active`, the refused row stays `complete` with its
# marker); the refused kind rides the mint as `result.resumes_kind` and the
# remediate round's cleared boundary returns to a NEW round of that kind
# (count + 1 — decompose, and the finishers synthesis / verification through
# the same runner path); the cap is four CONSECUTIVE remediate rounds
# (`v_remediate_streak`, quest-local, the seeded row, the code default), the
# fifth refusal falling to the byte-unchanged stop-loud row; the exempt kinds
# never route; a remediate row with no refused kind takes the loud fallback.
# The explore_phase_test chassis: planted history is the sanctioned
# direct-insert pattern, phases carry explicit staggered created_at (under
# the transactional default `now()` is transaction-START time — the streak
# and `latest_phase` read the sequence order). All keyless.
class RemediatePhaseTest < Minitest::Test
  FINISHERS = %w[synthesis verification].freeze
  RESUMABLE = %w[decompose frontier-build descent descent-drain synthesis verification].freeze

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @seq = 0
    @rounds = Hash.new(0)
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

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase, config: read_config, event: event)
  end

  def preview(event: "phase_complete") = @runner.preview_boundary(quest_id: @quest_id, event: event)

  def guard_values(phase_id: nil)
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row,
                                          phase: phase_id && conn[:phases].where(id: phase_id).first,
                                          config: read_config, session_id: nil, watcher: nil)
  end

  def exit_label(dry)
    conn[:phase_transitions].where(ordinal: dry.fetch(:transition).fetch(:ordinal)).first[:phase_kind_exit]
  end

  def stop_line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }

  def result_of(phase_id)
    result = conn[:phases].where(id: phase_id).first[:result]
    (result.is_a?(String) ? JSON.parse(result) : result) || {}
  end

  def phases_in_order = conn[:phases].where(quest_id: @quest_id).order(:created_at, :round_no).to_a

  # ── the planted history (explicit staggered created_at — the I29 law) ──

  def plant(kind, round_no: nil, at: Time.now - 600, result: nil)
    @rounds[kind] += 1 unless round_no
    row = {user_id: @user_id, quest_id: @quest_id, kind: kind,
           round_no: round_no || @rounds[kind], state: "complete",
           started_at: at, ended_at: at + 60, created_at: at}
    row[:result] = Sequel.lit("?::jsonb", JSON.generate(result)) if result
    conn[:phases].insert(**row)
    conn[:phases].where(quest_id: @quest_id, kind: kind, round_no: row[:round_no]).first[:id]
  end

  def plant_remediate(round_no:, at:, resumes: "decompose")
    plant("remediate", round_no: round_no, at: at, result: {"resumes_kind" => resumes})
  end

  # A BARE claim (no terminal, no derivation, no open entry) — the sweep's
  # first zero; bare claims are unreferenced too (no evidence).
  def bare_claim(text: "a bare claim the sweep refuses")
    seq = (@seq += 1)
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    seq
  end

  def lifecycle_notes = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(:occurred_at).select_map(:note)

  def event_types
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h["type"] }
    end
  end

  def event_payloads(type)
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h }
        .select { |h| h["type"] == type }
        .map { |h| JSON.parse(h["data"].to_s.empty? ? "{}" : h["data"]) }
    end
  end

  # ── (i) the route: loud-but-routed, from every refuseable kind ───────

  RESUMABLE.each do |kind|
    define_method("test_a_refused_#{kind}_boundary_routes_to_a_fresh_remediate_round_loud_but_routed") do
      bare_claim
      refused_id = plant(kind, round_no: 2, at: Time.now - 300)
      fresh_runner

      dry = preview(event: "graph_invalid")
      assert_equal "remediate", dry.fetch(:transition).fetch(:to_phase), "the route row wins the event"
      assert_equal "graph-remediate", exit_label(dry)
      assert_equal "three_zeros", dry.fetch(:failing).fetch(:check)

      verdict = boundary(refused_id)

      assert_equal :entered, verdict, "a route, never a stop"
      minted = conn[:phases].where(quest_id: @quest_id, kind: "remediate").to_a
      assert_equal 1, minted.size, "exactly one remediate round"
      assert_equal ["pending", 1], [minted.first[:state], minted.first[:round_no]]
      assert_equal kind, result_of(minted.first[:id])["resumes_kind"], "the refused kind rides the mint"
      assert_equal "active", quest_row[:state], "the quest never stops for a routine hygiene condition"
      assert_empty lifecycle_notes, "no lifecycle row — nothing stopped or paused"
      refused = conn[:phases].where(id: refused_id).first
      assert_equal "complete", refused[:state], "the refused row stays complete"
      marker = result_of(refused_id)["stop"]
      refute_nil marker, "the carried-stop-marker provenance on the refused row"
      assert_equal "graph_invalid", marker["rule_id"]
      assert_equal "graph-remediate", marker["route"]
      assert_equal kind, marker["phase_kind"]
      assert_equal 2, marker["phase_no"]
      refute_nil stop_line, "the loud line"
      assert_match(/\APROCESS_STOP: graph_invalid at phase 2 \(#{kind}\) — the three-zeros sweep refused the boundary \(bare=1 unreferenced=1 dual_arm=0 under_parented=0\) — route: graph-remediate/, stop_line)
      types = event_types
      assert_includes types, "quest.stop", "the alert-class stop event published"
      stop = event_payloads("quest.stop").last
      assert_equal "graph-remediate", stop["route"]
      assert_equal "graph_invalid", stop["rule_id"]
      alerts = event_payloads("assurance_alert").select { |a| a["predicate"] == "boundary_crossing" }
      assert alerts.any? { |a| a["rule_id"] == "graph_invalid" }, "the boundary-crossing signal fires"
      # The console's stop-loud menu keys on the STOPPED state: a routed quest
      # shows no stop-loud menu even with the loud line as its latest note.
      menus = Kquest::Ui::ConsoleMenus.derive(quest: quest_row, latest_note: stop_line, latest_phase: nil,
                                              alert_param: nil, stop_rules: [])
      refute menus.fetch(:menus).any? { |m| m[:id] == "stop-loud" }, "no stop-loud menu while active"
    end
  end

  def test_the_wildcard_lists_and_the_operator_surface_carry_the_kind_without_a_surface_change
    wildcards = Kquest::Orchestrator::PhaseRunner::WILDCARDS
    assert_includes wildcards.fetch("any-phase"), "remediate"
    assert_includes wildcards.fetch("any-work-phase"), "remediate"
    refute_includes wildcards.fetch("any-finisher-phase"), "remediate", "a work phase, never a finisher"
    surface = Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE
    # 25 → 26 (I50 `proposal-unit` §S8.2): `propose` joins the phase surface so
    # a build round can propose; nothing else about this list moves.
    # I66-R16 (base finding P8): `section_review` joins too — the standing
    # verification instrument teaches the call the surface never offered
    # (measured through the REAL driver: "no such tool: section_review").
    assert_equal 27, surface.size, "one name added (propose), the rest byte-unchanged (I66-R16: +section_review)"
    assert_includes surface, "propose"
    assert_includes surface, "section_review"
    %w[evidence_add claim_set edge_add frontier_add frontier_file claim_add node_get status].each do |tool|
      assert_includes surface, tool, "remediate can fix anything with the registered tools"
    end
    assert_equal %w[settle corroborate explore survey], Kquest::Orchestrator::PhaseRunner::ZEROS_EXEMPT_KINDS,
                 "byte-unchanged — remediate is NOT zeros-exempt"
  end

  # ── (ii) the return: a NEW round of the refused kind ─────────────────

  RESUMABLE.each do |kind|
    define_method("test_a_cleared_#{kind}_remediate_boundary_returns_to_a_new_round_of_the_kind") do
      plant(kind, round_no: 1, at: Time.now - 500)
      plant(kind, round_no: 2, at: Time.now - 400)
      remediate_id = plant_remediate(round_no: 1, at: Time.now - 300, resumes: kind)
      fresh_runner

      dry = preview
      assert dry.fetch(:zeros_ok), "the zeros hold"
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase)
      assert_equal "remediated-return", exit_label(dry)

      verdict = boundary(remediate_id)

      assert_equal :entered, verdict
      minted = conn[:phases].where(quest_id: @quest_id, kind: kind).order(Sequel.desc(:round_no)).first
      assert_equal 3, minted[:round_no], "count + 1 — a NEW round of the refused kind"
      assert_equal "pending", minted[:state]
      refute result_of(remediate_id).key?("stop"), "a route is not a stop — no marker on the returning row"
      assert_equal "active", quest_row[:state]
      assert_empty lifecycle_notes
      assert_nil stop_line, "the return is silent"
    end
  end

  def test_the_finisher_twins_return_through_the_real_runner_path_and_their_own_laws_are_unchanged
    # Through the runner, not by planting: synthesis refused → remediate r1 →
    # zeros cleared → synthesis r2; the finisher laws ride the NEW round exactly
    %w[synthesis verification].each do |kind|
      conn[:phases].where(quest_id: @quest_id).delete
      conn[:claims].where(quest_id: @quest_id).delete
      @rounds.clear
      bare_claim
      refused_id = plant(kind, round_no: 1, at: Time.now - 300)
      fresh_runner
      assert_equal :entered, boundary(refused_id)
      remediate = conn[:phases].where(quest_id: @quest_id, kind: "remediate").first
      assert_equal kind, result_of(remediate[:id])["resumes_kind"]
      # the round ran and cleared the zeros (the bare fixture claim is gone —
      # the round's work, simulated; the mint under test is the boundary's)
      conn[:claims].where(quest_id: @quest_id).delete
      conn[:phases].where(id: remediate[:id]).update(state: "complete", started_at: Time.now, ended_at: Time.now)
      fresh_runner
      assert_equal :entered, boundary(remediate[:id])
      new_round = conn[:phases].where(quest_id: @quest_id, kind: kind).order(Sequel.desc(:round_no)).first
      assert_equal 2, new_round[:round_no], "#{kind}: a NEW finisher round"
      contract = Kquest::Orchestrator::PhaseContract.new(
        conn: conn, quest: quest_row, phase: new_round, config: read_config,
        session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                  phase_id: new_round[:id], model: "test-model"}
      )
      assert_equal 128, contract.max_turns, "#{kind}: the finishers ride the 128 turn cap (I31, operator ruling 5)"
      assert_equal :failed, @runner.send(:classify_verdict, :turn_cap, kind: kind),
                   "#{kind}: the I13 finisher classification is unchanged"
      err = assert_raises(Kquest::Engine::Error) do
        @runner.send(:mark_phase!, new_round, state: "complete")
      end
      assert_match(/may not be marked complete without its terminal artifact/, err.message,
                   "#{kind}: the complete guard rides the NEW round unchanged")
    end
  end

  # ── (iii) the cap: four consecutive rounds, then the stop-loud row ───

  def test_four_consecutive_remediate_rounds_then_the_fifth_refusal_stops_loud
    bare_claim
    plant("decompose", round_no: 2, at: Time.now - 600)
    r4 = plant_remediate(round_no: 4, at: Time.now - 200)
    plant_remediate(round_no: 1, at: Time.now - 500)
    plant_remediate(round_no: 2, at: Time.now - 400)
    plant_remediate(round_no: 3, at: Time.now - 300)
    fresh_runner

    assert_equal 4, guard_values.value("v_remediate_streak"), "four trailing remediate rows"
    dry = preview(event: "graph_invalid")
    assert_equal "stopped", dry.fetch(:transition).fetch(:to_phase), "the byte-unchanged stop-loud row"
    assert_equal "stop-loud", exit_label(dry)

    verdict = boundary(r4)

    assert_equal :stopped, verdict
    assert_equal "stopped", quest_row[:state]
    assert_equal 4, conn[:phases].where(quest_id: @quest_id, kind: "remediate").count, "no fifth round"
    lifecycle = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(Sequel.desc(:occurred_at)).first
    assert_equal %w[active stopped], [lifecycle[:from_state], lifecycle[:to_state]]
    assert_match(/PROCESS_STOP: graph_invalid at phase 4 \(remediate\) — .* — route: stop-loud/, lifecycle[:note])
    assert_equal "stop-loud", result_of(r4)["stop"]["route"], "the marker on the refused remediate row"
    assert_match(/route: stop-loud/, stop_line)
  end

  def test_each_refused_remediate_round_mints_the_next_and_carries_the_original_refused_kind
    bare_claim
    plant("decompose", round_no: 2, at: Time.now - 400)
    r1 = plant_remediate(round_no: 1, at: Time.now - 300)
    fresh_runner

    assert_equal :entered, boundary(r1)

    minted = conn[:phases].where(quest_id: @quest_id, kind: "remediate").order(Sequel.desc(:round_no)).first
    assert_equal 2, minted[:round_no], "remediate r2"
    assert_equal "decompose", result_of(minted[:id])["resumes_kind"], "the ORIGINAL refused kind, never remediate"
    assert_equal 2, guard_values.value("v_remediate_streak"), "the chain counts"
    assert_equal "active", quest_row[:state]
  end

  def test_the_streak_is_zero_right_after_a_refused_work_phase_and_resets_after_any_other_kind
    bare_claim
    plant_remediate(round_no: 1, at: Time.now - 400)
    refused_id = plant("decompose", round_no: 3, at: Time.now - 300)
    fresh_runner

    assert_equal 0, guard_values.value("v_remediate_streak"), "the decompose row resets the trailing count"

    assert_equal :entered, boundary(refused_id)

    minted = conn[:phases].where(quest_id: @quest_id, kind: "remediate").order(Sequel.desc(:round_no)).first
    assert_equal 2, minted[:round_no], "remediate r2 — the kind's count + 1, not the streak"
    assert_equal "decompose", result_of(minted[:id])["resumes_kind"]
  end

  def test_the_cap_reads_the_quest_override_then_the_seeded_row_then_the_code_default
    bare_claim
    plant("decompose", round_no: 2, at: Time.now - 600)
    plant_remediate(round_no: 1, at: Time.now - 500)
    r2 = plant_remediate(round_no: 2, at: Time.now - 400)
    fresh_runner

    seeded = conn[:tool_config].where(key: "quest.remediate_max_rounds").first
    refute_nil seeded, "the seeded row"
    assert_equal 4, seeded[:num_value], "operator ruling: 4 consecutive remediate rounds"
    assert_equal 4, guard_values.value("quest.remediate_max_rounds")
    assert_equal 4, Kquest::Orchestrator::GuardValues::REMEDIATE_MAX_ROUNDS_DEFAULT, "the code fallback mirrors the row"
    assert_equal :entered, boundary(r2), "streak 2 < 4 → a third round"
    r3 = conn[:phases].where(quest_id: @quest_id, kind: "remediate").order(Sequel.desc(:round_no)).first
    conn[:phases].where(id: r3[:id]).update(state: "complete", started_at: Time.now, ended_at: Time.now)
    fresh_runner
    assert_equal 3, guard_values.value("v_remediate_streak"), "three consecutive rounds now"

    conn[:tool_config].where(key: "quest.remediate_max_rounds").delete
    fresh_runner
    assert_equal 4, guard_values.value("quest.remediate_max_rounds"), "no row → the code default carries the ruled cap"
    assert_equal "remediate", preview(event: "graph_invalid").fetch(:transition).fetch(:to_phase), "3 < 4 → a fourth round"

    conn[:tool_config].insert(key: "quest.remediate_max_rounds", num_value: 2, text_value: nil,
                              provenance: "remediate_phase_test-minted cap row")
    fresh_runner
    assert_equal 2, guard_values.value("quest.remediate_max_rounds")
    assert_equal "stopped", preview(event: "graph_invalid").fetch(:transition).fetch(:to_phase), "streak 3 ≥ 2 → stop-loud"

    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.remediate_max_rounds" => 4)))
    fresh_runner
    assert_equal 4, guard_values.value("quest.remediate_max_rounds"), "the quest-local override wins over the row (2)"
    assert_equal "remediate", preview(event: "graph_invalid").fetch(:transition).fetch(:to_phase), "3 < 4 → routes again"
  ensure
    conn[:tool_config].where(key: "quest.remediate_max_rounds", provenance: "remediate_phase_test-minted cap row").delete
  end

  # ── (iv) the exempt kinds never route; a kindless remediate row pauses ──

  %w[settle corroborate explore survey].each do |kind|
    define_method("test_an_exempt_#{kind}_boundary_never_routes_to_remediate") do
      bare_claim
      phase_id = plant(kind, round_no: 1, at: Time.now - 100)
      fresh_runner

      dry = preview
      assert_equal 1, dry.fetch(:zeros).fetch(:bare_claims), "the zeros are still COMPUTED and REPORTED"
      assert dry.fetch(:zeros_ok), "…and do not halt an exempt kind"
      refute_equal "three_zeros", dry.fetch(:failing)&.fetch(:check)

      boundary(phase_id)

      assert_empty conn[:phases].where(quest_id: @quest_id, kind: "remediate"), "the sweep never ran — nothing to route"
    end
  end

  def test_a_remediate_row_with_no_refused_kind_takes_the_loud_fallback_pause
    remediate_id = plant("remediate", round_no: 1, at: Time.now - 100) # an operator-minted row: no resumes_kind
    fresh_runner

    dry = preview
    assert dry.fetch(:zeros_ok)
    assert_nil dry.fetch(:transition), "no return row matches a kindless remediate row"
    assert_equal "no_transition", dry.fetch(:failing).fetch(:check)

    assert_equal :paused, boundary(remediate_id), "the loud fallback, unchanged"
    assert_equal "paused", quest_row[:state]
    assert_match(/no transition row matched remediate \/ phase_complete/, lifecycle_notes.last)
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "decompose")
  end

  # ── (v) the work backstops still route from a remediate phase ───────

  def test_the_phase_cap_and_retry_rows_still_route_from_a_remediate_phase
    phase_id = plant("remediate", round_no: 1, at: Time.now - 100)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.max_phases" => 1)))
    fresh_runner
    assert_equal :entered, boundary(phase_id, event: "phase_cap")
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
                                 "SR-01 (any-work-phase phase_cap → synthesis) routes from remediate"
    conn[:phases].where(quest_id: @quest_id, kind: "synthesis").delete

    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("phase.retry_cap" => 0)))
    fresh_runner
    assert_equal :paused, boundary(phase_id, event: "retry_cap_exhausted"),
                 "SR-08 (any-phase retry_cap_exhausted → paused) routes from remediate"
  end

  # ── (vi) the turn-end remediation stays line one for remediate ──────

  def test_the_turn_end_remediation_teaches_a_remediate_session_too
    OrchestratorFixtures.seed_preamble(conn)
    phase_id = plant("remediate", round_no: 1, at: Time.now - 100)
    bare_claim
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first, config: read_config,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id, phase_id: phase_id, model: "test-model"}
    )
    message = contract.terminal_remediation
    refute_nil message, "remediate is NOT zeros-exempt — the in-session teach applies"
    assert_match(/REMEDIATION: the three-zeros sweep is RED/, message)
    assert_match(/remediation 1\/2/, message)
  end
end
