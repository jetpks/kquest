# frozen_string_literal: true

require "json"
require "socket"
require "async/http"
require_relative "../test_helper"
require_relative "../support/tool_rig"
require_relative "../support/mock_exa_server"

$stdout.sync = true # a wedged run's chars must reach the log before any kill

# I63 `wire-error-arm` — THE PROOF FILE (ledger E33; the I62 judge's F1): a
# provider 429/401/400/5xx (or any "did not answer") on a web call comes back
# IN BAND, inside the tool's deadline — the wire's non-2xx wedge is dead, the
# four frozen provider-error classes answer each door's fixture, and the
# neighbouring arms (the transport's own classes, a 2xx the wire cannot read,
# a server that never answers) are measured and ruled by name.
#
# AC1–AC6. Every wire call runs under `under_watchdog` (D8/corollary 21): a
# SEPARATE THREAD raises `Wedged < Exception` into the test's own thread at
# 10 s — the reactor's own timers never fire while it is wedged (measured,
# I62: `tool_timeout_s = 2` still wedged at 15 s) — and the raise is
# COMMITTED: still inside the same test 20 s later it ends the process red,
# naming the test; a healthy call disarms its own watchdog. A wedged reactor
# reads RED, never a HANG.
class WebWireErrorTest < Minitest::Test
  # the wire error proofs drive the mock beside the harness transaction
  non_transactional! "the wire error proofs drive the mock beside the harness transaction"

  include ToolRig

  WATCHDOG_S = 10
  ESCALATE_S = 20
  # the suite-liveness window (R5): the serial suite's slowest legitimate gap between two
  # test completions measured 1.02 s (verbose serial, this box, 2026-12-09 — the 1 s
  # TOOL-DEADLINE test); 30 s is ESCALATE_S rounded up generously, ~30× that maximum — a
  # later legitimate slow test never trips the commitment, only a filth hang does.
  LIVENESS_S = 30

  # An Exception, not a StandardError — the harness's `rescue StandardError`
  # must never absorb it (D8).
  class Wedged < Exception; end

  # door → the fixture its frozen provider-error lines live in (D2). The
  # search door reads web_search.md; the contents door web_fetch.md;
  # agenda_stage inherits the contents door's lines (no fixture, no copy).
  HOME_DOORS = {"web_fetch" => "web_fetch", "web_search" => "web_search",
                "agenda_stage" => "web_fetch"}.freeze

  # THE FAMILY MATRIX (AC1/AC2): 8 statuses × 3 doors = 24 cells.
  FAMILY_STATUSES = [429, 401, 403, 400, 404, 500, 503, 301].freeze

  def setup
    mint
    @mock = MockExaServer.new.start
    conn[:web_providers].where(name: "test-provider").delete
    conn[:web_providers].insert(name: "test-provider", base_url: @mock.url, api_key_ref: nil)
    conn[:tool_config].where(key: "tools.web_provider").delete
    conn[:tool_config].insert(key: "tools.web_provider", text_value: "test-provider",
                              provenance: "test-minted config data")
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    # 1 s: any wedged wire call converts to a ToolDeadline refusal and FAILS
    # the byte-match — every in-band cell here returned inside the deadline.
    config["engine.tool_timeout_s"] = {value: 1, mode: "advisory"}
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
    @next_seq = 0
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    super
    @mock&.stop
  end

  # ── the watchdog (AC6) ────────────────────────────────────────────────

  # increments per test run — the watchdog's "is this still the same test?" reading (D8):
  # the commitment stands until the test returns OR a LATER test starts, never past that.
  # `last_completion_at`/`completions_since_wedge` are the SUITE-LIVENESS clock (R5), but
  # this class's own `run` does NOT tick it: inside the serial suite the clock must tick
  # for EVERY test in the process, so the tick lives in the process-wide reporter below —
  # exactly ONE source, or the clock would freeze whenever the suite moved on to other
  # classes' tests (the R5 defect the R5.1 repair closes).
  class << self
    attr_accessor :generation, :liveness_thread, :completions_since_wedge,
                  :last_started_name, :last_completion_at
  end
  self.generation = 0
  self.liveness_thread = nil
  self.completions_since_wedge = 0
  self.last_completion_at = nil

  def run
    self.class.last_started_name = "#{self.class.name}##{name}"
    self.class.generation += 1
    super
  end

  # D8: a SEPARATE THREAD, armed on the test's own thread. At 10 s it raises `Wedged` into
  # the watched thread; after that raise it stays COMMITTED — still inside the same test 20 s
  # later (nothing disarmed it and no later test has started) it ends the process red, naming
  # the test. A healthy return or an ordinary failure disarms it; the watchdog's OWN raise
  # stays armed — a raise that landed must not end its own commitment. The BATCH shapes share
  # ONE watchdog around the whole barrier: sibling fibers are not threads — the watchdog's
  # subject is the (wedged) thread, and a per-fiber watchdog's ensure would never run when
  # the raise lands at the barrier.
  def arm_watchdog(thread, seconds, subject = "#{self.class.name}##{name}")
    returned = Queue.new
    generation = self.class.generation
    own_thread = thread == Thread.current # armed on the test's own thread
    watchdog = Thread.new do
      unless returned.pop(timeout: seconds)
        message = "#{subject} did not return within #{seconds}s — the reactor WEDGED"
        # ONCE per process, at the FIRST raise into a test's OWN thread — never a throwaway
        # thread's (the bite proof below raises into its own throwaway thread and never arms it)
        arm_liveness if own_thread
        thread.raise(Wedged, message)
        escalate = lambda do
          warn "WATCHDOG: #{name} wedged — not finished #{ESCALATE_S}s after the raise — exiting red"
          exit! 3
        end
        if own_thread
          # Never a second raise here (it would land in whatever the thread runs next): the
          # wedged test either finishes — a later test starts, or nothing more runs — or the
          # process is still inside it ESCALATE_S later, blocked on what the raise left
          # behind (the teardown, the isolation reset, the next setup — measured).
          escalate.call unless returned.pop(timeout: ESCALATE_S) || self.class.generation != generation
        else
          # One raise unwinds ONE blocking layer (the reactor's own close runs its loop once
          # more — measured): repeat until the test disarms it, then give up red.
          (ESCALATE_S - 1).times do
            break if returned.pop(timeout: 1)
            thread.raise(Wedged, message)
          end
          escalate.call unless returned.pop(timeout: 1)
        end
      end
    end
    [watchdog, returned]
  end

  def under_watchdog(label = "#{self.class.name}##{name}")
    watchdog, returned = arm_watchdog(Thread.current, WATCHDOG_S, label)
    yield
  ensure
    # healthy ($! nil) or an ordinary failure in flight: disarm; the watchdog's own raise stays armed
    disarm(watchdog, returned) unless $!.is_a?(Wedged)
  end

  def disarm(watchdog, returned)
    returned << true
    watchdog.kill
    watchdog.join
  end

  # THE PROCESS-WIDE COMPLETION CLOCK (R5.1): the suite-liveness commitment's clock ticks for
  # EVERY test IN THE PROCESS, through ONE mechanism — an AbstractReporter whose `record` the
  # runner calls exactly once per test (`Minitest::Runnable.run`, minitest 6.1.0 :504–506),
  # in the serial runner AND in every `test:parallel` worker process. This file's own tests
  # alone must NOT tick it: inside the serial suite the file's tests sit among the others,
  # and a clock only this class bumps would freeze while OTHER classes' tests kept completing
  # — LIVENESS_S after this file's last test the commitment would fire a FALSE "no test
  # completed" line and kill a healthy remainder of the suite (measured at the R5 tip: the
  # line claimed 0 completions while the log showed 128,912 — repaired RED-first). Minitest
  # builds a fresh composite per run and exposes it to plugins only during `init_plugins`
  # (minitest.rb :325–331, `self.reporter = nil` afterwards), so the reporter lands in the
  # composite the runner actually records into through minitest's own plugin contract —
  # registered ONCE at load time, before any test runs, once per process.
  class CompletionClockReporter < Minitest::AbstractReporter
    def record(result)
      WebWireErrorTest.last_completion_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      WebWireErrorTest.completions_since_wedge += 1 if WebWireErrorTest.liveness_thread
    end
  end

  CLOCK_PLUGIN = Module.new do
    def self.minitest_plugin_init(_options)
      Minitest.reporter << CompletionClockReporter.new
    end
  end
  Minitest.register_plugin CLOCK_PLUGIN

  # THE SUITE-LIVENESS COMMITMENT (R5): after the first Wedged raise the process must show a
  # COMPLETED test every LIVENESS_S. A healthy process completes tests constantly (the serial
  # suite's slowest legitimate gap between two completions measured 1.02 s, and the clock
  # above ticks for EVERY test in the process), so it can only ever fire in the filth hang
  # that completes nothing — the teardown, the isolation reset, or the next test's setup
  # after `run` already bumped the generation (the one site D8's stand-down leaves unwatched).
  # It never stands down after later completions: the measured hang came AFTER several healthy
  # completions. The per-test branch above still names the wedged test itself when the stick
  # is inside that test (the raise + ESCALATE_S); this names the test the process was last INSIDE.
  def arm_liveness
    return if self.class.liveness_thread
    self.class.completions_since_wedge = 0
    self.class.liveness_thread = Thread.new do
      loop do
        sleep 1
        last = self.class.last_completion_at
        next if last.nil?
        next unless Process.clock_gettime(Process::CLOCK_MONOTONIC) - last > LIVENESS_S
        warn "WATCHDOG: #{self.class.last_started_name} — no test completed #{LIVENESS_S}s " \
             "after a watchdog raise (#{self.class.completions_since_wedge} completed since " \
             "the first raise) — the process is wedged; exiting red"
        exit! 3
      end
    end
  end

  # ── the rig ───────────────────────────────────────────────────────────

  def invoke(door, **args)
    under_watchdog { Sync { @harness.invoke(build_tool(door), audit_name: door, **args) } }
  end

  def wire_count = @mock.request_logs.size

  def audit_rows(tool)
    conn[:tool_calls].where(session_id: @session.fetch(:id), tool: tool).order(:seq).to_a
  end

  def counts
    {
      sources: conn[:sources].where(user_id: @user_id).count,
      search_results: conn[:search_results].where(quest_id: @quest_id).count,
    }
  end

  def next_url
    @next_seq += 1
    "https://example.test/next-#{@next_seq}"
  end

  def class_for(status)
    case status
    when 429 then "provider-rate-limited"
    when 401, 403 then "provider-credential-rejected"
    when 400, 404 then "provider-request-refused"
    else "provider-failed"
    end
  end

  # the integer on the first three families; kquest's own "HTTP <status>"
  # words on provider-failed (R2 ii — never the provider's body or message)
  def slots_for(status)
    if [429, 401, 403, 400, 404].include?(status)
      {status: status}
    else
      {status: "HTTP #{status}"}
    end
  end

  def family_args(door, status)
    door == "web_search" ? {query: "the family query #{status}"} : {url: "https://example.test/family-#{door}-#{status}"}
  end

  # AC1/AC2 per cell: the call RETURNS with the door's frozen line byte for
  # byte; the mock's log grew by EXACTLY ONE (the wire called once — no
  # retry, no backoff); the audit row is ok=false with the census token;
  # nothing is saved and no hit minted.
  def assert_in_band(door, status)
    home = HOME_DOORS.fetch(door)
    class_id = class_for(status)
    slots = slots_for(status)
    before = counts
    n0 = wire_count
    @mock.script([{type: :error, status: status, message: "the family cell #{status}"}])

    outcome = invoke(door, **family_args(door, status))

    assert_equal({error: Kquest::Tools::Texts.refusal(home, class_id, **slots)}, outcome,
                 "#{door} status=#{status}: the frozen line, byte for byte")
    assert_equal n0 + 1, wire_count, "#{door} status=#{status}: the wire called EXACTLY once"
    row = audit_rows(door).last
    assert_equal false, row[:ok], "#{door} status=#{status}: the audit row is ok=false"
    assert_equal Kquest::Tools::Texts.error_class(home, class_id), row[:error_class],
                 "#{door} status=#{status}: the census token is the error_class"
    refute_includes row[:error_class].to_s, "::", "no :: path in the audit"
    assert_equal before, counts, "#{door} status=#{status}: nothing saved, no hit minted"
    outcome
  end

  # AC1 per cell: the NEXT call on the same endpoint SUCCEEDS — the body was
  # closed before the client, the pool freed, no leaked connection.
  def assert_the_next_call_succeeds(door)
    url = next_url
    @mock.script([{type: :results, results: [{url: url, title: "Next page", text: "the next body"}]}])
    outcome = invoke(door, **(door == "web_search" ? {query: "the next query #{url}"} : {url: url}))
    assert_instance_of String, outcome, "the NEXT call on the same endpoint succeeds (the pool freed)"
    outcome
  end

  # ── AC1 + AC2: the wedge is dead; the outcome teaches by family ───────

  def test_every_status_family_through_every_door_is_in_band_inside_the_deadline
    HOME_DOORS.each do |door, _|
      FAMILY_STATUSES.each do |status|
        assert_in_band(door, status)
        assert_the_next_call_succeeds(door)
      end
    end
  end

  # ── AC5: the batch shapes ─────────────────────────────────────────────

  def test_two_calls_in_one_batch_both_refused_in_band_then_the_next_call_succeeds
    @mock.script([{type: :error, status: 429, message: "too fast"},
                  {type: :error, status: 500, message: "provider down"}])
    outcomes = Array.new(2)
    n0 = wire_count
    # ONE watchdog around the whole batch (sibling fibers share the thread)
    under_watchdog("#{name}: the both-refused batch") do
      Sync do
        barrier = Async::Barrier.new
        barrier.async do
          outcomes[0] = @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch",
                                                                         url: "https://example.test/batch-a")
        end
        barrier.async do
          outcomes[1] = @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch",
                                                                         url: "https://example.test/batch-b")
        end
        barrier.wait
      end
    end

    line_429 = Kquest::Tools::Texts.refusal("web_fetch", "provider-rate-limited", status: 429)
    line_500 = Kquest::Tools::Texts.refusal("web_fetch", "provider-failed", status: "HTTP 500")
    assert_equal [line_429, line_500].sort, outcomes.map { |o| o.fetch(:error) }.sort,
                 "both siblings in band, each with its own family's line"
    rows = audit_rows("web_fetch").last(2)
    assert_equal %w[PROVIDER-FAILED PROVIDER-RATE-LIMITED].sort,
                 rows.map { |r| r[:error_class] }.sort, "two audit rows, the census tokens"
    assert rows.all? { |r| r[:ok] == false }, "both refusals audit ok=false"
    assert_equal n0 + 2, wire_count, "two wire requests — the wire called once per call"
    assert_the_next_call_succeeds("web_fetch")
  end

  def test_one_call_errors_while_its_batch_mate_succeeds
    saved_url = "https://example.test/batch-mate"
    @mock.script([{type: :error, status: 401, message: "nope"},
                  {type: :results, results: [{url: saved_url, title: "Mate", text: "the mate's body"}]}])
    outcomes = Array.new(2)
    under_watchdog("#{name}: the erroring/succeeding batch") do
      Sync do
        barrier = Async::Barrier.new
        barrier.async do
          outcomes[0] = @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch",
                                                                         url: "https://example.test/batch-errors")
        end
        barrier.async do
          outcomes[1] = @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch",
                                                                         url: saved_url)
        end
        barrier.wait
      end
    end

    strings, refusals = outcomes.partition { |o| o.is_a?(String) }
    assert_equal 1, strings.size, "the mate succeeded: ONE String"
    assert_equal 1, refusals.size, "the erroring sibling refused in band"
    assert_equal({error: Kquest::Tools::Texts.refusal("web_fetch", "provider-credential-rejected",
                                                      status: 401)},
                 refusals.first, "the 401 sibling reads the credential line")
    # the two rows land in schedule order — the SET carries the census token
    rows = audit_rows("web_fetch").last(2)
    refused_row = rows.find { |r| r[:error_class] == "PROVIDER-CREDENTIAL-REJECTED" }
    refute_nil refused_row, "the 401 sibling's audit row carries the census token"
    assert_equal false, refused_row[:ok]
  end

  def test_a_failing_call_then_a_working_call_on_the_same_endpoint_no_contamination
    fetch_url = "https://example.test/contam-fetch"
    @mock.script([
      {type: :error, status: 500, message: "down"},
      {type: :results, results: [{url: fetch_url, title: "F", text: "the fetched body"}]},
      {type: :error, status: 429, message: "slow"},
      {type: :results, results: [{url: "https://example.test/hit-1", title: "H", text: "the hit"}]},
    ])
    n0 = wire_count

    failing_search = invoke("web_search", query: "the failing query")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_search", "provider-failed",
                                                      status: "HTTP 500")}, failing_search)
    working_fetch = invoke("web_fetch", url: fetch_url)
    assert_instance_of String, working_fetch, "a working fetch on the SAME endpoint after the failure"
    failing_fetch = invoke("web_fetch", url: "https://example.test/contam-2")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_fetch", "provider-rate-limited",
                                                      status: 429)}, failing_fetch)
    working_search = invoke("web_search", query: "the working query")
    assert_instance_of String, working_search, "a working search after the failing fetch"
    assert_equal n0 + 4, wire_count, "four calls — the client and pool are per call, no contamination"
  end

  # ── AC3: the direct shape (no harness around it) ──────────────────────

  def test_the_direct_shape_is_in_band_without_the_harness
    @mock.script(Array.new(3) { {type: :error, status: 429, message: "too fast"} })
    n0 = wire_count
    {
      "web_fetch" => {url: "https://example.test/direct-fetch"},
      "agenda_stage" => {url: "https://example.test/direct-stage"},
      "web_search" => {query: "the direct query"},
    }.each do |door, args|
      # AC6's letter: every wire call in the file runs under the watchdog — this direct shape
      # included (the ONLY bare execute_tool; at the base's wire it wedges forever with nothing
      # to raise into it — the R5.2 seat measured exactly that as an outer-bounded unnamed hang
      # when this test led the file's order).
      produced = under_watchdog do
        assert_raises(Kquest::Engine::Error) { execute_tool(build_tool(door), **args) }
      end
      home = HOME_DOORS.fetch(door)
      assert_equal Kquest::Tools::Texts.refusal(home, "provider-rate-limited", status: 429),
                   produced.message, "#{door}: the frozen line is the raise's message"
      assert_equal "PROVIDER-RATE-LIMITED", produced.error_class, "#{door}: the census token"
    end
    assert_equal n0 + 3, wire_count, "the wire called exactly once per door"
  end

  # ── AC2: the provider's words never reach the model ───────────────────

  def test_a_providers_message_and_body_never_reach_the_model
    @mock.script([{type: :error, status: 429,
                   message: "line one\noperator-only words\n#{'x' * 5000}"}])
    outcome = invoke("web_fetch", url: "https://example.test/leak-1")
    assert_instance_of Hash, outcome
    refute_includes outcome[:error], "line one", "a newline-bearing message never reaches the line"
    refute_includes outcome[:error], "operator-only words"
    refute_includes outcome[:error], "xxxx", "5 KB of provider text never reaches the line"
    assert_operator outcome[:error].bytesize, :<, 400, "the frozen line alone"

    @mock.script([{type: :raw, status: 200, content_type: "text/html",
                   body: "<html><body>#{'x' * 8000}</body></html>"}])
    html = invoke("web_search", query: "the html query")
    refute_includes html[:error], "xxxx", "an 8 KB HTML body never reaches the line"
    refute_includes html[:error], "<html>"
    assert_operator html[:error].bytesize, :<, 400, "the frozen line alone"

    Kquest::Tools::WebWire::UNANSWERED.each_value do |phrase|
      assert_operator phrase.length, :<=, 80, "every UNANSWERED phrase stays bounded"
    end
  end

  # ── AC4: the neighbouring arms, measured and ruled by name ────────────

  def test_a_refused_connection_and_an_unresolvable_host_are_in_band
    dead = TCPServer.new("127.0.0.1", 0)
    dead_port = dead.addr[1]
    dead.close
    # a port nothing listens on: the transport refuses — the mock's request
    # log cannot see this cell (no wire-count assertion on it)
    conn[:web_providers].where(name: "test-provider").update(base_url: "http://127.0.0.1:#{dead_port}")
    outcome = invoke("web_fetch", url: "https://example.test/refused")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_fetch", "provider-failed",
                                                      status: "no HTTP status — the connection was refused")},
                 outcome, "a refused connection is in band, kquest's own words")
    row = audit_rows("web_fetch").last
    assert_equal false, row[:ok]
    assert_equal "PROVIDER-FAILED", row[:error_class]

    # the reserved .invalid TLD: the host does not resolve
    conn[:web_providers].where(name: "test-provider").update(base_url: "http://nonexistent-host.invalid")
    dns = invoke("web_fetch", url: "https://example.test/dns")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_fetch", "provider-failed",
                                                      status: "no HTTP status — the host did not resolve")},
                 dns, "a host that does not resolve is in band")
    assert_equal "PROVIDER-FAILED", audit_rows("web_fetch").last[:error_class]
    assert_empty conn[:sources].where(user_id: @user_id).to_a, "nothing saved on either arm"
  end

  def test_a_2xx_whose_body_the_wire_cannot_read_is_in_band
    @mock.script([{type: :raw, status: 200, content_type: "text/html",
                   body: "<html><body>maintenance</body></html>"}])
    html = invoke("web_fetch", url: "https://example.test/html")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_fetch", "provider-failed",
                                                      status: "HTTP 200 with a body that is not the wire's JSON")},
                 html, "an HTML 2xx is the provider failed, never a raw JSON::ParserError")
    assert_equal "PROVIDER-FAILED", audit_rows("web_fetch").last[:error_class]

    @mock.script([{type: :raw, status: 200, content_type: "application/json", body: ""}])
    empty = invoke("web_search", query: "the empty reply query")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_search", "provider-failed",
                                                      status: "HTTP 200 with a body that is not the wire's JSON")},
                 empty, "an empty 2xx body (no body object) answers the empty STRING, in band")
    assert_equal "PROVIDER-FAILED", audit_rows("web_search").last[:error_class]

    # a JSON reply without a results array: the SEARCH door refuses
    # provider-failed (H23's second half); the FETCH door's same reply stays
    # the landed EMPTY-FETCH classification
    @mock.script([{type: :raw, status: 200, content_type: "application/json",
                   body: JSON.generate({requestId: "abc", resolved: true})}])
    noshape = invoke("web_search", query: "the noshape query")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_search", "provider-failed",
                                                      status: "HTTP 200 with a body that is not the wire's shape")},
                 noshape, "a body that is not the wire's shape is the provider failed")
    assert_equal "PROVIDER-FAILED", audit_rows("web_search").last[:error_class]

    n0 = wire_count
    fetch_noshape = invoke("web_fetch", url: "https://example.test/noshape")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_fetch", "empty-fetch",
                                                      url: "https://example.test/noshape".inspect,
                                                      reason: "an empty reply")},
                 fetch_noshape, "the fetch door's landed EMPTY-FETCH classification is untouched")
    assert_equal "EMPTY-FETCH", audit_rows("web_fetch").last[:error_class]
    assert_equal n0 + 1, wire_count
  end

  def test_a_reply_cut_short_is_in_band
    # a one-shot server that DECLARES 400 bytes and sends 16, then closes —
    # the wire's read ends mid-body: EOFError (an IOError) → in band. The
    # wrong-by-design length is the point; the wire never trusts it.
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    server_thread = Thread.new do
      io = server.accept
      begin
        io.setsockopt(Socket::IPPROTO_TCP, Socket::TCP_NODELAY, 1)
      rescue StandardError
        nil
      end
      begin
        io.gets
        len = 0
        while (h = io.gets) && h != "\r\n"
          len = Regexp.last_match(1).to_i if h =~ /^content-length:\s*(\d+)/i
        end
        io.read(len) if len.positive?
        io.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n" \
                 "Content-Length: 400\r\n\r\n{\"results\":[")
        io.close
      rescue StandardError, IOError
        nil
      end
    end
    conn[:web_providers].where(name: "test-provider").update(base_url: "http://127.0.0.1:#{port}")

    outcome = invoke("web_fetch", url: "https://example.test/truncated")
    assert_equal({error: Kquest::Tools::Texts.refusal("web_fetch", "provider-failed",
                                                      status: "an incomplete reply — the connection closed before the body ended")},
                 outcome, "a reply cut short is in band, kquest's own words")
    row = audit_rows("web_fetch").last
    assert_equal false, row[:ok]
    assert_equal "PROVIDER-FAILED", row[:error_class]
    assert_empty conn[:sources].where(user_id: @user_id).to_a, "nothing saved"
  ensure
    server.close rescue nil
    server_thread&.join(1)
  end

  def test_a_server_that_never_answers_is_the_harness_deadline_never_a_wedge
    @mock.script([{type: :hang}])
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    outcome = invoke("web_fetch", url: "https://example.test/hang")
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0

    assert outcome.is_a?(Hash) && outcome.key?(:error), "in band, not a wedge"
    assert outcome[:error].start_with?("REFUSAL: TOOL-DEADLINE: web_fetch exceeded tool_timeout_s"),
           "a server that accepts and never answers is the harness's TOOL-DEADLINE (ruled: it stays)"
    assert_equal "ToolDeadline", audit_rows("web_fetch").last[:error_class]
    assert_operator elapsed, :<, WATCHDOG_S, "the deadline fired at its 1 s pin, the reactor alive"
    assert_the_next_call_succeeds("web_fetch")
  end

  # ── AC6: the watchdog's own bite (the mechanism's landed proof) ───────

  # The BASE wire's exact wedge (an unread error body, then client.close)
  # reproduced on a THROWAWAY thread's reactor: the raise reaches that
  # thread and THIS test reads it — caught in 1 s. If the bite never lands,
  # the biter ends the process red (never a hang).
  def test_the_watchdog_bites_a_deliberately_wedged_reactor
    @mock.script([{type: :error, status: 400, message: "the bite"}])
    endpoint = Async::HTTP::Endpoint.parse(@mock.url)
    wedged = Thread.new do
      Sync do
        client = Async::HTTP::Client.new(endpoint)
        response = nil
        begin
          response = client.post("/contents",
                                 headers: {"content-type" => "application/json"},
                                 body: JSON.generate({"urls" => ["https://example.test/bite"]}))
          raise Kquest::Pipeline::Error, "non-2xx" unless (200...300).cover?(response.status)

          response.body.join
        ensure
          client.close # the base's own shape: the body UNREAD — the pool waits forever
        end
      end
    end
    biter = Thread.new do
      sleep 1 # caught in 1 s
      first = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      while wedged.alive?
        begin
          wedged.raise Wedged, "the reactor did not return within 1s — the reactor WEDGED " \
                               "(the base's own shape: an unread body, then the client)"
        rescue StandardError
          break
        end
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) - first > 10
          puts "BITE_FAILED: the throwaway thread never died — ending the run RED"
          $stdout.flush
          exit!(3)
        end
        sleep 0.5
      end
    end

    error = assert_raises(Wedged) { wedged.value }
    assert_includes error.message, "did not return within 1s"
  ensure
    biter&.join(1)
  end
end

Minitest.after_run { puts "WEB_WIRE_ERROR_OK" }
