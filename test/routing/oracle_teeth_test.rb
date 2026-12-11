# frozen_string_literal: true

require_relative "../test_helper"
require_relative "oracle_support"
require_relative "oracle/a_set"

# THE TEETH, SMOKED (I67 `quest-state`, AC6's default-suite cell) — ONE rule's predicate
# inverted in a COPY of the index; the mutated decider must disagree with the OLD evaluator
# (the landed boundary_read over the read-once rows) on at least one cell OF THE SETTLE
# GROUP — named by cell. The FULL-enumeration teeth run under `rake routing:oracle`
# (ROUTING_TEETH=<rule name>); this file keeps the default-suite cell cheap (E5).
class RoutingTeethSmokeTest < Minitest::Test
  def test_the_teeth_bite_on_one_group
    name = "loop-entry@settle"
    index = RoutingOracle.mutated_index(name)
    rows = RoutingOracle.seeded_rows(Kquest::App["db.gateway"].connection)
    runner = RoutingOracle.old_evaluator(rows)
    cells = 0
    mismatching = []
    RoutingOracle::SetA.run(label: "teeth-smoke", rows: rows, runner: runner, index: index,
                            limit_groups: [["phase_complete", "settle"]], prefix: "TEETH") do |check, lg|
      RoutingOracle::SetA.each_group_state(lg) do |state, dims|
        cells += 1
        decision = Kquest::Routing.decide(state, index: index)
        old = begin
          RoutingOracle.old_signature(rows, runner, state)
        rescue Kquest::Engine::Error
          :raises
        end
        next if old == :raises

        mismatching << RoutingOracle.cell_name(state.event, state, Array(dims)) if RoutingOracle.new_signature(decision) != old
      end
    end
    puts "TEETH_MUTATION rule=#{name} cells=#{cells} (the smoke's one group)"
    puts "TEETH_RED cells=#{mismatching.size} first=#{mismatching.first&.[](0, 160)}"
    assert_operator mismatching.size, :>=, 1, "a mutated rule produced NO mismatching cell — the oracle is hollow"
    assert_includes mismatching.first, "[phase_complete/settle]", "the mismatching cell is named"
  end
end
