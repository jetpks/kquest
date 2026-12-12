# frozen_string_literal: true

require_relative "decision"
require_relative "rules"

module Kquest
  module Routing
    # THE DECIDER (I67 `quest-state`): `Kquest::Routing.decide(state)` — PURE, TOTAL, and in
    # the LANDED evaluator's order (PhaseRunner#evaluate_boundary, phase_runner.rb:396–454):
    #
    #   1. INTEGRITY   — the four zeros refuse the boundary → the table routes `graph_invalid`
    #   2. STOP-RULE   — the sweep in rule order; every advisory crossing before the firing rule
    #                    is CARRIED (L15: signals never act); the first ROUTEABLE crossing routes
    #                    its event through the table and carries the firing hash and — where the
    #                    interrupted boundary is a point the quest must return to — the detour
    #                    carrier the landed detour reader attaches (the landed runner, R5/F-REF-3)
    #   3. TABLE       — the first applicable rule whose predicate holds, ORDINAL order
    #                    (I65-R20: row order is load-bearing; R21's pre-mints and R7's returns
    #                    are the rules' own shapes)
    #   4. FALLBACK    — briefing-init awaits; any other no-match is the loud unmatched pause
    #                    (I68-R1: row 93's intended route — the rework-pause — is LIVE at the table stage)
    #
    # No IO, no clock, no connection: microseconds. Every state yields a Decision. The decider
    # reads a NIL stop-rule threshold as never crossing and a nil guard RHS as comparing false
    # — the landed sweep's own reading under a budget 0 = OFF (R7; the builder resolves the
    # OFF arm the landed way, so the tuples carry nil there — never raise, never read nil as 0).
    module Decider
      HARD_BY_NATURE = %w[SR-01 SR-05 SR-06 SR-07 SR-08 SR-16 SR-17 SR-18 SR-19].freeze
      ROUTE_EVENTS = {
        "SR-01" => "phase_cap", "SR-02" => "budget_exhausted", "SR-03" => "budget_exhausted",
        "SR-04" => "budget_exhausted", "SR-08" => "retry_cap_exhausted",
        "SR-16" => "transcript_ceiling", "SR-17" => "slow_stall_unattended",
        "SR-18" => "slow_stall_unattended", "SR-19" => "slow_stall_unattended"
      }.freeze
      SKIPPED_RULES = %w[SR-09 SR-10 SR-11 SR-12 SR-13 SR-14].freeze
      COMPOSITE = %w[SR-17 SR-18 SR-19].freeze
      # The terminus exits (the landed detour reader's own list): a boundary whose
      # own match is one of these was already a route into synthesis — no detour carrier.
      TERMINUS_EXIT_LABELS = %w[queue-drained-exit map-empty-exit route-to-synthesis].freeze
      DETOUR_EVENTS = %w[budget_exhausted phase_cap].freeze

      # event → from-phase → the applicable rules in ORDINAL order (the wildcards expanded).
      INDEX = begin
        idx = RULES.map(&:event).uniq.to_h { |e| [e, FROM_PHASES.to_h { |f| [f, []] }] }
        RULES.each do |rule|
          froms = WILDCARDS.key?(rule.from) ? WILDCARDS.fetch(rule.from) : [rule.from]
          froms.each { |f| idx[rule.event][f] << rule }
        end
        idx.transform_values { |h| h.transform_values(&:freeze).freeze }.freeze
      end

      class << self
        def decide(state, index: INDEX)
          zeros = state.zeros
          unless state.zeros_ok?
            return route(state, "graph_invalid", :integrity, "graph_invalid",
                         "the three-zeros sweep refused the boundary (bare=#{zeros[0]} " \
                         "unreferenced=#{zeros[1]} dual_arm=#{zeros[2]} under_parented=#{zeros[3]})",
                         [], index, zeros: zeros)
          end

          # I68: ONE sweep — the landed crossing sweep's list (every crossing, in rule
          # order; the dry-run's `crossed_rules`); decide reads it exactly as the landed boundary
          # did (the first routeable crossing routes; the advisories before it are carried).
          advisories = []
          sweep(state).each do |cross|
            if cross[:routeable]
              firing = cross.slice(:rule_id, :config_key, :event, :value, :threshold, :reason)
              detour = detour_for(state, cross[:event], cross[:rule_id],
                                  table_match(state, state.event, index))
              return route(state, cross[:event], :stop_rule, cross[:rule_id], nil, advisories, index,
                           zeros: zeros, firing: firing, detour: detour)
            end
            advisories << cross[:rule_id] unless COMPOSITE.include?(cross[:rule_id])
          end

          route(state, state.event, :table, nil, nil, advisories, index, zeros: zeros)
        end

        # EVERY crossing of the sweep in rule order — the landed reader's published shape
        # (crossing_for: rule_id, config_key, event, value, threshold, operator, mode, routeable,
        # reason — the reason text byte-identical, the metric truncated to 80 as landed).
        def sweep(state)
          slow = {growth_ok: false, window_ok: false, unattended_ok: false}
          state.stop_rules.filter_map do |rule|
            next unless crossed?(rule.value, rule.operator, rule.threshold)

            cross = crossing(state, rule, slow)
            next unless cross

            {rule_id: rule.rule_id, config_key: rule.config_key, event: cross[:event],
             value: rule.value, threshold: rule.threshold, operator: rule.operator,
             mode: rule.mode, routeable: cross[:routeable],
             reason: "#{rule.rule_id} crossed #{rule.config_key}: #{rule.metric[0, 80]} — " \
                     "value #{format_value(rule.value)} #{rule.operator} #{format_value(rule.threshold)}"}
          end
        end

        # The TABLE stage alone — the landed re-fire's own read (refire_interrupted_boundary!
        # consulted the table for the interrupted boundary alone: no zeros refusal, no sweep).
        def table_only(state, index: INDEX)
          route(state, state.event, :table, nil, nil, [], index, zeros: state.zeros)
        end

        def format_value(v)
          case v
          when nil then "nil"
          when BigDecimal then v.to_s("f")
          else v.to_s
          end
        end

        # One rule's crossing over the state (the landed sweep's own semantics):
        # nil = not crossed (or consumed through the table's own guards).
        private

        def crossing(state, rule, slow)
          return nil unless crossed?(rule.value, rule.operator, rule.threshold)

          case rule.rule_id
          when "SR-15" then {routeable: false}
          when "SR-16"
            routeable = (HARD_BY_NATURE.include?(rule.rule_id) || rule.mode == "hard") && state.wall_pauses?
            {routeable: routeable, event: routeable ? ROUTE_EVENTS.fetch(rule.rule_id) : nil}
          when *SKIPPED_RULES then nil
          when *COMPOSITE
            slow[:growth_ok] = true if rule.rule_id == "SR-17"
            slow[:window_ok] = true if rule.rule_id == "SR-18"
            slow[:unattended_ok] = true if rule.rule_id == "SR-19"
            return nil unless slow.values.all?

            {routeable: true, event: "slow_stall_unattended"}
          else
            routeable = HARD_BY_NATURE.include?(rule.rule_id) || rule.mode == "hard"
            if ROUTE_EVENTS.key?(rule.rule_id) && routeable
              {routeable: true, event: ROUTE_EVENTS.fetch(rule.rule_id)}
            else
              {routeable: false}
            end
          end
        end

        # The landed `crossed?` (phase_runner.rb:2085): nil on either side never crosses —
        # under a budget 0 = OFF the threshold is nil (R7) and the line cannot fire.
        def crossed?(value, operator, threshold)
          return false if value.nil? || threshold.nil?

          v = value.is_a?(BigDecimal) ? value : Float(value)
          t = threshold.is_a?(BigDecimal) ? threshold : Float(threshold)
          case operator
          when ">=" then v >= t
          when ">" then v > t
          when "<=" then v <= t
          when "<" then v < t
          else raise Kquest::Engine::Error, "unknown stop-rule operator #{operator.inspect}"
          end
        end

        # the landed detour reader over the STATE: the carrier rides ONLY the
        # sweep's route — never the zeros' (the landed computes it in the `if firing` branch
        # alone) — and only where the interrupted boundary is a point the quest must return to:
        # a scoped section-review round, or a work boundary whose own match is not a terminus
        # exit. `original` is the ORIGINAL event's own match (boundary_read computes it before
        # the sweep pre-empts it, phase_runner.rb:528).
        def detour_for(state, firing_event, rule_id, original)
          return nil unless state.phase_kind
          return nil unless DETOUR_EVENTS.include?(firing_event)

          carrier = state.section_review
          if carrier.scoped?
            return {resume: {phase_id: state.phase_id, kind: state.phase_kind},
                    return_to: carrier.return_to, rule_id: rule_id}
          end
          return nil unless WILDCARDS.fetch("any-work-phase").include?(state.phase_kind)
          return nil if original && TERMINUS_EXIT_LABELS.include?(original.exit)

          {resume: {phase_id: state.phase_id, kind: state.phase_kind},
           return_to: state.phase_kind, rule_id: rule_id}
        end

        # The table for one event: the first applicable rule whose predicate holds.
        def route(state, event, stage, stop_rule, prefix, advisories, index, zeros:, firing: nil,
                  detour: nil)
          from = state.from_phase
          rule = ((index[event] || {})[from] || []).find { |r| !r.reported && r.predicate.call(state) }
          if rule.nil?
            return fallback(state, event, stage, stop_rule, advisories, index, zeros: zeros,
                                                                firing: firing, detour: detour)
          end

          reason = "#{rule.name}: #{rule.sentence}"
          reason = "#{prefix} — #{reason}" if prefix
          act_for(rule, state, event, stage, stop_rule, advisories, reason,
                  zeros: zeros, firing: firing, detour: detour)
        end

        # boundary_read's matched row for one event — the decider's own first-match scan
        # (used by the detour, which reads the ORIGINAL event's match, never a second copy
        # of the guard language).
        def table_match(state, event, index)
          from = state.from_phase
          ((index[event] || {})[from] || []).find { |r| !r.reported && r.predicate.call(state) }
        end

        def fallback(state, event, stage, stop_rule, advisories, index, zeros:, firing: nil,
                     detour: nil)
          from = state.from_phase
          if stage == :table && state.phase_kind.nil?
            return Decision.of(act: :await, stage: :fallback, event: event, from: from,
                               target: nil, exit: nil, reason: "briefing-init: no transition row matches #{event} — the operator is present by definition",
                               advisories: advisories, zeros: zeros)
          end

          reported = ((index[event] || {})[from] || []).find(&:reported)
          reason =
            if reported
              "no transition row matches #{from} / #{event} — the landed row #{reported.name} " \
              "is unresolvable in the landed evaluator (its guard #{reported.guard.inspect} " \
              "raises on a non-numeric RHS, phase_runner.rb:2130; ledger P9; R3) — the loud " \
              "fallback pauses for the operator (P-NOREPORT)"
            else
              "no transition row matches #{from} / #{event} — the loud fallback pauses for the " \
              "operator (P-NOREPORT)"
            end
          # The stage is the stage that DROVE the no-match: the sweep's and the zeros' own loud
          # pauses carry :stop_rule / :integrity (fire_event found no row for their event);
          # only the table stage's own no-match is the :fallback loud pause (P-NOREPORT) —
          # the old side's stages say exactly that (evaluate_boundary:424–452).
          Decision.of(act: :unmatched_pause, stage: stage == :table ? :fallback : stage,
                      event: event, from: from, target: nil, exit: nil, stop_rule: stop_rule,
                      loud: true, reason: reason, advisories: advisories, firing: firing,
                      zeros: zeros, detour: detour)
        end

        # fire_transition's shape: the act is read from the ROW's target, the scope from the
        # rule's exit label over the state's typed carriers and picks.
        def act_for(rule, state, event, stage, stop_rule, advisories, reason, zeros:, firing: nil,
                    detour: nil)
          loud = stage != :table || loud_row?(rule)
          base = {rule: rule, ordinal: rule.ordinal, event: event, from: state.from_phase,
                  exit: rule.exit, stop_rule: stop_rule, loud: loud, advisories: advisories,
                  zeros: zeros, firing: firing, detour: detour}
          case rule.to
          when "quest-done"
            Decision.of(act: :complete, stage: stage, target: rule.to, reason: reason, **base)
          when "stopped"
            Decision.of(act: :stop, stage: stage, target: rule.to, reason: reason, **base)
          when "paused"
            Decision.of(act: :pause, stage: stage, target: rule.to, scope: {pause: pause_kind(rule)},
                        reason: reason, **base)
          else
            mint_or_refire(rule, state, stage, reason, base)
          end
        end

        def pause_kind(rule)
          case rule.exit
          when "staged-wait" then :staged_wait
          when "section-escalate" then :section_escalate
          when "level-escalate" then :level_escalate
          else :generic
          end
        end

        # The loud shape (fire_transition's three row-shape keys + every stop-fired route).
        def loud_row?(rule)
          rule.exit == "drain-entry" || rule.exit == "map-empty-exit" || rule.exit == "staged-wait" ||
            (rule.from == "descent-drain" && rule.to == "synthesis")
        end

        def mint_or_refire(rule, state, stage, reason, base)
          carrier = state.section_review
          if rule.exit == "section-loop" && rule.from == "synthesis" && state.section_loop.detour
            return Decision.of(act: :refire, stage: stage, target: rule.to, reason: reason,
                               scope: {resume_phase_id: state.section_loop.resume_phase_id,
                                       return_to: state.section_loop.return_to}, **base)
          end
          if rule.exit == "section-review-return" && state.return_pick == :band
            return Decision.of(act: :refire, stage: stage, target: rule.to, reason: reason,
                               scope: {resume_phase_id: carrier.entered_from_phase_id,
                                       return_to: carrier.return_to}, **base)
          end

          target, scope = mint_shape(rule, state)
          if scope.is_a?(Hash) && scope[:pause]
            return Decision.of(act: :pause, stage: stage, target: target, scope: scope, reason: reason, **base)
          end

          Decision.of(act: :mint, stage: stage, target: target, scope: scope, reason: reason, **base)
        end

        def pick_scope(pick, extra = nil)
          return nil unless pick

          {section: pick.address, draft_row_id: pick.row_id, draft_revision: pick.revision}.merge(extra || {})
        end

        # The mint arms (enter_phase! + arm_section_loop_mint! + arm_ladder_mint!): the target
        # kind and the scope each exit label mints — the landed shapes, as data.
        def mint_shape(rule, state)
          carrier = state.section_review
          carried = {}
          carried[:return_to] = carrier.return_to if carrier.return_to
          carried[:entered_from_phase_id] = carrier.entered_from_phase_id if carrier.entered_from_phase_id
          case rule.exit
          when "section-loop"
            [rule.to, {section: state.draftable_first&.address, return_to: rule.from,
                       draftable: state.v_sections_to_draft}]
          when "section-review-enter" then [rule.to, pick_scope(state.first_owed_review, carried)]
          when "section-revise-reenter" then [rule.to, pick_scope(state.first_owed_revise, carried)]
          when "section-revise", "section-recheck", "section-rearm"
            [rule.to, pick_scope(SectionPick.new(address: carrier.section, row_id: carrier.draft_row_id,
                                                 revision: carrier.draft_revision), carried)]
          when "section-review-return"
            case state.return_pick
            when :revise then ["synthesis", pick_scope(state.return_pick_section, carried)]
            when :escalate
              ["synthesis", pick_scope(state.return_pick_section, carried).merge(pause: :section_escalate)]
            when :level
              ["verification", {level: state.return_pick_level, chapter: state.return_pick_chapter}]
            when :redraft
              ["synthesis", {level: state.return_pick_level, chapter: state.return_pick_chapter,
                             level_defects: true}]
            when :review then ["verification", pick_scope(state.return_pick_section, carried)]
            else [rule.to, nil]
            end
          when "chapter-assemble"
            ["verification", {level: "chapter", chapter: state.chapters_to_assemble.first}]
          when "report-assemble" then ["verification", {level: "report"}]
          when "chapter-next"
            next_owed = state.chapters_to_assemble.first
            ["verification", next_owed ? {level: "chapter", chapter: next_owed} : {level: "report"}]
          when "level-reopen"
            ["synthesis", pick_scope(state.first_owed_revise, reopened_by: carrier.level)]
          when "level-redraft"
            ["synthesis", {level: carrier.level, chapter: carrier.chapter}]
          when "report-bind" then ["synthesis", nil]
          when "remediated-return.decompose", "remediated-return.synthesis", "remediated-return.verification",
               "remediated-return.frontier-build", "remediated-return.descent", "remediated-return.descent-drain"
            [rule.to, (s = state.resumes_scope_section) && {section: s}]
          when "graph-remediate"
            ["remediate", {resumes_kind: state.resumes_kind, resumes_scope_section: state.resumes_scope_section}]
          else [rule.to, nil]
          end
        end

        def fmt(v)
          v.is_a?(BigDecimal) ? v.to_s("f") : v.to_s
        end
      end
    end
  end
end
