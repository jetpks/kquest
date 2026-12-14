# frozen_string_literal: true

require_relative "decider"

module Kquest
  module Routing
    # THE ACTUATOR (I68 `router-cutover`, arc 5 ENTRY 2 — IO OUT): applies a Decision by
    # PATTERN MATCHING, in ONE short transaction with no suspension point inside it (no sleep, no
    # wait, no yield between BEGIN and COMMIT — plan HOW rule 2; every database wait goes through
    # pg's async_exec, the scheduler-aware path, Ruby-quest K1168 / K1563). The DECISION chooses
    # the act, the rule, the exit, the stop rule and the detour; the runner (the `sink:`) performs
    # the per-act WRITES exactly as landed (enter_phase! and its mint arms, perform_pause!,
    # perform_stop!, complete_quest!, the re-fire) — the act mints the RULE's target generically
    # and the landed arms rewrite it (the pick-rewrite and return-pick arms, I64/I65/I66), so the
    # Decision's `target` / `scope` are the DECLARED outcome the wiring tests hold the mint to.
    #
    # What sits where (the transaction's extent):
    #   BEFORE the transaction — the boundary's parity snapshot write (the runner) and the
    #   advisory signals (pure publishes derived from the Decision; the landed order: every
    #   advisory crossing signals before the act).
    #   INSIDE  — every write of the act, in the landed order (the stop marker on the boundary
    #   phase, the ledgered pause/stop/complete, the mints, the carriers, the detour).
    #   AFTER COMMIT — the act's own publishes and stderr lines, in their landed order (a Redis
    #   XADD is a socket wait — never inside the transaction; a listener reading over its own
    #   connection never sees a stop before its rows are committed).
    class Actuator
      # The row-shaped view of a Decision's rule — the shape the landed act methods read
      # (`row.fetch(:to_phase)`, `:phase_kind_exit`, `:event`, `:from_phase`).
      def self.row_of(decision)
        rule = decision.rule
        {ordinal: rule.ordinal, from_phase: rule.from, event: rule.event, guard: rule.guard,
         to_phase: rule.to, phase_kind_exit: rule.exit}
      end

      def initialize(conn:)
        @conn = conn
      end

      # → the verdict symbol the runner loops on (:quest_done / :paused / :stopped / :entered /
      # :awaiting_briefing). `sink:` is the runner (fire_stop!, fire_transition,
      # fire_unmatched_pause, attach_loop_detour!, perform_pause!, the outbox).
      def apply(decision, quest:, phase:, config:, sink:)
        return :awaiting_briefing if decision.act == :await

        sink.outbox_open
        begin
          verdict = @conn.transaction do
            case decision.stage
            # F-REF-6 (measured): the table-scan no-match (stage :fallback) is the landed
            # P-NOREPORT supervisor pause ALONE — the QUIET ledgered pause, never the loud
            # four-part stop shape (finisher_turn_cap_test pins it); only the integrity and
            # stop-rule stages carry the loud act.
            when :table, :fallback then table_act(decision, quest, phase, config, sink)
            else loud_act(decision, quest, phase, config, sink) # :integrity / :stop_rule
            end
          end
          sink.outbox_flush
          verdict
        ensure
          sink.outbox_close
        end
      end

      private

      # The table stage (the landed fire_transition dispatch): the one designed pause of I68-R1
      # carries its exit label and the Decision's reason as its ledger note (the staged-wait
      # precedent); every other act is the landed dispatch.
      def table_act(decision, quest, phase, config, sink)
        return sink.fire_unmatched_pause(quest, phase, decision.event) if decision.act == :unmatched_pause

        row = self.class.row_of(decision)
        if decision.act == :pause && decision.exit == "rework-pause"
          sink.perform_pause!(quest, phase, decision.exit, decision.reason, row)
          return :paused
        end
        sink.fire_transition(quest: quest, phase: phase, row: row, config: config)
      end

      # fire_event's shape: the four-part stop line FIRST (rule_id, reason, route = the exit
      # label — "pause-and-present" when no row routes the event), then the transition; the
      # sweep's detour carrier rides the mint when the act entered a phase.
      def loud_act(decision, quest, phase, config, sink)
        reason = decision.firing ? decision.firing.fetch(:reason) : decision.reason
        route_name = decision.act == :unmatched_pause ? "pause-and-present" : decision.exit
        sink.fire_stop!(quest: quest, phase: phase, rule_id: decision.stop_rule, reason: reason,
                        route_name: route_name, config: config)
        return sink.fire_unmatched_pause(quest, phase, decision.event) if decision.act == :unmatched_pause

        verdict = sink.fire_transition(quest: quest, phase: phase, row: self.class.row_of(decision),
                                       config: config, rule_id: decision.stop_rule, reason: reason)
        sink.attach_loop_detour!(decision.detour, phase) if decision.detour && verdict == :entered
        verdict
      end
    end
  end
end
