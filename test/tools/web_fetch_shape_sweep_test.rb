# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/mock_exa_server"

# I62 — THE RAW-CLASS SWEEP over web_fetch (the I61 R12 shape, AC7): every
# string parameter × a fixed matrix of wrong shapes through the REAL
# ToolHarness lands SUCCESS or an in-band census refusal — never
# TOOL-FAILURE, never a raw error_class, never a partial write. The world
# holds a cross-quest saved page (the attach's substrate). The census is
# read from Texts.refusal_classes("web_fetch") — never a literal list. At
# the base this is RED by design: the base answers the eight url-door
# non-address cells with a raw Kquest::Pipeline::Error (Grounds P9) —
# R2's third arm is the fix.
class WebFetchShapeSweepTest < Minitest::Test
  non_transactional! "the sweep drives the wire mock beside the harness transaction"

  include ToolRig

  CROSS_URL = "https://example.test/cross-quest-page"
  CROSS_SNAPSHOT = "the cross-quest page's saved snapshot body"
  SWEEP_URL = "https://example.test/sweep-page"
  SWEEP_TEXT = "the sweep page's fetched snapshot body"
  OTHER_TOPIC = "I62 shape-sweep: the cross-quest world"

  # The fixed matrix (AC7's named set): an Integer, an Array of strings, a
  # Hash, an empty string, an explicit nil, an unknown SR<n>, a malformed url.
  SWEEP_VALUES = {
    "an Integer" => 42,
    "an Array of strings" => ["https://example.test/a"],
    "a Hash" => { "k" => "v" },
    "an empty string" => "",
    "an explicit nil" => nil,
    "an unknown SR<n>" => "SR9",
    "a malformed url" => "not a url"
  }.freeze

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
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
    # the cross-quest world: a second QUEST row of the SAME user, NO session
    # row (E8/D16); the page saved there through the REAL door
    other_quest = conn[:quests].insert(user_id: @user_id, topic: OTHER_TOPIC,
                                       handle: IdentityFixtures.handle(:quest),
                                       web_call_budget: 16, token_budget: 1_000_000,
                                       spend_budget_usd: 1.0)
    other_phase = conn[:phases].insert(user_id: @user_id, quest_id: other_quest, kind: "decompose")
    Sync do
      Kquest::Pipeline::FetchBody.call(
        user_id: @user_id, url: CROSS_URL, title: "Saved Elsewhere", role: "citable",
        snapshot_text: CROSS_SNAPSHOT, raw_body: CROSS_SNAPSHOT,
        quest_id: other_quest, phase_id: other_phase, conn: conn
      )
    end
    # one scripted reply per wire request the success cells consume
    @mock.script(Array.new(16) do
      {type: :results, results: [{url: SWEEP_URL, title: "Sweep", text: SWEEP_TEXT}]}
    end)
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    @mock&.stop
    super
  end

  def invoke(**args)
    Sync { @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch", **args) }
  end

  def audit_rows
    conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "web_fetch").order(:seq).to_a
  end

  def counts
    {
      sources: conn[:sources].where(user_id: @user_id).count,
      memberships: conn[:quest_sources].where(user_id: @user_id).count,
      jobs: conn[:embed_jobs].where(user_id: @user_id).count,
      ledger: conn[:search_results].where(quest_id: @quest_id).count
    }
  end

  def census_tokens
    @census_tokens ||= Kquest::Tools::Texts.refusal_classes("web_fetch")
                                          .map { |c| Kquest::Tools::Texts.error_class("web_fetch", c) }
  end

  def test_every_wrong_shape_lands_in_band_and_writes_nothing_partial
    # 4 → 8 (I63 `wire-error-arm`, E33): the FOUR wire provider-error classes
    # join web_fetch's census (rate-limited, credential-rejected,
    # request-refused, failed) — none leaves. The 28 cells and every other
    # assertion are unchanged: the wire classes are no argument shape's
    # outcome, so no cell below moves.
    assert_equal 8, census_tokens.size, "web_fetch's census classes (no class joins or leaves)"

    cells = []
    SWEEP_VALUES.each { |tag, value| cells << ["url × #{tag}", { url: value }] }
    SWEEP_VALUES.each { |tag, value| cells << ["result × #{tag}", { result: value }] }
    SWEEP_VALUES.each { |tag, value| cells << ["result × #{tag} beside a valid url", { result: value, url: SWEEP_URL }] }
    SWEEP_VALUES.each { |tag, value| cells << ["save × #{tag} beside a valid url", { save: value, url: SWEEP_URL }] }
    assert_equal 28, cells.size, "the fixed matrix: url, result, save × the seven wrong shapes"

    cells.each do |tag, args|
      before = counts
      outcome = invoke(**args)
      row = audit_rows.last
      if outcome.is_a?(String)
        # SUCCESS: audited ok=true, error_class nil, its membership registers
        assert_equal true, row[:ok], "#{tag}: a success audits ok=true (#{row[:error_class].inspect})"
        assert_nil row[:error_class], "#{tag}: no error_class on a success"
        source = conn[:sources].where(user_id: @user_id, canonical_url: SWEEP_URL).first
        refute_nil source, "#{tag}: a success registers its source"
        assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: source[:id]).count,
                     "#{tag}: the membership row stands"
      else
        token = census_tokens.find { |c| outcome[:error].start_with?("REFUSAL: #{c}:") }
        assert token, "#{tag}: the refusal opens a CENSUS class " \
                      "(got: #{outcome[:error].to_s[0, 80].inspect})"
        assert_equal false, row[:ok], "#{tag}: a refusal audits ok=false"
        assert_equal token, row[:error_class], "#{tag}: the census token is the error_class"
        assert_equal before, counts,
                     "#{tag}: a refusal writes NOTHING (sources/memberships/jobs/ledger unchanged)"
      end
      refute_includes row[:error_class].to_s, "::", "#{tag}: never a raw :: class"
      refute_equal "TOOL-FAILURE", row[:error_class], "#{tag}: never the TOOL-FAILURE backstop"
    end

    # no source row stands without a membership in ANY quest of the user
    naked = conn[:sources].where(user_id: @user_id).to_a.reject do |source|
      conn[:quest_sources].where(source_id: source[:id]).count >= 1
    end
    assert_empty naked, "every sources row of the user holds a membership in some quest"
    assert_equal 0, conn[:search_results].where(quest_id: @quest_id).count,
                 "the sweep never touches a search_results row"
  end
end

Minitest.after_run { puts "WEB_FETCH_SHAPE_SWEEP_OK" }
