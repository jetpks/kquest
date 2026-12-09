# frozen_string_literal: true

require_relative "../test_helper"

# The key-diff script's order-safe CLI pin (I13 AC4): `--help` prints the
# contract and exits 0, and the recording double derives the seeds' key set
# by EXECUTING config/db/seeds.rb against an empty-db double (33 tool keys
# / 18 engine keys — the prepared-scratch census, and the script never
# carries a hand-copied key). The full compare leg is the S-key-diff
# gate's scratch-DB run, never a suite test: the suite's serial db is
# swept mid-run by design, so its config state (and thus the drift
# verdict) is order-dependent — loud gate evidence lives there, not here.
# Subprocess legs only: no db writes, no redis, order-safe under any
# worker shuffle.
class SeedKeyDiffScriptTest < Minitest::Test
  SCRIPT = File.expand_path("../../script/seed_key_diff.rb", __dir__)

  def run_script(*argv, env: {})
    out = IO.popen([env, RbConfig.ruby, SCRIPT, *argv], "r",
                   err: [:child, :out]) { |io| io.read }
    [out, $?.exitstatus]
  end

  def test_help_prints_the_contract_and_exits_zero
    out, rc = run_script("--help")
    assert_equal 0, rc, "--help exits 0"
    assert_includes out, "usage:", "--help prints a usage line"
    assert_includes out, "SEED_KEY_DIFF_OK", "--help carries the exit contract"
    assert_includes out, "SEED_KEY_DIFF_DRIFT", "--help carries the exit contract"
    assert_includes out, "SEED_KEY_DIFF_UNSUPPORTED", "--help carries the exit contract"
  end

  def test_the_recording_double_derives_the_seeds_key_set
    out, rc = run_script(env: { "SEED_KEY_DIFF_COLLECT" => "1" })
    assert_equal 0, rc, "the collector phase exits 0"
    keys = JSON.parse(out)
    # I64 section-review re-aim: 40 → 41 — quest.section_review_max_rounds joins
    assert_equal 41, keys.fetch("tool_config").size,
                 "the seeds ship 41 tool_config keys (the prepared-scratch census; " \
                 "33 + the I19 phase_task_text.settle and system-preamble rows + the I20 " \
                 "phase_task_text.corroborate row + the I21 phase_task_text.explore and " \
                 "phase_task_text.survey rows + the I30 phase_task_text.remediate and " \
                 "quest.remediate_max_rounds rows + the I64 quest.section_review_max_rounds row)"
    assert_equal 18, keys.fetch("engine_config").size,
                 "the seeds ship 18 engine_config keys"
    # derived from the seeds source, not hand-copied: spot-pinned rows ride along
    assert_includes keys.fetch("tool_config"), "ui.listing_cap.sidebar"
    assert_includes keys.fetch("engine_config"), "engine.inference_busy_backoff_cap_s"
  end
end
