# frozen_string_literal: true

# The Lane B door tests' seam double for Lane A's frozen cross-lane interface
# — PhaseRunner#preview_boundary (I06 Grounds ruling 8). The dispatch ran the
# lanes in PARALLEL, so this worktree does not carry the reader; the doors
# compose it through OperatorWrite.repair_preview, and these tests exercise
# THE DOORS against the frozen CONTRACT shape (the A3 required-key Hash), not
# against Lane A's implementation. The stub is per-test and process-safe:
# Minitest's Object#stub restores the original method when the block exits —
# it never leaks into the serial suite (where Lane A's real reader will run
# under its own tests).
module RepairPreviewStub
  # The A3 required-key shape, GREEN (all three zeros hold, no routeable
  # crossing, the transition matched).
  def green_preview(zeros: {bare_claims: 0, unreferenced: 0, dual_arm_claims: 0})
    {zeros: zeros, zeros_ok: zeros.values.all?(0), crossed_rules: [], firing_rule: nil,
     transition: {ordinal: 1, to_phase: "frontier-build"},
     verdict: :green, failing: nil}
  end

  # The A3 required-key shape, RED on the named failing check (the guard's
  # teaching values ride `failing[:values]` — e.g. "bare=0 unreferenced=0
  # dual_arm=2").
  def red_preview(check: :three_zeros, values: "bare=0 unreferenced=0 dual_arm=2")
    {zeros: {bare_claims: 0, unreferenced: 0, dual_arm_claims: 2}, zeros_ok: false,
     crossed_rules: [], firing_rule: nil, transition: nil,
     verdict: :red, failing: {check: check, values: values}}
  end

  # Runs the block with PhaseRunner.new returning a fake runner whose
  # preview_boundary answers `hash` — restored on block exit.
  def with_repair_preview(hash)
    fake = Object.new
    fake.define_singleton_method(:preview_boundary) { |**_kwargs| hash }
    Kquest::Orchestrator::PhaseRunner.stub(
      :new, ->(conn:, supervisor:) { fake }
    ) do
      yield
    end
  end
end
