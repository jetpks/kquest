# frozen_string_literal: true

require_relative "../test_helper"
require "json"

# AC3 (the in-process twin of the gate's command; re-aimed by I68 `router-cutover` — the
# retired seed TSVs are CODE now) — the identifier map is TOTAL:
# every guard identifier in `Kquest::Routing::RULES`' guard texts and every metric the
# 19 rows of `Kquest::Routing::StopRules::RAW` read is exactly one named
# `Kquest::Routing::State` field; the script exits 0 and prints IDENTIFIER_MAP_TOTAL; row
# 93's `verification_clean = false` is reported as the landed raise (R3), never a gap.
class RoutingIdentifierMapTest < Minitest::Test
  RUN_RESULTS = []

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "IDENTIFIER_MAP_TEST_OK identifiers=#{RoutingIdentifierMapTest.guard_count} " \
           "fields=#{Kquest::Routing::Identifiers::INVENTORY.size}"
      $stdout.flush
    end
  end

  class << self
    attr_accessor :guard_count
  end
  self.guard_count = 0

  ROOT = File.expand_path("../..", __dir__)

  # The guard-clause derivation, clause by clause — the script's algorithm
  # (a clause is `<lhs> <op> <rhs>`, a bare identifier, or `none`; a RHS is a
  # number, a literal word, or a dotted config key; anything else is the
  # landed raise).
  def derive
    used = Hash.new { |h, k| h[k] = [] }
    unresolvable = []
    lits = Kquest::Routing::LITERAL_WORDS
    # the ROWS are the code law now: one Rule per landed row, ordinals KEEP their landed
    # numbers (57–60 deleted) — the clause walk is the script's own, keyed by ordinal
    Kquest::Routing::RULES.each do |rule|
      i = rule.ordinal
      guard = rule.guard
      guard.split(/\s+AND\s+/).each do |conj|
        conj.split(/\s+OR\s+/).each do |raw|
          clause = raw.strip.sub(/\s+over\s+\S+\z/, "")
          if (m = clause.match(/\A([a-zA-Z_][a-zA-Z0-9_.]*)\s*(>=|<=|>|<|=)\s*(\S+)\z/))
            used[m[1]] << i
            rhs = m[3]
            next if rhs.match?(/\A\d+(\.\d+)?\z/) || lits.include?(rhs)
            next used[rhs] << i if rhs.match?(/\A(quest|phase|descent|engine|tools|assurance)\.[a-z_]+\z/)

            unresolvable << [i, clause]
          elsif clause == "none"
            next
          elsif clause.match?(/\A[a-zA-Z_][a-zA-Z0-9_.]*\z/)
            used[clause] << i
          else
            unresolvable << [i, clause]
          end
        end
      end
    end
    [used, unresolvable]
  end

  def test_the_map_is_total_over_the_code_law
    inv = Kquest::Routing::Identifiers::INVENTORY
    metrics = Kquest::Routing::Identifiers::STOP_RULE_METRICS
    used, unresolvable = derive
    self.class.guard_count = used.keys.size

    # the stop rows are the code law now: the 8-column RAW (the retired seed's shape, one
    # array per row, rule_id order), the config key at the landed column 7
    stop_rows = Kquest::Routing::StopRules::RAW
    stop_keys = stop_rows.map { |r| r[7] }
    assert_equal 19, stop_rows.size, "19 stop-rule rows, as landed"

    missing = (used.keys - inv.keys)
    assert_empty missing, "every guard identifier is a State field (missing: #{missing.inspect})"
    no_metric = (metrics.values - inv.keys)
    assert_empty no_metric, "every stop-rule metric is a State field (missing: #{no_metric.inspect})"
    bad_keys = (stop_keys - inv.keys - Kquest::Routing::Literals::STOP_RULE_ROWS.map { |r| r[1] })
    assert_empty bad_keys,
                 "every stop-rule threshold key is a field or a stop rule's key (#{bad_keys.inspect})"
    unread = (inv.keys - used.keys - metrics.values)
    assert_empty unread, "every field is read by a guard or a stop rule (unread: #{unread.inspect})"
    state_members = Kquest::Routing::State.members
    absent = inv.values.reject { |f| state_members.include?(f.member) }
    assert_empty absent, "every inventory member exists on State (#{absent.map(&:member).inspect})"

    # row 93 is the landed raise (R3), reported by row — never a silent gap
    assert_includes unresolvable.map(&:first), 93,
                    "row 93's `verification_clean = false` is the unresolvable clause"
    assert_equal [[93, "verification_clean = false"]], unresolvable,
                 "no OTHER clause is unresolvable"
  end

  def test_the_gate_script_exits_zero_and_prints_the_total
    out = IO.popen([RbConfig.ruby, File.join(ROOT, "script/routing_identifiers.rb")],
                   err: [:child, :out], &:read)
    assert_equal true, $CHILD_STATUS.success?, "the identifier script exits non-zero"
    assert_includes out, "IDENTIFIER_MAP_TOTAL", "the script prints the total marker"
  end

  # --json is deleted from ARGV BEFORE the positional reads: the flag alone reads
  # the code law's rows and prints the machine form (exit 0)
  def test_the_json_flag_alone_prints_the_machine_form
    out = IO.popen([RbConfig.ruby, File.join(ROOT, "script/routing_identifiers.rb"), "--json"],
                   err: [:child, :out], &:read)
    assert_equal true, $CHILD_STATUS.success?, "the identifier script exits non-zero with --json alone"
    assert_includes out, "IDENTIFIER_MAP_TOTAL", "the total marker still prints"
    parsed = JSON.parse(out[/^\[.*^\]/m]) # the machine form: one JSON array before the marker
    assert_kind_of Array, parsed, "the --json output parses as JSON"
    assert_equal Kquest::Routing::Identifiers::INVENTORY.size, parsed.size,
                 "the machine form carries the total map (one entry per inventory field)"
  end

  def test_the_printed_summary_names_the_derived_counts
    out = IO.popen([RbConfig.ruby, File.join(ROOT, "script/routing_identifiers.rb")],
                   err: [:child, :out], &:read)
    line = out[/^identifier map: .*$/, 0]
    used, = derive
    assert_equal used.keys.size, line[/(\d+) guard identifiers/, 1].to_i,
                 "the printed guard-identifier count is the derivation's"
    assert_equal Kquest::Routing::Identifiers::STOP_RULE_METRICS.values.uniq.size,
                 line[/(\d+) stop metrics/, 1].to_i,
                 "the printed stop-metric count is the derivation's"
    assert_equal Kquest::Routing::Identifiers::INVENTORY.size,
                 line[/(\d+) fields/, 1].to_i,
                 "the printed field count is the inventory's"
    assert_equal Kquest::Routing::State.members.size, line[/State members (\d+)/, 1].to_i,
                 "the printed member count is the State's"
  end
end
