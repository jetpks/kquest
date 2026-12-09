# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/outline_fixtures"
require "json"

# ONE ARTEFACT, TWO SURFACES (I49 `contracted-outline`; BRIEF §3, §6 L22, §6
# L11 ("the report is a view"); §S6; AC2). The Report page and the Frontier
# page hand their pages the SAME `outline` prop — JSON-equal including the
# section array's order and addresses — and each is equal to the ONE reader's
# own return value on the same connection. Neither action computes an address,
# a θ, a partition or a count: the graph below has a unary chain AND a fork, so
# an action that re-derived anything would have to agree by accident in three
# places.
class OutlineSurfacesTest < Minitest::Test
  include ActionTestHelper
  include OutlineFixtures

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    outline_setup
    seed_listing_cap("frontier", 50)
    seed_listing_cap("reports", 50)
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    outline_teardown
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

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

  def props(path)
    status, _, body = inertia_get(path)
    assert_equal 200, status, "#{path} renders"
    parse_json(body)["props"]
  end

  def frontier_props = props("/quests/#{@quest_id}/frontier")
  def report_props = props("/quests/#{@quest_id}/report")

  # One chapter, a unary chain (three questions on one edge), a fork of two,
  # and one map question — so the document has a chain, a fork, a level-3
  # address and a non-section.
  def plant_graph
    ch = chapter(position: 1, title: "the chapter the document is about")
    head = question(need: "the question the run starts at", at: -900, chapter_id: ch)
    deep = question(need: "the sharper form of it", at: -800, parent_id: head, kind: "refinement")
    question(need: "the sharpest form of it", at: -700, parent_id: deep, kind: "aspect")
    fork = question(need: "a question that forks", at: -600, chapter_id: ch)
    question(need: "the first branch", at: -500, parent_id: fork)
    question(need: "the second branch", at: -400, parent_id: fork)
    question(need: "a question on the map", at: -300)
    ch
  end

  def test_the_two_pages_get_the_same_outline_and_it_is_the_readers_own
    plant_graph
    reader = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @quest_id)

    from_frontier = frontier_props.fetch("outline")
    from_report = report_props.fetch("outline")

    assert_equal from_frontier, from_report,
                 "one artefact: the two props are the same value (order and addresses included)"
    assert_equal JSON.parse(JSON.generate(reader)), from_frontier,
                 "and each is the ONE reader's own return value"
    assert_equal ["1", "1.1", "1.2", "1.2.1", "1.2.2"], from_frontier.fetch("sections").map { |s| s["address"] },
                 "the graph's real shape: a chapter, a contracted chain, a fork"
    assert_equal 3, from_frontier.fetch("sections").find { |s| s["address"] == "1.1" }.fetch("chain").size
    assert_equal 1, from_frontier.fetch("map").fetch("open")
  end

  # The props are the SERVER's, verbatim: nothing on either surface re-words
  # the artifact's fields or the labels.
  def test_the_props_carry_the_frozen_labels_and_the_numbers
    plant_graph
    document = frontier_props.fetch("outline")
    assert_equal Kquest::Queries::ContractedOutline::LABELS.transform_keys(&:to_s),
                 document.fetch("label"),
                 "the page renders the server's words — the labels arrive byte-identical"
    totals = document.fetch("totals")
    assert_equal document.fetch("sections").size, totals.fetch("sections")
    assert_equal totals.fetch("partial") + totals.fetch("fresh"), totals.fetch("owed")
    assert_equal 200, document.fetch("cap")
    assert_equal 0, document.fetch("more")
  end

  # A quest at ANY state renders it — the empty skeleton's document is the
  # server's fact (the page's empty state is §AC9's), never a missing prop.
  def test_a_quest_with_no_chapters_still_carries_the_document
    document = report_props.fetch("outline")
    assert_equal [], document.fetch("sections")
    assert_equal 0, document.fetch("totals").fetch("sections")
    assert_equal({open: 0}, document.fetch("map").transform_keys(&:to_sym))
    assert_equal document, frontier_props.fetch("outline")
  end

  # Neither action computes the document: the ONLY reader is named in both
  # sources, and neither source's CODE mentions a document field (an address,
  # a level, a chain, a partition, a θ resolution) — comments stripped, so
  # the assertion is about what the action does, not what it says.
  # I65 §G6 re-aim: the frontier action's `section_states:` payload (the
  # coverage reader's rows as {address => {state, escalated}}) legitimately
  # carries `:address` keys — it derives NOTHING of the document (the ONE
  # outline reader is asserted above for both files); the derivation grep
  # keeps its full pattern on the report arm and drops only the :address
  # token on the frontier arm, with the §S2.9 payload named.
  def test_neither_action_derives_the_document
    %w[slices/reports/actions/report_show.rb slices/graph/actions/frontier_index.rb].each do |path|
      source = File.read(File.expand_path("../../#{path}", __dir__))
      assert_includes source, "Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)",
                      "#{path} reads the ONE reader"
      code = source.lines.reject { |line| line.lstrip.start_with?("#") }.join
      pattern = path.end_with?("frontier_index.rb") ?
                /:parent_address|:level\b|:chain\b|:settled|:fresh|:partial|Theta\.new/ :
                /:parent_address|:level\b|:chain\b|:settled|:fresh|:partial|Theta\.new|:address\b/
      refute_match(pattern,
                   code, "#{path} derives nothing of the document")
      assert_includes source, "SectionCoverage" if path.end_with?("frontier_index.rb")
    end
  end
end

Minitest.after_run { puts "OUTLINE_SURFACES_OK" }
