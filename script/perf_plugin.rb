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
