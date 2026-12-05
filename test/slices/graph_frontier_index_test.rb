# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# GET /quests/:quest_id/frontier — the frontier inspector (I16 Part 5): the
# mass fuse, closure classes, aging bands, the OVERHANG BADGE, server-side
# filter/sort, ALL CAPPED, and the visibility gate on both sides.
class GraphFrontierIndexTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    seed_listing_cap("frontier", 50)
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
    user = Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                     name: row[:name], email: row[:email], avatar_url: row[:avatar_url])
    sign_in(user)
    user
  end

  def seed_listing_cap(surface, cap)
    key = "ui.listing_cap.#{surface}"
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: cap, text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  def mint_frontier(need:, uncertainty: 3, relevance: 3, state: "open", seq: nil, opened_at: nil)
    claim_id = PipelineFixtures.mint_claim(conn, user_id: @tenancy[:user_id],
                                           quest_id: @tenancy[:quest_id],
                                           seq: seq || (conn[:claims].where(quest_id: @tenancy[:quest_id]).count + 1),
                                           text: "claim #{need}")
    phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    kind: "descent",
                                    round_no: conn[:phases].where(quest_id: @tenancy[:quest_id]).count + 1)
    row = {user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
           claim_id: claim_id, need: need, uncertainty: uncertainty,
           relevance: relevance, spawned_by_phase_id: phase_id,
           state: state, closed_at: state == "closed" ? Time.now : nil,
           closure_type: state == "closed" ? "fetch" : nil}
    # Under the transactional default `now()` is transaction-START time, so
    # rows minted within one test tie — an explicit opened_at pins the age
    # order the sort=age assertion reads (I29 ruling).
    row[:opened_at] = opened_at if opened_at
    conn[:frontier_entries].insert(row)
  end

  def test_owner_renders_the_frontier_page_object
    mint_frontier(need: "a primary on X", uncertainty: 4, relevance: 5)
    status, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier")
    assert_equal 200, status
    data = parse_json(body)
    assert_equal "Frontier/Index", data["component"]
    props = data["props"]
    assert_equal({"open_entries" => 1, "mass" => 20}, props["mass"], "the mass fuse reading")
    assert_equal 1, props["listing"]["rows"].size
    assert_equal "a primary on X", props["listing"]["rows"].first["need"]
    assert_equal 20, props["listing"]["rows"].first["mass"]
  end

  def test_capped_with_showing_fields_and_telemetry
    seed_listing_cap("frontier", 2)
    mint_frontier(need: "n1", uncertainty: 2, relevance: 2)
    mint_frontier(need: "n2", uncertainty: 5, relevance: 5, seq: 2)
    mint_frontier(need: "n3", uncertainty: 1, relevance: 1, seq: 3)
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier")
    listing = parse_json(body)["props"]["listing"]
    assert_equal 2, listing["rows"].size
    assert_equal 3, listing["requested"]
    assert_equal 2, listing["cap"]
    assert_equal "n2", listing["rows"].first["need"], "the mass fuse order (default)"
    telemetry = conn[:cap_records].where(user_id: @tenancy[:user_id], surface: "frontier")
    assert telemetry.count >= 1
    assert_equal @tenancy[:quest_id], telemetry.first[:quest_id]
  end

  def test_the_overhang_badge_reads_the_rollup_for_this_surface
    Kquest::Ui::CapRecords.record!(conn, user_id: @tenancy[:user_id], surface: "frontier",
                                   requested: 90, cap: 50, existed: 90)
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier")
    badge = parse_json(body)["props"]["overhang"]
    assert_equal "frontier", badge["surface"]
    assert_equal 40, badge["overhang"]
  ensure
    conn[:cap_records].where(user_id: @tenancy[:user_id]).delete
  end

  def test_closure_classes_and_aging_bands_render
    mint_frontier(need: "open one")
    mint_frontier(need: "closed one", state: "closed", seq: 2)
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier")
    props = parse_json(body)["props"]
    classes = props["closure_classes"].map { |c| [c["state"], c["n"]] }.to_h
    assert_equal 1, classes["open"]
    assert_equal 1, classes["closed"]
    assert props["aging_bands"].key?("under_1d"), "the aging_open_needs shape's bands"
    assert_equal 1, props["aging_bands"]["under_1d"].to_i, "the aging bands count the OPEN set"
  end

  def test_state_filter_and_sort_params_are_server_side
    mint_frontier(need: "open one")
    mint_frontier(need: "closed one", state: "closed", seq: 2)
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier", params: {state: "closed"})
    listing = parse_json(body)["props"]["listing"]
    assert_equal 1, listing["rows"].size
    assert_equal "closed one", listing["rows"].first["need"]
    refute_nil listing["rows"].first["closure_type"]
  end

  def test_invisible_quest_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    status, = inertia_get("/quests/#{other[:quest_id]}/frontier")
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  # ---- the map (stage 1 step (3) of the quest restructure) -------------------

  def seed_chapters(*titles)
    titles.each_with_index do |t, i|
      conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                             position: i + 1, title: t, state: "active", source: "test")
    end
    conn[:chapters].where(quest_id: @tenancy[:quest_id]).order(:position).select_map(:id)
  end

  def entry_for(need)
    conn[:frontier_entries].where(quest_id: @tenancy[:quest_id], need: need).first[:id]
  end

  def test_the_page_carries_the_skeleton_and_the_split
    c1, = seed_chapters("first", "second")
    mint_frontier(need: "beside one")
    mint_frontier(need: "filed one", seq: 2)
    conn[:frontier_entries].where(id: entry_for("beside one")).update(chapter_id: c1, chapter_set_by: "operator")
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier")
    props = parse_json(body)["props"]
    assert_equal({"open" => 2, "on_path" => 1, "filed" => 1}, props["split"])
    chs = props["chapters"]
    assert_equal %w[first second], chs.map { |c| c["title"] }
    assert_equal [1, 2], chs.map { |c| c["position"] }
    assert_equal ["beside one"], chs.first["on_path_needs"].map { |n| n["need"] }
    assert_equal 0, chs.first["claims"], "honest zeros before triage links any claim"
    by_need = props["listing"]["rows"].to_h { |r| [r["need"], r["chapter_id"]] }
    assert_equal({"beside one" => c1, "filed one" => nil}, by_need, "each row carries its adjacency")
    beside_row = props["listing"]["rows"].find { |r| r["need"] == "beside one" }
    assert_equal "operator", beside_row["chapter_set_by"], "rows carry the filing's provenance"
    assert beside_row.key?("chapter_reason")
    assert_equal "operator", props["chapters"].first["on_path_needs"].first["chapter_set_by"],
                 "the skeleton's on-path needs carry it too"
  end

  def test_where_filters_the_map_by_adjacency
    c1, = seed_chapters("first")
    mint_frontier(need: "beside one")
    mint_frontier(need: "filed one", seq: 2)
    conn[:frontier_entries].where(id: entry_for("beside one")).update(chapter_id: c1, chapter_set_by: "operator")
    _, _, b1 = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier", params: {where: "filed"})
    assert_equal ["filed one"], parse_json(b1)["props"]["listing"]["rows"].map { |r| r["need"] }
    _, _, b2 = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier", params: {where: "onpath"})
    assert_equal ["beside one"], parse_json(b2)["props"]["listing"]["rows"].map { |r| r["need"] }
    _, _, b3 = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier")
    assert_equal 2, parse_json(b3)["props"]["listing"]["rows"].size, "default: the whole map"
    assert_equal "filed", parse_json(inertia_get("/quests/#{@tenancy[:quest_id]}/frontier", params: {where: "filed"})[2])["props"]["filters"]["where"]
  end

  def test_the_qualified_order_and_age_filter_hold_on_the_joined_map
    c1, = seed_chapters("first")
    # Staggered opened_at: under the transactional default now() is
    # transaction-START time — the two minted entries would tie and the age
    # order the assertion reads would be arbitrary (I29 ruling).
    mint_frontier(need: "beside one", uncertainty: 2, relevance: 2, opened_at: Time.now - 2)
    mint_frontier(need: "filed one", seq: 2, uncertainty: 5, relevance: 5, opened_at: Time.now - 1)
    conn[:frontier_entries].where(id: entry_for("beside one")).update(chapter_id: c1, chapter_set_by: "operator")
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier",
                             params: {sort: "uncertainty", where: "onpath", age_days: "30"})
    assert_equal [], parse_json(body)["props"]["listing"]["rows"],
                 "age_days=30 means OLDER than 30 days — fresh rows are excluded; the join's " \
                 "qualified opened_at answers without an ambiguous-column 500"
    _, _, fresh = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier",
                              params: {sort: "uncertainty", where: "onpath"})
    assert_equal ["beside one"], parse_json(fresh)["props"]["listing"]["rows"].map { |r| r["need"] },
                 "sort + where together on the join"
    _, _, body2 = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier", params: {sort: "age"})
    assert_equal ["filed one", "beside one"], parse_json(body2)["props"]["listing"]["rows"].map { |r| r["need"] },
                 "age = opened_at DESC: the later-minted row first"
  end

  def test_filing_an_entry_beside_a_chapter
    c1, = seed_chapters("first")
    mint_frontier(need: "a filed one")
    entry = entry_for("a filed one")
    status, headers, = post("/quests/#{@tenancy[:quest_id]}/frontier/#{entry}/chapter", params: {chapter_id: c1})
    assert_equal 302, status
    assert_match %r{/frontier}, headers["location"].to_s
    row = conn[:frontier_entries].where(id: entry).first
    assert_equal c1, row[:chapter_id]
    assert_equal "operator", row[:chapter_set_by], "the door writes operator provenance"
    assert_nil row[:chapter_reason]
  end

  def test_an_operator_override_replaces_a_model_filing_and_clears_its_reason
    c1, c2 = seed_chapters("first", "second")
    mint_frontier(need: "a model filing")
    entry = entry_for("a model filing")
    conn[:frontier_entries].where(id: entry).update(chapter_id: c1, chapter_set_by: "model",
                                                    chapter_reason: "the model's reason")
    status, = post("/quests/#{@tenancy[:quest_id]}/frontier/#{entry}/chapter", params: {chapter_id: c2})
    assert_equal 302, status
    row = conn[:frontier_entries].where(id: entry).first
    assert_equal c2, row[:chapter_id]
    assert_equal "operator", row[:chapter_set_by], "the override is the reason"
    assert_nil row[:chapter_reason]
  end

  def test_unfiling_clears_the_adjacency
    c1, = seed_chapters("first")
    mint_frontier(need: "beside")
    entry = entry_for("beside")
    conn[:frontier_entries].where(id: entry).update(chapter_id: c1, chapter_set_by: "operator")
    status, = post("/quests/#{@tenancy[:quest_id]}/frontier/#{entry}/chapter", params: {chapter_id: ""})
    assert_equal 302, status
    row = conn[:frontier_entries].where(id: entry).first
    assert_nil row[:chapter_id]
    assert_nil row[:chapter_set_by], "unfiled: no chapter, no provenance (the CHECK)"
    assert_nil row[:chapter_reason]
  end

  def test_filing_beside_a_chapter_in_another_quest_is_422_and_lands_nothing
    seed_chapters("first")
    mint_frontier(need: "a filed one")
    entry = entry_for("a filed one")
    other = OrchestratorFixtures.mint_tenancy(conn)
    foreign = conn[:chapters].insert(user_id: other[:user_id], quest_id: other[:quest_id],
                                     position: 1, title: "elsewhere")
    status, = post("/quests/#{@tenancy[:quest_id]}/frontier/#{entry}/chapter", params: {chapter_id: foreign})
    assert_equal 422, status
    assert_nil conn[:frontier_entries].where(id: entry).first[:chapter_id]
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_filing_is_owner_only_and_404s_an_unknown_entry
    seed_chapters("first")
    mint_frontier(need: "a filed one")
    entry = entry_for("a filed one")
    other = OrchestratorFixtures.mint_tenancy(conn)
    status, = post("/quests/#{other[:quest_id]}/frontier/#{entry}/chapter", params: {chapter_id: ""})
    assert_equal 404, status, "not the owner's quest"
    status, = post("/quests/#{@tenancy[:quest_id]}/frontier/00000000-0000-0000-0000-000000000000/chapter",
                   params: {chapter_id: ""})
    assert_equal 404, status, "unknown entry"
    assert_nil conn[:frontier_entries].where(id: entry).first[:chapter_id]
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  # ---- step (5): the claim↔chapter links and their review door -----------------

  def link(chapter_id, seq, set_by: "model", reason: "report §N", cosine: 0.3)
    claim = PipelineFixtures.mint_claim(conn, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], seq: seq,
                                        text: "claim #{seq}")
    id = conn[:chapter_claims].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], chapter_id: chapter_id,
                                      claim_id: claim, role: "supporting", set_by: set_by, reason: reason, cosine: cosine)
    conn[:chapter_claims].where(id: id).first[:id]
  end

  def test_the_page_carries_each_chapters_linked_claims_with_provenance_and_closure
    c1, = seed_chapters("first")
    l = link(c1, 1, set_by: "model", reason: "report §1 footnote cites K1", cosine: 0.27)
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier")
    ch = parse_json(body)["props"]["chapters"].first
    assert_equal 1, ch["claims"]
    assert_equal 1, ch["links"].size
    row = ch["links"].first
    assert_equal l, row["link_id"]
    assert_equal 1, row["claim_seq"]
    assert_equal "model", row["set_by"]
    assert_equal "report §1 footnote cites K1", row["reason"]
    assert_equal 0.27, row["cosine"]
    assert_equal false, row["has_terminal"], "a bare claim is open"
    assert_equal false, row["path_closed"]
  end

  def test_unlink_removes_the_link_and_leaves_the_claim_and_the_chapter
    c1, = seed_chapters("first")
    l = link(c1, 1)
    status, headers, = post("/quests/#{@tenancy[:quest_id]}/chapter_claims/#{l}/unlink")
    assert_equal 302, status
    assert_match %r{/frontier}, headers["location"].to_s
    assert_equal 0, conn[:chapter_claims].where(id: l).count
    assert_equal 1, conn[:claims].where(quest_id: @tenancy[:quest_id]).count, "the claim stays"
    assert_equal 1, conn[:chapters].where(quest_id: @tenancy[:quest_id]).count
  end

  def test_unlink_is_owner_only_and_404s_an_unknown_link
    c1, = seed_chapters("first")
    l = link(c1, 1)
    other = OrchestratorFixtures.mint_tenancy(conn)
    status, = post("/quests/#{other[:quest_id]}/chapter_claims/#{l}/unlink")
    assert_equal 404, status, "not the owner's quest"
    status, = post("/quests/#{@tenancy[:quest_id]}/chapter_claims/00000000-0000-0000-0000-000000000000/unlink")
    assert_equal 404, status, "unknown link"
    assert_equal 1, conn[:chapter_claims].where(id: l).count, "nothing removed"
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end
end
