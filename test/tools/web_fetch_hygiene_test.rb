# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/mock_exa_server"
require "fast/completions"

# The web tools' hygiene rig (I15 G4): H9 — the wire's empty-content
# classification refuses the frozen `empty-fetch` line (borrowed by
# agenda_stage; no second frozen copy) and never saves an empty page — and
# H6 — a fetch whose title yields empty/blank/nil saves with the
# SYNTHESIZED title (`host · basename`), the CHECK unreachable, both the
# answer and the duplicate-fetch refusal quoting the stored title.
#
# ToolRig + the MockExa chassis (the web_fetch_test setup); the REAL-harness
# legs use the write-funnel chassis (live_sessions.add + the REAL
# write_guard_for — web_fetch and agenda_stage are MUTATION tools).
class WebFetchHygieneTest < Minitest::Test
  # web_fetch_hygiene — the fetch's budget echo queries beside the wire call (nfields/cmd_tuples for nil)
  non_transactional! "the fetch's budget echo queries beside the wire call (nfields/cmd_tuples for nil)"

  include ToolRig

  def setup
    mint
    @mock = MockExaServer.new.start
    conn[:web_providers].where(name: "test-provider").delete
    conn[:web_providers].insert(name: "test-provider", base_url: @mock.url, api_key_ref: nil)
    conn[:tool_config].where(key: "tools.web_provider").delete
    conn[:tool_config].insert(key: "tools.web_provider", text_value: "test-provider",
                              provenance: "test-minted config data")
    @tool = build_tool("web_fetch")
    # the REAL harness chassis (the write-funnel rig's shape) for the
    # through-the-harness legs
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    super
    @mock&.stop
  end

  # ── H9: the empty-content classification ────────────────────────────────

  # I60 D11: these tests seed the hit a web_search would have minted. I62
  # (E28) retired the served gate the seed used to satisfy — it is HARMLESS
  # now (the url door wires ungated); the helper stays for the alias legs.
  def mint_hit(url, seq: 1)
    conn[:search_results].insert(user_id: @user_id, quest_id: @quest_id, result_seq: seq,
                                 search_seq: 1, ord: seq, url: url,
                                 canonical_url: Kquest::Pipeline::CanonicalUrl.call(url),
                                 title: "A page", created_session_id: @session[:id])
  end

  def test_an_empty_reply_refuses_empty_fetch_and_saves_nothing
    url = "https://example.test/empty"
    mint_hit(url)
    @mock.script([{type: :results, results: []}])

    assert_refusal("web_fetch", "empty-fetch",
                   slots: {url: url.inspect, reason: "an empty reply"},
                   planted: ["never cite an unfetched page"]) do
      execute_tool(@tool, url: url)
    end

    assert_empty conn[:sources].where(user_id: @user_id).to_a, "NO sources row"
    assert_empty conn[:quest_sources].where(quest_id: @quest_id).to_a, "NO membership row"
    assert_equal 1, @mock.captured_requests.size, "the wire was called once (the budget preceded it)"
  end

  def test_an_empty_or_whitespace_text_refuses_and_saves_nothing
    mint_hit("https://example.test/zero", seq: 1)
    mint_hit("https://example.test/ws", seq: 2)
    @mock.script([
      {type: :results, results: [{url: "https://example.test/zero", title: "Zero", text: ""}]},
      {type: :results, results: [{url: "https://example.test/ws", title: "WS",
                                  text: "   \n\t  "}]}
    ])

    assert_refusal("web_fetch", "empty-fetch",
                   slots: {url: "https://example.test/zero".inspect, reason: "an empty reply"},
                   planted: ["never cite an unfetched page"]) do
      execute_tool(@tool, url: "https://example.test/zero")
    end
    assert_refusal("web_fetch", "empty-fetch",
                   slots: {url: "https://example.test/ws".inspect, reason: "an empty reply"},
                   planted: ["never cite an unfetched page"]) do
      execute_tool(@tool, url: "https://example.test/ws")
    end
    assert_empty conn[:sources].where(user_id: @user_id).to_a,
                 "an EMPTY-or-whitespace text is never saved (the 0-byte path is dead)"
  end

  def test_through_the_real_harness_the_empty_fetch_audits_its_census_token
    url = "https://example.test/harness-empty"
    mint_hit(url)
    @mock.script([{type: :results, results: []}])

    outcome = Sync { @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch",
                                                              url: url) }

    assert outcome.is_a?(Hash) && outcome.key?(:error), "the frozen refusal is the outcome"
    assert_includes outcome[:error], "REFUSAL: EMPTY-FETCH:"
    row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "web_fetch")
                           .order(:seq).last
    assert_equal false, row[:ok], "ok: false"
    assert_equal "EMPTY-FETCH", row[:error_class], "the census token, never raw"
    refute_includes row[:error_class].to_s, "::", "no :: path in the audit"
    assert_empty conn[:sources].where(user_id: @user_id).to_a, "nothing saved"
  end

  def test_agenda_stage_inherits_the_borrowed_line_and_audits_its_own_tool
    url = "https://example.test/agenda-empty"
    mint_hit(url)
    @mock.script([{type: :results, results: []}])

    produced = assert_raises(Kquest::Engine::Error) do
      execute_tool(build_tool("agenda_stage"), url: url)
    end
    assert_equal Kquest::Tools::Texts.refusal("web_fetch", "empty-fetch",
                                              url: url.inspect, reason: "an empty reply"),
                 produced.message, "the BORROWED line, byte-identical (the evidence_add precedent)"
    assert_equal "EMPTY-FETCH", produced.error_class

    # the audit row reads tool: "agenda_stage" through the REAL harness
    Sync { @harness.invoke(build_tool("agenda_stage"), audit_name: "agenda_stage", url: url) }
    row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "agenda_stage")
                           .order(:seq).last
    assert_equal false, row[:ok]
    assert_equal "EMPTY-FETCH", row[:error_class], "the audit row reads tool: agenda_stage"
    assert_empty conn[:sources].where(role: "agenda").to_a, "nothing staged"
  end

  def test_agenda_stage_has_no_second_frozen_copy
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("agenda_stage", "empty-fetch") }
  end

  # ── H6: the synthesized title ───────────────────────────────────────────

  def test_an_empty_wire_title_is_synthesized_and_quoted_everywhere
    url = "https://example.test/page"
    mint_hit(url)
    @mock.script([{type: :results, results: [{url: url, title: "", text: "the saved body"}]}])

    answer = execute_tool(@tool, url: url)

    source = conn[:sources].where(user_id: @user_id).first
    refute_nil source, "the source is SAVED (the CHECK is unreachable)"
    expected = Kquest::Pipeline::FetchBody.synthesize_title(url)
    assert_equal expected, source.fetch(:title)
    assert_operator source.fetch(:title).strip.length, :>, 0, "non-blank"
    assert_equal "example.test · page", source.fetch(:title), "shaped <host> · <basename>"
    assert_includes answer, "\"#{expected}\"", "the answer quotes the stored title"

    # a second fetch refuses duplicate-fetch quoting the SYNTHESIZED title
    assert_refusal("web_fetch", "duplicate-fetch",
                   slots: {src: "C1", title: expected},
                   planted: [expected]) do
      execute_tool(@tool, url: url)
    end
  end

  def test_a_whitespace_title_and_a_json_null_title_are_synthesized_too
    mint_hit("https://example.test/ws-title", seq: 101)
    mint_hit("https://example.test/null-title", seq: 102)
    @mock.script([
      {type: :results, results: [{url: "https://example.test/ws-title", title: "   ",
                                  text: "body"}]},
      {type: :results, results: [{url: "https://example.test/null-title", title: nil,
                                  text: "body"}]}
    ])

    execute_tool(@tool, url: "https://example.test/ws-title")
    source = conn[:sources].where(canonical_url: "https://example.test/ws-title").first
    assert_equal "example.test · ws-title", source.fetch(:title)

    execute_tool(@tool, url: "https://example.test/null-title")
    source = conn[:sources].where(canonical_url: "https://example.test/null-title").first
    assert_equal "example.test · null-title", source.fetch(:title),
                 "today's URL fallback is REPLACED by the synthesized form (G4-7: FetchBody " \
                 "synthesizes on nil too)"
  end

  # ── H6 (8): the composer's unit cases ───────────────────────────────────

  def test_the_title_composer_unit_cases
    compose = ->(u) { Kquest::Pipeline::FetchBody.synthesize_title(u) }

    assert_equal "example.test", compose.call("https://example.test/")
    assert_equal "example.test · search", compose.call("https://www.example.test/v1/search?q=x")
    assert_equal "example.test · my file.txt", compose.call("https://example.test/dir/my%20file.txt")
    assert_equal "raw.githubusercontent.com · thread.c",
                 compose.call("https://raw.githubusercontent.com/ruby/ruby/master/thread.c")
    long = compose.call("https://example.test/#{'x' * 200}")
    # the BASENAME truncates to 120 characters (the joiner prefix stays)
    assert_equal "example.test · ", long[0, 15]
    assert_equal "x" * 120, long.delete_prefix("example.test · ")
    # always a non-blank String, even at the floor
    assert_operator compose.call("").strip.length, :>, 0
    assert_operator compose.call("::::").strip.length, :>, 0
  end

  def test_a_given_non_blank_title_is_stored_verbatim
    mint_hit("https://example.test/kept", seq: 103)
    @mock.script([{type: :results, results: [{url: "https://example.test/kept", title: "Wire",
                                              text: "body"}]}])

    answer = execute_tool(@tool, url: "https://example.test/kept")

    source = conn[:sources].where(canonical_url: "https://example.test/kept").first
    assert_equal "Wire", source.fetch(:title), "the given title wins"
    assert_includes answer, "\"Wire\""
  end

  def test_the_dedup_path_returns_the_stored_title
    mint_hit("https://example.test/dedup", seq: 104)
    @mock.script([{type: :results, results: [{url: "https://example.test/dedup", title: "First",
                                              text: "same bytes"}]}])
    first = execute_tool(@tool, url: "https://example.test/dedup")
    assert_includes first, "\"First\""

    # a direct re-stage through the door (the agenda re-staging legality):
    # created: false, title: = the existing row's
    result = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: "https://example.test/dedup", title: "First", role: "citable",
      snapshot_text: "same bytes", raw_body: "same bytes",
      quest_id: @quest_id, phase_id: @session.fetch(:phase_id), conn: conn
    )
    refute result.fetch(:created)
    assert_equal "First", result.fetch(:title), "the STORED title on the dedup path"
  end

  # ── H6: D1's decode-failure clause (the I15 judge-applied remedy) ──────

  def test_an_undecodable_path_segment_keeps_its_raw_form_never_the_terminal_arm
    # "a decode failure keeps the raw segment" (D1): a percent-encoded byte
    # that is NOT valid UTF-8 (legacy Latin-1 URLs) made the composer raise
    # the harness's TERMINAL ArgumentError — no audit row, no tool result —
    # where base refused in-band (ck_sources_title_nonempty). The raw
    # segment is the honest title; nothing escapes the harness.
    latin1 = "https://example.test/caf%E9.html"
    truncated = "https://example.test/doc/%E3%81note"

    assert_equal "example.test · caf%E9.html",
                 Kquest::Pipeline::FetchBody.synthesize_title(latin1)
    assert_equal "example.test · %E3%81note",
                 Kquest::Pipeline::FetchBody.synthesize_title(truncated)

    mint_hit(latin1, seq: 105)
    @mock.script([{type: :results, results: [{url: latin1, title: "", text: "the saved body"}]}])
    outcome = Sync { @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch",
                                                              url: latin1) }

    assert_instance_of String, outcome, "the fetch SAVES — no ArgumentError escapes invoke"
    assert_includes outcome, "\"example.test · caf%E9.html\"", "the answer quotes the raw-segment title"
    source = conn[:sources].where(user_id: @user_id).first
    assert_equal "example.test · caf%E9.html", source.fetch(:title)
    row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "web_fetch").order(:seq).last
    assert_equal true, row[:ok], "a SUCCESS audit row"
    assert_nil row[:error_class]

    # the second door inherits the same composer (no terminal path either)
    mint_hit(truncated, seq: 106)
    @mock.script([{type: :results, results: [{url: truncated, title: "", text: "agenda body"}]}])
    staged = Sync { @harness.invoke(build_tool("agenda_stage"), audit_name: "agenda_stage",
                                                               url: truncated) }
    assert_includes staged.to_s, "example.test · %E3%81note", "agenda_stage quotes the same title"
  end
end
