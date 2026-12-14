# frozen_string_literal: true

# The per-test timing reporter for `rake test:perf` (I28 suite-deadline) — a
# Minitest plugin, loaded with `-r` (never by the suite itself):
#
#   PERF_OUT=<abs>/perf HANAMI_ENV=test bundle exec rake test:perf
#
# Writes `<PERF_OUT>.classes` (per-class seconds + counts, slowest first) and
# `<PERF_OUT>.tests` (the 60 slowest tests); the summary line is unchanged.
# A MEASUREMENT, never a gate — the gate is `rake test:serial`.
require "minitest"

class PerfReporter < Minitest::AbstractReporter
  def initialize(out) = (@out = out; @t = Hash.new(0.0); @n = Hash.new(0); @tests = [])

  def record(result)
    k = result.respond_to?(:klass) ? result.klass : result.name.to_s.split("#").first
    @t[k] += result.time.to_f
    @n[k] += 1
    @tests << [result.time.to_f, k, result.name]
  end

  def report
    File.write(@out + ".classes", @t.sort_by { |_, v| -v }.map { |k, v| format("%8.3f %4d %s", v, @n[k], k) }.join("\n"))
    File.write(@out + ".tests", @tests.sort_by { |t, _, _| -t }.first(60).map { |t, k, n| format("%7.3f %s#%s", t, k, n) }.join("\n"))
  end
end

module Minitest
  def self.plugin_perf_init(options) = (self.reporter << PerfReporter.new(ENV.fetch("PERF_OUT")))
end
Minitest.extensions << "perf"

# I69 `routing-tests` (D6): the per-class BUDGET line. `script/perf_budget.txt` carries
# `N=<seconds>` (+ its derivation and the tip profile's top-10 classes as comments);
# after a `test:perf` run EVERY class's seconds must be <= N or the run fails loudly:
#
#   PERF_BUDGET_RED class=<klass> seconds=<s> budget=<N>   (one per violation, non-zero exit)
#   PERF_BUDGET_OK max=<top> budget=<N> classes=<n>        (a green run, column-zero sentinel)
#
# N's derivation (D6): the post-conversion profile's slowest class, rounded UP to the
# next whole second, floor 2 s, ceiling 20 s — so the shipped N can never be vacuous
# and can never be met only by capping. The enforcement reads the SAME per-class file
# the measurement wrote (`.classes`), so the guard and the measurement cannot drift.
module PerfBudget
  BUDGET_FILE = File.expand_path("perf_budget.txt", __dir__) # script/perf_budget.txt

  module_function

  # The budget N — the first `N=` line of the budget file (the derivation comments
  # above it never start with N=). A missing or unparseable file aborts loudly.
  def n(file: BUDGET_FILE)
    line = File.readlines(file).find { |l| l.start_with?("N=") }
    abort "PERF_BUDGET_FILE_RED #{file}: no N= line" unless line

    value = line.delete_prefix("N=").strip
    abort "PERF_BUDGET_FILE_RED #{file}: N=#{value.inspect} is not a number" unless value.match?(/\A\d+(\.\d+)?\z/)

    value.to_f
  end

  # Enforce the budget over one `.classes` file (the measurement's own output):
  # every violating class prints its RED line, the exit is non-zero; a green run
  # prints the single OK sentinel. `out` and `abort_run` are injected so the rake
  # task owns the stream and the exit (the plugin stays loadable by the child too).
  def enforce(classes_file, out: $stdout, abort_run: ->(_msg) { exit 1 })
    n = self.n
    rows = File.readlines(classes_file).filter_map do |l|
      secs, _tests, klass = l.strip.split(/\s+/, 3)
      next unless klass

      [klass, secs.to_f]
    end
    abort_run.call("PERF_BUDGET_FILE_RED #{classes_file}: no classes measured") if rows.empty?

    violations = rows.select { |_, secs| secs > n }
    violations.each { |klass, secs| out.puts format("PERF_BUDGET_RED class=%s seconds=%.3f budget=%d", klass, secs, n) }
    return abort_run.call("PERF_BUDGET_RED violations=#{violations.size} budget=#{n}") unless violations.empty?

    top, max = rows.max_by { |_, secs| secs }
    out.puts format("PERF_BUDGET_TOP class=%s seconds=%.3f", top, max)
    out.puts format("PERF_BUDGET_OK max=%.3f budget=%d classes=%d", max, n, rows.size)
  end
end
