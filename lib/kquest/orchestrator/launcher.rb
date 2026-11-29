# frozen_string_literal: true

require_relative "worker_registry"

module Kquest
  module Orchestrator
    # The launcher loop (I08 DR-08 ruling A): a tiny periodic loop over the
    # lifecycle state that keeps EXACTLY ONE worker process per ACTIVE quest —
    # it boots a `bin/quest-worker.rb <quest_id>` child for each quest in
    # `active` without a live worker (registry-verified, never pidfile-guessed),
    # reaps exited children, and hosts the assurance poller (I08 §3.4: ONE
    # global pass per cadence — the cross-quest predicates
    # `tw_hub_divergence`/`tw_fingerprint_drift` would double-fire from a
    # per-quest host).
    #
    # IO seams are constructor-injected (the landed RetryGovernor sleeper
    # pattern): `spawner:` boots the child process, `sleeper:` paces the loop,
    # so the one-worker-per-active-quest law is unit-tested keylessly.
    class Launcher
      TICK_S = 10

      # THE decision, as a pure function: which quests need a worker booted —
      # the quests in `active` whose quest_id no live worker entry claims,
      # PLUS the `repair_hold:` set (I06-RS A5: paused/stopped quests with an
      # open operator session — the RepairSession's repair-hold workers; the
      # selection site names the verdict vocabulary). The inputs GREW; the
      # existing laws stay pinned: exactly one worker per quest (the live
      # check) and a plain paused/stopped quest (not in the repair_hold set)
      # still gets NO worker.
      def self.workers_to_boot(quests:, live:, repair_hold: [])
        live_quest_ids = live.filter_map { |w| w[:value]["quest_id"] }
        quests.select do |q|
          next false if live_quest_ids.include?(q[:id].to_s)

          q[:state] == "active" || repair_hold.include?(q[:id])
        end
      end

      # conn: the Sequel connection; registry: a WorkerRegistry (this
      # launcher's own heartbeat entry); poller: the assurance poller
      # (optional — hosted here per the recorded ruling); spawner/sleeper: the
      # IO seams (defaults spawn the quest-worker bin / sleep). The spawner
      # returns a child pid (Integer) the reaper can wait on non-blockingly.
      #
      # The 2026-11-28 no-work law (the operator's observation): quests in
      # the never-started-briefing shape (no staged agenda, no phase beyond
      # unstarted decompose-r1, no open operator session) have NOTHING for
      # a worker to do — a booted worker exits :awaiting_briefing in
      # milliseconds, its registry key expires in 30 s, and the launcher
      # re-boots it: a spawn/exit churn loop every few seconds, forever, for
      # quests that may never be briefed. The launcher now skips them; any
      # transition out of the shape (agenda staged, a phase minted, an
      # operator session opened) is picked up on the NEXT tick — no extra
      # wiring. The worker's own :awaiting_briefing exit stays as the
      # backstop for races.
      def initialize(conn:, registry:, poller: nil, spawner: nil, sleeper: nil,
                     tick_s: TICK_S)
        @conn = conn
        @registry = registry
        @poller = poller
        @spawner = spawner || ->(quest_id) {
          bin = File.expand_path("../../../bin/quest-worker.rb", __dir__)
          Process.spawn(RbConfig.ruby, bin, quest_id.to_s)
        }
        @sleeper = sleeper || ->(s) { sleep s }
        @tick_s = tick_s
        @children = {} # child pid => quest_id (EVERY child: a re-boot for the
                       # same quest must not orphan the previous pid from
                       # reaping — the 2026-11-28 duplicate-worker finding)
      end

      # One launcher tick: boot missing workers, reap exited children, run the
      # assurance pass. Returns the booted quest ids (the tick's observable).
      def tick
        booted = boot_missing_workers!
        reap_exited_children!
        @poller&.pass
        booted
      end

      # The loop. Runs until the supervisor stops it (DR-08: falcon supervises
      # this service alongside kquest.web).
      def run
        loop do
          tick
          @sleeper.call(@tick_s)
        end
      end

      private

      def boot_missing_workers!
        hold = repair_hold_quests
        live = @registry.live_workers
        self.class.workers_to_boot(quests: quests_with_work + hold, live: live,
                                   repair_hold: hold.map { |q| q.fetch(:id) }).map do |quest|
          @children[@spawner.call(quest.fetch(:id))] = quest.fetch(:id)
          quest.fetch(:id)
        end
      end

      # The active quests that HAVE work: everything except the
      # never-started-briefing shape. Set math over three cheap queries —
      # quest counts are dashboard-scale, never stream-scale.
      def quests_with_work
        agenda = @conn[:quest_sources].select_map(:quest_id).to_set
        open_operator = open_operator_quest_ids
        @conn[:quests].where(state: "active").select(:id, :state).to_a.select do |q|
          id = q.fetch(:id)
          next true if agenda.include?(id) || open_operator.include?(id)

          phases = @conn[:phases].where(quest_id: id).to_a
          phases.any? do |p|
            !(p.fetch(:kind) == "decompose" && p.fetch(:round_no) == 1 &&
              p.fetch(:state) == "pending" && p.fetch(:started_at).nil?)
          end
        end
      end

      # The repair-hold selection seam (I06-RS A5, `repair_hold`-NAMED at the
      # selection site — the verdict vocabulary, greppable where the
      # selection happens): paused/stopped quests with an open operator
      # session, each served by EXACTLY ONE worker (the same one-worker law;
      # the worker exits cleanly when the session ends unresumed). A plain
      # paused/stopped quest gets NO worker (the no-worker-for-plain-paused
      # law stays) and the active-quest selection behavior is UNCHANGED.
      def repair_hold_quests
        open_operator = open_operator_quest_ids
        @conn[:quests].where(state: %w[paused stopped]).select(:id, :state).to_a
                      .select { |q| open_operator.include?(q.fetch(:id)) }
      end

      def open_operator_quest_ids
        @conn[:sessions].where(driver: "operator", ended_at: nil)
                        .select_map(:quest_id).to_set
      end

      # Reap exited children: waitpid NOHANG per pid — a live child returns
      # nil (stay in the map), an exited child is reaped and dropped; the
      # next tick re-boots if the quest is still active without a live worker
      # (the registry is the truth: a crashed worker's key expires in ≤ 30 s).
      def reap_exited_children!
        @children.each do |pid, quest_id|
          reaped =
            begin
              pid == Process.wait(pid, Process::WNOHANG)
            rescue Errno::ECHILD
              true
            end
          @children.delete(pid) if reaped
        end
        nil
      end
    end
  end
end
