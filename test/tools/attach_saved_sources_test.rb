# frozen_string_literal: true

require "digest"
require_relative "../support/tool_rig"
require_relative "../support/mock_exa_server"

# I62 attach-saved-sources — the proof file (AC1–AC6): a URL the user has
# already saved — in ANOTHER quest — becomes THIS quest's source when
# fetched: attached from the saved snapshot with ZERO network requests,
# never refused (operator ruling E26 (1)); the honest duplicate names the
# TRUE id; the served gate is dead (E28); search is unbiased (ruling (2));
# the three racing pairs land in band (D6). Every call rides the REAL
# ToolHarness (savepoint, the REAL SessionSupervisor write guard over ONE
# live session row, the audit row) with the wire stubbed by MockExaServer —
# its request log is the wire count. The cross-quest world is a SECOND
# QUEST row of the SAME user with NO session row (E8/D16).
class AttachSavedSourcesTest < Minitest::Test
  non_transactional! "the attach proofs drive the wire mock beside the harness transaction"

  include ToolRig

  CROSS_URL = "https://example.test/cross-quest-page"
  CROSS_TITLE = "Saved Elsewhere"
  CROSS_SNAPSHOT = "the cross-quest page's saved snapshot body"
  OTHER_TOPIC = "I62 attach-saved-sources: the cross-quest world"

  def setup
    mint
    @mock = MockExaServer.new.start
    conn[:web_providers].where(name: "test-provider").delete
    conn[:web_providers].insert(name: "test-provider", base_url: @mock.url, api_key_ref: nil)
    conn[:tool_config].where(key: "tools.web_provider").delete
    conn[:tool_config].insert(key: "tools.web_provider", text_value: "test-provider",
                              provenance: "test-minted config data")
    # the REAL harness chassis (the write-funnel rig's shape): ONE live
    # session row, the REAL write guard, the audit row on every call
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
    @saved = save_in_other_quest(title: CROSS_TITLE, text: CROSS_SNAPSHOT)
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    @mock&.stop
    super
  end

  # ── the world ────────────────────────────────────────────────────────

  # A second QUEST row (+ phase) of the SAME user, NO session row (E8/D16);
  # the page is saved there through the REAL door.
  def save_in_other_quest(title:, text:, url: CROSS_URL)
    other_quest = conn[:quests].where(topic: OTHER_TOPIC).first&.fetch(:id) ||
                  conn[:quests].insert(user_id: @user_id, topic: OTHER_TOPIC,
                                       handle: IdentityFixtures.handle(:quest),
                                       web_call_budget: 16, token_budget: 1_000_000,
                                       spend_budget_usd: 1.0)
    other_phase = conn[:phases].where(quest_id: other_quest, kind: "decompose").first&.fetch(:id) ||
                  conn[:phases].insert(user_id: @user_id, quest_id: other_quest, kind: "decompose")
    saved = nil
    Sync do
      saved = Kquest::Pipeline::FetchBody.call(
        user_id: @user_id, url: url, title: title, role: "citable",
        snapshot_text: text, raw_body: text,
        quest_id: other_quest, phase_id: other_phase, conn: conn
      )
    end
    saved
  end

  def invoke(**args)
    Sync { @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch", **args) }
  end

  def search(query: "q")
    Sync { @harness.invoke(build_tool("web_search"), audit_name: "web_search", query: query) }
  end

  def wire_count = @mock.request_logs.size

  def audit_rows
    conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "web_fetch").order(:seq).to_a
  end

  # The harness converts a refusal into {error: "REFUSAL: …"} — it does NOT
  # raise (ToolRig#assert_refusal expects a raise: direct execute calls
  # only). Through the harness: byte-match the outcome's line against the
  # runtime-parsed frozen fixtures/web_fetch.md line with the SAME slots,
  # then read the audit row's error_class (the census token, never raw).
  def assert_harness_refusal(class_id, slots:)
    outcome = yield
    assert_instance_of Hash, outcome, "a refusal through the harness is the outcome hash, never a raise"
    assert_equal Kquest::Tools::Texts.refusal("web_fetch", class_id, **slots), outcome[:error],
                 "byte-matched against the runtime-parsed frozen fixtures/web_fetch.md line"
    slots.each_value { |value| assert_includes outcome[:error], value.to_s, "every slot renders" }
    row = audit_rows.last
    assert_equal false, row[:ok], "ok: false"
    assert_equal Kquest::Tools::Texts.error_class("web_fetch", class_id), row[:error_class],
                 "the census-able rule-id token is the error_class (DR-01)"
    refute_includes row[:error_class].to_s, "::", "no :: path in the audit"
    outcome
  end

  def web_used
    conn[:tool_calls].where(quest_id: @quest_id, ok: true)
                     .where(Sequel[:tool] => %w[web_search web_fetch agenda_stage]).count
  end

  # ── AC1: the attach — zero wire, never refused ───────────────────────

  def test_a_cross_quest_saved_url_attaches_by_the_url_door_with_zero_wire
    n0 = wire_count
    sources_before = conn[:sources].where(user_id: @user_id).count

    outcome = invoke(url: CROSS_URL)

    assert_instance_of String, outcome, "the attach is a SUCCESS, never a refusal: " \
      "#{outcome.is_a?(Hash) ? outcome[:error][0, 160] : ''}"
    used = web_used # the count INCLUDING this attach's own ok row (R1(c))
    assert_equal(
      "web_fetch: attached C1 [#{@saved[:urn]}] \"#{CROSS_TITLE}\" #{CROSS_SNAPSHOT.bytesize} bytes " \
      "from your saved snapshot — no network request — anchorable now (evidence_add src:\"C1\" " \
      "cites byte ranges copied from a served chunk parcel) web_calls=#{used}/16",
      outcome,
      "the §S1.2 attach line, byte-matched (the saved row's title and byte count — D5)"
    )
    assert_equal n0, wire_count, "ZERO network requests — attached from the saved snapshot"
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: @saved[:source_id]).count,
                 "exactly ONE quest_sources row for (this quest, the saved source)"
    assert_equal sources_before, conn[:sources].where(user_id: @user_id).count, "NO new sources row"
    row = audit_rows.last
    assert_equal true, row[:ok], "the audit row ok=true"
    assert_nil row[:error_class], "the audit row error_class nil"
    assert_equal used, web_used, "the echo equals web_calls_used after the attach (R1(c))"
  end

  def test_a_cross_quest_saved_url_attaches_through_the_alias_and_the_alias_wins_visibly
    @mock.script([{type: :results, results: [{url: CROSS_URL, title: "Cross Hit", text: "cross snippet"}]}])
    out = search
    assert_includes out, "SR1 #{CROSS_URL} \"Cross Hit\" — cross snippet",
                    "the cross-quest hit renders exactly as an unfetched one (ruling (2))"
    n0 = wire_count

    outcome = invoke(result: "SR1", url: "https://example.test/never-mind")

    assert_instance_of String, outcome, outcome.is_a?(Hash) ? outcome[:error] : ""
    assert_match(/\Aweb_fetch: SR1 → attached C1 \[#{Regexp.escape(@saved[:urn])}\]/, outcome,
                 "the same attach line through the alias — the ALIAS won, visibly")
    assert_includes outcome, "from your saved snapshot — no network request"
    assert_equal n0, wire_count,
                 "the non-blank url riding beside was IGNORED (D11's precedence — zero wire)"
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: @saved[:source_id]).count
  end

  def test_an_unchunked_saved_snapshot_attaches_and_mints_its_chunk_job
    conn[:chunks].where(source_id: @saved[:source_id]).delete
    conn[:embed_jobs].where(source_id: @saved[:source_id], kind: "chunk").delete
    n0 = wire_count

    outcome = invoke(url: CROSS_URL)

    assert_instance_of String, outcome, outcome.is_a?(Hash) ? outcome[:error] : ""
    assert_includes outcome, "attached C1", "an un-chunked snapshot ATTACHES (D3), never refuses"
    assert_equal n0, wire_count, "zero wire requests"
    assert conn[:embed_jobs].where(source_id: @saved[:source_id], kind: "chunk").count >= 1,
           "the attach MINTED the source's chunk job (the source-scoped key was unpinned)"
  end

  def test_an_exhausted_hard_budget_refuses_only_the_wire
    conn[:quests].where(id: @quest_id).update(
      web_call_budget: 0,
      process_config: Sequel.lit("?::jsonb",
                                 JSON.generate("modes" => {"quest.web_call_budget" => "hard"}))
    )
    local = mint_source(snapshot: "the local staged body", title: "Local Staged")
    local_url = "https://example.test/#{local[:urn]}"
    n0 = wire_count

    assert_harness_refusal("url-not-served",
                           slots: {located: "(no url and no result in the call)",
                                   defect: "the call names no page"}) { invoke }
    assert_harness_refusal("url-not-served",
                           slots: {located: "result \"SR9\"",
                                   defect: "no web_search of this quest minted that id"}) do
      invoke(result: "SR9")
    end
    assert_harness_refusal("duplicate-fetch", slots: {src: "C1", title: "Local Staged"}) do
      invoke(url: local_url)
    end

    attached = invoke(url: CROSS_URL)
    assert_instance_of String, attached,
                 "an exhausted HARD budget never refuses a page the user already has: " \
                 "#{attached.is_a?(Hash) ? attached[:error][0, 160] : ''}"
    assert_includes attached, "web_fetch: attached C2 [#{@saved[:urn]}]"
    assert_equal n0, wire_count, "ZERO wire requests across the matrix"
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: @saved[:source_id]).count,
                 "exactly one membership from the attach"

    assert_harness_refusal("budget-exceeded", slots: {line: "web_calls=1/0, mode=hard"}) do
      invoke(url: "https://example.test/never")
    end

    classes = audit_rows.map { |r| [r[:ok], r[:error_class]] }
    assert_equal [[false, "URL-NOT-SERVED"], [false, "URL-NOT-SERVED"], [false, "DUPLICATE-FETCH"],
                  [true, nil], [false, "BUDGET-EXCEEDED"]], classes,
                 "the five audit rows: the addressing arms and the duplicate precede the budget; " \
                 "the attach passes; only the wire door reads BUDGET-EXCEEDED"
    assert_includes attached, "web_calls=1/0",
                    "the echo is the landed arithmetic (used+1 — R1(c)); the reply makes NO other budget claim"
  end

  # ── AC2: the honest duplicate names the TRUE id, on both doors ───────

  def test_a_same_quest_staged_url_refuses_duplicate_fetch_naming_the_true_id_on_both_doors
    staged_url = "https://example.test/staged-cross-hit"
    Sync do
      Kquest::Pipeline::FetchBody.call(
        user_id: @user_id, url: staged_url, title: "Cross Hit", role: "citable",
        snapshot_text: "the staged cross body", raw_body: "the staged cross body",
        quest_id: @quest_id, phase_id: @session.fetch(:phase_id), conn: conn
      )
    end
    mint_source(snapshot: "another body", title: "Second Doc") # the quest's C2
    @mock.script([{type: :results, results: [{url: staged_url, title: "Cross Hit", text: "hit snippet"}]}])
    out = search
    assert_includes out, "SR1 #{staged_url} \"Cross Hit\" — saved as C1 — hit snippet"
    n0 = wire_count

    by_url = invoke(url: staged_url)
    assert_harness_refusal("duplicate-fetch", slots: {src: "C1", title: "Cross Hit"}) { by_url }
    by_alias = invoke(result: "SR1")
    assert_harness_refusal("duplicate-fetch", slots: {src: "C1", title: "Cross Hit"}) { by_alias }

    assert_equal by_url[:error], by_alias[:error], "byte-identical on both doors"
    assert_equal n0, wire_count, "no wire request on either door"
  end

  def test_several_saved_snapshots_attach_the_newest
    newest = save_in_other_quest(title: "Newest Snapshot", text: "the newest bytes")
    n0 = wire_count

    outcome = invoke(url: CROSS_URL)

    assert_instance_of String, outcome, outcome.is_a?(Hash) ? outcome[:error] : ""
    assert_includes outcome, "\"Newest Snapshot\"", "the NEWEST snapshot attaches (D2)"
    assert_includes outcome, "#{'the newest bytes'.bytesize} bytes",
                 "the byte count is the saved row's snapshot_byte_count (D5)"
    assert_equal n0, wire_count
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: newest[:source_id]).count,
                 "memberships(newer) == 1"
    assert_equal 0, conn[:quest_sources].where(quest_id: @quest_id, source_id: @saved[:source_id]).count,
                 "memberships(older) == 0 — the older snapshot never attaches"
  end

  # ── AC3: the served gate is DEAD and DELETED (E28) ───────────────────

  def test_a_never_served_url_is_fetched_once_and_saved
    url = "https://example.test/never-served-page"
    @mock.script([{type: :results, results: [{url: url, title: "Never Served", text: "8 bytes!"}]}])
    n0 = wire_count

    outcome = invoke(url: url)

    assert_instance_of String, outcome, outcome.is_a?(Hash) ? outcome[:error] : ""
    assert_match(/\Aweb_fetch: saved C1 \[kb:src:\w+\] "Never Served" 8 bytes — anchorable now/, outcome,
                 "the landed saved line — no URL-NOT-SERVED gate")
    assert_equal n0 + 1, wire_count, "the wire called EXACTLY once"
  end

  def test_a_link_followed_from_a_fetched_page_reaches_the_wire_ungated
    @mock.script([
      {type: :results, results: [{url: "https://example.test/hub-page", title: "Hub",
                                  text: "the hub page cites https://example.test/deep-page in its body"}]},
      {type: :results, results: [{url: "https://example.test/deep-page", title: "Deep",
                                  text: "the deep page's snapshot"}]}
    ])
    first = invoke(url: "https://example.test/hub-page")
    assert_match(/\Aweb_fetch: saved C1 /, first.to_s)
    n_mid = wire_count

    second = invoke(url: "https://example.test/deep-page")

    assert_instance_of String, second, second.is_a?(Hash) ? second[:error] : ""
    assert_match(/\Aweb_fetch: saved C2 /, second,
                 "a link followed from a fetched page is FETCHED — the gate is gone (E28)")
    assert_equal n_mid + 1, wire_count
  end

  # ── AC4: the addressing arms — byte-matched, bounded, blank is absent ─

  def test_the_addressing_arms_refuse_in_band_byte_matched
    n0 = wire_count
    sources_before = conn[:sources].where(user_id: @user_id).count
    long_url = "ftp://example.test/#{"x" * 90}" # a non-address beyond the bound
    never_minted = "no web_search of this quest minted that id"
    non_address = "not an absolute http(s) address"
    cells = [
      ["(a) the empty call", {},
       {located: "(no url and no result in the call)", defect: "the call names no page"}],
      ["(b) never-minted SR9", {result: "SR9"},
       {located: "result \"SR9\"", defect: never_minted}],
      ["(b) lowercase sr1", {result: "sr1"},
       {located: "result \"sr1\"", defect: never_minted}],
      ["(b) a number", {result: 42},
       {located: "result (a number)", defect: never_minted}],
      ["(b) an array", {result: ["SR1"]},
       {located: "result (an array)", defect: never_minted}],
      ["(b) an object", {result: {"r" => 1}},
       {located: "result (an object)", defect: never_minted}],
      ["(c) not an address", {url: "not a url"},
       {located: "url \"not a url\"", defect: non_address}],
      ["(c) ftp", {url: "ftp://example.test/x"},
       {located: "url \"ftp://example.test/x\"", defect: non_address}],
      ["(c) a number", {url: 42},
       {located: "url (a number)", defect: non_address}],
      ["(c) an array", {url: ["https://example.test/a"]},
       {located: "url (an array)", defect: non_address}],
      ["(c) an object", {url: {"u" => 1}},
       {located: "url (an object)", defect: non_address}],
      ["(c) a boolean", {url: true},
       {located: "url (a boolean)", defect: non_address}],
      ["(c) beyond the 80-character bound", {url: long_url},
       {located: "url \"#{long_url[0, 80]}…\"", defect: non_address}]
    ]
    assert_equal 13, cells.size, "the fixed thirteen byte-matched cells"

    cells.each do |tag, args, slots|
      assert_harness_refusal("url-not-served", slots: slots) { invoke(**args) }
    end

    assert_equal n0, wire_count, "no refusal reaches a lookup or the wire"
    assert_equal sources_before, conn[:sources].where(user_id: @user_id).count, "nothing is written"
  end

  def test_a_blank_result_beside_a_url_and_a_blank_url_beside_a_result_are_absent
    hit_url = "https://example.test/blank-arms-hit"
    @mock.script([
      {type: :results, results: [{url: hit_url, title: "Blank Arms", text: "the hit body"}]},
      {type: :results, results: [{url: hit_url, title: "Blank Arms", text: "the hit body"}]}
    ])
    out = search
    assert_includes out, "SR1 #{hit_url}"
    n0 = wire_count

    # R3: a null/blank url is no url — the alias addresses the hit
    first_alias = invoke(result: "SR1", url: nil)
    assert_match(/\Aweb_fetch: SR1 → saved C1 /, first_alias.to_s,
                 "the alias addressed the hit, the null url ignored")
    # the hit's page is now staged HERE — the blank-url alias reads the
    # honest duplicate naming the hit page's TRUE id (the alias won, visibly)
    assert_harness_refusal("duplicate-fetch", slots: {src: "C1", title: "Blank Arms"}) do
      invoke(result: "SR1", url: "   ")
    end

    # ... and a null/blank result is NO result — the url addresses the page
    # (two distinct cross-quest saved pages: BOTH attach)
    x1 = save_in_other_quest(title: "Blank Arms X1", text: "x1 body", url: "https://example.test/blank-x1")
    x2 = save_in_other_quest(title: "Blank Arms X2", text: "x2 body", url: "https://example.test/blank-x2")
    assert_instance_of String, invoke(url: "https://example.test/blank-x1", result: nil),
                 "result: null is ABSENT — the url addresses the page (attach)"
    assert_instance_of String, invoke(url: "https://example.test/blank-x2", result: ""),
                 "result: \"\" is ABSENT — the url addresses the page (attach)"
    assert_equal n0 + 1, wire_count, "exactly ONE wire request across the four shapes"
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: x1[:source_id]).count
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: x2[:source_id]).count
  end

  # ── AC5: no bias in search (ruling (2)) ──────────────────────────────

  def test_a_cross_quest_hit_renders_byte_identical_to_an_unfetched_hit
    @mock.script([{type: :results, results: [
      {url: CROSS_URL, title: "Cross Hit", text: "cross snippet"},
      {url: "https://example.test/unfetched-page", title: "Unfetched", text: "unfetched snippet"}
    ]}])
    out = search
    cross = out.lines.find { |l| l.include?(CROSS_URL) }
    unfetched = out.lines.find { |l| l.include?("unfetched-page") }
    assert_equal "SR1 #{CROSS_URL} \"Cross Hit\" — cross snippet\n", cross,
                 "byte-exact: NO marker of any kind on a cross-quest saved hit"
    assert_equal "SR2 https://example.test/unfetched-page \"Unfetched\" — unfetched snippet\n", unfetched
    refute_includes cross, "saved as", "no in-your-library marker, ever (ruling (2))"
  end

  def test_an_attached_source_is_marked_saved_by_a_later_search
    outcome = invoke(url: CROSS_URL)
    assert_includes outcome.to_s, "attached C1"
    @mock.script([{type: :results, results: [
      {url: CROSS_URL, title: "Cross Hit", text: "cross snippet"},
      {url: "https://example.test/unfetched-page", title: "Unfetched", text: "unfetched snippet"}
    ]}])
    out = search
    assert_includes out, "SR1 #{CROSS_URL} \"Cross Hit\" — saved as C1 — cross snippet",
                    "once ATTACHED here, a later search marks it like any staged source"
    refute_includes out.lines.find { |l| l.include?("unfetched-page") }, "saved as",
                   "the never-fetched neighbour stays unmarked"
  end

  # ── AC6: the racing pairs in one batch land in band, never raw ────────

  def test_two_racing_attaches_of_one_saved_url_both_succeed_with_one_membership_and_zero_wire
    outcomes = Array.new(2)
    starts = Async::Queue.new
    n0 = wire_count
    Sync do
      # THE ARBITER (the I61 shape): an UNCOMMITTED membership row on its
      # own pooled connection holds the pk both racers' insert_ignore
      # arbitrates on until BOTH are running, then rolls back — without it
      # one racer may run after the other's commit and read the honest
      # DUPLICATE-FETCH (a lawful outcome, but this proof pins BOTH ATTACH).
      # The ONE sanctioned sleep sequences the fixture's OWN release, never
      # contention.
      arbiter = Async do
        conn.transaction do
          conn[:quest_sources].insert(quest_id: @quest_id, source_id: @saved[:source_id],
                                      user_id: @user_id)
          2.times { starts.dequeue }
          sleep 0.3
          raise Sequel::Rollback
        end
        :released
      end
      barrier = Async::Barrier.new
      barrier.async do
        starts << true
        outcomes[0] = begin
          @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch", url: CROSS_URL)
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.async do
        starts << true
        outcomes[1] = begin
          @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch", url: CROSS_URL)
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.wait
      arbiter.wait
    end

    first, second = outcomes
    assert_instance_of String, first, "racer 1 attached in band: #{first.inspect}"
    assert_instance_of String, second, "racer 2 attached in band: #{second.inspect}"
    assert first.start_with?("web_fetch: attached "), first
    assert second.start_with?("web_fetch: attached "), second
    assert_equal first[/\bC\d+\b/], second[/\bC\d+\b/], "the SAME C<n> in every reply"
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: @saved[:source_id]).count,
                 "ONE membership row — never a second"
    assert_equal n0, wire_count, "ZERO wire requests"
    rows = audit_rows.last(2)
    assert_equal 2, rows.size, "two audited rows"
    assert rows.all? { |r| r[:ok] }, "both attach success rows"
  end

  def test_two_racing_fetches_of_one_never_saved_url_share_one_snapshot_and_one_membership
    url = "https://example.test/raced-fresh-page"
    text = "the raced page's snapshot body"
    canonical = Kquest::Pipeline::CanonicalUrl.call(url)
    snapshot_sha = Digest::SHA256.hexdigest(text)
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(
      Digest::SHA256.digest(canonical + snapshot_sha)
    )[0, 10]
    @mock.script(Array.new(4) do
      {type: :results, results: [{url: url, title: "Raced Fresh", text: text}]}
    end)
    outcomes = Array.new(2)
    starts = Async::Queue.new
    n0 = wire_count
    Sync do
      # THE ARBITER (D10's measured race): an UNCOMMITTED sources row on the
      # racers' (user_id, urn) holds the unique key BOTH fresh paths' insert
      # will arbitrate on until BOTH are running, then rolls back. Each
      # racer's top-of-register check runs BEFORE its blocked sources insert
      # (the uncommitted arbiter row is invisible), so BOTH commit to the
      # fresh path; the winner's insert then lands and the loser's
      # (post-wait) fresh path reaches its bookkeeping mint against the
      # winner's committed row — mint_fetch_row!'s savepoint makes the loser
      # the idem noop, never a raw UniqueConstraintViolation.
      arbiter = Async do
        conn.transaction do
          conn[:sources].insert(
            user_id: @user_id, url: url, canonical_url: canonical, urn: urn,
            title: "the arbiter's phantom", role: "citable", fetched_at: Time.now,
            snapshot_sha256: snapshot_sha, raw_sha256: snapshot_sha,
            snapshot_byte_count: text.bytesize
          )
          2.times { starts.dequeue }
          sleep 0.3
          raise Sequel::Rollback
        end
        :released
      end
      barrier = Async::Barrier.new
      barrier.async do
        starts << true
        outcomes[0] = begin
          @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch", url: url)
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.async do
        starts << true
        outcomes[1] = begin
          @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch", url: url)
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.wait
      arbiter.wait
    end

    first, second = outcomes
    assert_instance_of String, first, "racer 1 succeeded in band: #{first.inspect}"
    assert_instance_of String, second, "racer 2 succeeded in band: #{second.inspect}"
    assert_match(/\Aweb_fetch: saved C1 /, first.to_s, first.to_s[0, 120])
    assert_match(/\Aweb_fetch: saved C1 /, second.to_s, second.to_s[0, 120])
    assert_equal 1, conn[:sources].where(user_id: @user_id, urn: urn).count, "ONE sources row"
    source_id = conn[:sources].where(user_id: @user_id, urn: urn).first[:id]
    assert_equal 1, conn[:quest_sources].where(quest_id: @quest_id, source_id: source_id).count,
                 "ONE membership"
    assert_equal 1, conn[:embed_jobs].where(idem_key: "fetch:#{@user_id}:#{urn}").count,
                 "ONE fetch bookkeeping row — the loser's mint is the idem noop (D10)"
    assert_equal n0 + 2, wire_count, "TWO wire requests (each call's own)"
    rows = audit_rows.last(2)
    assert rows.all? { |r| r[:ok] }, "both audited rows ok=true — never a raw class"
  end

  def test_a_fetch_racing_the_search_that_serves_it_is_refused_in_band
    url = "https://example.test/raced-hit-page"
    outcomes = Array.new(2)
    starts = Async::Queue.new
    @mock.script([{type: :results, results: [{url: url, title: "Raced Hit", text: "raced snippet"}]}])
    Sync do
      # THE ARBITER: an UNCOMMITTED ledger row holds (quest_id, result_seq)
      # — the search's insert blocks on it until BOTH racers are running and
      # the fetch's ledger read has happened, then rolls back; the search's
      # mint then lands with its own call (the recorded race, I60 §S3).
      arbiter = Async do
        conn.transaction do
          conn[:search_results].insert(
            user_id: @user_id, quest_id: @quest_id, result_seq: 1, search_seq: 1, ord: 1,
            url: url, canonical_url: url, title: "Raced Hit",
            created_session_id: @session.fetch(:id)
          )
          2.times { starts.dequeue }
          sleep 0.3
          raise Sequel::Rollback
        end
        :released
      end
      barrier = Async::Barrier.new
      barrier.async do
        starts << true
        outcomes[0] = begin
          @harness.invoke(build_tool("web_fetch"), audit_name: "web_fetch", result: "SR1")
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.async do
        starts << true
        outcomes[1] = begin
          @harness.invoke(build_tool("web_search"), audit_name: "web_search",
                          query: "the raced page")
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.wait
      arbiter.wait
    end

    fetch_out, search_out = outcomes
    assert_instance_of Hash, fetch_out, "the fetch refused in band: #{fetch_out.inspect}"
    assert_harness_refusal("url-not-served",
                           slots: {located: "result \"SR1\"",
                                   defect: "no web_search of this quest minted that id"}) { fetch_out }
    assert_instance_of String, search_out, "the search succeeded: #{search_out.inspect}"
    assert_includes search_out, "SR1 #{url}", "the hit commits with its own call"
  end

  def test_the_attach_and_the_addressing_refusal_audit_clean
    invoke(url: CROSS_URL) # the attach
    invoke(result: "SR9")  # the never-minted arm
    rows = audit_rows.last(2)
    assert_equal [[true, nil], [false, "URL-NOT-SERVED"]], rows.map { |r| [r[:ok], r[:error_class]] },
                 "the attach audits ok=true/nil; the addressing refusal audits its census token"
    rows.each do |row|
      refute_includes row[:error_class].to_s, "::", "no raw :: class in any audit row"
      refute_equal "TOOL-FAILURE", row[:error_class], "never the TOOL-FAILURE backstop"
    end
  end
end

Minitest.after_run { puts "ATTACH_SAVED_SOURCES_OK" }
