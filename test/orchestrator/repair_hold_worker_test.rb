# frozen_string_literal: true

require_relative "../test_helper"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/quest_worker"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/worker_registry"
require_relative "../../lib/kquest/orchestrator/launcher"
require_relative "../../lib/kquest/engine/session_supervisor"

# The repair-hold worker + launcher (I06-RS A5): the boot guard generalizes —
# boot is lawful when the quest is `active` OR (paused/stopped AND an open
# operator session exists); everything else still refuses :not_active. The
# repair verdicts LOOP; the worker exits cleanly (finish → unregister) when
# the session ends unresumed. The launcher boots EXACTLY ONE worker for the
# repair-hold shape (the `repair_hold`-named selection seam) and never
# doubles; a plain paused/stopped quest gets NO worker. The launcher's view
# is GLOBAL → the shared test db is swept first (the substrate discipline).
class RepairHoldWorkerTest < Minitest::Test
  # repair_hold_worker — the worker's periodic Reaper#sweep queries beside the engine loop's own queries
  non_transactional! "the worker's periodic Reaper#sweep queries beside the engine loop's own queries"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
  end

  def teardown
    Sync { @registry&.unregister! if @registry.respond_to?(:unregister!) }
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def mint_quest(state:)
    t = OrchestratorFixtures.mint_tenancy(conn, state: state)
    @user_id = t[:user_id]
    t[:quest_id]
  end

  def open_session(quest_id)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: quest_id, kind: "decompose",
                                    round_no: 3, state: "complete", started_at: Time.now,
                                    ended_at: Time.now)
    OrchestratorFixtures.open_operator_session(conn, user_id: @user_id, quest_id: quest_id,
                                               phase_id: phase_id, purpose: "repair")
  end

  def registry(quest_id)
    @registry ||= Kquest::Orchestrator::WorkerRegistry.new(redis: @redis, kind: "quest",
                                                           quest_id: quest_id, prefix: @prefix)
  end

  # A scripted runner (the quest_worker_test pattern): the loop law is the
  # subject, not the runner's internals.
  class ScriptedRunner
    attr_accessor :verdicts

    def initialize(verdicts)
      @verdicts = verdicts
    end

    def run_next(_quest_id)
      v = @verdicts.shift
      raise Minitest::Assertion, "the scripted verdicts ran dry (a LOOP ran away)" if v.nil?

      v
    end
  end

  def scripted_worker(quest_id, runner)
    r = registry(quest_id)
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn, liveness: r)
    Kquest::Orchestrator::QuestWorker.new(conn: conn, quest_id: quest_id, registry: r,
                                          supervisor: supervisor, runner: runner,
                                          watcher: nil, projector: nil,
                                          sleeper: ->(_s) {})
  end

  def live_workers
    Sync { Kquest::Orchestrator::WorkerRegistry.live_workers(@redis, prefix: @prefix) }
  end

  # ── the boot guard generalization ─────────────────────────────────────

  def test_boots_for_a_paused_quest_with_an_open_session_and_loops_on_repair_verdicts
    quest_id = mint_quest(state: "paused")
    open_session(quest_id)
    runner = ScriptedRunner.new(%i[repair_hold repair_ran repair_hold no_work])

    Sync do
      verdict = scripted_worker(quest_id, runner).run

      assert_equal :no_work, verdict,
                   "the loop CONTINUED through repair_hold/repair_ran (never exited on them)"
      assert_empty runner.verdicts, "the three repair verdicts + the exit verdict were consumed"
    end
  end

  def test_boots_for_a_stopped_quest_with_an_open_session
    quest_id = mint_quest(state: "stopped")
    open_session(quest_id)
    runner = ScriptedRunner.new(%i[repair_hold no_work])

    Sync do
      assert_equal :no_work, scripted_worker(quest_id, runner).run
    end
  end

  def test_refuses_plain_paused_and_stopped_without_a_session
    paused = mint_quest(state: "paused")
    stopped = mint_quest(state: "stopped")

    Sync do
      assert_equal :not_active, scripted_worker(paused, ScriptedRunner.new([])).run,
                   "the no-worker-for-plain-paused law stays"
      assert_equal :not_active, scripted_worker(stopped, ScriptedRunner.new([])).run
      assert_empty live_workers, "no registry entry for either refusal"
    end
  end

  def test_exits_cleanly_and_unregisters_when_the_session_ends_unresumed
    quest_id = mint_quest(state: "paused")
    open_session(quest_id)
    runner = ScriptedRunner.new(%i[repair_ran not_active])

    Sync do
      verdict = scripted_worker(quest_id, runner).run

      assert_equal :not_active, verdict,
                   "paused, no open session → :not_active → finish → unregister"
      assert_empty live_workers, "no orphan processes — the registry entry is gone"
    end
  end

  # ── the launcher's repair-hold selection seam ─────────────────────────

  def launcher
    Kquest::Orchestrator::Launcher.new(
      conn: conn,
      registry: Kquest::Orchestrator::WorkerRegistry.new(redis: @redis, kind: "launcher",
                                                         prefix: @prefix),
      spawner: ->(_qid) { @spawned << true; Process.spawn("true") },
      sleeper: ->(_s) {}
    )
  end

  def test_the_launcher_boots_exactly_one_repair_hold_worker_and_never_doubles
    quest_id = mint_quest(state: "paused")
    open_session(quest_id)
    @spawned = []

    Sync do
      l = launcher
      booted = l.tick

      assert_equal [quest_id], booted, "exactly one worker for the repair-hold shape"

      # The booted worker's registry entry is live → the next tick boots
      # NOTHING (the one-worker law; the registry is the truth).
      Kquest::Orchestrator::WorkerRegistry.new(redis: @redis, kind: "quest",
                                               quest_id: quest_id,
                                               prefix: @prefix).register!
      assert_empty l.tick, "the second tick boots NOTHING — never doubles"
      assert_equal 1, @spawned.size
    ensure
      Kquest::Orchestrator::WorkerRegistry.new(redis: @redis, kind: "quest",
                                               quest_id: quest_id, prefix: @prefix).unregister!
    end
  end

  def test_a_plain_paused_quest_gets_no_worker_and_active_selection_is_unchanged
    paused = mint_quest(state: "paused")
    active = mint_quest(state: "active")
    conn[:phases].insert(user_id: @user_id, quest_id: active, kind: "decompose", round_no: 1,
                         state: "pending", started_at: Time.now)
    @spawned = []

    Sync do
      booted = launcher.tick

      assert_equal [active], booted,
                   "the plain paused quest gets NO worker; the active selection is UNCHANGED"
    end
  end

  def test_workers_to_boot_grows_with_the_repair_hold_input
    paused = {id: 1, state: "paused"}
    active = {id: 2, state: "active"}

    booted = Kquest::Orchestrator::Launcher.workers_to_boot(quests: [paused, active],
                                                            live: [], repair_hold: [1])

    assert_equal [paused, active], booted,
                 "the paused quest boots ONLY through the repair_hold input"
    assert_empty Kquest::Orchestrator::Launcher.workers_to_boot(quests: [paused], live: []),
                 "the unchanged law stays pinned: a paused quest not in repair_hold gets " \
                 "NO worker"
  end
end
