# frozen_string_literal: true

require_relative "rules"
require_relative "stop_rules"

module Kquest
  module Routing
    # THE VOCABULARIES (I68 `router-cutover`, plan ruling 1): the four lists the database's
    # CHECK constraints used to encode — phase kinds, boundary events, exit labels, stop-rule
    # ids — as frozen Ruby constants, EXACTLY today's (DERIVED from structure.sql's CHECK lists
    # at f78f7b4 by tmp/i68/gen_data.rb). The constraints are replaced by tests
    # (test/routing/vocabulary_test.rb): every stored phases.kind and every exit label a rule
    # carries is in its list; a routing change is a Ruby change with a unit test.
    module Vocabulary
      # `ck_phases_kind` — the kinds a phases row may store (briefing-init is the PHASE-LESS
      # boundary's from-phase, never a stored kind).
      PHASE_KINDS = ["decompose", "frontier-build", "descent", "synthesis", "verification", "descent-drain", "settle", "corroborate", "explore", "survey", "remediate"].freeze
      # the RETIRED from-phase CHECK's list — the from-phases a rule may name (the kinds + the
      # phase-less briefing-init boundary).
      FROM_PHASES = ["briefing-init", "decompose", "frontier-build", "descent", "synthesis", "verification", "any-phase", "any-work-phase", "any-finisher-phase", "descent-drain", "settle", "corroborate", "explore", "survey", "remediate"].freeze
      # the RETIRED boundary-event CHECK's list — the boundary events.
      EVENTS = ["phase_complete", "graph_invalid", "transcript_ceiling", "slow_stall_unattended", "retry_cap_exhausted", "budget_exhausted", "phase_cap", "verification_failed"].freeze
      # the RETIRED target CHECK's list — the targets a rule may route to.
      TARGETS = ["decompose", "frontier-build", "descent", "synthesis", "verification", "quest-done", "paused", "stopped", "descent-drain", "settle", "corroborate", "explore", "survey", "remediate"].freeze
      # the RETIRED exit-label CHECK's list — the labels (a superset of the labels the
      # rules carry: the three a landed row never used stay in the vocabulary).
      EXIT_LABELS = ["autonomy-handoff", "counter-exit", "mass-floor-gate", "mass-decay-armed", "mass-decay-primary", "plateau-cut-backstop", "drained-exit", "descent-repeat", "citation-coverage-exit", "verification-terminal", "rework-pause", "route-to-synthesis", "pause-and-present", "stop-loud", "drain-entry", "drain-repeat", "settle-repeat", "queue-drained-exit", "corroborate-repeat", "explore-repeat", "survey-repeat", "budget-done", "graph-remediate", "remediated-return", "survey-build", "explore-build", "theta-band-handoff", "map-promote", "map-empty-exit", "staged-wait", "section-review-rearm", "section-escalate", "section-revise", "section-review-return", "section-review-recheck", "section-revise-reenter", "section-review-enter", "chapter-assemble", "report-assemble", "chapter-next", "level-reopen", "level-escalate", "level-redraft", "report-bind", "section-loop"].freeze
      # The stop-rule ids (`ck_stop_rules_rule_id`'s shape, one per Ruby stop rule).
      STOP_RULE_IDS = StopRules::IDS
    end
  end
end
