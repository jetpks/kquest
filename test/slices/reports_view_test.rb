# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/grade_fixtures"
require_relative "../support/identity_fixtures"
require "json"

# GET /quests/:quest_id/report — the grade VIEW beside the prose report
# (quest restructure stage 2, I22 `report-view`; AC (4) "any quest at any
# state renders the view" and (5) "the trace-back route's door test — page
# route + receipt"): the page object carries `view` — the vocabulary in the
# query's order, the voice, the quest-wide totals, the chapters in position
# order with their grade counts and the surprise sample (each row with its
# warrant spans' byte coordinates) — and the server-declared default tab
# (`report` when a version exists, `view` when none does); the landed props
# ride unchanged; the EXISTING span route resolves every sampled span to the
# snapshot's bytes (the page route + the receipt, end to end); a quest at
# any state renders it; invisible quests 404.
class ReportsViewTest < Minitest::Test
  include ActionTestHelper
  include GradeFixtures

  def setup
    grade_setup
    seed_listing_cap("reports", 50)
    sign_in_as_owner
  end

  def teardown
    grade_teardown
  end

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @user_id).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def seed_listing_cap(surface, cap)
    key = "ui.listing_cap.#{surface}"
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: cap, text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  def view_props
    status, _, body = inertia_get("/quests/#{@quest_id}/report")
    assert_equal 200, status
    data = parse_json(body)
    assert_equal "Reports/Show", data["component"]
    data["props"]
  end

  def mint_version(version_seq: 1)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis", round_no: version_seq)
    session_id = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id, phase_id: phase_id)
    vid = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: vid, user_id: @user_id, quest_id: @quest_id, version_seq: version_seq,
      synthesis_phase_id: phase_id, created_session_id: session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id, report_handle: vid, version_seq: version_seq),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64, standing: true
    )
  end

  # A chapter with one established report (one span) and one attested claim.
  def plant_graph
    ch = chapter(position: 1, title: "the chapter")
    s1 = source
    s2 = source
    e1 = terminal_claim("a report", sources: [s1])
    e2 = terminal_claim("an attested claim", sources: [s1, s2])
    link(e1, ch)
    link(e2, ch)
    [ch, e1, e2, s1]
  end

  def test_the_page_carries_the_view_beside_the_prose_report_with_the_report_tab_default
    plant_graph
    mint_version
    props = view_props
    %w[versions standing citations binding_index staleness stop_markers].each do |k|
      assert props.key?(k), "the landed props ride unchanged (#{k})"
    end
    view = props["view"]
    assert_equal "report", view["default_tab"], "a quest with a report version opens on the prose report"
    assert_equal %w[established independent-attested single-source circular synthesis residual open],
                 view["vocabulary"].map { |w| w["grade"] }
    assert_equal "single-source", view["vocabulary"].find { |w| w["grade"] == "single-source" }["label"]
    assert_equal "closed · one witness — withhold", view["vocabulary"].find { |w| w["grade"] == "single-source" }["reading"]
    assert_equal 2, view["claims"]
    assert_equal 1, view["totals"]["established"]
    assert_equal 1, view["totals"]["independent-attested"]
    assert_equal 0, view["totals"]["open"]
    ch = view["chapters"].first
    assert_equal "the chapter", ch["title"]
    assert_equal 1, ch["grades"]["established"]
    assert_equal 2, ch["warranted"]
    assert_equal 2, ch["sampled"]
    assert_equal "independent-attested", ch["rows"].first["grade"], "the highest grade heads the sample"
    assert_equal "independent-attested on 2 channels", ch["rows"].first["why"]
    assert_match(/warranted view of the graph, not a demonstration/, view["voice"])
  end

  def test_a_quest_without_a_report_opens_on_the_view_at_any_state
    conn[:quests].where(id: @quest_id).update(state: "paused")
    plant_graph
    view = view_props["view"]
    assert_equal "view", view["default_tab"], "no version: the server declares the view tab"
    assert_equal 1, view["chapters"].size
  end

  def test_a_quest_with_no_chapters_renders_an_honest_empty_view
    claim("a bare claim")
    view = view_props["view"]
    assert_equal [], view["chapters"]
    assert_equal 1, view["claims"]
    assert_equal 1, view["totals"]["open"]
  end

  def test_every_sampled_span_resolves_to_the_snapshot_bytes_through_the_existing_serve_route
    _ch, _e1, _e2, s1 = plant_graph
    rows = view_props["view"]["chapters"].first["rows"]
    spans = rows.flat_map { |r| r["spans"] }
    assert_equal 3, spans.size, "one span for the report, two for the attested claim"
    spans.each do |sp|
      status, headers, body = get("/quests/#{@quest_id}/graph/evidence/#{sp['evidence_id']}/span")
      assert_equal 200, status, "the EXISTING span route (the receipt) — never re-derived"
      assert_match "application/json", headers["content-type"]
      data = parse_json(body)
      assert_equal sp["byte_start"], data["byte_start"]
      assert_equal sp["byte_end"], data["byte_end"]
      assert_equal sp["source_urn"], data["source_urn"]
      assert_equal SNAPSHOT.byteslice(sp["byte_start"], sp["byte_end"] - sp["byte_start"]), data["cited_text"]
      assert_equal true, data["verified"], "byte-pinned against snapshot_byte_count"
      assert_equal s1[:text].byteslice(sp["byte_start"], 8), data["cited_text"], "the slice IS the snapshot's bytes"
    end
  end

  def test_a_derived_sampled_row_carries_its_leaves_spans_and_the_d18_counts
    ch = chapter(position: 1)
    s1 = source
    s2 = source
    root = derived_claim("a structure with its own anchor", kind: "synthesis", parents: [s1], own: [s2])
    link(root, ch)
    row = view_props["view"]["chapters"].first["rows"].first
    assert_equal "synthesis", row["grade"]
    assert_equal [1, 1, 2], [row["leaf_channels"], row["own_channels"], row["channels"]]
    assert_equal %w[own K2], row["spans"].map { |sp| sp["via"] }
    assert_equal true, row["path_closed"]
    assert_equal true, row["derived_arm"]
  end

  def test_invisible_quest_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    status, = inertia_get("/quests/#{other[:quest_id]}/report")
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end
end
