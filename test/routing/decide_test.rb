# frozen_string_literal: true

require_relative "../test_helper"
require "kquest/routing"

# THE PURE DECIDER'S PROPERTIES (I67 `quest-state`, AC4) — over EVERY group's exhaustive
# enumeration (ONE derivation per process for THIS file's properties: its OWN Inventory with
# its OWN `observed` hook, class-memoized so the θ property and the retired rule ride the
# SAME pass — R20's remedy; the table test derives its own instance elsewhere): `decide` is
# total (every state a Decision, a valid act and stage); every route target legal; the
# terminus set lawful; θ read only by the rules whose guard names it — the decision-level
# flip with its origin rule over every θ-live state, PLUS the MECHANICAL link (a rule's
# predicate READS quest_theta if and only if its guard names quest_theta, observed through a
# spy — the base-independent, exhaustive per-rule form); no state reaches a retired rule
# (unreachable / shadowed / unresolvable — the classes the SAME pass derives, over
# Enumeration.base — hold S3 / R23). The stage order is the LANDED evaluator's (R5): the
# ORDERED list integrity → stop_rule → table → fallback and four behavioral cells.
class RoutingDecideTest < Minitest::Test
  L = Kquest::Routing::Literals
  E = Kquest::Routing::Enumeration
  TERMINUS = %w[queue-drained-exit map-empty-exit route-to-synthesis drained-exit
                mass-decay-primary plateau-cut citation-coverage-exit verification-terminal].freeze

  # the groups whose OWN rules name quest_theta (the flip is live exactly there — elsewhere
  # the static link test proves no predicate reads it, so the decision cannot move)
  THETA_GROUPS = begin
    Kquest::Routing::Decider::INDEX.each_with_object({}) do |(event, by_from), h|
      by_from.each do |from, rules|
        h[[event, from]] = rules.any? { |r| r.guard.include?("quest_theta") }
      end
    end.freeze
  end.freeze

  # the legal route targets — I68: the to-phase CHECK is retired with the table; the
  # vocabulary is the CODE law now (Vocabulary::TARGETS), read once at class level
  PHASE_TARGETS = Kquest::Routing::Vocabulary::TARGETS

  RULES_BY_ORDINAL = Kquest::Routing::RULES.to_h { |r| [r.ordinal, r] }.freeze

  TERMINUS_FROMS = TERMINUS.to_h do |exit|
    [exit, Kquest::Routing::RULES.select { |r| r.exit == exit }.flat_map do |r|
      Kquest::Routing::WILDCARDS.key?(r.from) ? Kquest::Routing::WILDCARDS.fetch(r.from) : [r.from]
    end.uniq]
  end.freeze

  # ── marker honesty (hold §4 S4 / R24): DECIDE_OK prints ONLY from a fully green run of
  # THIS file — failures AND errors — through the sibling idiom (builder_wiring_test.rb:20–38):
  # RUN_RESULTS filled in after_teardown, the sentinel composed in Minitest.after_run from
  # the values the retired-rule test computed.
  RUN_RESULTS = []
  RESULTS = {}

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    # I70 D10's nil-guard: a NARROWED run (a solo sweep process) may execute
    # no enumeration pass — `RESULTS[:fired]` is then nil and the bare `.size`
    # crashed every solo RoutingDecideTest process at exit while its test
    # passed. The guard changes nothing on a FULL run (fired is always set
    # there — the marker's arithmetic stays byte-identical).
    fired = RESULTS[:fired] || []
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && RESULTS[:retired]
      puts "DECIDE_CELLS cells=#{RESULTS[:cells]} flips=#{RESULTS[:flips]} distinct_rules_fired=#{fired.size}"
      puts "DECIDE_THETA_LINK rules=#{Kquest::Routing::RULES.size} theta_readers=#{Kquest::Routing::RULES.count { |r| r.guard.include?('quest_theta') } }"
      puts "DECIDE_RETIRED retired=#{RESULTS[:retired]} fired_distinct=#{fired.size} #{RESULTS[:classes]}"
      puts "DECIDE_OK rules=#{RESULTS[:rules]} families=#{RESULTS[:families]} retired=#{RESULTS[:retired]}"
      $stdout.flush
    end
  end

  # THIS file's OWN derivation (R20's remedy — the second full scan was the avoidable part
  # of the E5 exceedance): the staleness lesson stands — `Inventory.cached` may already
  # exist unobserved when this file's first test runs under the seeded shuffle, and a
  # dropped hook would silently zero the θ flips — so decide_test builds its OWN instance
  # with its OWN hook, memoized at CLASS level so the θ property and the retired-rule
  # property ride the SAME pass in any test order. The derivation is pure in RULES; the
  # teeth's MUTATED index is passed per call in the oracle and is NEVER memoized here
  # (proven: the teeth smoke + this file in one process, both orders).
  def derivation = self.class.derivation

  class << self
    def derivation
      @derivation ||= begin
        cells = 0
        flips = 0
        fired = []
        violations = []
        observed = lambda do |event, from, state|
          cells += 1
          d = Kquest::Routing.decide(state)
          where = "#{event}/#{from}"
          violations << "#{where}: no Decision" unless d.is_a?(Kquest::Routing::Decision)
          violations << "#{where}: not frozen" unless d.frozen?
          violations << "#{where}: act #{d.act.inspect} invalid" unless Kquest::Routing::Decision::ACTS.include?(d.act)
          violations << "#{where}: stage #{d.stage.inspect} invalid" unless Kquest::Routing::Decision::STAGES.include?(d.stage)
          fired << d.rule.ordinal if d.rule
          if d.route?
            violations << "#{where}: route target #{d.target.inspect} illegal" unless PHASE_TARGETS.include?(d.target)
          elsif [nil, "quest-done", "paused", "stopped"].none?(d.target)
            violations << "#{where}: non-route target #{d.target.inspect} illegal"
          end
          violations << "#{where}: terminus #{d.exit} at an unlawful from #{state.from_phase}" if TERMINUS.include?(d.exit) && !TERMINUS_FROMS[d.exit].include?(state.from_phase)
          violations << "#{where}: quest-done through #{d.exit.inspect}" if d.act == :complete && (d.exit != "verification-terminal" || d.target != "quest-done")

          next unless THETA_GROUPS.fetch([event, from], false)

          # θ read only through θ-naming rules: the flip may move the decision only when the
          # origin — whichever θ-naming rule started or stopped matching — names quest_theta
          d2 = Kquest::Routing.decide(state.with(quest_theta: "depth"))
          d1_rule = d.rule
          next if d2.rule == d1_rule

          flips += 1
          unless [d1_rule, d2.rule].compact.any? { |r| r.guard.include?("quest_theta") }
            violations << "#{where}: the θ flip moved #{d1_rule&.name}.inspect to #{d2.rule&.name}.inspect with no θ-naming origin"
          end
        end
        inventory = Kquest::Routing::Inventory.new(observed: observed)
        {inventory: inventory, cells: cells, flips: flips, fired: fired.uniq.freeze,
         violations: violations.freeze}.freeze
      end
    end
  end

  def test_decide_is_total_and_theta_only_moves_through_theta_rules
    d = derivation
    assert_empty d[:violations], "#{d[:violations].first(12).join("\n")} (#{d[:violations].size} violations)"
    assert_operator d[:flips], :>=, 1, "the θ flip moved at least one decision (the property is live)"
    # R16: no cut, no growth — the enumeration's cell count is the derived one (the four
    # shadowed rows' deletion shrinks every group that indexed them; 179,373 measured)
    assert_equal 179_373, d[:cells], "the enumeration's cell count is the derived 179,373"
    # the sentinel's values, stashed for Minitest.after_run (column zero, green-run only)
    RESULTS[:cells] = d[:cells]
    RESULTS[:flips] = d[:flips]
    RESULTS[:fired] = d[:fired]
  end

  # THE MECHANICAL LINK (the predicate-level θ law, proven by OBSERVATION for EVERY rule):
  # a rule's predicate READS quest_theta if and only if its guard names quest_theta — a read
  # is recorded through a spy (the predicates reach the state only through public_send), so
  # no base state can hide it and no short-circuit survives the arming bases; combined with
  # the decision-level flip above, this is the full θ law.
  def test_a_rules_predicate_reads_theta_iff_its_guard_names_it
    spy_class = Class.new(BasicObject) do
      def initialize(state, log)
        @state = state
        @log = log
      end

      def method_missing(name, *)
        @log << name
        @state.public_send(name)
      end

      def respond_to_missing?(*)
        true
      end
    end
    leaks = []
    # the union over bases that arm each short-circuiting left arm (agenda_staged, the
    # section-review scopes, the level carriers) — a && hides its RHS when the LHS is falsy
    bases = [
      L.base_state,
      L.base_state(agenda_staged: true),
      L.base_state(section_review_scope: true),
      L.base_state(section_review_scope: true, section_review_level: "chapter"),
      L.base_state(agenda_staged: true, section_review_scope: true, section_review_level: "report")
    ]
    Kquest::Routing::RULES.each do |rule|
      reads = []
      bases.each { |b| rule.predicate.call(spy_class.new(b, reads)) }
      names = rule.guard.include?("quest_theta")
      leaks << rule.name if reads.include?(:quest_theta) != names
    end
    assert_empty leaks, "rules whose quest_theta reads contradict their guard: #{leaks.join(', ')}"
  end

  def test_no_state_reaches_a_retired_rule
    inv = derivation[:inventory]
    retired = inv.rules.select { |rc| %i[unreachable shadowed unresolvable].include?(rc.klass) }
    retired_ordinals = retired.map { |rc| rc.rule.ordinal }
    fired = derivation[:fired]
    leaks = fired & retired_ordinals
    assert_empty leaks, "the decider reached retired rules: " +
                        leaks.map { |o| RULES_BY_ORDINAL.fetch(o).name }.join(", ")
    # I68: the deletions leave NO unreachable / shadowed / unresolvable row and no gap class —
    # the derived inventory is copy + live alone (the four retired rows are not in RULES at all,
    # so this is the STRONGER law: no enumerated state can reach a row the code does not carry)
    assert_equal 0, retired_ordinals.size, "no unreachable / shadowed / unresolvable row remains"
    assert_equal 15, derivation[:inventory].by_class(:copy).size, "the 15 per-band copies derive"
    assert_equal 89, derivation[:inventory].by_class(:live).size, "the 89 live rules derive"
    assert_equal 104, fired.size, "every one of the 104 rules fires as some state's first match"
    assert_equal((1..56).to_a + (61..108).to_a, Kquest::Routing::RULES.map(&:ordinal).sort,
                 "the ordinals KEEP their landed numbers (57–60 deleted, row 93 live)")
    # the sentinels' values, computed HERE and printed by Minitest.after_run only if every
    # test of the file passed (R24)
    RESULTS[:classes] = %i[copy live shadowed unreachable order_dependent unresolvable].map do |k|
      "#{k}=#{inv.by_class(k).size}"
    end.join(" ")
    RESULTS[:rules] = Kquest::Routing::RULES.size
    RESULTS[:families] = Kquest::Routing::RULES.map(&:family).uniq.size
    RESULTS[:retired] = retired.size
    assert_equal [104, 95, 0], [RESULTS[:rules], RESULTS[:families], RESULTS[:retired]],
                 "104 rules over 95 families, none retired (the DECIDE_OK values)"
  end

  def test_the_stage_order_is_the_landed_order
    assert_equal %i[integrity stop_rule table fallback], Kquest::Routing::Decision::STAGES,
                 "the stage order is the LANDED evaluator's (R5), as an ORDERED list"
    # decompose is NOT zeros-exempt (settle would never refuse)
    base = {bare_claims: 2, phases_launched: 201, quest_web_call_budget: 10, web_calls_used: 11}
    d_dirty = Kquest::Routing.decide(L.base_state(**base, phase_kind: "decompose"))
    assert_equal :integrity, d_dirty.stage, "dirty zeros refuse BEFORE the sweep"
    d_sweep = Kquest::Routing.decide(L.base_state(phases_launched: 201, phase_kind: "settle"))
    assert_equal :stop_rule, d_sweep.stage, "a firing sweep pre-empts the table"
    d_table = Kquest::Routing.decide(L.base_state(phase_kind: "settle", v_settle_queue: 3))
    assert_equal :table, d_table.stage, "a clean boundary routes through the table"
    d_fallback = Kquest::Routing.decide(L.base_state(phase_kind: "remediate", resumes_kind: nil))
    assert_equal :fallback, d_fallback.stage, "a no-match is the loud fallback"
    assert_equal %i[integrity stop_rule table fallback],
                 [d_dirty.stage, d_sweep.stage, d_table.stage, d_fallback.stage],
                 "the four behavioral cells in the landed order"
  end
end
