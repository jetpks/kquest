# frozen_string_literal: true

# `rake routing:oracle` — the FULL oracle (I67 `quest-state`, AC5–AC7): `decide` equals the
# landed evaluator over the three state sets' four runs — (a) every group's exhaustive
# enumeration, (s) the sweep's dimensions, (b) the walker's lattice through the REAL builder,
# (c) the ≥ 100,000-state seeded sample — then the decider's measured throughput. The compared
# tuple is the WHOLE R5 tuple (route, firing rule, advisory SEQUENCE, detour, the four zeros).
# The seeded rows are read ONCE (the stand-in dataset, STEER b); only set (b) touches Postgres
# per cell. A landed raise (row 93, R3) counts APART. `ROUTING_TEETH=<rule name>` inverts ONE
# rule's predicate in a copy of the index and the run MUST report ≥ 1 mismatching cell BY NAME
# (AC6) — a run that mutates a rule and reports nothing fails. NOT part of the default suite:
# `test/**/*_test.rb` never loads these sets (E5's cost steer).
desc "The routing oracle: decide EQUALS the landed evaluator over the enumerated sets, with the bound and the throughput printed (ROUTING_TEETH=<rule name> inverts one rule instead)"
task "routing:oracle" do
  $LOAD_PATH.unshift(File.expand_path("../../lib", __dir__)) # the reference's "../lib" resolved lib/lib (named deviation)
  require "hanami/prepare"
  require "kquest/routing"
  require_relative "../../test/routing/oracle_support"
  require_relative "../../test/routing/oracle/a_set"
  require_relative "../../test/routing/oracle/b_set"
  require_relative "../../test/routing/oracle/c_set"

  if (rule = ENV["ROUTING_TEETH"])
    RoutingOracle::Teeth.run(rule)
  else
    RoutingOracle::Run.all
  end
end

module RoutingOracle
  # THE TEETH (AC6): the mutated index over the FULL enumeration vs the unmutated old
  # evaluator — every mismatching cell is the oracle BITE; zero is hollow and fails.
  module Teeth
    module_function

    def run(rule_name)
      index = RoutingOracle.mutated_index(rule_name)
      rows = RoutingOracle.seeded_rows(Kquest::App["db.gateway"].connection)
      runner = RoutingOracle.old_evaluator(rows)
      # N1 (R18(b) reversed): the teeth now count SET (b) again — the cells that differ from
      # the UNMUTATED baseline (set (b) runs twice: the baseline, then the mutated index; a
      # cell counts iff it mismatches under the mutation and not under the baseline). The
      # set-(a) baseline is 0 (proven by set (a) above, now over Enumeration.base — R23).
      $stdout.puts "TEETH_MUTATION rule=#{rule_name} baseline=unmutated set_a=enumeration_vs_old " \
                   "set_b=cells_differing_from_the_unmutated_baseline"
      $stdout.flush
      _cells, mismatches, _raises, _wrong, _secs =
        SetA.run(label: "teeth", rows: rows, runner: runner, index: index, prefix: "TEETH") do |check, _lg|
          SetA.each_group_state { |state, dims, assignment| check.call(state, dims, assignment) }
        end
      a_count = mismatches[:count]
      _b_cells, _b_ids, _b_cfgs, b_baseline, _b_secs = SetB.run(print: false)
      _b_cells, _b_ids, _b_cfgs, b_mutated, _b_secs = SetB.run(print: false, index: index)
      b_count = b_mutated[:count] - b_baseline[:count]
      count = a_count + b_count
      if count.zero?
        $stdout.puts "TEETH_RED cells=0 set_a=#{a_count} set_b=#{b_count} first=none — the oracle is hollow"
        $stdout.flush
        exit 1
      end
      first = a_count.positive? ? mismatches[:samples].first : "set_b cell differing from the baseline"
      $stdout.puts "TEETH_RED cells=#{count} set_a=#{a_count} set_b=#{b_count} first=#{first.to_s[0, 200]}"
      $stdout.flush
    end
  end

  # THE WHOLE RUN (AC5/AC7): the four sets, then the throughput, then the bound and the
  # sentinel. ORACLE_OK prints ONLY from a fully green run.
  module Run
    module_function

    def all
      rows = RoutingOracle.seeded_rows(Kquest::App["db.gateway"].connection)
      runner = RoutingOracle.old_evaluator(rows)
      rules = Kquest::Routing::RULES.size
      families = Kquest::Routing::RULES.map(&:family).uniq.size
      mismatches = 0
      samples = []
      raises = 0
      wrong = 0
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      _c, mm, r, w, _s = SetA.run(label: "a", rows: rows, runner: runner) do |check, _lg|
        SetA.each_group_state { |state, dims, assignment| check.call(state, dims, assignment) }
      end
      mismatches += mm[:count]
      samples += mm[:samples]
      raises += r
      wrong += w

      _c, mm, w, _s = SetS.run(rows: rows, runner: runner)
      mismatches += mm[:count]
      samples += mm[:samples]
      wrong += w

      _c, _i, _cf, mm, _s = SetB.run
      mismatches += mm[:count]
      samples += mm[:samples]

      _c, mm, r, w, _s = SetC.run(rows: rows, runner: runner)
      mismatches += mm[:count]
      samples += mm[:samples]
      raises += r
      wrong += w

      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
      throughput
      $stdout.puts format("ORACLE_RUNTIME total=%.1fs", seconds)
      $stdout.flush
      if mismatches.zero? && wrong.zero?
        $stdout.puts "ORACLE_OK rules=#{rules} families=#{families} mismatches=0 landed_raises=#{raises}"
        $stdout.flush
      else
        $stdout.puts "ORACLE_RED mismatches=#{mismatches} wrong_unresolvable=#{wrong} first=#{samples.first.to_s[0, 200]}"
        $stdout.flush
        exit 1
      end
    end

    # The pure decider's throughput: decisions per second on the seeded random set.
    def throughput(n: 20_000, seed: 42)
      rng = Random.new(seed)
      states = Array.new(n) { |i| SetC.random_state(rng, i) }
      decided = nil
      GC.start
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      states.each { |s| decided = Kquest::Routing.decide(s) }
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
      raise "the throughput run decided nothing" unless decided

      $stdout.puts format("DECIDE_THROUGHPUT decisions_per_second=%.0f n=%d seconds=%.4f", n / elapsed, n, elapsed)
      $stdout.flush
    end
  end
end
