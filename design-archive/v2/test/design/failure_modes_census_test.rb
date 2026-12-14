# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"

# The I04 failure-modes census (the check-failure-modes.sh law as ordinary
# Minitest — I29 item G): the handling table's structure (exact 7-column
# header, 7 fields per row, no empty cell, at least 12 rows), FM ids unique
# and sequential with the closed class vocabulary, and (†) every evidence
# citation resolves — the 14 `repos/fast-llm/gems/completions/…` citations
# are SPACE-ROOT-relative (the space_root walk is the repair the shell
# checker cannot do from the clone) with the § anchor present in the file.
class FailureModesCensusTest < Minitest::Test
  HEADER = %w[id signature class required_behavior max_retries_or_bound evidence destination].freeze
  TSV = File.join(DesignCensus.iteration("I04-agent-loop"), "artifacts", "failure-modes.tsv")
  CLASSES = %w[retryable terminal wedge-guard budget-guard].freeze

  def table
    @table ||= DesignCensus.tsv(TSV, HEADER)
  end

  def test_the_failure_modes_table_structure
    assert_operator table[:rows].size, :>=, 12, "failure modes (the >= 12 floor)"
    table[:rows].each_with_index do |row, i|
      assert_equal 7, row.size, "row #{i + 2}: #{row.size} fields (expected 7)"
      row.each_with_index do |cell, col|
        refute_match(/\A\s*\z/, cell, "row #{i + 2} col #{col + 1} (#{HEADER[col]}): empty cell")
      end
    end
  end

  def test_the_failure_mode_ids_are_sequential_and_classes_in_enum
    ids = table[:rows].map { |r| r[0] }
    assert_equal ids, ids.uniq, "duplicate FM ids: #{(ids - ids.uniq).join(' ')}"
    ids.each_with_index do |id, i|
      assert_equal format("FM-%02d", i + 1), id, "row #{i + 2} id is '#{id}' (expected #{format('FM-%02d', i + 1)})"
    end
    table[:rows].each_with_index do |row, i|
      assert_includes CLASSES, row[2], "row #{i + 2}: class '#{row[2]}' outside the enum"
    end
  end

  def test_every_evidence_citation_resolves
    skip "space root absent — the evidence paths are space-root-relative" unless DesignCensus.space_root
    table[:rows].each do |row|
      cell = row[5]
      path, anchor = cell.split(" §", 2)
      refute_empty path.to_s.strip, "#{row[0]}: evidence cell has no path"
      assert cell.include?(" §"), "#{row[0]}: evidence cell lacks a ' §<section>' marker"
      ok, resolved = resolve_path(path.strip)
      assert ok, "#{row[0]}: evidence path does not resolve: #{path}"
      assert File.read(resolved).include?(anchor.to_s),
             "#{row[0]}: section marker '#{anchor}' not found in #{path}"
    end
  end

  private

  # absolute, repo-root-relative, or space-root-relative (the checker's
  # resolve_path with the census's repos/-based space root walk).
  def resolve_path(path)
    return [true, path] if File.exist?(path)
    return [true, File.join(DesignCensus::REPO_ROOT, path)] if File.exist?(File.join(DesignCensus::REPO_ROOT, path))

    sr = DesignCensus.space_root
    return [true, File.join(sr, path)] if sr && File.exist?(File.join(sr, path))

    [false, nil]
  end
end
