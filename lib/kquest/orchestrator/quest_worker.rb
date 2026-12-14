# frozen_string_literal: true

require_relative "worker_registry"
require_relative "reaper"
require_relative "phase_runner"
require_relative "transcript_watcher"
require_relative "ledger_projector"
require_relative "../engine/session_supervisor"

module Kquest
  module Orchestrator
    # The quest worker process (I08 §2.1/§2.7, DR-02 ruling A): ONE worker
    # for ONE active quest (the dev shape, I08 §6: "one terminal per active
    # quest"). Boots cold (L7), registers in the worker registry, refuses to
    # run unless the quest is `active`, exits when the quest leaves `active`
    # (exit is safe: nothing is live; resume is a fresh worker — L7).
    #
    # Hosts: the phase runner loop, the transcript watcher (the byte-accurate
    # census), the ledger projector + event publisher, and the session reaper
    # pass (boot + periodic). The ASSURANCE POLLER is NOT hosted here — the
    # launcher hosts it (the recorded ruling: the cross-quest predicates
    # fire once globally).
    #
    # The §8 amendment's loop half: the runner's briefing executor is wired
    # with THIS loop's periodic passes after EVERY exchange turn (per-turn
    # SSE visibility without a second thread — Grounds §4.4), and the loop
    # CONTINUES on `:briefing_hold`/`:briefing_ran` — the worker stays up
    # while the operator session is open (the agent half of the chat).
    class QuestWorker
      attr_reader :registry, :watcher

      def initialize(conn:, quest_id:, registry:, supervisor:, runner:, watcher: nil,
                     projector: nil, reaper: nil, sleeper: nil, tick_s: 1,
                     live_projector: nil, live_projector_tick_s: 1)
        @conn = conn
        @quest_id = quest_id
        @registry = registry
        @supervisor = supervisor
        @runner = runner
        @watcher = watcher
        @projector = projector
        @reaper = reaper || Reaper.new(conn: conn, liveness: registry)
        @sleeper = sleeper || ->(s) { sleep s }
        @tick_s = tick_s
        @live_projector = live_projector
        @live_projector_tick_s = live_projector_tick_s
      end

      # The worker loop. Returns the exit verdict:
      #   :not_active          — the quest is not `active` (the boot refusal)
      #   :awaiting_briefing   — active, but the briefing has not landed
      #   :quest_done/:paused/:stopped — the quest left `active` at a boundary
      #   :no_work             — the runner has nothing to do
      #   (:briefing_hold/:briefing_ran LOOP — the runner serves the open
      #    operator session; the worker stays up, never exits on them)
      def run
        quest = @conn[:quests].where(id: @quest_id).first
        return :not_active unless quest

        # The boot guard (I06-RS A5, purpose-aware since I51 `briefing-pen`):
        # boot is lawful when the quest is `active` OR (paused/stopped AND an
        # open CONVERSATION exists — a `briefing` or `repair` session, note
        # §2.10). Everything else still refuses :not_active — the
        # never-started-briefing churn law and the no-worker-for-plain-paused
        # law stay, and an inert `operator_write` session summons nothing (it
        # has no turn to serve).
        state = quest.fetch(:state)
        unless state == "active" || operator_session_holdable?(quest)
          return :not_active
        end

        @registry.register!
        live_projector_task = start_live_projector
        boot_passes(project: live_projector_task.nil?)
        # The §8 wiring: the runner's briefing executor fires THIS loop's
        # periodic passes after EVERY exchange turn (Grounds §4.4). Guarded so
        # injected double/stub runners stay compatible.
        if @runner.respond_to?(:after_turn=)
          @runner.after_turn = -> { periodic_passes(project: live_projector_task.nil?) }
        end
        #
        # The heartbeat rides its OWN task (the 2026-11-28 duplicate-worker
        # law): `run_next` blocks for an entire phase attempt — minutes of
        # LLM streaming — and an inline heartbeat can only fire once per
        # attempt, so the registry key's 30 s TTL expired MID-ATTEMPT, the
        # launcher concluded the quest was worker-less, and booted a
        # duplicate; every duplicate expired the same way, and one quest
        # accumulated 52 concurrent workers (the connection-exhaustion
        # report, and the true source of the overnight's concurrent model
        # streams). The task beats every `heartbeat_s` regardless of what
        # the run loop is doing; the reactor tears it down at exit.
        heartbeat_task = Async do
          loop do
            @registry.heartbeat!(session_ids: live_session_ids)
            @sleeper.call(@registry.heartbeat_s)
          end
        end
        begin
          loop do
            verdict = @runner.run_next(@quest_id)
            return finish(verdict, heartbeat_task, live_projector_task) unless continue?(verdict)

            periodic_passes(project: live_projector_task.nil?)
            @sleeper.call(@tick_s)
          end
        ensure
          # The exception path's safety net — the exit path already stopped
          # them in finish (stop is idempotent).
          heartbeat_task.stop
          live_projector_task&.stop
        end
      end

      private

      # The keeps-working law. The runner keeps working while phases advance;
      # every lifecycle terminal (and the awaiting-briefing idle state) exits the
      # worker. The §8 verdicts LOOP: an open operator session is a live steering
      # surface — hold while nothing is enqueued (:briefing_hold), keep serving
      # turns (:briefing_ran). I06-RS A5: the REPAIR verdicts loop the same way —
      # the repair-hold worker serves an open RepairSession on a
      # paused/stopped quest. I51 `briefing-pen` adds exactly one verdict,
      # `:operator_hold` (S1.5): the open session holds the gate but has NO
      # conversation to serve (the graph/one-off doors write `operator_write`) —
      # exiting would only have the launcher re-spawn the worker into the same
      # hold. Every other verdict's law is unchanged.
      def continue?(verdict)
        %i[ran entered briefing_hold briefing_ran repair_hold repair_ran operator_hold].include?(verdict)
      end

      # The repair-hold boot shape (I06-RS A5), now CONVERSATION-shaped (I51
      # §S1.6): a paused/stopped quest with an open `briefing` OR `repair`
      # session — the operator holds the gate and the worker serves the turns. A
      # briefing on a paused quest is served like a repair one (note §2.10); an
      # `operator_write` session has nothing to serve and earns no worker. The
      # session ending unresumed exits the worker through the loop itself: the
      # next run_next returns :not_active (paused/stopped, no open session) →
      # finish → unregister — no orphan processes.
      def operator_session_holdable?(quest)
        return false unless %w[paused stopped].include?(quest.fetch(:state))

        Kquest::Queries::BriefingState.new(conn: @conn).open_conversation?(quest_id: quest.fetch(:id))
      end

      def live_session_ids
        @conn[:sessions].where(quest_id: @quest_id, ended_at: nil).select_map(:id)
      end

      def boot_passes(project: true)
        @reaper.sweep(quest_id: @quest_id)
        @projector&.project(@quest_id) if project
        @watcher&.census
        nil
      end

      def periodic_passes(project: true)
        @reaper.sweep(quest_id: @quest_id)
        @projector&.project(@quest_id) if project
        @watcher&.census
        nil
      end

      # The LIVE rail projector (2026-12-06, the console's frozen mid-phase
      # rail): `run_next` BLOCKS for a whole phase attempt — minutes of LLM
      # streaming — so the inline periodic passes fired only between attempts
      # and phase.state / tool.event / spend.tick went silent for the length
      # of a phase (the operator's turns/context/web-calls "only move on
      # refresh"; the DB was current, the stream was not). The projector now
      # rides its OWN task, like the heartbeat, so the rail is live DURING a
      # phase.
      #
      # The factory is CALLED INSIDE the task: the connection and redis client
      # it builds belong to the task's fiber. That is deliberate — Sequel is
      # fiber-keyed (config/providers/db.rb's fiber_concurrency) and the
      # runner's connection is BUSY inside the phase; and the shared
      # Async::Redis client is single-fiber (concurrent XADDs from two fibers
      # would corrupt the protocol), so the task gets its own.
      #
      # A failed pass is logged and the task carries on: a transient DB error
      # must not silence the rail for the rest of the phase (the Fanout's
      # resilient-loop precedent). The task yields with a FIBER-AWARE sleep —
      # the injected @sleeper is the blocking kind, and blocking here would
      # stall the reactor the driver is decoding on.
      def start_live_projector
        return nil unless @live_projector

        Async do |task|
          projector = @live_projector.call
          loop do
            begin
              projector.project(@quest_id)
            rescue StandardError => e
              Console.logger.error(self, "live projector pass failed: #{e.class}: #{e.message}")
            end
            task.sleep(@live_projector_tick_s)
          end
        end
      end

      # The exit order (the D6b repair — operator ruling 2026-12-02, "b fix
      # it"): the heartbeat task is STOPPED before the registry key is
      # deleted. It was the other way round — the DEL ran here, inside the
      # loop, and the task was stopped only afterwards in the ensure — and in
      # between the reactor could schedule one more beat: a blind `SET … EX`
      # that re-created the key AFTER the exit's DEL and left a dead worker
      # registered for a TTL (RepairHoldWorkerTest#test_exits_cleanly… failed
      # ~1 run in 10, serial too; BACKLOG D6b). `stop` cancels the task — its
      # next resumption raises instead of running another beat — so no beat
      # can be issued once it returns; any beat already issued precedes the
      # DEL on the registry's single ordered connection.
      def finish(verdict, heartbeat_task, live_projector_task = nil)
        heartbeat_task.stop
        live_projector_task&.stop
        @registry.unregister!
        verdict
      end
    end
  end
end
