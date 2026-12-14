# frozen_string_literal: true

require_relative "../../../lib/kquest/routing"

module Kquest
  module Routing
    # THE FOUR RETIRED RULES (I68-R5, correction 58) as FIXTURES, in their ordinal positions —
    # the landed rows 57–60 of the retired seed table at `f78f7b4` (name / sentence / guard /
    # evidence byte-for-byte from the base `lib/kquest/routing/rules.rb` at HEAD), each with its
    # landed predicate. The shadowed-removal proof needs them LIVE again (in a copy of the
    # decider's index) to prove the 104-rule code law decides identically and that each is
    # implied by an EARLIER rule of its group. Ordinals KEEP their landed numbers — 57–60 are
    # the deletions, row 93 stays live.
    module RetiredRules
      ALL = [
        Rule.new(ordinal: 57, name: "build-loop.zeros-guarded@decompose", family: nil,
                 sentence: "[SHADOWED by the unmined build-loop row above it] the zeros-guarded build loop",
                 from: "decompose", event: "phase_complete", guard: "bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND v_decompose_remaining > 0",
                 to: "decompose", exit: "counter-exit", evidence: "/Users/eric/architect/spaces/20261110-knowledge-builder/repos/hermit-kb/quest/quest-driver §next_phase; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §3. The transition table",
                 reported: nil,
                 predicate: ->(s) { ::Kquest::Routing.cmp(s.bare_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.unreferenced, "=", 0.0) && ::Kquest::Routing.cmp(s.dual_arm_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.v_decompose_remaining, ">", 0.0) }),
        Rule.new(ordinal: 58, name: "mass-floor-gate@decompose", family: nil,
                 sentence: "the zeros hold, nothing unmined and the frontier mass is under the floor within the build rounds: build the frontier",
                 from: "decompose", event: "phase_complete", guard: "bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND v_decompose_remaining = 0 AND fb_eligible",
                 to: "frontier-build", exit: "mass-floor-gate", evidence: "/Users/eric/architect/spaces/20261110-knowledge-builder/repos/hermit-kb/quest/quest-driver §fb_eligible; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/muse-20261122T-frontier-building-phase.md §Build landed + rollout ruling",
                 reported: nil,
                 predicate: ->(s) { ::Kquest::Routing.cmp(s.bare_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.unreferenced, "=", 0.0) && ::Kquest::Routing.cmp(s.dual_arm_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.v_decompose_remaining, "=", 0.0) && ::Kquest::Routing.truthy(s.fb_eligible) }),
        Rule.new(ordinal: 59, name: "mass-decay-armed@decompose", family: nil,
                 sentence: "the zeros hold, nothing unmined and the frontier is open: descend",
                 from: "decompose", event: "phase_complete", guard: "bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND v_decompose_remaining = 0 AND v_frontier_open > 0",
                 to: "descent", exit: "mass-decay-armed", evidence: "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §3. The transition table; design-law (v_decompose_remaining)",
                 reported: nil,
                 predicate: ->(s) { ::Kquest::Routing.cmp(s.bare_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.unreferenced, "=", 0.0) && ::Kquest::Routing.cmp(s.dual_arm_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.v_decompose_remaining, "=", 0.0) && ::Kquest::Routing.cmp(s.v_frontier_open, ">", 0.0) }),
        Rule.new(ordinal: 60, name: "route-to-synthesis@decompose", family: nil,
                 sentence: "the zeros hold and nothing is left to mine or open: route to synthesis",
                 from: "decompose", event: "phase_complete", guard: "bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND v_decompose_remaining = 0",
                 to: "synthesis", exit: "route-to-synthesis", evidence: "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §3. The transition table; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §4. What the counters actually mean",
                 reported: nil,
                 predicate: ->(s) { ::Kquest::Routing.cmp(s.bare_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.unreferenced, "=", 0.0) && ::Kquest::Routing.cmp(s.dual_arm_claims, "=", 0.0) && ::Kquest::Routing.cmp(s.v_decompose_remaining, "=", 0.0) })
      ].freeze

      # The dial set's from-phases (the FULL 72-cell Cartesian sweep: these three from-phases
      # × phases_launched [0,1,200,201] × web_calls_used [0,10,11] × verification_clean
      # [false,true]).
      DIAL_FROMS = %w[decompose synthesis settle].freeze
    end
  end
end
