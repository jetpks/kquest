# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require "json"
require_relative "../support/pipeline_fixtures"
require_relative "../support/never_raw"

# The never-raw backstop's rig (I15 G2, BACKLOG H0): a REAL ToolHarness over
# a real tenancy, its `failure_log:` seam recording the operator log, and rig
# tools (Fast::Completions::Tool subclasses) raising a CHOSEN exception — any
# non-domain exception through `execute` yields ONE frozen TOOL-FAILURE line
# (the tool, the class, "an internal failure, not your arguments", retry
# once, then the per-tool route-around), the raw message + backtrace reach
# the operator log EXACTLY once, and the audit row keeps the RAW class in
# `error_class` with ok: false (the census key stays truthful).
#
# NOT a ToolRig file — deliberately: its audit rows carry the raw classes
# the law permits THERE (error_class is the census surface), so the
# ToolRig teardown sweep must never see them. Own PipelineFixtures
# tenancy, cleanup in teardown.
#
# The four domain arms are pinned NEGATIVELY here (the byte-preservation
# gates own the bytes): a tool raising Kquest::Engine::Error is never
# wrapped (its own refusal is the outcome, the recorder stays silent), and
# an ArgumentError re-raises OUT of invoke (a dispatch-boundary defect is
# terminal — never a frozen line).
class ToolFailureRigTest < Minitest::Test
  # The raising classes (I15 G2's list — top-level names AND :: paths, ≥10):
  RAISING_CLASSES = [
    RuntimeError, KeyError, NoMethodError, IOError, TypeError, ZeroDivisionError,
    JSON::ParserError, Sequel::Error, Kquest::Pipeline::Error, Errno::ENOENT, FrozenError
  ].freeze

  # The REAL tool names the per-tool routes render through (A2 table spots).
  ROUTED_NAMES = %w[list web_fetch report_bind source_grep].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @quest_id = tenancy[:quest_id]
    @session = {id: tenancy[:session_id], user_id: tenancy[:user_id], quest_id: tenancy[:quest_id],
                phase_id: tenancy[:phase_id], model: "test-model", driver: "orchestrator"}
    @logged = []
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config, write_guard: nil,
                                               failure_log: ->(line) { @logged << line })
  end

  def teardown
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # A rig tool whose execute raises the chosen class with the sentinel.
  def raising_tool(name, klass, message)
    Class.new(Fast::Completions::Tool) do
      description "raises #{klass} (the rig's raw arm)"
      tool_name name
      parameters { {"type" => "object", "properties" => {}} }

      define_method(:execute) { raise klass, message }
    end
  end

  # ── (1) the ten-class sweep: ONE frozen shape, zero raw text ─────────

  def test_every_nondomain_exception_becomes_one_frozen_line_with_raw_class_in_the_audit
    outcomes = {}
    audit_names = {}
    RAISING_CLASSES.each_with_index do |klass, i|
      tool = raising_tool("rig_breaker", klass, "RAW-SECRET-#{i}").new
      @logged = []
      audit_name = ROUTED_NAMES[i % ROUTED_NAMES.size]
      audit_names[klass.name] = audit_name

      outcome = Sync { @harness.invoke(tool, audit_name: audit_name) }
      outcomes[klass.name] = outcome

      expected_route = Kquest::Engine::ToolHarness::TOOL_FAILURE_ROUTES.fetch(audit_name)
      expected = Kquest::Engine::ToolHarness::TOOL_FAILURE_TEXT %
                 {tool: audit_name, class: klass.name, route: expected_route}
      assert_equal({error: expected}, outcome,
                   "#{klass.name}: the outcome is EXACTLY the frozen line with the per-tool route")

      # the raw sentinel appears in NO outcome (the model never sees it)
      refute_includes outcome[:error], "RAW-SECRET-#{i}",
                      "#{klass.name}: the raw message never reaches the model"

      # the audit row keeps the RAW class, ok: false (the census key stays
      # truthful — H0's ruling)
      row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: audit_name).order(:seq).last
      refute_nil row, "#{klass.name}: the audit row lands"
      assert_equal false, row[:ok], "#{klass.name}: ok: false"
      assert_equal klass.name, row[:error_class],
                   "#{klass.name}: the RAW class stays in error_class (the census key)"

      # the operator log: EXACTLY one line per failure, carrying the tool,
      # the class, the sentinel, and a backtrace frame from THIS rig file
      assert_equal 1, @logged.size, "#{klass.name}: exactly one operator-log line"
      line = @logged.first
      assert_includes line, audit_name, "the log line names the tool"
      assert_includes line, klass.name, "the log line names the class"
      assert_includes line, "RAW-SECRET-#{i}", "the log line carries the raw message"
      assert_includes line, "tool_failure_rig_test.rb", "the log line carries the backtrace"
    end

    # byte-identical across classes once the (<class>) segment is removed —
    # compared WITHIN one audit_name (the routes differ per tool by law)
    audit_names.each do |klass_name, audit_name|
      stripped = outcomes.values_at(*outcomes.keys.select { |k| audit_names[k] == audit_name })
                         .map { |outcome| outcome[:error].sub(/\([^)]+\)/, "()") }.uniq
      assert_equal 1, stripped.size,
                   "one frozen shape for #{audit_name} across its classes: #{stripped.inspect}"
    end

    # every class name rides its own line
    outcomes.each do |name, outcome|
      assert_includes outcome[:error], "(#{name})",
                      "the exception CLASS rides the frozen line"
    end
  end

  def test_the_default_route_renders_for_an_unlisted_name
    tool = raising_tool("rig_breaker", RuntimeError, "RAW-SECRET-default").new
    outcome = Sync { @harness.invoke(tool, audit_name: "unlisted_widget") }

    expected = Kquest::Engine::ToolHarness::TOOL_FAILURE_TEXT %
               {tool: "unlisted_widget", class: "RuntimeError",
                route: Kquest::Engine::ToolHarness::TOOL_FAILURE_DEFAULT_ROUTE}
    assert_equal({error: expected}, outcome, "an unlisted name takes the DEFAULT route")
    assert_equal "RuntimeError",
                 conn[:tool_calls].where(session_id: @session.fetch(:id)).order(:seq).last[:error_class]
  end

  # ── (2) the domain refusal arm: never wrapped, recorder silent ────────

  def test_an_engine_error_stays_its_own_refusal_never_wrapped
    tool = Class.new(Fast::Completions::Tool) do
      description "refuses in-band"
      tool_name "rig_refuser"
      parameters { {"type" => "object", "properties" => {}} }

      define_method(:execute) do
        raise Kquest::Engine::Error.new("REFUSAL: RIG-REFUSED: the in-band teaching line",
                                        error_class: "RIG-REFUSED")
      end
    end.new

    outcome = Sync { @harness.invoke(tool, audit_name: "rig_refuser") }

    assert_equal({error: "REFUSAL: RIG-REFUSED: the in-band teaching line"}, outcome,
                 "a domain refusal is its own message, byte-identical, never wrapped")
    assert_empty @logged, "the recorder is SILENT on the refusal arm"
    row = conn[:tool_calls].where(session_id: @session.fetch(:id)).order(:seq).last
    assert_equal false, row[:ok]
    assert_equal "RIG-REFUSED", row[:error_class], "the refusal keeps its own census token"
  end

  # ── (3) the terminal ArgumentError arm: re-raises, never a frozen line ─

  def test_argument_error_is_terminal_never_a_frozen_line
    tool = raising_tool("rig_arg_error", ArgumentError, "the dispatch-boundary defect").new

    assert_raises(ArgumentError) do
      Sync { @harness.invoke(tool, audit_name: "rig_arg_error") }
    end
    assert_empty @logged, "the recorder is SILENT on the terminal arm"
    assert_empty conn[:tool_calls].where(session_id: @session.fetch(:id)).to_a,
                 "no audit row: the ArgumentError re-raises OUT of the batch"
  end

  # ── (4) the savepoint law under the new arm ────────────────────────────

  def test_a_tool_that_writes_then_raises_rolls_back_and_still_audits
    tool = Class.new(Fast::Completions::Tool) do
      description "writes then raises"
      tool_name "rig_writer"
      parameters { {"type" => "object", "properties" => {}} }

      def initialize(conn:, user_id:, quest_id:)
        @conn = conn
        @user_id = user_id
        @quest_id = quest_id
      end

      define_method(:execute) do
        text = "the write that must roll back"
        seq = (@conn[:claims].where(quest_id: @quest_id).max(:quest_seq) || 0) + 1
        urn = "kb:claim:" + Kquest::Pipeline::Base58
          .encode(Digest::SHA256.digest(@quest_id + text))[0, 10]
        @conn[:claims].insert(
          user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
          text: text, urn: urn
        )
        raise RuntimeError, "RAW-SECRET-write"
      end
    end.new(conn: conn, user_id: @user_id, quest_id: @quest_id)

    outcome = Sync { @harness.invoke(tool, audit_name: "rig_writer") }

    assert_includes outcome[:error], "REFUSAL: TOOL-FAILURE:",
                    "the raise still becomes the frozen line"
    assert_equal 0, conn[:claims].where(quest_id: @quest_id).count,
                 "the savepoint rolled the tool's own write back (L5 holds under the new arm)"
    row = conn[:tool_calls].where(session_id: @session.fetch(:id)).order(:seq).last
    refute_nil row, "the audit row lands in the healthy outer transaction"
    assert_equal false, row[:ok]
    assert_equal "RuntimeError", row[:error_class]
    assert_equal 1, @logged.size, "the operator log still gets its one line"
  end

  # ── (5) the constant is the fixture's byte ─────────────────────────────

  def test_the_frozen_text_is_the_fixture_line_and_the_census_token
    assert_equal Kquest::Tools::Texts.frozen_refusal("harness", "tool-failure"),
                 Kquest::Engine::ToolHarness::TOOL_FAILURE_TEXT,
                 "the constant is byte-identical to the runtime-parsed frozen fixture"
    assert_equal "TOOL-FAILURE", Kquest::Tools::Texts.error_class("harness", "tool-failure")
  end

  # ── (6) the routes table ────────────────────────────────────────────────

  def test_the_routes_table_covers_every_frozen_tool_but_harness
    routes = Kquest::Engine::ToolHarness::TOOL_FAILURE_ROUTES
    # I50 `proposal-unit`: the three proposal verbs join the DEFAULT route
    # (the engine table stays frozen — no new route string), so the census name
    # set minus the frozen exclusions is unchanged at 24.
    # I64 section-review re-aim: `section_review` joins the DEFAULT route too
    # (I50's precedent — the engine table stays frozen).
    rotated = %w[harness frontier_file frontier_list chapter_build propose dispose edit section_review]
    assert_equal (Kquest::Tools::Texts.tool_names - rotated).sort,
                 routes.keys.sort,
                 "EXACTLY the frozen tool names (every tool_names member except harness; " \
                 "frontier_file (I19), frontier_list (I05 DR-16), chapter_build (I05 DR-17) " \
                 "and the I50 proposal verbs ride the DEFAULT route — the engine table is frozen)"
    routes.each_value do |route|
      assert_instance_of String, route
      refute_empty route
      assert route.frozen?, "every route is a frozen String"
      refute_includes route, "%", "a route is rendered text, never a template"
    end
    assert_equal "try another URL form (the raw or blob page) or web_search for the same target",
                 routes.fetch("web_fetch"), "the A2 table's bytes (web_fetch spot)"
    assert_equal "re-open the draft with report_draft, then bind again before ending",
                 routes.fetch("report_bind"), "the A2 table's bytes (report_bind spot)"
  end

  # ── (7) the DEFAULT log path (Console) ─────────────────────────────────

  def test_without_the_seam_the_default_console_error_path_fires_once
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    plain = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                            config: config, write_guard: nil)
    tool = raising_tool("rig_breaker", KeyError, "RAW-SECRET-console").new
    calls = []

    Console.logger.stub(:error, ->(subject, *args) { calls << [subject, args] }) do
      Sync { plain.invoke(tool, audit_name: "list") }
    end

    assert_equal 1, calls.size, "exactly ONE Console error call per failure"
    subject, args = calls.first
    assert_equal "tool-failure", subject, "the subject literal is the operator's grep key"
    assert_equal 1, args.size
    assert_includes args.first, "KeyError", "the String argument names the class"
    assert_includes args.first, "RAW-SECRET-console", "the String argument carries the raw message"
    assert_includes args.first, "tool_failure_rig_test.rb", "the String argument carries a backtrace line"
  end

  # ── (8) a broken log sink never masks the contract ─────────────────────

  def test_a_raising_failure_log_never_masks_the_frozen_outcome_or_the_audit
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    broken = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                             config: config, write_guard: nil,
                                             failure_log: ->(_line) { raise "the log sink is down" })
    tool = raising_tool("rig_breaker", KeyError, "RAW-SECRET-sink").new

    outcome = Sync { broken.invoke(tool, audit_name: "list") }

    expected = Kquest::Engine::ToolHarness::TOOL_FAILURE_TEXT %
               {tool: "list", class: "KeyError",
                route: Kquest::Engine::ToolHarness::TOOL_FAILURE_ROUTES.fetch("list")}
    assert_equal({error: expected}, outcome, "the frozen line survives the broken sink")
    row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "list").order(:seq).last
    refute_nil row, "the audit row still lands"
    assert_equal false, row[:ok]
    assert_equal "KeyError", row[:error_class]
  end

  # ── (9) the predicate's unit cases ─────────────────────────────────────

  def test_the_raw_class_predicate
    assert NeverRaw.raw_exception_class?("KeyError")
    assert NeverRaw.raw_exception_class?("Sequel::SerializationFailure")
    assert NeverRaw.raw_exception_class?("Kquest::Pipeline::Error")
    refute NeverRaw.raw_exception_class?("TOOL-FAILURE")
    refute NeverRaw.raw_exception_class?("EngineRefusal")
    refute NeverRaw.raw_exception_class?("ToolArgumentsFailure")
    refute NeverRaw.raw_exception_class?("")
  end

  # ── (10) an ANONYMOUS exception class: the census token, never a nil ───
  # (the operator-ruled I15 judge remedy): a class with no name must not
  # throw the audit away — a nil error_class violates
  # ck_tool_calls_error_shape, and that violation escaped invoke to the
  # gem's raw outer arm.
  def test_an_anonymous_exception_class_lands_the_census_token_and_the_frozen_line
    anon = Class.new(StandardError)
    tool = Class.new(Fast::Completions::Tool) do
      description "raises an anonymous class"
      tool_name "rig_anon"
      parameters { {"type" => "object", "properties" => {}} }

      define_method(:execute) { raise anon, "RAW-SECRET-anon" }
    end.new

    outcome = Sync { @harness.invoke(tool, audit_name: "list") }

    assert_nil anon.name, "the raising class is anonymous (no name)"
    expected = Kquest::Engine::ToolHarness::TOOL_FAILURE_TEXT %
               {tool: "list", class: "(anonymous class)",
                route: Kquest::Engine::ToolHarness::TOOL_FAILURE_ROUTES.fetch("list")}
    assert_equal({error: expected}, outcome, "the frozen line — the anonymous class never escapes invoke")
    refute_includes outcome[:error], "RAW-SECRET-anon"

    row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "list").order(:seq).last
    refute_nil row, "the audit row LANDS (ck_tool_calls_error_shape is satisfied)"
    assert_equal false, row[:ok]
    assert_equal "(anonymous class)", row[:error_class], "the census token — never a nil"
    refute NeverRaw.raw_exception_class?(row[:error_class]), "the token is not a raw exception class"
    refute_includes row[:error_class].to_s, "::"

    assert_equal 1, @logged.size, "exactly one operator-log line"
    assert_includes @logged.first, "RAW-SECRET-anon", "the raw message still reaches the operator log"
  end
end
