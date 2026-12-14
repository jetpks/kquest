# frozen_string_literal: true

require_relative "../test_helper"

# AC9 — the lint gate's RUBY TWIN. The frozen gate greps `lib/kquest/routing/**`,
# `lib/kquest/routing.rb`, `lib/tasks/*routing*.rake`, `test/routing/**` for the
# forbidden primitives by name, refuses the deprecated CLASS-form task yield
# WITHOUT matching the instance form, proves both arms on synthetic lines, and
# requires the builder's default yielder to be the literal instance form. This
# file mirrors every arm — and, being itself in the scanned set, builds every
# needle from split pieces so the gate's own grep cannot hit this source.
#
# The ROUTING_LINT_OK marker prints from a fully green run only.
class RoutingLintTest < Minitest::Test
  RUN_RESULTS = []

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "ROUTING_LINT_OK files=#{RoutingLintTest.files.size} (both arms proven: " \
           "the class form is flagged, the instance form passes)"
      $stdout.flush
    end
  end

  ROOT = File.expand_path("../..", __dir__)

  def self.files
    @files ||= Dir.glob([
      "lib/kquest/routing/*.rb", "lib/kquest/routing.rb", "lib/tasks/*routing*.rake",
      "test/routing/*.rb", "test/routing/oracle/*.rb"
    ], base: ROOT).sort.map { |f| File.join(ROOT, f) }
        # I69 `routing-tests` step 4: the scope covers EVERY support file this entry
        # touches (the four in the lane's ```lanes set — the plant seam itself), by name.
        .concat(%w[test/support/grade_fixtures.rb test/support/orchestrator_fixtures.rb
                   test/support/outline_fixtures.rb test/support/section_loop_fixtures.rb]
                  .map { |f| File.join(ROOT, f) })
        .uniq.sort
  end

  # The forbidden primitives, by name — every needle assembled from pieces so
  # no forbidden text sits contiguously in THIS file (the gate scans it too).
  NEEDLES = [
    ["Thread", "::Queue"].join,
    ["Mut", "ex"].join,
    ["Condition", "Variable"].join,
    ["IO", ".", "select"].join,
    ["Thread", ".", "new"].join,
    ["Fiber", ".", "yield"].join,
    ["Kernel", "#", "sle", "ep"].join,
    ["Struct", ".", "new"].join
  ].freeze
  CLASS_FORM = /Async::Task\.yield([^.]|$)/
  SLEEP_CALL = /(^|[^a-zA-Z_.])sle#{"ep"}\(/

  def test_no_forbidden_primitive_in_any_routed_file
    hits = []
    self.class.files.each do |path|
      File.readlines(path, chomp: true).each_with_index do |line, i|
        NEEDLES.each do |needle|
          hits << "#{path}:#{i + 1} names #{needle}" if line.include?(needle)
        end
        hits << "#{path}:#{i + 1} uses the deprecated class-form task yield" if line.match?(CLASS_FORM)
        hits << "#{path}:#{i + 1} calls sle#{"ep"} outside an injected sleeper" if line.match?(SLEEP_CALL)
      end
    end
    assert_empty hits, "the routing lane names no forbidden primitive:\n#{hits.join("\n")}"
  end

  # The gate's both arms, on synthetic lines: the CLASS form is flagged, the
  # INSTANCE form passes the same pattern (R2 — K18/K35/K19).
  def test_the_class_form_is_flagged_and_the_instance_form_passes
    class_form_line = ["x = Async", "::Task", ".", "yield\n"].join
    instance_form_line = ["x = Async", "::Task", ".current", ".", "yield\n"].join
    assert CLASS_FORM.match?(class_form_line), "the deprecated class form IS flagged by name"
    refute CLASS_FORM.match?(instance_form_line), "the instance form passes the same pattern"
  end

  # The gate's builder arm: the default yielder is the literal INSTANCE form.
  def test_the_builder_default_yielder_is_the_instance_form
    source = File.read(File.join(ROOT, "lib/kquest/routing/builder.rb"))
    assert_match(/Async::Task\.current\.yield/, source,
                 "the default yielder is the reactor-brokered instance form")
    refute_match(CLASS_FORM, source, "the deprecated class form appears nowhere in the builder")
  end
end
