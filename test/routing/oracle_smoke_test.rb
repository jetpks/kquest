# frozen_string_literal: true

require_relative "../test_helper"
require_relative "oracle_support"
require_relative "oracle/a_set"
require_relative "oracle/b_set"
require_relative "oracle/c_set"

# THE ORACLE'S SMOKE (I67 `quest-state`, the default-suite cell — E5's cost steer keeps the
# full proof under `rake routing:oracle`): the oracle LOADS (the support and all three set
# files), the walker's lattice machinery drives set (b) on a HANDFUL of plants through the
# REAL builder and the real GuardValues, and set (c)'s generator draws a seeded handful whose
# tuples and fields agree. The full sets, the bound and the throughput are the rake task's.
#
# R18/R21: set (b)'s FULL run was RED-as-measured at the pre-repair tip — the state lane's
# builder answered NIL for verification_clean where the landed GuardValues answered FALSE on
# a result-less boundary phase (builder.rb:334–341; the supervisor's ruling I67-R18, the
# repair landed in lane `state`). The landed test carries NO tolerance for a defect the same
# landing removes (hold §4 S1 / R21): the handful asserts that NO identifier diverges — the
# full 64-identifier comparison runs per cell and the pin is STRICT (assert_empty). GREEN at
# the combined tree (nothing diverges); RED-as-measured at a tree still carrying the defect.
class RoutingOracleSmokeTest < Minitest::Test
  # marker honesty (hold §4 S4 / R24): the ORACLE_SMOKE_B line prints ONLY from a fully
  # green run of THIS file — failures AND errors — through the sibling idiom
  # (builder_wiring_test.rb:20–38), composed from the values the set-(b) test computed.
  RUN_RESULTS = []
  SMOKE_B = {}

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && SMOKE_B[:cells]
      puts "ORACLE_SMOKE_B plants=#{SMOKE_B[:plants]} cells=#{SMOKE_B[:cells]} divergent_identifiers=#{SMOKE_B[:named].inspect}"
      $stdout.flush
    end
  end
  def test_the_oracle_loads_and_its_sets_answer
    assert defined?(RoutingOracle::SetA), "set (a) loads"
    assert defined?(RoutingOracle::SetS), "set (s) loads (folded beside (a) — the fence's three set files)"
    assert defined?(RoutingOracle::SetB), "set (b) loads"
    assert defined?(RoutingOracle::SetC), "set (c) loads"
    rows = RoutingOracle.seeded_rows(Kquest::App["db.gateway"].connection)
    assert_equal 108, rows.size, "the stand-in dataset reads the 108 seeded rows ONCE"
    runner = RoutingOracle.old_evaluator(rows)
    state = Kquest::Routing::Literals.base_state
    refute_nil RoutingOracle.old_signature(rows, runner, state), "the old evaluator answers the R5 tuple"
  end

  def test_set_b_on_a_handful_of_walker_plants_names_its_comparison
    walker = StopDialWalkerTest.new("oracle-smoke")
    walker.setup
    runner = SectionLoopFixtures.runner(walker.conn)
    cells = 0
    named = []
    begin
      %w[settle corroborate].each do |band|
        _uid, quest_id, boundary, = walker.mint_walker_quest(band, %w[FU])
        config = runner.send(:read_config, walker.conn[:quests].where(id: quest_id).first)
        Kquest::Queries::Theta::THETAS.each do |theta|
          walker.conn.transaction(savepoint: true) do
            walker.conn[:quests].where(id: quest_id).update(theta: theta, stop: "scope-complete")
            state = Kquest::Routing::State.build(conn: walker.conn,
                                                 quest: walker.conn[:quests].where(id: quest_id).first,
                                                 phase: walker.conn[:phases].where(id: boundary).first,
                                                 event: "phase_complete")
            gv = Kquest::Orchestrator::GuardValues.new(conn: walker.conn,
                                                       quest: walker.conn[:quests].where(id: quest_id).first,
                                                       phase: walker.conn[:phases].where(id: boundary).first,
                                                       config: config, session_id: nil, watcher: nil)
            cells += 1
            Kquest::Routing::Identifiers::INVENTORY.each_key do |n|
              named << n if state.value(n) != gv.value(n)
            end
            raise Sequel::Rollback
          end
        end
      end
    ensure
      walker.teardown
    end
    # the values the after_run sentinel composes its line from (R24)
    SMOKE_B[:plants] = 2
    SMOKE_B[:cells] = cells
    SMOKE_B[:named] = named.uniq
    # R21 (hold §4 S1): STRICT — NO identifier diverges on the handful. The comparison is
    # the full 64-identifier map per cell (Kquest::Routing::Identifiers::INVENTORY, the
    # routing State#value vs the real Orchestrator GuardValues#value); the R18 defect this
    # landing removes is the one divergence a tolerant pin used to name.
    assert_empty named.uniq,
                 "set (b)'s handful must not diverge on ANY identifier (State#value vs the " \
                 "real GuardValues#value over Kquest::Routing::Identifiers::INVENTORY — the " \
                 "R18 state repair lands with this test)"
  end

  def test_set_c_generator_fields_and_tuples_agree_on_a_seeded_handful
    rng = Random.new(42)
    fields_checked = 0
    50.times do |i|
      state = RoutingOracle::SetC.random_state(rng, i)
      rules = RoutingOracle.stop_rules_for(
        state.members.zip(state.deconstruct).to_h.slice(*RoutingOracle::SetC::BUDGET_MEMBERS.map { |m| m }))
      state.stop_rules.each_with_index do |r, idx|
        next unless RoutingOracle::BUDGET_MEMBERS.value?(r.rule_id)

        # the tuple's threshold follows the LANDED OFF arm: nil iff the field is nil or zero
        field = state.public_send(RoutingOracle::BUDGET_MEMBERS.key(r.rule_id))
        expected_threshold = field.nil? || field.zero? ? nil : field
        if expected_threshold.nil?
          assert_nil r.threshold, "cell #{i} rule #{r.rule_id}: the OFF arm reads nil"
        else
          assert_equal expected_threshold, r.threshold,
                       "cell #{i} rule #{r.rule_id}: the tuple threshold follows the landed arm"
        end
        fields_checked += 1
      end
    end
    assert_operator fields_checked, :>=, 50, "the budget tuples were checked over the handful"
    puts "ORACLE_SMOKE_C budget_tuple_checks=#{fields_checked}"
  end
end
