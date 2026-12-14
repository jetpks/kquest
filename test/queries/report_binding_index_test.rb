# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"

# I23 `citation-index` (I02 DR-19) — the citation index over a FRESH quest:
# a briefing stages every source as `agenda`, and the index must read them
# (the pre-amendment `role = 'citable'` predicate emptied it, so no `[^n]`
# resolved while source_list rendered C1..Cn). Plus the PURE alias marker
# the finisher's refusals carry — `ReportBinding.alias_marker` (the marker
# a token first appears) and `ReportBinding.alias_marker` (a graph alias in
# citation position) — no connection, exercised on strings.
class ReportBindingIndexTest < Minitest::Test
  include ToolRig

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @query = Kquest::Queries::ReportBinding.new(conn: conn)
  end

  def mint_version
    id = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: id, user_id: @user_id, quest_id: @quest_id, version_seq: 1,
      synthesis_phase_id: @session[:phase_id], created_session_id: @session[:id],
      model: "test-model", body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id, report_handle: id, version_seq: 1),
      body_sha256: "0" * 64, quest_fingerprint: "0" * 64
    )
    conn[:report_versions].where(id: id).first
  end

  # ── the fresh-quest shape: an agenda-only corpus ───────────────────────

  def test_an_agenda_only_quest_indexes_every_source_in_staging_order
    staged = 27.times.map { |i| mint_source(snapshot: "agenda #{i}", role: "agenda",
                                             title: "Agenda #{i}", added_at: Time.now - 600 + i) }

    index = @query.citation_index(user_id: @user_id, quest_id: @quest_id)

    assert_equal 27, index.size, "27 agenda rows — the crypto quest's shape — are 27 citable ordinals"
    assert_equal staged.map { |s| s[:id] }, index.map { |r| r[:id] }, "added_at order, never role-filtered"
    assert_equal staged.map { |s| s[:urn] }, index.map { |r| r[:urn] }
    %i[urn title canonical_url fetched_at].each { |k| assert index.all? { |r| r.key?(k) }, "the row carries #{k}" }
  end

  def test_every_ordinal_of_an_agenda_only_index_resolves_and_the_next_does_not
    staged = 3.times.map { |i| mint_source(snapshot: "agenda #{i}", role: "agenda", added_at: Time.now - 300 + i) }
    version = mint_version

    result = @query.bind(user_id: @user_id, quest_id: @quest_id, version_row: version,
                         body: "first[^1] second[^2] third[^3]")
    assert_equal staged.map { |s| s[:id] }, result[:citations].map { |c| c[:source_id] }
    assert_equal [false] * 3, result[:citations].map { |c| c[:imported] }, "in-corpus, never an import"
    assert_equal 3, result[:footnote_block].lines.size

    error = assert_raises(Kquest::Engine::Error) do
      @query.bind(user_id: @user_id, quest_id: @quest_id, version_row: version, body: "beyond[^4]")
    end
    assert_equal "citation [^4] does not resolve", error.message
  end

  def test_the_index_is_source_list_s_index_one_law_over_a_mixed_corpus
    a = mint_source(snapshot: "agenda first", role: "agenda", added_at: Time.now - 90)
    c = mint_source(snapshot: "fetched second", role: "citable", added_at: Time.now - 60)
    b = mint_source(snapshot: "agenda third", role: "agenda", added_at: Time.now - 30)

    index = @query.citation_index(user_id: @user_id, quest_id: @quest_id)
    source_index = Kquest::Queries.source_index(conn, user_id: @user_id, quest_id: @quest_id)

    assert_equal [a[:id], c[:id], b[:id]], index.map { |r| r[:id] }, "staging order interleaves the roles"
    assert_equal source_index.map { |r| r[:id] }, index.map { |r| r[:id] },
                 "the citation index IS the staging index source_list's C-ids resolve by"
    listing = execute_tool(build_tool("source_list")).lines
    assert_match(/\AC2 \[#{Regexp.escape(c[:urn])}\] citable /, listing[1], "C2 is the fetched source")
    bound = @query.bind(user_id: @user_id, quest_id: @quest_id, version_row: mint_version, body: "[^2]")
    assert_equal c[:id], bound[:citations].first[:source_id], "[^2] is C2 — one law, by construction"
  end

  def test_the_index_stays_scoped_to_this_quest_and_user
    mine = mint_source(snapshot: "mine", role: "agenda", added_at: Time.now - 60)
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "another quest of the same user",
                                       web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0)
    conn[:quest_sources].insert(quest_id: other_quest, source_id: mine[:id], user_id: @user_id)

    index = @query.citation_index(user_id: @user_id, quest_id: @quest_id)
    assert_equal [mine[:id]], index.map { |r| r[:id] }, "this quest's staging, once"
    other_index = @query.citation_index(user_id: @user_id, quest_id: other_quest)
    assert_equal [mine[:id]], other_index.map { |r| r[:id] },
                 "the same source is its own ordinal in the other quest — indexes are per quest"
    assert_equal [], @query.citation_index(user_id: SecureRandom.uuid, quest_id: @quest_id).map { |r| r[:id] },
                 "and per user"
  end

  # ── the alias marker (pure) ─────────────────────────────────────────────

  def test_alias_marker_finds_the_first_graph_alias_in_citation_position
    assert_equal "E37", Kquest::Queries::ReportBinding.alias_marker("claims[^E37] here")
    assert_equal "E4", Kquest::Queries::ReportBinding.alias_marker("claims [^E4] and [^K12]"),
                 "the FIRST alias in the body, document order"
    assert_equal "C3", Kquest::Queries::ReportBinding.alias_marker("source [^C3]")
    assert_nil Kquest::Queries::ReportBinding.alias_marker("numeric [^37] and a literal [^n] and [^note]")
    assert_nil Kquest::Queries::ReportBinding.alias_marker("E37 and K12 without marker syntax")
  end

  # I61 `section-drafts` (D8): ALIAS_MARKER gains the `kq:` arm — a question
  # handle in citation position does not resolve and is refused with the
  # landed class; `[^n]` and `[^note]` literals stay NON-markers.
  def test_alias_marker_gains_the_kq_question_handle_arm
    assert_equal "kq:quest-AbCdEfGh12:claim-AbCdEfGh12",
                 Kquest::Queries::ReportBinding.alias_marker(
                   "x [^kq:quest-AbCdEfGh12:claim-AbCdEfGh12] y"
                 ), "the two-colon handle form"
    assert_equal "kq:claim-AbCdEfGh12",
                 Kquest::Queries::ReportBinding.alias_marker("x [^kq:claim-AbCdEfGh12] y"),
                 "the one-colon handle form"
    assert_nil Kquest::Queries::ReportBinding.alias_marker("a literal [^note] stays out"),
                 "a non-numeric, non-marker label is never a citation marker"
    assert_nil Kquest::Queries::ReportBinding.alias_marker("numeric [^37] stays out")
  end
end
