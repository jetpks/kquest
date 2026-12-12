# frozen_string_literal: true

module Kquest
  module Routing
    # THE DECISION (I67 `quest-state`) — the typed, immutable message between deciding and
    # applying: the ACT, the target kind and its scope, the exit label, the rule's NAME, the
    # stop-rule id, a frozen reason sentence. Nothing in this entry applies it (the runner still
    # routes through the table); ENTRY 2's actuator pattern-matches it.
    #
    # act:        :mint (a round is entered) · :refire (the interrupted boundary re-fires — the
    #             return rows) · :pause · :stop · :complete · :await (briefing-init, no row) ·
    #             :unmatched_pause (the loud P-NOREPORT fallback)
    # stage:      :integrity (the three zeros) · :stop_rule (the sweep) · :table · :fallback —
    #             the LANDED evaluator's order (evaluate_boundary: zeros → sweep → table →
    #             fallback; R5) — a SYMBOL member (the armed state-value block pattern-matches
    #             `in { stage: Symbol => s }`)
    # rule:       the named rule that fired (nil only at the fallback); ordinal: its landed row
    # target:     the row's to_phase (a phase kind, paused, stopped, quest-done) — the ACTUAL
    #             minted kind where a return pick rewrites the default mint
    # scope:      the mint's / pause's scope as a frozen Hash (symbol keys) — nil when unscoped
    # stop_rule:  the firing stop rule's id (the sweep) or "graph_invalid" (the zeros) — nil otherwise
    # loud:       true where the landed route emits the four-part stop shape
    # advisories: the advisory crossings the landed boundary SIGNALS before the firing rule, in
    #             rule order (L15: signals never act — carried for the actuator's SSE half,
    #             never a route)
    # firing:     R5 — the firing sweep crossing AS THE LANDED READER publishes it (rule_id,
    #             config_key, event, value, threshold, reason), frozen; nil outside the sweep
    # zeros:      R5 — the four integrity counts (bare, unreferenced, dual_arm, under_parented),
    #             frozen Array, the graph_invalid refusal's inputs
    # detour:     R5 / F-REF-3 — the carrier the landed detour reader attaches when the sweep interrupts
    #             a point the quest must return to ({resume:, return_to:, rule_id:}), frozen;
    #             nil when the sweep does not fire or attaches nothing
    Decision = Data.define(:act, :stage, :rule, :ordinal, :event, :from, :target, :exit, :scope,
                           :stop_rule, :loud, :reason, :advisories, :firing, :zeros, :detour) do
      ACTS = %i[mint refire pause stop complete await unmatched_pause].freeze
      STAGES = %i[integrity stop_rule table fallback].freeze

      def self.of(act:, stage:, rule: nil, ordinal: nil, event:, from:, target:, exit:,
                  scope: nil, stop_rule: nil, loud: false, reason:, advisories: [],
                  firing: nil, zeros: nil, detour: nil)
        new(act: act, stage: stage, rule: rule, ordinal: ordinal, event: event, from: from,
            target: target, exit: exit, scope: scope && scope.dup.freeze, stop_rule: stop_rule,
            loud: loud, reason: reason.freeze, advisories: advisories.freeze,
            firing: firing && firing.dup.freeze, zeros: zeros && zeros.dup.freeze,
            detour: detour && deep_freeze(detour))
      end

      def route? = act == :mint || act == :refire

      def self.deep_freeze(h)
        h.transform_values { |v| v.is_a?(Hash) ? deep_freeze(v) : v }.freeze
      end
    end

    # The vocabularies ON the Decision (the acts and the R5 stage order — the ORDERED list
    # decide_test asserts).
    Decision::ACTS = %i[mint refire pause stop complete await unmatched_pause].freeze
    Decision::STAGES = %i[integrity stop_rule table fallback].freeze
  end
end
