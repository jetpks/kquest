# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"
require "digest"
require "open3"
require "timeout"

# The design-fidelity census (the DELTA law as ordinary Minitest — I29 item
# G): script/design_fidelity_check.sh IS the canonical engine (side A = the
# design DDL applied verbatim, side B = the app's own migrations, one
# catalog digest), run here as a subprocess — re-implementing the catalog
# digest in Ruby would fork the law. The census asserts the DRIFT class,
# never a crash: the run's `^[<>] ` mismatch set is capped at the recorded
# baseline of 130 lines (its sha256 PRINTED below, never pinned) and
# config/db/structure.sql is byte-identical across the run (the script
# re-dumps it from the migrated side B).
class FidelityCensusTest < Minitest::Test
  SCRIPT = File.join(DesignCensus::REPO_ROOT, "script", "design_fidelity_check.sh")
  STRUCTURE_SQL = File.join(DesignCensus::REPO_ROOT, "config", "db", "structure.sql")
  BASELINE = 130

  def test_the_fidelity_delta_stays_the_recorded_drift_class_and_never_grows
    before = File.binread(STRUCTURE_SQL)
    out, status = run_script
    mismatches = out.scan(/^[<>] .*\n|^[<>] .*\z/).sort
    sha = Digest::SHA256.hexdigest(mismatches.join)
    puts "fidelity mismatch set (RECORDED, never pinned): #{mismatches.size} lines, " \
         "sha256 #{sha[0, 16]}..."
    assert_operator mismatches.size, :<=, BASELINE,
                    "the fidelity mismatch set grew past the recorded #{BASELINE}-line baseline"
    if status.success?
      assert_empty mismatches, "exit 0 with a mismatch set is a contradiction"
    else
      assert_operator mismatches.size, :>=, 1,
                      "nonzero exit with an empty mismatch set is a crash, not the drift class"
    end
    assert_equal before, File.binread(STRUCTURE_SQL), "structure.sql byte-identical across the run"
  end

  private

  def run_script
    Timeout.timeout(300) { Open3.capture2e("bash", SCRIPT) }
  rescue Timeout::Error
    flunk "the fidelity script exceeded its 300s budget (a hang, never a pass)"
  end
end
