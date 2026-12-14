# frozen_string_literal: true

# `rake test:perf` — the serial suite under the per-test timing reporter
# (script/perf_plugin.rb). A MEASUREMENT, never a gate: the gate is
# `rake test:serial`. `TEST=<file>[,<file>…]` narrows the run (the
# `rake test:serial TEST=` shape); `PERF_OUT=<path prefix>` names the two
# output files (`<prefix>.classes`, `<prefix>.tests`; default `tmp/perf`).
# Prints the wall/CPU split so the next wait is found by measurement.
# I69 `routing-tests` (D6): the run now also ENFORCES the per-class budget
# line `script/perf_budget.txt` — every class's seconds <= N, else
# `PERF_BUDGET_RED …` and a non-zero exit (the wall itself stays a
# measurement line; the budget is the regression guard).
desc "Run the serial suite under the timing reporter (PERF_OUT=<prefix> → <prefix>.classes/.tests; TEST=<file,…> narrows) and enforce the script/perf_budget.txt per-class budget"
task "test:perf" do
  require "rbconfig"
  require "fileutils"
  out = File.expand_path(ENV.fetch("PERF_OUT", "tmp/perf"))
  FileUtils.mkdir_p(File.dirname(out))
  files = ENV["TEST"] ? ENV["TEST"].split(",") : FileList["test/**/*_test.rb"].sort
  abort "test:perf: no test files" if files.empty?
  plugin = File.expand_path("script/perf_plugin.rb")
  cmd = [RbConfig.ruby, "-Itest", "-Ilib", "-r#{plugin}",
         "-e", "ARGV.each { |f| require File.expand_path(f) }", *files]

  before = Process.times
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  ok = system(*cmd)
  wall = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  after = Process.times
  # The suite is the CHILD process: its CPU is the waited-children delta.
  cpu = (after.cutime - before.cutime) + (after.cstime - before.cstime)
  puts format("PERF wall %.1fs · cpu %.1fs (user %.1f + sys %.1f) · %.0f%% of wall · %s · %s",
              wall, cpu, after.cutime - before.cutime, after.cstime - before.cstime,
              wall.positive? ? 100.0 * cpu / wall : 0.0, out + ".classes", out + ".tests")
  # D6: the budget line joins the suite. The parent loads the plugin for the
  # enforcement (the child loaded it only as a reporter) and reads the SAME
  # `.classes` file the run just wrote — the guard cannot drift from the
  # measurement. A RED exits non-zero from HERE, after the wall line printed.
  require plugin
  PerfBudget.enforce(out + ".classes")
  exit(ok ? 0 : 1)
end
