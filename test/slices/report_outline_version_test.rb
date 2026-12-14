# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/queries/report_baseline"
require_relative "../../lib/kquest/queries/outline_region"
require "json"

# ONE READER, THREE PRESENTATIONS — AND THE FOURTH, WHICH READS THE ARTIFACT
# (I55 `frozen-artifact`; AC7, AC8, Spec §S8/§S10).
#
# The Report page serves two different outlines and this file proves they are
# two: the no-param tab's payload IS `ContractedOutline#call`'s, and the
# `?version=N` tab's payload IS the version's artifact region — deliberately
# NOT the tree's, because the fixture artifact carries an outline the tree no
# longer has. An unknown or malformed `?version=` is a 404 before any prop is
# assembled. And the promise: the `promise:` prop names the appeared and retired
# chapters by TITLE, from the two server-side payloads, with the frozen sentence
# that says the identity is the title.
class ReportOutlineVersionTest < Minitest::Test
  include ActionTestHelper

  Region = Kquest::Queries::OutlineRegion

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    seed_listing_cap("reports", 50)
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def seed_listing_cap(surface, cap)
    key = "ui.listing_cap.#{surface}"
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: cap, text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  # ── the props ──────────────────────────────────────────────────────────

  def page(params = {})
    status, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/report", params: params)
    [status, (parse_json(body)["props"] if status == 200)]
  end

  def live_payload
    Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @tenancy[:quest_id])
  end

  # ── AC7.1 the live tab is the ONE reader's payload ─────────────────────

  def test_the_no_param_outline_tab_is_the_one_readers_payload
    chapter
    status, props = page
    assert_equal 200, status
    assert_equal JSON.generate(live_payload[:sections]), JSON.generate(props["outline"]["sections"]),
                 "the live tab renders the tree through the ONE reader — not a copy, not a second read"
    assert_nil props["bound_outline"], "no ?version= — no frozen outline is assembled"
  end

  # ── AC7.2 ?version=N reads the ARTIFACT ────────────────────────────────

  def test_a_version_param_reads_the_artifact_and_never_the_tree
    chapter
    frozen = frozen_payload
    version = mint_version(version_seq: 1, standing: true, region: frozen)

    status, props = page(version: 1)
    assert_equal 200, status
    bound = props["bound_outline"]
    assert_equal true, bound["present"]
    assert_equal 1, bound["version_seq"]
    assert_nil bound["sentence"]
    assert_equal JSON.generate(frozen[:sections]), JSON.generate(bound["outline"]["sections"]),
                 "the payload is the ARTIFACT's — the fixture's outline names a chapter the tree " \
                 "does not have"
    refute_equal JSON.generate(live_payload[:sections]),
                 JSON.generate(bound["outline"]["sections"]),
                 "and it is deliberately not the tree's"
    assert_equal JSON.generate(frozen[:totals]), JSON.generate(bound["outline"]["totals"])
    # the reader's frozen label sentences are re-attached at read time, so the two
    # tabs word the same document the same way
    assert_equal Kquest::Queries::ContractedOutline::LABELS, bound["outline"]["label"].transform_keys(&:to_sym)
    assert_equal @tenancy[:quest_id], bound["outline"]["quest_id"]
  end

  def test_every_version_row_carries_its_own_server_built_links
    chapter
    mint_version(version_seq: 1, standing: true)
    mint_version(version_seq: 2)

    _, props = page
    rows = props["versions"]["rows"]
    assert_equal [2, 1], rows.map { |r| r["version_seq"] }, "newest first"
    parent = conn[:quests].where(id: @tenancy[:quest_id]).get(:handle)
    rows.each do |row|
      assert_equal "/quests/#{@tenancy[:quest_id]}/report/versions/#{row['version_seq']}/body",
                   row["body_url"]
      assert_equal "/quests/#{@tenancy[:quest_id]}/report?version=#{row['version_seq']}",
                   row["outline_url"]
      assert_equal "kq:#{parent}:#{row['id']}", row["uri"],
                   "the composed kq: URI, rendered from the parent chain"
    end
    assert version_row(1)
  end

  def test_an_unknown_or_malformed_version_is_a_404_before_any_prop
    chapter
    mint_version(version_seq: 1, standing: true)

    [99, "abc", "", "-1", "1.5"].each do |bad|
      status, props = page(version: bad)
      assert_equal 404, status, "?version=#{bad.inspect} is a 404"
      assert_nil props, "…and no props were assembled (existence is never leaked)"
    end
  end

  def test_a_draft_version_is_the_named_absence_not_the_live_outline
    chapter
    version = mint_version(version_seq: 1, standing: false, bound: false)

    status, props = page(version: 1)
    assert_equal 200, status
    bound = props["bound_outline"]
    assert_equal false, bound["present"]
    assert_equal "draft", bound["reason"]
    assert_equal format(Kquest::Queries::FrozenOutline::DRAFT, version), bound["sentence"]
    assert_nil bound["outline"], "a frozen tab never falls back to the live outline"
  end

  # ── AC8. the promise, named ────────────────────────────────────────────

  def test_the_promise_prop_names_appeared_and_retired_chapters_by_title
    chapter(title: "the first scope")
    chapter(position: 2, title: "the second scope")
    write_baseline
    # the tree moves: one chapter renamed, one added
    conn[:chapters].where(quest_id: @tenancy[:quest_id], position: 2)
                   .update(title: "the second scope, renamed")
    chapter(position: 3, title: "a chapter the promise never had")

    _, props = page
    promise = props["promise"]
    refute_nil promise, "a promise exists, so the difference is named"
    assert_equal ["the second scope, renamed", "a chapter the promise never had"],
                 promise["appeared"], "in the live tree's document order"
    assert_equal ["the second scope"], promise["retired"]
    assert_equal false, promise["identical"]
    assert_equal Kquest::Queries::ReportBaseline::PROMISE_SENTENCE, promise["sentence"],
                 "the frozen sentence, verbatim — the page renders it and words nothing"
    assert_includes promise["sentence"], "compared by chapter TITLE"
    assert_includes promise["sentence"], "a renamed chapter reads as one retired and one appeared"
  end

  def test_an_unchanged_tree_reads_identical_and_no_baseline_reads_the_absence
    chapter
    _, props = page
    assert_nil props["promise"], "no promise → nil, never an empty comparison"
    assert_equal false, props["baseline"]["present"]
    assert_equal "not_finalized", props["baseline"]["reason"]
    assert_equal "no baseline — this quest has not been finalized; the promise is written the " \
                 "moment Finalize accepts the skeleton", props["baseline"]["sentence"]
    assert_nil props["baseline"]["download_url"]

    write_baseline
    _, props = page
    assert_equal true, props["promise"]["identical"], "nothing has moved since Finalize"
    assert_equal [], props["promise"]["appeared"]
    assert_equal [], props["promise"]["retired"]
    assert_equal true, props["baseline"]["present"]
    assert_equal "/quests/#{@tenancy[:quest_id]}/report/baseline", props["baseline"]["download_url"]
    assert_equal "kq:#{parent_handle}:#{props['baseline']['id']}", props["baseline"]["uri"]
  end

  private

  def parent_handle = conn[:quests].where(id: @tenancy[:quest_id]).get(:handle)

  def chapter(position: 1, title: "the first scope")
    ProposalFixtures.chapter(conn, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                   position: position, title: title, state: "active")
  end

  # An outline the TREE does not have — so "read from the artifact" is a
  # measurement and not a coincidence of two equal reads.
  def frozen_payload
    {cap: 200, more: 0,
     totals: {sections: 4, settled: 1, partial: 1, fresh: 2, owed: 2, with_content: 2,
              out_of_scope: 0},
     map: {open: 0},
     sections: [
       {address: "1", level: 1, parent_address: nil, kind: "chapter",
        title: "the chapter that was renamed away",
        chapter: {position: 1, title: "the chapter that was renamed away", state: "active"},
        chain: [], section: "partial", open: 0, closed: 0,
        theta: {value: "depth", set_by: "operator", reason: nil, set_on: "quest",
                inherited: false},
        warrant: {claims: 1, terminal: 1, path_closed: 0, open: 0}}
     ]}
  end

  def version_row(seq)
    conn[:report_versions].where(quest_id: @tenancy[:quest_id], version_seq: seq).first
  end

  def mint_version(version_seq:, standing: false, bound: true, region: nil)
    phase = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                 kind: "synthesis", round_no: version_seq)
    session_id = PipelineFixtures.mint_session(conn, user_id: @tenancy[:user_id],
                                                    quest_id: @tenancy[:quest_id], phase_id: phase)
    handle = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: handle,
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], version_seq: version_seq,
      synthesis_phase_id: phase, created_session_id: session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id],
                                                          report_handle: handle, version_seq: version_seq),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64, standing: standing,
      bound_at: bound ? Time.now : nil, binding_pass: bound ? "empty" : nil
    )
    text = if region
             "#{Region.render(region)}\n\n## the-question\nthe prose the version was bound with.\n"
           else
             "\n## the-question\nthe prose the version was bound with.\n"
           end
    Kquest::BlobUploader.store(StringIO.new(text), kind: :report,
                                                       quest_handle: parent_handle,
                                                       report_handle: handle,
                                                       version_seq: version_seq)
    version_seq
  end

  # The promise, through its ONE writer (the Finalize hook's own call), over a
  # session row so `write!` can read the operator from it.
  def write_baseline
    phase = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                 kind: "decompose")
    session_id = PipelineFixtures.mint_session(conn, user_id: @tenancy[:user_id],
                                                    quest_id: @tenancy[:quest_id], phase_id: phase)
    Kquest::Queries::ReportBaseline.write!(conn, quest_id: @tenancy[:quest_id],
                                                session_id: session_id)
  end
end

Minitest.after_run { puts "REPORT_OUTLINE_PROPS_OK" }
