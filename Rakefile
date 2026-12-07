# frozen_string_literal: true

require "hanami/rake_tasks"
require "rake/testtask"

# THE Ruby gate — one process, one TEST database. `rake test` IS `test:serial` (the alias below). The SECOND command is `rake test:parallel` (lib/tasks/parallel_tests.rake): the same suite in N worker processes, each on its own database clone — a cross-check of the serial gate, never the gate itself (I29 suite-isolation, behind structural isolation).
Rake::TestTask.new("test:serial") do |t|
  t.pattern = "test/**/*_test.rb"
end

# `bundle exec rake test` — the serial suite and nothing else.
desc "Run the test suite — the serial suite (rake test IS test:serial; rake test:parallel and rake test:sweep are second commands)"
task test: "test:serial"

# Add your custom rake tasks to the lib/tasks directory
Rake.add_rakelib "lib/tasks"
