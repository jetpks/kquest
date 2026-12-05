# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"

# The I01–I08 coverage census (the eight check-coverage.sh laws as ordinary
# Minitest — I29 item G): each iteration's DESIGN.md traceability covers its
# R-range exactly once (the range READ from the checker's own header line —
# never a hand-copied table), statuses are the closed vocabulary, DEFERRED
# rows name a destination ENTRY, DECISIONS.md parses (sequential DR ids,
# non-empty Decision / Rationale / Alternatives considered, Options +
# Recommendation on every OPERATOR-RULING-NEEDED record), and the three
# schema-bearing iterations carry ERD/DDL parity.
class CoverageCensusTest < Minitest::Test
  PARITY_SCHEMA = {
    "I01-core-model" => "schema.sql",
    "I02-cross-quest" => "schema-i02.sql",
    "I03-retrieval" => "schema-i03.sql"
  }.freeze

  def r_range(dir)
    checker = File.join(dir, "artifacts", "check-coverage.sh")
    m = File.read(checker).match(/R-(\d+)\.\.R-(\d+)/)
    raise "no R-range in #{checker}" unless m

    [m[1].to_i, m[2].to_i]
  end

  def assert_iteration_covers(dir)
    rows = DesignCensus.traceability_rows(dir)
    lo, hi = r_range(dir)
    (lo..hi).each do |n|
      rid = format("R-%03d", n)
      named = rows.select { |r| r[:id] == rid }
      assert_equal 1, named.size, "#{File.basename(dir)}: #{rid} appears #{named.size} times (expected exactly 1)"
      status = named.first[:status]
      case status
      when "DESIGNED"
        # admitted
      when "DEFERRED"
        assert_match(/ENTRY [2-8]/, named.first[:row], "#{rid} DEFERRED but names no destination ENTRY 2..8")
      else
        flunk "#{rid} has unrecognized status '#{status}' (want DESIGNED or DEFERRED)"
      end
    end
  end

  def assert_decisions_parse(dir)
    records = DesignCensus.decisions(dir)
    assert_operator records.size, :>=, 1, "#{File.basename(dir)}: DECISIONS.md has DR records"
    records.each_with_index do |rec, i|
      assert_equal format("DR-%02d", i + 1), rec[:id],
                   "#{File.basename(dir)}: DR numbering not sequential from 01 at position #{i + 1}"
      ["Decision", "Rationale", "Alternatives considered"].each do |field|
        assert DesignCensus.field_present?(rec[:body], field),
               "#{rec[:id]} in #{File.basename(dir)}: field '#{field}' is empty or missing"
      end
      next unless rec[:body].include?("OPERATOR-RULING-NEEDED")

      assert DesignCensus.field_present?(rec[:body], "Options"),
             "#{rec[:id]} flagged OPERATOR-RULING-NEEDED but lacks Options"
      assert DesignCensus.field_present?(rec[:body], "Recommendation"),
             "#{rec[:id]} flagged OPERATOR-RULING-NEEDED but lacks Recommendation"
    end
  end

  # One case per iteration, I01..I08, generated as literal methods below —
  # every census case is a literal `def test_`, never a generated method.
  def test_i01_core_model_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I01-core-model"))
    assert_decisions_parse(DesignCensus.iteration("I01-core-model"))
  end

  def test_i02_cross_quest_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I02-cross-quest"))
    assert_decisions_parse(DesignCensus.iteration("I02-cross-quest"))
  end

  def test_i03_retrieval_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I03-retrieval"))
    assert_decisions_parse(DesignCensus.iteration("I03-retrieval"))
  end

  def test_i04_agent_loop_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I04-agent-loop"))
    assert_decisions_parse(DesignCensus.iteration("I04-agent-loop"))
  end

  def test_i05_tool_surface_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I05-tool-surface"))
    assert_decisions_parse(DesignCensus.iteration("I05-tool-surface"))
  end

  def test_i06_quest_process_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I06-quest-process"))
    assert_decisions_parse(DesignCensus.iteration("I06-quest-process"))
  end

  def test_i07_assurance_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I07-assurance"))
    assert_decisions_parse(DesignCensus.iteration("I07-assurance"))
  end

  def test_i08_app_architecture_traceability_and_decisions
    assert_iteration_covers(DesignCensus.iteration("I08-app-architecture"))
    assert_decisions_parse(DesignCensus.iteration("I08-app-architecture"))
  end

  # ERD/DDL parity (I01, I02, I03): every entity block in the erDiagram has a
  # CREATE TABLE in that iteration's schema artifact and vice versa.
  def test_i01_erd_and_ddl_entities_match
    assert_erd_ddl_parity("I01-core-model")
  end

  def test_i02_erd_and_ddl_entities_match
    assert_erd_ddl_parity("I02-cross-quest")
  end

  def test_i03_erd_and_ddl_entities_match
    assert_erd_ddl_parity("I03-retrieval")
  end

  private

  def assert_erd_ddl_parity(iteration)
    dir = DesignCensus.iteration(iteration)
    erd = DesignCensus.erd_tokens(dir)[:entities]
    ddl = DesignCensus.create_tables(File.read(File.join(dir, "artifacts", PARITY_SCHEMA.fetch(iteration))))
    assert_equal ddl.sort, erd.sort,
                 "#{iteration}: ERD entities == #{PARITY_SCHEMA[iteration]} CREATE TABLE set " \
                 "(only in ERD: #{(erd - ddl).join(' ')}; only in DDL: #{(ddl - erd).join(' ')})"
  end
end
