# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/mock_exa_server"

# I60 first-try-tools — AC7: a search hit is SR3, not a URL re-typed from
# logprobs (operator ruling (d)); EMPTY-FETCH stops inviting the variant
# spiral. I62 (E28): the served-URL gate retires — any absolute http(s)
# address reaches the wire, and a url the user already saved in another
# quest ATTACHES from the saved snapshot (the proofs live in
# attach_saved_sources_test.rb).
class FirstTryWebTest < Minitest::Test
  # the wire runs beside the harness transaction (nfields for nil)
  non_transactional! "the wire clients run beside the harness transaction (nfields/cmd_tuples for nil)"

  include ToolRig

  def setup
    mint
    @mock = MockExaServer.new.start
    conn[:web_providers].where(name: "test-provider").delete
    conn[:web_providers].insert(name: "test-provider", base_url: @mock.url, api_key_ref: nil)
    conn[:tool_config].where(key: "tools.web_provider").delete
    conn[:tool_config].insert(key: "tools.web_provider", text_value: "test-provider",
                              provenance: "test-minted config data")
    @search = build_tool("web_search")
    @fetch = build_tool("web_fetch")
  end

  def teardown
    super
    @mock&.stop
  end

  def ledger
    conn[:search_results].where(quest_id: @quest_id).order(:result_seq).to_a
  end

  def wire_requests
    @mock.request_logs.size
  end

  # ── the ledger + the SR render (D10) ────────────────────────────────

  def test_two_hits_render_sr_aliases_and_mint_the_ledger
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A title", text: "aaa body of the hit"},
      {url: "https://example.test/hit-b", title: "B title", text: "bbb body"}
    ]}])
    out = Sync { @search.execute(query: "q", max_results: 5) }
    lines = out.split("\n")
    assert_equal "SR1 https://example.test/hit-a \"A title\" — aaa body of the hit", lines[0]
    assert_equal "SR2 https://example.test/hit-b \"B title\" — bbb body", lines[1]
    assert lines.last.start_with?("web_calls="), "the budget echo is last"
    rows = ledger
    assert_equal [1, 2], rows.map { |r| r[:result_seq] }
    assert_equal [1, 1], rows.map { |r| r[:search_seq] }
    assert_equal [1, 2], rows.map { |r| r[:ord] }
    assert_equal "https://example.test/hit-a", rows.first[:url]
  end

  def test_a_third_hit_mints_a_quest_global_monotonic_ordinal
    @mock.script([{type: :results, results: [{url: "https://example.test/hit-a", title: "A", text: "a"}]}])
    Sync { @search.execute(query: "q1") }
    @mock.rearm!
    @mock.script([{type: :results, results: [{url: "https://example.test/hit-b", title: "B", text: "b"}]}])
    Sync { @search.execute(query: "q2") }
    assert_equal [1, 2], ledger.map { |r| r[:result_seq] }, "the SR ordinal is quest-global and monotonic"
    assert_equal [1, 2], ledger.map { |r| r[:search_seq] }
  end

  def test_web_search_mutates
    assert_equal true, @search.mutates?,
                 "web_search WRITES the ledger — the write-guard recheck must run before it (D10)"
  end

  # ── web_fetch through the alias (D11) ───────────────────────────────

  def test_fetch_by_alias_saves_and_names_the_hit
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A", text: "a"},
      {url: "https://example.test/hit-b", title: "B title", text: "bbb body text"}
    ]}])
    Sync { @search.execute(query: "q") }
    @mock.rearm!
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-b", title: "B title", text: "the fetched snapshot body"}
    ]}])
    n0 = wire_requests
    answer = execute_tool(@fetch, result: "SR2")
    assert_match(/\Aweb_fetch: SR2 → saved C\d+ \[kb:src:\w+\] "B title" \d+ bytes — anchorable now/, answer)
    assert_equal n0 + 1, wire_requests, "the alias fetch drives the wire once"
  end

  def test_a_later_search_marks_the_saved_hit
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A", text: "a"},
      {url: "https://example.test/hit-b", title: "B", text: "b"}
    ]}])
    Sync { @search.execute(query: "q") }
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-b", title: "B", text: "the fetched snapshot body"}
    ]}])
    execute_tool(@fetch, result: "SR2")
    @mock.rearm!
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A", text: "a"},
      {url: "https://example.test/hit-b", title: "B", text: "b"}
    ]}])
    out = Sync { @search.execute(query: "q") }
    assert_includes out, "SR4 https://example.test/hit-b \"B\" — saved as C1 — b",
                    "the saved marker names the staged C-id (§3.9's fix, from the same ledger)"
  end

  # ── the addressing arms (I62 R2: the class keeps its arms) ─────────

  # I62 (E28): the zero-wire gate case died WITH the gate — a never-served
  # url is FETCHED once (its replacement in attach_saved_sources_test.rb is
  # test_a_never_served_url_is_fetched_once_and_saved).
  def test_a_never_served_url_is_fetched_once
    @mock.script([{type: :results, results: [
      {url: "https://invented.test/never-served", title: "Never Served", text: "8 bytes!"}
    ]}])
    n0 = wire_requests
    answer = execute_tool(@fetch, url: "https://invented.test/never-served")
    assert_match(/\Aweb_fetch: saved C\d+ \[kb:src:\w+\] "Never Served" 8 bytes — anchorable now/, answer,
                 "the gate is dead (E28): the url reaches the wire exactly once")
    assert_equal n0 + 1, wire_requests
  end

  def test_an_unminted_result_refuses_the_same_class_naming_the_id
    @mock.script([{type: :results, results: [{url: "https://example.test/hit-a", title: "A", text: "a"}]}])
    Sync { @search.execute(query: "q") }
    n0 = wire_requests
    assert_refusal("web_fetch", "url-not-served",
                   slots: {located: "result \"SR9\"",
                           defect: "no web_search of this quest minted that id"}) do
      execute_tool(@fetch, result: "SR9")
    end
    assert_equal n0, wire_requests
  end

  def test_a_call_with_neither_address_refuses_the_same_class
    assert_refusal("web_fetch", "url-not-served",
                   slots: {located: "(no url and no result in the call)",
                           defect: "the call names no page"}) do
      execute_tool(@fetch)
    end
  end

  def test_a_link_followed_from_a_fetched_page_is_fetched
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A", text: "the cited page links https://example.test/deep-path for details"}
    ]}])
    Sync { @search.execute(query: "q") }
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A", text: "the cited page links https://example.test/deep-path for details"}
    ]}])
    execute_tool(@fetch, result: "SR1")
    @mock.rearm!
    @mock.script([{type: :results, results: [
      {url: "https://example.test/deep-path", title: "Deep", text: "the deep page's snapshot"}
    ]}])
    n0 = wire_requests
    answer = execute_tool(@fetch, url: "https://example.test/deep-path")
    assert_includes answer, "saved C2", "the verbatim-served url reaches the wire"
    assert_equal n0 + 1, wire_requests
  end

  def test_a_url_staged_in_this_quest_refuses_duplicate_fetch_naming_the_true_id
    @mock.script([{type: :results, results: [{url: "https://example.test/hit-a", title: "A", text: "a"}]}])
    Sync { @search.execute(query: "q") }
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A", text: "the fetched body"}
    ]}])
    execute_tool(@fetch, result: "SR1")
    assert_refusal("web_fetch", "duplicate-fetch", slots: {src: "C1", title: "A"},
                   planted: ["C1"]) do
      execute_tool(@fetch, result: "SR1")
    end
  end

  def test_an_empty_reply_stops_suggesting_url_form_roulette
    @mock.script([{type: :results, results: [{url: "https://example.test/hit-a", title: "A", text: "a"}]}])
    Sync { @search.execute(query: "q") }
    # re-script with an EMPTY results reply (the mock's script-less default)
    @mock.rearm!
    @mock.script([])
    produced = assert_raises(Kquest::Engine::Error) do
      execute_tool(@fetch, result: "SR1")
    end
    assert_equal "EMPTY-FETCH", produced.error_class
    assert_includes produced.message, "do NOT guess other URL forms"
    refute_includes produced.message, "try another URL form",
                    "the text that invited the next hallucination is gone (§3.3)"
  end

  def test_an_empty_reply_from_the_url_door_carries_the_same_law
    @mock.script([{type: :results, results: [{url: "https://example.test/hit-a", title: "A", text: "a"}]}])
    Sync { @search.execute(query: "q") }
    @mock.script([{type: :results, results: [
      {url: "https://example.test/hit-a", title: "A",
       text: "the page links https://example.test/second-page for details"}
    ]}])
    execute_tool(@fetch, result: "SR1")
    @mock.rearm!
    @mock.script([])
    # the url door: a link followed from a fetched page (E28: the wire
    # is the arbiter), never saved
    produced = assert_raises(Kquest::Engine::Error) do
      execute_tool(@fetch, url: "https://example.test/second-page")
    end
    assert_equal "EMPTY-FETCH", produced.error_class
    assert_includes produced.message, "do NOT guess other URL forms"
  end
end

Minitest.after_run { puts "FIRST_TRY_WEB_OK" }
