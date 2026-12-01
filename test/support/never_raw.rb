# frozen_string_literal: true

require "json"

# The never-raw law's standing gate (I15 G1, BACKLOG H0): every ToolRig rig
# in the suite includes this module (ToolRig itself includes it) and its
# teardown sweeps the rig's not-ok audit rows through
# `assert_never_raw_audit` — a raw exception class (or a `::` class path)
# on a not-ok row is a suite failure, never a tolerance. The companion
# `assert_never_raw_outcomes` pins the same law over serialized outcomes
# (a rig that owns its seams never sees the generic TOOL-FAILURE backstop).
#
# `raw_exception_class?` is the predicate: TRUE only when the name resolves
# (Object.const_get) to a class at or under Exception. A NameError is FALSE
# — the harness's CamelCase rule-ids (ToolDeadline, WriteGuard,
# EngineRefusal, ToolArgumentsFailure) and every UPPER-CASE census token
# (TOOL-FAILURE, EMPTY-FETCH, CONSTRAINT, DUPLICATE-RANGE, …) are NOT raw;
# KeyError, Sequel::SerializationFailure, Kquest::Pipeline::Error ARE.
module NeverRaw
  def raw_exception_class?(name)
    klass = Object.const_get(name.to_s)
    klass.is_a?(Class) && klass <= Exception
  rescue NameError
    false
  end

  # The audit-row law: every NOT-ok row's error_class is neither a raw
  # exception class nor a :: path — the census key stays a rule-id, never
  # an exception name (H0: the raw class rides the TOOL-FAILURE line's
  # (%{class}) segment and the operator log; a raw class in error_class is
  # a FINDING, exactly like the dedup rig's own pin). Ok rows pass
  # vacuously (error_class is NULL there — the ck_tool_calls_error_shape).
  def assert_never_raw_audit(rows)
    rows.each do |row|
      name = row[:error_class].to_s
      refute raw_exception_class?(name),
             "not-ok audit row #{row[:seq]} (#{row[:tool]}) carries the raw " \
             "exception class #{name.inspect} — the never-raw law owns this arm"
      refute name.include?("::"),
             "not-ok audit row #{row[:seq]} (#{row[:tool]}) carries a :: path " \
             "class #{name.inspect} — the never-raw law owns this arm"
    end
  end

  # The outcome law over the serialized captures: no generic TOOL-FAILURE
  # line anywhere — a rig that owns its seams (its failures are in-band
  # refusals or successes) never sees the harness's generic backstop.
  def assert_never_raw_outcomes(*outcomes)
    generated = JSON.generate(outcomes)
    refute_includes generated, "REFUSAL: TOOL-FAILURE:",
                    "a rig that owns its seams never sees the generic TOOL-FAILURE backstop"
  end

  # The predicate ALSO answers as a module function (the rigs' unit cases
  # call NeverRaw.raw_exception_class? directly); the two assertions stay
  # INSTANCE-side — they lean on the including test's Minitest surface.
  module_function :raw_exception_class?
end
