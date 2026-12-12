# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"

# The I06 transitions census (both TSVs; the live seeds copy is the law of
# record, the design copy never moves — I29 item G): structure (the exact
# 6-column header, 6 fields per row, the enum vocabularies, non-empty guard)
# and first-match order over each copy, plus reachability in the LIVE table.
#
# The two copies carry the two ratified ends of the I21 reorder:
#   * the DESIGN copy keeps the I06 P-PRIO law — every `any-*` wildcard stop
#     row BEFORE every specific succession row (check-transitions.sh §2); and
#     its enum vocabulary is the checker's own four `*_ENUM` lines (read at
#     run time, never hand-copied);
#   * the LIVE copy keeps the reorder law — every `any-*` row BELOW every
#     specific row (first applicable row fires; the kind-specific budget rows
#     evaluate before the wildcard they compete with — the I21 reorder
#     census's law, also pinned by seed_contract_test's 43/7 split), and its
#     leg vocabulary is the checker's enums PLUS the closed I19–I21 extension
#     sets pinned below (the seeds are the law of record; a leg value outside
#     both is a defect).
class TransitionsCensusTest < Minitest::Test
  COLUMNS = %w[from_phase event guard to_phase phase_kind_exit evidence].freeze
  DESIGN_TSV = File.join(DesignCensus.iteration("I06-quest-process"), "artifacts", "transitions.tsv")
  LIVE_TSV = File.join(DesignCensus::REPO_ROOT, "config", "db", "seeds", "transitions.tsv")
  TERMINALS = %w[quest-done paused stopped].freeze

  # The wildcard expansions (check-transitions.sh's expand()): a wildcard
  # from_phase stands for the machine phases it covers.
  WILDCARDS = {
    "any-phase" => %w[briefing-init decompose frontier-build descent synthesis verification],
    "any-work-phase" => %w[decompose frontier-build descent],
    "any-finisher-phase" => %w[synthesis verification]
  }.freeze

  # The live table's closed leg extensions beyond the I06 checker enums, with
  # their introducing iterations: the phase kinds (I19 `settle`, I21
  # `explore-survey`, descent-drain, corroborate, I30 `remediate` — I01 DR-32)
  # and their exit disciplines (`graph-remediate`, `remediated-return`).
  LIVE_FROM_TO_EXTENSIONS = %w[corroborate descent-drain explore remediate settle survey].freeze
  LIVE_EXIT_EXTENSIONS = %w[budget-done corroborate-repeat drain-entry drain-repeat
                            explore-repeat graph-remediate queue-drained-exit remediated-return
                            settle-repeat survey-repeat].freeze

  ENUM_NAMES = %w[FROM_ENUM EVENT_ENUM TO_ENUM EXIT_ENUM].freeze

  def enums
    @enums ||= begin
      text = File.read(File.join(DesignCensus.iteration("I06-quest-process"), "artifacts", "check-transitions.sh"))
      ENUM_NAMES.to_h do |name|
        line = text[/^#{name}="([^"]*)"/, 1]
        raise "no #{name} in check-transitions.sh" unless line

        [name, line.split.sort]
      end
    end
  end

  def assert_structure(path, extended:)
    tsv = DesignCensus.tsv(path, COLUMNS)
    allowed = {
      "from_phase" => enums["FROM_ENUM"] + (extended ? LIVE_FROM_TO_EXTENSIONS : []),
      "event" => enums["EVENT_ENUM"],
      "to_phase" => enums["TO_ENUM"] + (extended ? LIVE_FROM_TO_EXTENSIONS : []),
      "phase_kind_exit" => enums["EXIT_ENUM"] + (extended ? LIVE_EXIT_EXTENSIONS : [])
    }
    tsv[:rows].each_with_index do |row, i|
      assert_equal 6, row.size, "#{path} row #{i + 2}: #{row.size} fields (expected 6)"
      refute_empty row[2], "#{path} row #{i + 2}: empty guard"
    end
    allowed.each do |col, vocabulary|
      i = COLUMNS.index(col)
      outside = tsv[:rows].map { |r| r[i] }.uniq - vocabulary
      assert_empty outside, "#{path}: #{col} values outside the #{'extended ' if extended}enum: #{outside.join(' ')}"
    end
    tsv
  end

  # The design copy's P-PRIO: the wildcard stop block precedes all specific
  # rows in file order.
  def assert_design_order(path)
    tsv = DesignCensus.tsv(path, COLUMNS)
    last_any = tsv[:rows].rindex { |r| r[0].start_with?("any-") }
    first_specific = tsv[:rows].index { |r| !r[0].start_with?("any-") }
    refute_nil last_any, "#{path}: carries wildcard rows"
    refute_nil first_specific, "#{path}: carries specific succession rows"
    assert_operator last_any, :<, first_specific,
                    "#{path}: P-PRIO violated — last any-* row at #{last_any + 2}, " \
                    "first specific row at #{first_specific + 2} (stop rows must come first)"
  end

  # The live copy's reorder law: every any-* row sits BELOW every specific
  # row (first applicable row fires — the I21 reorder).
  def assert_live_order(path)
    tsv = DesignCensus.tsv(path, COLUMNS)
    first_any = tsv[:rows].index { |r| r[0].start_with?("any-") }
    last_specific = tsv[:rows].rindex { |r| !r[0].start_with?("any-") }
    refute_nil first_any, "#{path}: carries wildcard rows"
    refute_nil last_specific, "#{path}: carries specific succession rows"
    assert_operator first_any, :>, last_specific,
                    "#{path}: reorder law violated — first any-* row at #{first_any + 2} sits above " \
                    "a specific row (last specific at #{last_specific + 2})"
  end

  def test_the_design_copy_carries_the_structure_law
    assert_structure(DESIGN_TSV, extended: false)
  end

  def test_the_design_copy_keeps_the_p_prio_order
    assert_design_order(DESIGN_TSV)
  end

  def test_the_live_seeds_copy_carries_the_structure_law
    assert_structure(LIVE_TSV, extended: true)
  end

  def test_the_live_seeds_copy_keeps_the_reorder_law
    assert_live_order(LIVE_TSV)
  end

  def test_every_machine_node_is_reachable_in_the_live_table
    tsv = DesignCensus.tsv(LIVE_TSV, COLUMNS)
    edges = []
    tsv[:rows].each do |row|
      to = row[3]
      next if TERMINALS.include?(to)

      WILDCARDS.fetch(row[0], [row[0]]).each { |src| edges << [src, to] }
    end
    # The live machine's entry kinds (no in-edge from another entry):
    # briefing-init is the start; decompose is the build cycle's entry (the
    # worker's first phase — the mode rows replaced the direct
    # briefing-init→decompose edge).
    roots = %w[briefing-init decompose]
    reached = roots.dup
    loop do
      frontier = edges.select { |s, _| reached.include?(s) }.map(&:last).uniq - reached
      break if frontier.empty?

      reached += frontier
    end
    machine_nodes = (tsv[:rows].flat_map { |r| [r[0], r[3]] }.flat_map { |v| WILDCARDS.fetch(v, [v]) }.uniq -
                     TERMINALS).sort
    machine_nodes.each do |node|
      assert_includes reached, node, "#{node} is NOT reachable from the entry kinds (dead law)"
    end
    assert_includes tsv[:rows].map { |r| r[3] }, "quest-done", "quest-done never targeted — the machine has no completion"
  end
end
