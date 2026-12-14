# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"

# A CROSSING NEVER PRODUCES A REPORTLESS QUEST (I47 `theta-replaces-mode`;
# BRIEF §6 L14, §4 "What ends a quest"; AC7). The two `budget-done` rows are
# RETIRED: no transition row routes a budget crossing to `quest-done`, and
# `quest-done` keeps exactly one route — `verification / phase_complete /
# verification-terminal`. Driven through the REAL runner, over the CODE
# routing law (`Kquest::Routing::RULES` through `evaluate_boundary`), for
# every kind:
#
#   decompose   → paused (its own checkpoint row: the operator's raise path)
#   settle / corroborate / explore / survey / remediate
#               → synthesis through the any-work-phase row (never reportless)
#   synthesis / verification (finishers) → paused (the half-written report is
#               preserved; the operator raises the budget)
#
# and none of them completes the quest. The map's remainder is NOT a terminus.
class BudgetTerminusTest < Minitest::Test
  BUDGET_GUARD = "web_calls_used > quest.web_call_budget OR tokens_used > quest.token_budget OR " \
                 "spend_used_usd > quest.spend_budget_usd"

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, web_call_budget: 1)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def read_config = @runner.send(:read_config, quest_row)

  def hard_budget!
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("modes" => {"quest.web_call_budget" => "hard"})))
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
  end

  # A completed round of `kind` that has spent past the quest's web budget.
  def crossing(kind)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                                    round_no: 1, attempt_no: 1, state: "complete",
                                    started_at: Time.now - 120, ended_at: Time.now - 60,
                                    created_at: Time.now - 120)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: phase_id,
                                        mode: "autonomous", driver: "orchestrator", model: "test-model")
    2.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                               seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
    phase_id
  end

  def boundary(phase_id)
    @runner.evaluate_boundary(quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
                              config: read_config, event: "budget_exhausted")
  end

  def reset!
    conn[:frontier_entries].where(quest_id: @quest_id).delete
    conn[:claims].where(quest_id: @quest_id).delete
    conn[:tool_calls].where(quest_id: @quest_id).delete
    conn[:sessions].where(quest_id: @quest_id).delete
    conn[:phases].where(quest_id: @quest_id).delete
    conn[:quest_lifecycle_events].where(quest_id: @quest_id).delete
    conn[:quests].where(id: @quest_id).update(state: "active")
  end

  # ── the rows: no crossing reaches quest-done ──────────────────────────

  def test_no_transition_row_routes_a_budget_crossing_to_quest_done
    crossings = Kquest::Routing::RULES.select { |r| r.event == "budget_exhausted" }
    refute_empty crossings
    assert_empty crossings.select { |r| r.to == "quest-done" },
                 "the budget is never a terminus (BRIEF §6 L14)"
    assert_empty Kquest::Routing::RULES.select { |r| r.exit == "budget-done" },
                 "the retired exit label carries no row"
  end

  def test_quest_done_keeps_exactly_one_route
    done = Kquest::Routing::RULES.select { |r| r.to == "quest-done" }
    assert_equal 1, done.size
    assert_equal %w[verification phase_complete verification-terminal],
                 [done[0].from, done[0].event, done[0].exit],
                 "a clean verification is the only way to complete a quest"
  end

  # ── the crossings, driven through the runner ──────────────────────────

  %w[settle corroborate explore survey remediate].each do |kind|
    define_method("test_a_#{kind}_crossing_routes_to_synthesis_and_never_completes") do
      hard_budget!
      phase_id = crossing(kind)

      verdict = boundary(phase_id)

      assert_equal :entered, verdict, "#{kind}: the wildcard routes to the report"
      assert_equal "active", quest_row[:state], "#{kind}: never complete"
      assert_equal ["synthesis"], conn[:phases].where(quest_id: @quest_id, kind: "synthesis")
                                                .select_map(:kind)
      assert_match(/route: route-to-synthesis/,
                   @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }.to_s)
      reset! if kind != self.name.split("_")[2]
    end
  end

  def test_a_decompose_crossing_pauses_at_its_own_checkpoint
    hard_budget!
    phase_id = crossing("decompose")

    assert_equal :paused, boundary(phase_id)
    assert_equal "paused", quest_row[:state], "the build's checkpoint is the operator's raise path"
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "synthesis").to_a,
                 "the build does not route to synthesis — the operator disposes"
    assert_match(/route: pause-and-present/, @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }.to_s)
  end

  %w[synthesis verification].each do |kind|
    define_method("test_a_#{kind}_finisher_crossing_pauses_and_preserves_the_work") do
      hard_budget!
      phase_id = crossing(kind)

      # I66 continuous-acceptance §G6 re-aim (R4/R12 — the crossing split):
      # no standing version → the crossing routes to the bind round (row 106);
      # once the bind stands, the LANDED pause row fires (107, byte-identical).
      assert_equal :entered, boundary(phase_id), "#{kind}: the crossing binds first (R4)"
      bind = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:id)).first
      assert_equal "synthesis", bind[:kind]
      session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                          phase_id: bind[:id], mode: "autonomous",
                                          driver: "orchestrator", model: "m")
      handle = IdentityFixtures.handle(:report)
      conn[:report_versions].insert(
        id: handle || SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
        version_seq: 1, standing: true, synthesis_phase_id: bind[:id],
        synthesis_phase_kind: "synthesis", created_session_id: session_id, model: "m",
        body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id, report_handle: handle, version_seq: 1),
        body_sha256: Digest::SHA256.hexdigest("the terminus crossing's bound middle"),
        quest_fingerprint: Digest::SHA256.hexdigest("the terminus crossing's graph"),
        bound_at: Time.now, binding_pass: "terminus-crossing"
      )
      conn[:phases].where(id: bind[:id]).update(state: "complete", started_at: Time.now - 5,
                                                ended_at: Time.now - 1)

      assert_equal :paused, boundary(bind[:id]), "#{kind}: a half-written report is preserved"
      assert_equal "paused", quest_row[:state]
      refute_equal "complete", quest_row[:state]
    end
  end

  # ── `done (budget)` is not reachable by any crossing at any θ ─────────

  def test_no_theta_and_no_stop_can_complete_a_quest_on_a_crossing
    hard_budget!
    Kquest::Queries::Theta::THETAS.each do |theta|
      Kquest::Queries::Theta::STOPS.each do |stop|
        reset!
        conn[:quests].where(id: @quest_id).update(theta: theta, stop: stop)
        phase_id = crossing("explore")
        verdict = boundary(phase_id)
        refute_equal :quest_done, verdict, "#{theta}/#{stop}: a crossing is never a completion"
        refute_equal "complete", quest_row[:state], "#{theta}/#{stop}"
      end
    end
  end

  def test_the_blue_line_is_loud_and_names_the_row_that_fired
    hard_budget!
    crossing("settle")
    boundary(conn[:phases].where(quest_id: @quest_id, kind: "settle").first[:id])
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line
    assert_match(/route: route-to-synthesis$/, line)
    refute_match(/no transition row matched/, line, "a declared row fired")
  end
end

Minitest.after_run { puts "BUDGET_TERMINUS_OK" }
