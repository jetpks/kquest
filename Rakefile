# frozen_string_literal: true

require "hanami/rake_tasks"
require "rake/testtask"

# THE Ruby gate — one process, one TEST database. `rake test` IS `test:serial`
# (the alias below), so `bundle exec rake test` keeps working for every caller.
# The parallel runner that once owned `rake test` (N worker processes on
# per-worker clones of the test database) is DELETED, not optional — operator
# ruling 2026-12-02: "delete the parallel test path and the census. parallel will never work well because of the database. it's a failed experiment."
Rake::TestTask.new("test:serial") do |t|
  t.pattern = "test/**/*_test.rb"
end

# `bundle exec rake test` — the serial suite and nothing else.
desc "Run the test suite — the serial suite (rake test IS test:serial; the parallel runner is deleted)"
task test: "test:serial"

# Add your custom rake tasks to the lib/tasks directory
Rake.add_rakelib "lib/tasks"
