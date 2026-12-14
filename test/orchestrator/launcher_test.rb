# frozen_string_literal: true

require_relative "../test_helper"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/worker_registry"
require_relative "../../lib/kquest/orchestrator/launcher"

# The launcher (I08 DR-08 ruling A): EXACTLY ONE worker process per ACTIVE
# quest — the decision is a pure function (`workers_to_boot`), the loop is
# tick-testable with the injected spawner/sleeper seams (the RetryGovernor
# sleeper pattern), and the reaper pass drops exited children.
class LauncherTest < Minitest::Test
  def setup
    # The launcher's view is GLOBAL (it boots for every active quest), so the
    # test sweeps the shared test db first (the substrate action tests'
    # setup_db discipline) — the assertions stay about THIS test's quests.
    OrchestratorFixtures.sweep_all(conn)
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @quests = 3.times.map do |i|
      OrchestratorFixtures.mint_quest(conn, user_id: @user_id ||= mint_user,
                                      topic: "launcher quest #{i}",
                                      state: i.zero? ? "paused" : "active")
    end
    # The ACTIVE quests have work (a started phase — past the briefing
    # boundary); the paused one stays bare. Under the no-work law a bare
    # ACTIVE quest gets no worker either (it would exit :awaiting_briefing
    # in milliseconds — the boot/exit churn the 2026-11-28 fix retired).
    @quests.drop(1).each do |qid|
      conn[:phases].insert(user_id: @user_id, quest_id: qid, kind: "decompose",
                            round_no: 1, attempt_no: 1, state: "pending",
                            started_at: Time.now)
    end
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def mint_user
    @user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                   github_uid: SecureRandom.uuid,
                                   username: "u#{SecureRandom.hex(6)}",
                                   name: "Kquest::Orchestrator::Launcher Fixture", created_at: Time.now)
  end

  def quest_rows = conn[:quests].where(id: @quests).order(:created_at).select(:id, :state).to_a

  def test_launcher_boots_exactly_one_worker_per_active_quest
    booted = Kquest::Orchestrator::Launcher.workers_to_boot(quests: quest_rows, live: [])
    assert_equal 2, booted.size, "the paused quest gets NO worker; the two active do"

    # One live worker per active quest already → nothing to boot.
    live = quest_rows.select { |q| q[:state] == "active" }.map do |q|
      {value: {"quest_id" => q[:id].to_s, "kind" => "quest"}}
    end
    assert_empty Kquest::Orchestrator::Launcher.workers_to_boot(quests: quest_rows, live: live),
                 "a live worker per active quest is exactly one — nothing more to boot"
  end

  def test_launcher_tick_boots_missing_and_never_doubles
    spawned = []
    launcher_reg = Kquest::Orchestrator::WorkerRegistry.new(
      redis: @redis, kind: "launcher", prefix: @prefix
    )
    Sync do
      launcher_reg.register!
      launcher = Kquest::Orchestrator::Launcher.new(
        conn: conn, registry: launcher_reg,
        spawner: ->(quest_id) { spawned << quest_id; Process.spawn("sleep", "30") },
        sleeper: ->(_s) {}
      )
      first = launcher.tick
      assert_equal 2, first.size, "one worker per active quest on the first tick"
      assert_equal spawned.size, spawned.uniq.size, "exactly one worker per quest"

      # The booted workers register themselves (the child's first act): once
      # their entries are live, the tick boots NOTHING — the registry is the
      # truth, never a pidfile guess.
      quest_rows.select { |q| q[:state] == "active" }.each do |q|
        Kquest::Orchestrator::WorkerRegistry.new(
          redis: @redis, kind: "quest", quest_id: q[:id], prefix: @prefix
        ).register!
      end
      assert_empty launcher.tick, "the second tick boots NOTHING — the workers are live"
      assert_equal 2, spawned.size
    end
  ensure
    Sync { launcher_reg&.unregister! }
  end

  def test_launcher_reaps_exited_children_and_keeps_the_one_worker_law
    boots = 0
    registry = Kquest::Orchestrator::WorkerRegistry.new(
      redis: @redis, kind: "launcher", prefix: @prefix
    )
    Sync do
      registry.register!
      launcher = Kquest::Orchestrator::Launcher.new(
        conn: conn, registry: registry,
        spawner: ->(_quest_id) {
          boots += 1
          Process.spawn("true") # a child that exits immediately
        },
        sleeper: ->(_s) {}
      )
      launcher.tick
      5.times { launcher.tick }
      # The fake children exit immediately and register nothing, so the
      # launcher's registry-verified view keeps finding the active quests
      # unheld: it reaps each exited child and re-boots — the honest loop
      # (a crashed worker is rebooted while its quest is active; a crashed
      # worker's registry key expires with it).
      assert_operator boots, :>=, 2, "exited children are reaped and re-booted"
    end
  ensure
    Sync { registry&.unregister! }
  end
  # THE NO-WORK LAW, RE-CUT BY I51 (Spec §S1.7, D4): a quest has work when the
  # BUILD may run (`BriefingState`'s `finalized?` or `build_begun?` — the RELEASE
  # gate is Finalize, so a staged agenda no longer hands the build off) OR a live
  # CONVERSATION is waiting to be served (an open `briefing`/`repair` session —
  # purpose-scoped: an inert `operator_write` session has no turn to serve). Bare
  # quests and unstarted decompose-r1 quests get NO worker (they would exit
  # :awaiting_briefing in milliseconds and churn); every transition out of the
  # shape boots on the next tick.
  #
  # The `briefed` arm is the main path's own guard: `create_quest` mints an
  # ACTIVE quest with a binding decompose-r1 `pending` phase and an open session,
  # and `briefing_turn` enqueues rows that ONLY this worker consumes — a
  # selection that dropped the conversation conjunct would leave the briefing
  # chat dead, and every other briefing proof in the suite calls `run_next`
  # directly, so nothing else would see it.
  def test_quests_with_work_excludes_the_never_started_briefing_shape
    bare = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                           topic: "bare active quest", state: "active")
    unstarted = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                                topic: "unstarted r1", state: "active")
    conn[:phases].insert(user_id: @user_id, quest_id: unstarted, kind: "decompose",
                         round_no: 1, attempt_no: 1, state: "pending")
    # A staged agenda is NOT work any more (D4): the build waits for Finalize.
    staged = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                             topic: "agenda staged", state: "active")
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: staged,
                                     snapshot: "staged fixture snapshot")
    launched = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                                topic: "launched r1", state: "active")
    conn[:phases].insert(user_id: @user_id, quest_id: launched, kind: "decompose",
                         round_no: 1, attempt_no: 1, state: "pending",
                         started_at: Time.now)
    # The conversational arm: `create_quest`'s own shape — an ACTIVE quest whose
    # only phase is the unstarted binding r1, with an open BRIEFING session.
    briefed = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                              topic: "operator mid-briefing", state: "active")
    briefed_phase = conn[:phases].insert(user_id: @user_id, quest_id: briefed,
                                         kind: "decompose", round_no: 1, attempt_no: 1,
                                         state: "pending")
    conn[:sessions].insert(user_id: @user_id, quest_id: briefed,
                           phase_id: briefed_phase, mode: "interactive",
                           driver: "operator", model: "m", started_at: Time.now,
                           purpose: "briefing")
    # … and the SAME shape with an INERT session: an `operator_write` session has
    # no conversation to serve, so it must not summon a worker (S1.7's bullet).
    writing = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                              topic: "operator writing", state: "active")
    writing_phase = conn[:phases].insert(user_id: @user_id, quest_id: writing,
                                         kind: "decompose", round_no: 1, attempt_no: 1,
                                         state: "pending")
    conn[:sessions].insert(user_id: @user_id, quest_id: writing,
                           phase_id: writing_phase, mode: "interactive",
                           driver: "operator", model: "m", started_at: Time.now,
                           purpose: "operator_write")
    # … and a FINALIZED briefing with no begun phase is work too: the terminus
    # releases the build, so a worker must be there to start it.
    accepted = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                               topic: "finalized skeleton", state: "active")
    accepted_phase = conn[:phases].insert(user_id: @user_id, quest_id: accepted,
                                          kind: "decompose", round_no: 1, attempt_no: 1,
                                          state: "pending")
    accepted_session = conn[:sessions].insert(user_id: @user_id, quest_id: accepted,
                                              phase_id: accepted_phase, mode: "interactive",
                                              driver: "operator", model: "m",
                                              started_at: Sequel.lit("now()"),
                                              purpose: "briefing")
    conn[:sessions].where(id: accepted_session).update(ended_at: Sequel.lit("now()"))
    conn[:sessions].where(id: accepted_session).update(finalized_at: Sequel.lit("now()"))

    launcher = Kquest::Orchestrator::Launcher.new(
      conn: conn,
      registry: Kquest::Orchestrator::WorkerRegistry.new(redis: @redis, kind: "launcher",
                                                         prefix: @prefix),
      spawner: ->(_qid) { 0 }, sleeper: ->(_s) {}
    )
    with_work = launcher.send(:quests_with_work).map { |q| q.fetch(:id) }

    refute_includes with_work, bare, "a bare quest has no work"
    refute_includes with_work, unstarted, "unstarted decompose-r1 has no work"
    refute_includes with_work, staged, "a staged agenda is NOT the hand-off any more (Finalize is)"
    assert_includes with_work, launched, "a started phase is work"
    assert_includes with_work, briefed,
                    "an open BRIEFING session is work (the worker serves its turns)"
    refute_includes with_work, writing,
                    "an inert operator_write session summons no worker — it has nothing to serve"
    assert_includes with_work, accepted, "a finalized skeleton is work (the build may start)"

    # The paused half: `repair_hold_quests`, purpose-scoped, is what boots a
    # worker for an open conversation on a paused/stopped quest.
    paused_briefing = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                                      topic: "paused mid-briefing",
                                                      state: "paused")
    paused_phase = conn[:phases].insert(user_id: @user_id, quest_id: paused_briefing,
                                        kind: "decompose", round_no: 1, attempt_no: 1,
                                        state: "pending")
    conn[:sessions].insert(user_id: @user_id, quest_id: paused_briefing,
                           phase_id: paused_phase, mode: "interactive",
                           driver: "operator", model: "m", started_at: Time.now,
                           purpose: "briefing")
    paused_writing = OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                                     topic: "paused writing", state: "paused")
    paused_writing_phase = conn[:phases].insert(user_id: @user_id, quest_id: paused_writing,
                                                kind: "decompose", round_no: 1, attempt_no: 1,
                                                state: "pending")
    conn[:sessions].insert(user_id: @user_id, quest_id: paused_writing,
                           phase_id: paused_writing_phase, mode: "interactive",
                           driver: "operator", model: "m", started_at: Time.now,
                           purpose: "operator_write")
    hold = launcher.send(:repair_hold_quests).map { |q| q.fetch(:id) }
    assert_includes hold, paused_briefing, "a briefing on a paused quest is served (note §2.10)"
    refute_includes hold, paused_writing, "an operator_write session earns no worker"
  end

end
