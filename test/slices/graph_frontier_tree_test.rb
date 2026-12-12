# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# THE OPERATOR SEES THE TREE (I48 `question-tree`; BRIEF §5, §6 L17; AC7).
# The Frontier page's props are the SERVER's: every open AND closed listing row
# carries the question alias, the subject claim (when any), the depth, the
# parent's alias, the stance and the inherited root chapter — all read from
# `v_question`, never a client walk. The `where=filed|onpath` filters read the
# EFFECTIVE root (a descent counts as filed because its branch does), a
# claim-less question exports a real `question_seq` beside a NULL `claim_seq`,
# and the CSV carries both.
class GraphFrontierTreeTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    seed_listing_cap("frontier", 50)
    sign_in_as_owner
    @phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                     kind: "descent", round_no: 3)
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

  def chapter(position:, title: "chapter #{position}")
    conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                           position: position, title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: @tenancy[:quest_id], position: position).first[:id]
  end

  def question(need:, at: 0, u: 3, r: 3, claim_seq: nil, chapter_id: nil, parent_id: nil,
               state: "open")
    row = {user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], need: need,
           uncertainty: u, relevance: r, state: state, spawned_by_phase_id: @phase_id,
           opened_at: Time.now + at, parent_id: parent_id}
    if claim_seq
      row[:claim_id] = PipelineFixtures.mint_claim(conn, user_id: @tenancy[:user_id],
                                                   quest_id: @tenancy[:quest_id],
                                                   seq: claim_seq, text: "claim #{claim_seq}")
    end
    if chapter_id
      row[:chapter_id] = chapter_id
      row[:chapter_set_by] = "model"
    end
    if parent_id
      row[:expansion_kind] = "refinement"
      row[:expansion_set_by] = "model"
      row[:expansion_reason] = "the parent's answer turns on it"
    end
    if state == "closed"
      row[:closed_at] = Time.now
      row[:closure_type] = "internal"
    end
    conn[:frontier_entries].insert(row)
  end

  def props(params = {})
    _, _, body = inertia_get("/quests/#{@tenancy[:quest_id]}/frontier", params: params)
    parse_json(body)["props"]
  end

  def test_every_listing_row_carries_the_tree_fields
    ch = chapter(position: 3, title: "what the signatures prove")
    root = question(need: "the filed root", at: -400, chapter_id: ch, claim_seq: 12)
    question(need: "its descent", at: -300, parent_id: root)

    rows = props.fetch("listing").fetch("rows")
    by_need = rows.to_h { |r| [r["need"], r] }
    assert_equal 1, by_need.fetch("the filed root")["question_seq"]
    assert_equal 12, by_need.fetch("the filed root")["claim_seq"]
    assert_equal 1, by_need.fetch("the filed root")["depth"]
    assert_equal 3, by_need.fetch("the filed root")["root_chapter_position"]
    assert_equal "what the signatures prove", by_need.fetch("the filed root")["root_chapter_title"]

    descent = by_need.fetch("its descent")
    assert_equal 2, descent["question_seq"]
    assert_nil descent["claim_seq"], "a claim-less question carries a real alias and no claim"
    assert_equal 1, descent["parent_seq"], "the parent's alias"
    assert_equal "refinement", descent["expansion_kind"]
    assert_equal 2, descent["depth"]
    assert_equal 3, descent["root_chapter_position"], "the INHERITED root chapter"
  end

  def test_the_where_filters_read_the_effective_root
    ch = chapter(position: 1, title: "the filed chapter")
    root = question(need: "the filed root", at: -400, chapter_id: ch)
    question(need: "its descent", at: -300, parent_id: root)
    question(need: "a map question", at: -200)

    filed = props(where: "filed").fetch("listing").fetch("rows").map { |r| r["need"] }
    assert_equal ["a map question"], filed, "asked by its BRANCH: the descent is not on the map"

    on_path = props(where: "onpath").fetch("listing").fetch("rows").map { |r| r["need"] }
    assert_equal ["its descent", "the filed root"], on_path.sort,
                 "a descent counts as on-path because its branch does"
  end

  def test_a_claim_less_question_listed_with_a_null_claim_seq
    question(need: "a claim-less question", at: -100)
    row = props.fetch("listing").fetch("rows").first
    assert_equal "a claim-less question", row["need"]
    assert_equal 1, row["question_seq"]
    assert_nil row["claim_seq"]
  end

  def test_the_closed_branch_carries_the_tree_fields_too
    ch = chapter(position: 2, title: "the closed chapter")
    root = question(need: "the closed root", at: -400, chapter_id: ch, state: "closed")
    question(need: "its descent", at: -300, parent_id: root)

    rows = props(state: "closed").fetch("listing").fetch("rows")
    assert_equal ["the closed root"], rows.map { |r| r["need"] }
    row = rows.first
    assert_equal 1, row["question_seq"]
    assert_equal 2, row["root_chapter_position"]
    assert_equal 0, row["parent_seq"].to_i, "a root has no parent alias (nil)"
  end

  def test_the_csv_carries_both_aliases
    ch = chapter(position: 1, title: "c")
    root = question(need: "the filed root", at: -400, chapter_id: ch, claim_seq: 4, u: 4, r: 5)
    question(need: "a claim-less question", at: -300, u: 5, r: 5)

    status, _, body = get("/quests/#{@tenancy[:quest_id]}/frontier.csv")
    assert_equal 200, status
    lines = Array(body).join.lines
    assert_equal "question_seq,entry_id,claim_seq,need,uncertainty,relevance,mass,opened_at\n", lines.first
    assert_match(/^2,[^,]*,,a claim-less question,5,5,25,/, lines[1],
                 "the claim-less row leads with its Q and carries an EMPTY claim_seq")
    assert_match(/^1,[^,]*,4,the filed root,4,5,20,/, lines[2])
    _ = root
  end

  def test_the_filing_door_refuses_a_descent_with_a_teaching_flash
    ch = chapter(position: 1, title: "the filed chapter")
    root = question(need: "the root", at: -400)
    kid = question(need: "the descent", at: -300, parent_id: root)

    status, _, = post("/quests/#{@tenancy[:quest_id]}/frontier/#{kid}/chapter",
                      params: {chapter_id: ch})
    assert_equal 422, status
    assert_nil conn[:frontier_entries].where(id: kid).first[:chapter_id],
               "a branch is filed by its root — the door writes nothing"
  end

  def test_the_filing_door_still_files_a_root_level_question
    ch = chapter(position: 1, title: "the filed chapter")
    root = question(need: "the root", at: -400)
    status, _, = post("/quests/#{@tenancy[:quest_id]}/frontier/#{root}/chapter",
                      params: {chapter_id: ch})
    assert_equal 302, status
    assert_equal ch, conn[:frontier_entries].where(id: root).first[:chapter_id]
  end
end

Minitest.after_run { puts "QUESTION_SURFACE_OK" }
