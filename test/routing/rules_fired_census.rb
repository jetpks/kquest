# frozen_string_literal: true

# THE RULES-FIRED CENSUS (I69 `routing-tests`, ledger R4 / D7 / AC8) — the proof that
# EVERY LIVE rule of the 104-row transition table fires on at least ONE cell, printed by
# `rake routing:census` (lib/tasks/routing.rake). PURE and TEST-SIDE: `decide` over the
# full per-group `Enumeration` (the shared pure enumeration I68 landed — R20's remedy),
# plus a HAND-BUILT cell list: one `Data`-literal State per rule the enumeration never
# fires, each VERIFIED to decide back that very rule, so an unfired rule is never a
# phantom — it is reachable, named, and reasoned:
#
#   RULES_FIRED_OK fired=<n>/104 unfired=<m>        (fired + unfired = RULES.size)
#   UNFIRED <rule> BECAUSE <reason>                 (one line per enumeration-unfired rule)
#
# Ledger R4's nine-name list (`entry-handoff` ×3, `remediated-return` ×5+1,
# `build-loop.zeros-guarded@frontier-build`) was a limit of the RETIRED oracle's set (a)
# rotation — retired with the oracle at I68's `1e8ead1`. The landed Enumeration is the
# EXHAUSTIVE per-group Cartesian, and at the combined tip it fires all 104 (measured;
# `decide_test`'s own `DECIDE_RETIRED fired_distinct=104` agrees). The hand-built cells
# below therefore verify WITHOUT printing UNFIRED lines today — and they are the census's
# standing answer if the enumeration ever stops firing one of them. NOT part of the
# default suite (the file name carries no `_test` suffix): the full scan is a CPU-bound
# proof and stays outside the reactor (E5), under its own rake gate.
require "bigdecimal"

