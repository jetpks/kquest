# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/grade_fixtures"
require "json"

# GET /quests/:quest_id/frontier — the map's per-chapter line gains the grade
# counts (quest restructure stage 2, I22 `report-view`; AC (2) "the rollup"):
# each chapter carries `grades` (the seven grades' counts over its LINKED
# claims, every chapter state, summing to the map's own `claims` count) and
# the page carries the server's `grade_labels`; the landed props ride
# unchanged; a chapter with no links carries honest zeros; a claim under two
# chapters counts once in each (the map's convention).
class GraphFrontierGradesTest < Minitest::Test
  include ActionTestHelper
  include GradeFixtures

  def setup
    grade_setup
    seed_listing_cap("frontier", 50)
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

  def chapters_props
    status, _, body = inertia_get("/quests/#{@quest_id}/frontier")
    assert_equal 200, status
    data = parse_json(body)
    assert_equal "Frontier/Index", data["component"]
    [data["props"], data["props"]["chapters"]]
  end

  def test_each_chapter_carries_its_grade_counts_and_the_page_the_labels
    active = chapter(position: 1, title: "the active one")
    retired = chapter(position: 2, title: "the retired one", state: "retired")
    empty = chapter(position: 3, title: "the empty one")
    s1 = source
    s2 = source
    e1 = terminal_claim("report one", sources: [s1])
    link(e1, active)
    link(e1, retired)
    attested = terminal_claim("attested", sources: [s1, s2])
    link(attested, retired)
    link(claim("a bare claim"), active)
    props, chapters = chapters_props
    %w[listing mass closure_classes aging_bands filters split].each do |k|
      assert props.key?(k), "the landed props ride unchanged (#{k})"
    end
    assert_equal "single-source", props["grade_labels"]["single-source"]
    assert_equal 7, props["grade_labels"].size
    by_title = chapters.to_h { |c| [c["title"], c] }
    assert_equal({ "established" => 1, "open" => 1 }, by_title["the active one"]["grades"].reject { |_, n| n.zero? })
    assert_equal 2, by_title["the active one"]["claims"]
    assert_equal({ "established" => 1, "independent-attested" => 1 },
                 by_title["the retired one"]["grades"].reject { |_, n| n.zero? },
                 "the map SHOWS what is linked under a retired chapter")
    assert_equal 2, by_title["the retired one"]["claims"]
    assert_equal 0, by_title["the empty one"]["grades"].values.sum, "honest zeros"
    assert_equal 7, by_title["the empty one"]["grades"].size, "every grade key present"
    chapters.each do |c|
      assert_equal c["claims"], c["grades"].values.sum, "the grade counts sum to the rollup's linked count"
    end
  end

  def test_invisible_quest_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    status, = inertia_get("/quests/#{other[:quest_id]}/frontier")
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end
end
