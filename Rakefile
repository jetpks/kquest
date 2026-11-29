# frozen_string_literal: true

require "hanami/rake_tasks"
require "rake/testtask"

# The single-process suite — CI, debugging, one-file runs. The `test` gate
# itself is the parallel runner in lib/tasks/parallel_tests.rake (per-worker
# isolated databases; the command `bundle exec rake test` is unchanged).
Rake::TestTask.new("test:serial") do |t|
  t.pattern = "test/**/*_test.rb"
end

# Add your custom rake tasks to the lib/tasks directory
Rake.add_rakelib "lib/tasks"
