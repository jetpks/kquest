# frozen_string_literal: true

require_relative "../test_helper"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/quest_worker"
require_relative "../../lib/kquest/orchestrator/worker_registry"
require_relative "../../lib/kquest/engine/session_supervisor"

# The worker's EXIT ORDER (the D6b repair — operator ruling 2026-12-02, "b fix
# it"): the heartbeat task is stopped BEFORE the registry key is deleted. The
# old order (the DEL inside the loop, the task stopped afterwards in the
# ensure) let the reactor schedule one more beat between the two — a blind
# `SET … EX` re-creating the key after the exit's DEL — the repair-hold
# registry race (BACKLOG D6b: RepairHoldWorkerTest#test_exits_cleanly… failed
# ~1 run in 10, SERIAL). This rig pins the ORDER with a recording registry and
# a spinning heartbeat (the no-op sleeper), so the old order fails EVERY run
# instead of one run in ten.
class QuestWorkerExitOrderTest < Minitest::Test
  # quest_worker_exit_order — the worker's periodic Reaper#sweep queries beside the engine loop's own queries
  non_transactional! "the worker's periodic Reaper#sweep queries beside the engine loop's own queries"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @events = []
  end

  def teardown
    Sync { @registry&.unregister! if @registry.respond_to?(:unregister!) }
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # Records the registry's write order and, at the unregister, gives any
  # still-living heartbeat every chance to beat (several reactor turns): the
  # old order cannot survive that window, the new order has no heartbeat left.
  class RecordingRegistry
    def initialize(real, events)
      @real = real
      @events = events
    end

    def register!(**kwargs)
      @events << :register
      @real.register!(**kwargs)
    end

    def heartbeat!(**kwargs)
      @events << :heartbeat
      @real.heartbeat!(**kwargs)
    end

    def unregister!
      @events << :unregister
      @real.unregister!
      6.times { sleep 0.005 } # reactor turns — a live, spinning heartbeat beats here (its cadence is the registry's heartbeat_s; the beat is the event, this only yields the reactor)
      @events << :unregister_settled
      nil
    end

    def method_missing(name, ...)
      @real.public_send(name, ...)
    end

    def respond_to_missing?(name, include_private = false)
      @real.respond_to?(name, include_private)
    end
  end

  class ScriptedRunner
    MAX_TURNS = 2_000

    def initialize(verdicts, events)
      @verdicts = verdicts
      @events = events
    end

    def run_next(_quest_id)
      # B1 — a base finding, fixed here by ruling R1 (test-only): the
      # heartbeat is a CHILD task (quest_worker.rb) and only spins when the
      # worker's task yields the reactor; the scripted verdicts never block,
      # so under CPU load the first beat never landed and `beats >= 1` held
      # only when a query happened to block. Yield the reactor until the
      # beat is LOGGED — resume on the next reactor turn — and fail LOUDLY
      # past the bound (never a timing guess).
      turns = 0
      until @events.include?(:heartbeat)
        raise Minitest::Assertion, "the heartbeat never spun (#{turns} reactor turns — the order check's precondition is dead)" if (turns += 1) > MAX_TURNS

        Fiber.scheduler.yield
      end
      v = @verdicts.shift
      raise Minitest::Assertion, "the scripted verdicts ran dry (a LOOP ran away)" if v.nil?

      v
    end
  end

  class RaisingRunner
    def run_next(_quest_id)
      raise "the runner died mid-attempt"
    end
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

  def real_registry(quest_id)
    @registry ||= Kquest::Orchestrator::WorkerRegistry.new(redis: @redis, kind: "quest",
                                                           quest_id: quest_id, prefix: @prefix)
  end

  def worker(quest_id, runner)
    recorded = RecordingRegistry.new(real_registry(quest_id), @events)
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn, liveness: recorded)
    Kquest::Orchestrator::QuestWorker.new(conn: conn, quest_id: quest_id, registry: recorded,
                                          supervisor: supervisor, runner: runner,
                                          watcher: nil, projector: nil,
                                          sleeper: ->(_s) {})
  end

  def live_workers
    Sync { Kquest::Orchestrator::WorkerRegistry.live_workers(@redis, prefix: @prefix) }
  end

  def beats = @events.count(:heartbeat)

  # ── the exit order ────────────────────────────────────────────────────

  def test_the_heartbeat_is_stopped_before_the_registry_key_is_deleted
    quest_id = mint_quest(state: "paused")
    open_session(quest_id)

    Sync do
      assert_equal :not_active, worker(quest_id, ScriptedRunner.new(%i[repair_ran not_active], @events)).run
      assert_operator beats, :>=, 1, "the heartbeat spun during the run (the no-op sleeper)"
      after = @events.drop_while { |e| e != :unregister }
      refute_includes after, :heartbeat, "a heartbeat landed AFTER the unregister began — the D6b resurrection"
      assert_equal %i[unregister unregister_settled], after
      sleep 0.02 # reactor turns (the heartbeat_s cadence is the subject): a late beat would re-create the key here
      refute real_registry(quest_id).live?, "no beat re-created the worker's key after the exit"
      assert_empty live_workers, "no orphan registry entry"
    end
  end

  def test_every_terminal_verdict_leaves_no_registered_worker
    %i[not_active no_work quest_done paused stopped awaiting_briefing].each do |verdict|
      @registry = nil
      @events = [] # per verdict: the order is judged on THIS exit's log alone
      quest_id = mint_quest(state: verdict == :not_active ? "paused" : "active")
      open_session(quest_id) if verdict == :not_active

      Sync do
        runner = ScriptedRunner.new(%i[repair_ran] + [verdict], @events)
        assert_equal verdict, worker(quest_id, runner).run
        after = @events.drop_while { |e| e != :unregister }
        refute_includes after, :heartbeat, "#{verdict}: a heartbeat landed after the unregister began"
        assert_equal %i[unregister unregister_settled], after, "#{verdict}: the exit's log tail"
        sleep 0.01 # reactor turns (the heartbeat_s cadence is the subject): lets a late beat land before the orphan check
        assert_empty live_workers, "#{verdict}: no orphan registry entry"
      end
    end
  end

  def test_an_exception_in_the_loop_still_stops_the_heartbeat
    quest_id = mint_quest(state: "active")

    Sync do
      error = assert_raises(RuntimeError) { worker(quest_id, RaisingRunner.new).run }
      assert_match(/the runner died mid-attempt/, error.message)
      settled = beats
      sleep 0.02 # reactor turns (the heartbeat_s cadence is the subject): a late beat would show here
      assert_equal settled, beats, "the ensure stopped the heartbeat on the exception path"
    end
  end
end
