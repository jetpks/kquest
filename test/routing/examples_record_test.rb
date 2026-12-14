# frozen_string_literal: true

require_relative "../test_helper"

# THE FROZEN RECORD'S OWN SHAPE (I68 `router-cutover`, AC2) — test/routing/examples_record.rb
# is the 60 named examples' expected (rule, target, exit) as the LANDED reader answered them
# at the pre-cutover tip. This file replays the RECORD itself: exactly 60 lines, each the
# literal `  EXAMPLE <name> <rule> <target> <exit>` shape, names unique, every answered rule a
# rule of the code law, every target a legal Vocabulary target. (`examples_test.rb` replays
# the record's EXPECTATIONS against `decide`; this file pins the record's SHAPE — a mangled
# record fails here, loudly, before any replay can lie.)
class RoutingExamplesRecordTest < Minitest::Test
  # marker honesty (hold §4 S4 / R24): EXAMPLES_RECORD_OK prints ONLY from a fully green run
  # of THIS file — failures AND errors — through the sibling idiom (builder_wiring_test.rb).
  RUN_RESULTS = []

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "EXAMPLES_RECORD_OK n=#{LINES.size}"
      $stdout.flush
    end
  end

  # the record is DATA, not loadable Ruby: read its text and keep the EXAMPLE lines only
  LINES = File.readlines(File.expand_path("examples_record.rb", __dir__), chomp: true)
              .select { |l| l.match?(/^\s{2}EXAMPLE /) }.freeze

  # one parsed line: [name, rule, target, exit] (the `-` sentinel = the landed reader
  # matched NO row — the loud fallback / the briefing await)
  FIELDS = LINES.map { |l| l.strip.sub(/\AEXAMPLE /, "").split(" ") }.freeze

  def test_the_record_is_60_example_lines_in_the_landed_shape
    assert_equal 60, LINES.size, "the record carries exactly 60 EXAMPLE lines"
    fields = FIELDS
    malformed = LINES.each_with_index.filter_map do |line, i|
      # the literal shape: two-space indent, EXAMPLE, four whitespace-separated fields
      next unless line.match?(/\A  EXAMPLE [a-z0-9@.\-]+ (\S+) (\S+) (\S+)\z/)
      next if fields[i].size == 4

      "line #{i + 1}: #{line.inspect} is not `  EXAMPLE <name> <rule> <target> <exit>`"
    end
    assert_empty malformed, "every line is the landed shape:\n#{malformed.join("\n")}"
    names = fields.map(&:first)
    assert_equal names, names.uniq, "the example names are unique"
    assert names.all? { |n| n.match?(/\A[a-z0-9@.\-]+\z/) }, "every name is a bare example word"
  end

  def test_the_record_names_only_rules_and_targets_the_code_law_carries
    rules = Kquest::Routing::RULES.map(&:name)
    targets = Kquest::Routing::Vocabulary::TARGETS
    unknown_rules = FIELDS.filter_map { |f| f[1] unless f[1] == "-" || rules.include?(f[1]) }
    assert_empty unknown_rules,
                 "every answered rule is a Kquest::Routing::RULES name (#{unknown_rules.inspect})"
    bad_targets = FIELDS.filter_map { |f| f[2] unless f[2] == "-" || targets.include?(f[2]) }
    assert_empty bad_targets,
                 "every answered target is a Vocabulary::TARGETS target (#{bad_targets.inspect})"
    bad_exits = FIELDS.filter_map { |f| f[3] unless f[3] == "-" || Kquest::Routing::ExitLabels::ALL.include?(f[3]) }
    assert_empty bad_exits,
                 "every answered exit is a label a rule of the code law carries (#{bad_exits.inspect})"
    # the `-` sentinel: the landed reader matched no row — the loud fallback / the briefing await
    dashes = FIELDS.count { |f| f[1] == "-" }
    assert_operator dashes, :>=, 1, "the `-` sentinel is in use (the no-match examples stand)"
    assert_equal FIELDS.count { |f| f[1] == "-" }, FIELDS.count { |f| f[2] == "-" && f[3] == "-" },
                 "a `-` rule rides with `-` target and `-` exit (the no-match shape)"
  end
end
