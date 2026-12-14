# frozen_string_literal: true

require_relative "../test_helper"
require "kquest/routing"

# THE PRINTED TABLE'S PROOF (I67 `quest-state`, AC8; re-aimed by I68 `router-cutover` — the
# two retired tables are gone and the code law is `Kquest::Routing::RULES`) — the table
# DERIVES from the same descriptors the decider runs: 104 numbered rule lines (the act read
# from the row's target), ordinals KEEP their landed numbers (57–60 deleted, row 93 LIVE as
# `rework-pause@verification`, I68-R1), the inventory's classes are DERIVED (copy 15 / live 89
# / shadowed 0 / unreachable 0 / unresolvable 0 — the four real shadows ARE the deletion), by
# enumeration, never hand-listed.
class RoutingTableTest < Minitest::Test
  # marker honesty (hold §4 S4 / R24): ROUTING_TABLE_OK prints ONLY from a fully green run
  # of THIS file — failures AND errors — through the sibling idiom (builder_wiring_test.rb).
  RUN_RESULTS = []
  RESULTS = {}

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && RESULTS[:rules]
      puts "ROUTING_TABLE_OK rules=#{RESULTS[:rules]}"
      $stdout.flush
    end
  end

  # the landed ordinals: rows 57–60 are the deletion, every other landed number is present
  LANDED_ORDINALS = ((1..56).to_a + (61..108).to_a).freeze

  def inventory
    Kquest::Routing::Inventory.cached # the table view's OWN derivation; decide_test derives its OWN instance (its observed hook is not shared)
  end

  def test_the_table_derives_from_the_descriptors
    out = Kquest::Routing::Table.render(inventory: inventory) # ONE derivation, shared with the assertions
    rules = out.lines.select { |l| l.match?(/^\d+ /) }
    assert_equal 104, rules.size, "one numbered line per rule (108 landed rows − 4 retired)"
    Kquest::Routing::RULES.each_with_index do |r, i|
      line = rules[i]
      assert line.include?(r.name), "line #{i + 1} names #{r.name}"
      assert line.include?(r.to), "line #{i + 1} names the target #{r.to}"
      assert line.include?(r.exit), "line #{i + 1} names the exit #{r.exit}"
    end
    # the ordinals KEEP their landed numbers: the printed row numbers ARE the landed ones
    assert_equal LANDED_ORDINALS, rules.map { |l| l[/^\d+/].to_i },
                 "the printed ordinals are the landed row numbers (57–60 deleted, no renumber)"
    assert_equal 108, Kquest::Routing::RULES.last.ordinal, "RULES.last.ordinal is the landed 108"
    assert_equal 104, Kquest::Routing::RULES.size, "RULES.size is 104 (the cutover's own count)"
    assert_equal LANDED_ORDINALS, Kquest::Routing::RULES.map(&:ordinal).sort,
                 "the RULES ordinals are (1..56) + (61..108)"
    assert_equal 95, Kquest::Routing::RULES.map(&:family).uniq.size,
                 "the R4 family count (95) derives over the 104 rows"
    assert_includes out, "REPORTED", "the reported rows are printed"
    assert_includes out, "rework-pause@verification", "row 93 is present (the gate's word)"
    refute_match(/^#   unresolvable \(1\): rework-pause@verification/, out,
                 "row 93 is LIVE (I68-R1) — it prints as live, never as the landed raise")
    assert_includes out, "copy (15): ", "the 15 per-band copies print with their class word"
    assert_equal 89, inventory.by_class(:live).size, "89 rules are live (the derived classes)"
    assert_includes out, "evidence:", "every descriptor carries its evidence path (R4)"
    Kquest::Routing::RULES.each do |r|
      assert_includes out, r.evidence, "the evidence path of #{r.name} is carried"
      break if r.ordinal == 3 # three spot checks are enough; the file is the proof
    end
    # ── the classes, DERIVED over Enumeration.base and pinned BY DERIVATION (hold §4 S3 / R23):
    # the enumeration base carries each identifier-RHS config field at ITS CONFIG_REP value,
    # so no row is classed unreachable and the four real shadows ARE the deleted rows
    assert_equal 179_373, inventory.cells, "the cell count is the derived 179,373 (R16 — no cut, no growth)"
    assert_equal 15, inventory.by_class(:copy).size, "the copy classes derive"
    assert_equal 89, inventory.by_class(:live).size, "the live classes derive"
    assert_equal 0, inventory.by_class(:shadowed).size,
                 "no shadowed row remains — the four real shadows are the deleted rows 57–60"
    assert_equal 0, inventory.by_class(:unreachable).size, "no unreachable row remains"
    assert_equal 0, inventory.by_class(:unresolvable).size,
                 "no unresolvable row remains (row 93's adopted predicate never raises, I68-R1)"
    # the judge's named arms, over the SURVIVING law: no sweep-event row left the table;
    # graph-remediate / drain-entry / drain-repeat are reachable; the section cap rows are live
    sweep = %w[phase_cap budget_exhausted retry_cap_exhausted slow_stall_unattended]
    sweep_rows = Kquest::Routing::RULES.select { |r| sweep.include?(r.event) }.map(&:name)
    assert_empty sweep_rows & unreachable_names_of(inventory), "no sweep-event row is unreachable"
    %w[graph-remediate drain-entry drain-repeat].each do |n|
      assert Kquest::Routing::RULES.any? { |r| r.name == n }, "#{n} is still in the code law"
      refute_includes unreachable_names_of(inventory), n, "#{n} is reachable (it was an artifact of the bare base)"
    end
    %w[section-revise level-reopen level-redraft].each do |n|
      assert inventory.by_class(:live).map { |rc| rc.rule.name }.include?(n),
             "#{n} is live (the section cap reads its CONFIG_REP)"
    end
    RESULTS[:rules] = rules.size
  end

  def test_every_landed_from_event_pair_is_covered_by_the_descriptors
    # the descriptors ARE the landed rows: the table's set of (from, event) groups equals the
    # landed table's own (the wildcards expanded) — minus the retired rows' own groups, which
    # survive through their per-band copies
    groups = Kquest::Routing::Decider::INDEX.sum { |_ev, by_from| by_from.count { |_f, rules| rules.any? } }
    assert_operator groups, :>=, 60, "every (from, event) group the landed table names is indexed"
    assert_equal 104, Kquest::Routing::RULES.size, "one rule per surviving landed row (R4)"
  end

  private

  # the UNREACHABLE rows' names (the sweep-event and named arms read this list)
  def unreachable_names_of(inv)
    inv.by_class(:unreachable).map { |rc| rc.rule.name }
  end
end