module Kquest
  module Routing
    module RulesFiredCensus
      module_function

      # The HAND-BUILT cells (ledger R4's named rules): the rule name → the Data-literal
      # overrides over `Literals.base_state` whose decision IS that rule, plus the reason
      # the enumeration would never fire it (printed verbatim on the UNFIRED line).
      # The cells are the MEASURED firing cells of the landed Enumeration (I69 seat), so
      # every entry is verified green today; the reasons name the retired oracle's
      # rotation limit that once hid them (ledger R4).
      HAND_CELLS = {
        "entry-handoff.balanced" => {
          overrides: {event: "phase_complete", phase_kind: nil, agenda_staged: true,
                       quest_theta: "balanced"},
          reason: "the retired oracle's set (a) rotation consumed the 6-cell briefing-init " \
                  "group with pre-empting arms (a crossed stop rule ahead of the hand-off " \
                  "rows — ledger R4); the landed exhaustive Enumeration fires it at " \
                  "agenda_staged=true, quest_theta=balanced"
        },
        "entry-handoff.depth" => {
          overrides: {event: "phase_complete", phase_kind: nil, agenda_staged: true,
                       quest_theta: "depth"},
          reason: "the retired oracle's set (a) rotation consumed the 6-cell briefing-init " \
                  "group with pre-empting arms (a crossed stop rule ahead of the hand-off " \
                  "rows — ledger R4); the landed exhaustive Enumeration fires it at " \
                  "agenda_staged=true, quest_theta=depth"
        },
        "entry-handoff.breadth" => {
          overrides: {event: "phase_complete", phase_kind: nil, agenda_staged: true,
                       quest_theta: "breadth"},
          reason: "the retired oracle's set (a) rotation consumed the 6-cell briefing-init " \
                  "group with pre-empting arms (a crossed stop rule ahead of the hand-off " \
                  "rows — ledger R4); the landed exhaustive Enumeration fires it at " \
                  "agenda_staged=true, quest_theta=breadth"
        },
        "remediated-return.decompose" => {
          overrides: {event: "phase_complete", phase_kind: "remediate", resumes_kind: "decompose"},
          reason: "the retired oracle's set (a) rotation consumed the 7-cell remediate group " \
                  "with pre-empting arms (a crossed stop rule, a polluting arm — ledger R4); " \
                  "the landed exhaustive Enumeration fires it at resumes_kind=decompose"
        },
        "remediated-return.synthesis" => {
          overrides: {event: "phase_complete", phase_kind: "remediate", resumes_kind: "synthesis"},
          reason: "the retired oracle's set (a) rotation consumed the 7-cell remediate group " \
                  "with pre-empting arms (a crossed stop rule, a polluting arm — ledger R4); " \
                  "the landed exhaustive Enumeration fires it at resumes_kind=synthesis"
        },
        "remediated-return.verification" => {
          overrides: {event: "phase_complete", phase_kind: "remediate",
                       resumes_kind: "verification"},
          reason: "the retired oracle's set (a) rotation consumed the 7-cell remediate group " \
                  "with pre-empting arms (a crossed stop rule, a polluting arm — ledger R4); " \
                  "the landed exhaustive Enumeration fires it at resumes_kind=verification"
        },
        "remediated-return.frontier-build" => {
          overrides: {event: "phase_complete", phase_kind: "remediate",
                       resumes_kind: "frontier-build"},
          reason: "the retired oracle's set (a) rotation consumed the 7-cell remediate group " \
                  "with pre-empting arms (a crossed stop rule, a polluting arm — ledger R4); " \
                  "the landed exhaustive Enumeration fires it at resumes_kind=frontier-build"
        },
        "remediated-return.descent" => {
          overrides: {event: "phase_complete", phase_kind: "remediate", resumes_kind: "descent"},
          reason: "the retired oracle's set (a) rotation consumed the 7-cell remediate group " \
                  "with pre-empting arms (a crossed stop rule, a polluting arm — ledger R4); " \
                  "the landed exhaustive Enumeration fires it at resumes_kind=descent"
        },
        "remediated-return.descent-drain" => {
          overrides: {event: "phase_complete", phase_kind: "remediate",
                       resumes_kind: "descent-drain"},
          reason: "the retired oracle's set (a) rotation consumed the 7-cell remediate group " \
                  "with pre-empting arms (a crossed stop rule, a polluting arm — ledger R4); " \
                  "the landed exhaustive Enumeration fires it at resumes_kind=descent-drain"
        },
        "build-loop.zeros-guarded@frontier-build" => {
          overrides: {event: "phase_complete", phase_kind: "frontier-build", bare_claims: 0,
                       unreferenced: 0, dual_arm_claims: 0, v_decompose_remaining: 1},
          reason: "the retired oracle's set (a) rotation pre-empted the frontier-build cells " \
                  "(a crossed stop rule ahead of the table — ledger R4); the landed " \
                  "exhaustive Enumeration fires it at bare=unreferenced=dual_arm=0 with " \
                  "v_decompose_remaining=1"
        }
      }.freeze

      # THE CENSUS. Returns the printed lines' count; raises loudly (non-zero rake exit)
      # on any inconsistency — a rule neither fired nor hand-celled, a hand cell that
      # decides something else, or fired + unfired != RULES.size.
      def run(out: $stdout)
        base = Enumeration.base
        fired_cells = {}
        cells = 0
        groups = 0
        Enumeration.groups.each do |event, from|
          groups += 1
          Enumeration.each_state(event, from, base) do |state|
            cells += 1
            decision = Decider.decide(state)
            name = decision.rule&.name
            fired_cells[name] ||= state if name
          end
        end
        out.puts "CENSUS_ENUM cells=#{cells} groups=#{groups} rules=#{RULES.size}"

        # The hand-built cells are ALWAYS verified — today they second the enumeration's
        # own firing cells; if the enumeration ever regresses, they are the proof.
        hand_fired = {}
        HAND_CELLS.each do |name, spec|
          state = Literals.base_state(**spec.fetch(:overrides))
          decided = Decider.decide(state).rule&.name
          raise "CENSUS_HAND_CELL_RED #{name}: decided #{decided.inspect}, not the rule" unless decided == name

          hand_fired[name] = state
        end
        out.puts "CENSUS_HAND cells=#{HAND_CELLS.size} all_decide_their_rule=true"

        rules_by_name = RULES.to_h { |r| [r.name, r] }
        unknown = HAND_CELLS.keys - rules_by_name.keys
        raise "CENSUS_HAND_UNKNOWN #{unknown.join(',')}" unless unknown.empty?

        enumerated_unfired = rules_by_name.keys.reject { |n| fired_cells.key?(n) }
        missing_cells = enumerated_unfired - HAND_CELLS.keys
        raise "CENSUS_NO_HAND_CELL #{missing_cells.join(',')}" unless missing_cells.empty?

        enumerated_unfired.each do |name|
          out.puts "UNFIRED #{name} BECAUSE #{HAND_CELLS.fetch(name).fetch(:reason)}"
        end
        fired = RULES.size - enumerated_unfired.size
        raise "CENSUS_ARITHMETIC_RED fired=#{fired} unfired=#{enumerated_unfired.size}" \
              " (fired + unfired != #{RULES.size})" if fired + enumerated_unfired.size != RULES.size

        out.puts "RULES_FIRED_OK fired=#{fired}/#{RULES.size} unfired=#{enumerated_unfired.size}"
        # The cell list the report embeds: the named rules' own firing cells (the group
        # and the distinguishing fields), the R4 list's proof it fires today.
        HAND_CELLS.keys.sort.each do |name|
          state = hand_fired.fetch(name)
          out.puts "CENSUS_CELL #{name} @ #{state.phase_kind || 'briefing-init'}/#{state.event}"
        end
        fired
      end
    end
  end
end
