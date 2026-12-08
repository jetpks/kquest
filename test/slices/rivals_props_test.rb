# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# THE STAGED ROWS AND THE THREE PAGES' PROPS (I59 `rivals` §S1.6; AC5, AC4's
# same-payload arm). One read (`ContractedOutline#staged` — the chapters in
# `position` order then the questions by alias rank), one count
# (`StagedProposals#count` — I56's ONE count reader), three presentations:
# the briefing's `skeleton.staged`, the console's `proposals`, the Frontier's
# `staged_total`. The blind spot rides BOTH pages from the ONE outline
# payload each already computed, so the two pages answer the SAME value for
# the same quest, byte-equal to the reader's own.
class RivalsPropsTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
    puts format("RIVALS_PROPS_WALL %-55s %.3fs", name,
                Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def qid = @tenancy[:quest_id]

  # The fixture: chapter "one" ACCEPTED, a staged chapter "two", and one
  # staged QUESTION filed beside chapter one with a rival stance — the row
  # the amendment is about. The question's spawning phase is the decompose
  # row (the staging cell's `phase` names it).
  def build_staged_rows
    conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: qid, kind: "decompose",
                         round_no: 1, attempt_no: 1, state: "running", started_at: Time.now)
    ch1 = conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: qid, position: 1,
                                 title: "one", intent: "what one asks", state: "active",
                                 source: "propose")
    conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: qid, position: 2,
                           title: "two", intent: "what two asks", state: "proposed",
                           source: "propose")
    conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: qid, need: "the staged rival question",
      uncertainty: 3, relevance: 3, state: "proposed",
      spawned_by_phase_id: conn[:phases].where(quest_id: qid).first[:id],
      chapter_id: ch1, chapter_set_by: "model", chapter_reason: "the filing",
      expansion_kind: "rival", expansion_set_by: "model", expansion_reason: "an alternative reading"
    )
  end

  def briefing_props
    _, _, body = inertia_get("/quests/#{qid}/briefing")
    parse_json(body)["props"]
  end

  def frontier_props
    _, _, body = inertia_get("/quests/#{qid}/frontier")
    parse_json(body)["props"]
  end

  def console_props
    _, _, body = inertia_get("/quests/#{qid}/console")
    parse_json(body)["props"]
  end

  def test_the_staged_rows_and_the_three_props_read_one_value
    build_staged_rows

    briefing = briefing_props
    frontier = frontier_props
    console = console_props
    skeleton = briefing["skeleton"]

    # the outline's keys stay EXACTLY I51's seven
    assert_equal %w[cap label map more quest_id sections staged totals].sort,
                 skeleton.keys.sort, "I51's pinned key set — no top-level addition"

    # the staged list: the CHAPTER in position order, THEN the QUESTION by alias
    staged = skeleton["staged"]
    assert_equal %w[chapter question], staged.map { |r| r["kind"] }
    chapter_row = staged.first
    assert_equal 2, chapter_row["position"]
    assert_equal "two", chapter_row["title"]
    question_row = staged.last
    assert_equal "the staged rival question", question_row["need"]
    assert_kind_of Integer, question_row["question_seq"]
    assert_equal "proposed", question_row["state"]
    assert_equal false, question_row["on_map"], "filed beside a chapter, not on the map"
    assert_equal({"position" => 1, "title" => "one"}, question_row["chapter"],
                 "the filing the question hangs beside")
    assert_equal "rival", question_row.dig("expansion", "kind")
    assert_equal "model", question_row.dig("expansion", "set_by")
    assert_equal "balanced", question_row.dig("theta", "value"),
                 "the branch's resolved cell, inherited"
    assert_equal true, question_row.dig("theta", "inherited")
    assert_match(/^decompose/, question_row.dig("staged", "phase"))
    refute_nil question_row.dig("staged", "at"), "the staging time is the row's own"

    # AC4's same-payload arm: the briefing and the Frontier answer the SAME
    # blind spot, equal to the reader's own over the outline (the pages
    # derive nothing — the payload's own numbers ride whole)
    assert_equal briefing["blind_spot"], frontier["blind_spot"]
    own = Kquest::Queries::BlindSpot.new(conn: conn)
                               .call(quest_id: qid,
                                     outline: {
                                       sections: skeleton["sections"].map { |s| symbolize(s) },
                                       more: skeleton["more"]
                                     })
    assert_equal own, symbolize(briefing["blind_spot"])
    assert_equal({"questions" => 1, "without_rival" => 1, "considered" => 0},
                 briefing["blind_spot"]["quest"],
                 "the accepted chapter is the one member in scope — a staged row is not")

    # the count is the ONE count reader's (I56), everywhere
    count = Kquest::Queries::StagedProposals.new(conn: conn).count(quest_id: qid)
    assert_equal 2, count
    assert_equal staged, console.dig("proposals", "staged"),
                 "the console folds the SAME rows the pen lists"
    assert_equal count, console.dig("proposals", "total")
    assert_equal 0, console.dig("proposals", "more")
    assert_equal "/quests/#{qid}/console/proposals/dispose", console.dig("proposals", "door")
    assert_equal count, frontier["staged_total"], "the badge's number is the server's"
  end

  # THE PARENT EDGE (J1's repair, §S1.6): a staged child under an OPEN parent
  # carries `parent: {question_seq:, need:}` naming that parent — the edge is
  # the parent question whatever its state (§S2.2 renders "under Q<a> —
  # <need>"), never nil because the parent is not itself staged.
  def test_a_staged_child_under_an_open_parent_names_that_parent
    build_staged_rows
    parent = conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: qid, need: "the open parent question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: conn[:phases].where(quest_id: qid).first[:id],
      chapter_id: conn[:chapters].where(quest_id: qid, position: 1).first[:id],
      chapter_set_by: "model", chapter_reason: "the parent's filing")
    conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: qid, need: "the staged child",
      uncertainty: 3, relevance: 3, state: "proposed", parent_id: parent,
      spawned_by_phase_id: conn[:phases].where(quest_id: qid).first[:id],
      expansion_kind: "rival", expansion_set_by: "model", expansion_reason: "the descent")

    parent_seq = conn[:v_question].where(quest_id: qid, id: parent).first[:question_seq]
    wire = briefing_props.dig("skeleton", "staged").find { |r| r["need"] == "the staged child" }
    own = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: qid)[:staged]
                 .find { |r| r[:need] == "the staged child" }
    assert_equal({"question_seq" => parent_seq, "need" => "the open parent question"}, wire["parent"],
                 "the staged child hangs UNDER its open parent, not beside ch.1")
    assert_equal({question_seq: parent_seq, need: "the open parent question"}, own[:parent],
                 "the reader's own cell agrees with the wire")
  end

  private

  # The props ride the wire as JSON (string keys); the reader answers Ruby
  # (symbols). One recursive fold so the two can be compared whole.
  def symbolize(value)
    case value
    when Hash then value.to_h { |k, v| [k.to_sym, symbolize(v)] }
    when Array then value.map { |v| symbolize(v) }
    else value
    end
  end
end

Minitest.after_run { puts "RIVALS_PROPS_OK" }
