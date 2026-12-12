# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"

# The I05 fixture census (the check-fixtures.sh law as ordinary Minitest —
# I29 item G): every fixture file parses against the STRICT format, the
# 28 / 85 / 2 inventory floors, every tool registered, and (†) every
# EVIDENCE cell resolves — repo-relative under the design root, or
# space-root-relative for the repos/fast-llm citations (the loop's machines
# always resolve; an absent space root skips honestly).
class FixturesCensusTest < Minitest::Test
  FIXDIR = File.join(DesignCensus.iteration("I05-tool-surface"), "artifacts", "fixtures")

  def parsed
    @parsed ||= Dir.glob(File.join(FIXDIR, "*.md")).sort.map do |path|
      [File.basename(path, ".md"), DesignCensus.fixture(path)]
    end
  end

  def test_every_fixture_file_parses_the_strict_format
    assert_operator parsed.size, :>=, 1, "the fixtures dir carries files"
    tools = []
    parsed.each do |base, fx|
      assert_equal 1, fx[:header_count], "#{base}: exactly one `## ` header"
      assert_equal base, fx[:tool], "#{base}: the header matches the file name"
      assert fx[:canonical_ok], "#{base}: the canonical section has a non-empty fenced block"
      ids = fx[:refusals].map { |r| r[:id] }
      assert_equal ids, ids.uniq, "#{base}: refusal class ids unique per file"
      fx[:refusals].each do |r|
        assert_equal 1, r[:refusal_count], "#{base} refusal '#{r[:id]}': exactly one REFUSAL: line"
        assert r[:refusal_in_fence], "#{base} refusal '#{r[:id]}': the REFUSAL: line is inside a fenced block"
        assert r[:refusal_text], "#{base} refusal '#{r[:id]}': the REFUSAL text is non-empty"
        assert_equal 1, r[:evidence_count], "#{base} refusal '#{r[:id]}': exactly one EVIDENCE: line"
        refute_nil r[:evidence], "#{base} refusal '#{r[:id]}': carries an evidence cell"
      end
      tools << fx[:tool]
    end
    assert_empty tools.uniq - tools, "tool headers globally unique"
  end

  def test_the_census_floors_hold
    tools = parsed.map { |_, fx| fx[:tool] }
    refusals = parsed.sum { |_, fx| fx[:refusals].size }
    answers = parsed.sum { |_, fx| fx[:answers] }
    assert_operator tools.size, :>=, 28, "tools (the 28-tool I05 surface)"
    assert_operator refusals, :>=, 85, "refusal sections"
    assert_operator answers, :>=, 2, "answer segments"
  end

  def test_every_fixture_tool_is_a_registered_tool
    registered = Kquest::Tools::Texts.tool_names
    parsed.each do |base, fx|
      assert_includes registered, fx[:tool], "#{base}: the tool is registered"
    end
  end

  def test_every_evidence_cell_resolves
    skip "space root absent — the evidence paths are space-root-relative" unless DesignCensus.space_root
    checked = 0
    parsed.each do |base, fx|
      fx[:refusals].each do |r|
        ok, detail = DesignCensus.resolve_evidence(r[:evidence].to_s)
        assert ok, "#{base} refusal '#{r[:id]}': EVIDENCE #{detail}"
        checked += 1
      end
    end
    assert_operator checked, :>=, 85, "evidence cells checked"
  end
end
