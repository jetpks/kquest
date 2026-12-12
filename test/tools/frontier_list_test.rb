# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../../lib/kquest/orchestrator/phase_runner"

# I24 `map-visibility` (I05 DR-16) — frontier_list: the frontier LISTING.
# Before this tool nothing enumerated the open frontier: four sessions across
# two fresh quests reached for a `frontier_list` by name and were refused
# (UNKNOWN-LABEL on `list {"label":"frontier"}`), then shown the empty
# string by `retrieve kinds=["frontier_need"]`. The frozen fixture is the
# byte source (ToolRig); this file pins order, the filed= filter both ways,
# the cap + overflow, the ONE cursor law, the empty renders, and the
# registration.
class FrontierListTest < Minitest::Test
  include ToolRig

  CAP = {"ui.listing_cap.frontier" => 50}.freeze
  TAKES_Q = Kquest::Tools::Base::CURSOR_TAKES.fetch("Q")

  def setup
    mint
    @tool = build_tool("frontier_list", config: default_config.merge(CAP))
  end

  # ── fixtures ──────────────────────────────────────────────────────────

  def claim(seq)
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq,
                                text: "a posed claim #{seq}")
  end

  def chapter(position:, state: "active", title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
  end

  # `at:` pins opened_at: the alias is the rank over (opened_at, id), and the
  # suite's transactional default stamps every row with the transaction's
  # start — without a pin the aliases would tie and sort by uuid.
  def entry(seq:, need:, u:, r:, chapter_position: nil, state: "open", at: 0)
    claim_id = claim(seq)
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: claim_id, need: need,
           uncertainty: u, relevance: r, state: state, opened_at: Time.now + at,
           spawned_by_phase_id: @session.fetch(:phase_id)}
    if chapter_position
      row.merge!(chapter_id: conn[:chapters].where(quest_id: @quest_id, position: chapter_position)
                                     .first[:id],
                 chapter_set_by: "operator")
    end
    row.merge!(closed_at: Time.now, closure_type: "internal") if state == "closed"
    conn[:frontier_entries].insert(row)
  end

  # Three open questions, planted in alias order (Q1 = K1, Q2 = K2, Q3 = K3):
  # mass 9 (unfiled), 20 (filed beside ch.2), 25 (unfiled).
  def plant_frontier
    chapter(position: 2, title: "the hinge chapter")
    entry(seq: 1, need: "a light unfiled question", u: 3, r: 3, at: -300)
    entry(seq: 2, need: "a heavy filed question", u: 4, r: 5, chapter_position: 2, at: -200)
    entry(seq: 3, need: "the heaviest unfiled question", u: 5, r: 5, at: -100)
  end

  def list(**args) = execute_tool(@tool, **args)

  # ── the listing ───────────────────────────────────────────────────────

  def test_lists_the_open_frontier_in_mass_order_naming_each_questions_fate
    plant_frontier

    lines = list.lines.map(&:chomp)
    assert_equal 3, lines.size
    assert_equal "Q3 (K3) the heaviest unfiled question (u5 r5 mass25) [unfiled · map root]", lines[0]
    assert_equal "Q2 (K2) a heavy filed question (u4 r5 mass20) " \
                 "[beside ch.2 \"the hinge chapter\" · root]", lines[1]
    assert_equal "Q1 (K1) a light unfiled question (u3 r3 mass9) [unfiled · map root]", lines[2],
                 "mass desc, never shuffled — and every line opens with the question alias"
  end

  def test_closed_entries_are_not_listed
    plant_frontier
    entry(seq: 9, need: "a closed question", u: 5, r: 5, state: "closed")

    assert_equal 3, list.lines.size, "only the OPEN frontier (v_frontier_open)"
    refute_includes list, "a closed question"
  end

  # ── the filed= filter, both ways ──────────────────────────────────────

  def test_filed_true_lists_only_the_questions_filed_beside_a_chapter
    plant_frontier

    assert_equal ["Q2 (K2) a heavy filed question (u4 r5 mass20) " \
                  "[beside ch.2 \"the hinge chapter\" · root]"],
                 list(filed: true).lines.map(&:chomp)
  end

  def test_filed_false_lists_only_the_unfiled_map
    plant_frontier

    assert_equal ["Q3 (K3) the heaviest unfiled question (u5 r5 mass25) [unfiled · map root]",
                  "Q1 (K1) a light unfiled question (u3 r3 mass9) [unfiled · map root]"],
                 list(filed: false).lines.map(&:chomp)
  end

  def test_filed_must_be_a_json_boolean
    assert_refusal("frontier_list", "filed-invalid", slots: {got: 'filed:"true"'},
                   planted: ['filed:"true"']) do
      list(filed: "true")
    end
  end

  # ── the empty renders (never the silent "") ───────────────────────────

  def test_an_empty_frontier_says_so
    answer = list
    assert answer.start_with?("frontier_list: none open — "),
           "an empty frontier names what is empty — never \"\" (the retrieve defect)"
    assert_includes answer, "frontier_add poses a question", "the next step rides the answer"
    refute_equal "", answer
  end

  def test_the_empty_answers_name_the_filter_that_found_nothing
    answer = list(filed: true)
    assert answer.start_with?("frontier_list: none filed — "),
           "nothing is filed: the answer names the filter and the other side"
    assert_includes answer, "frontier_list filed=false lists it"

    plant_frontier
    conn[:frontier_entries].where(quest_id: @quest_id, chapter_id: nil).delete
    answer = list(filed: false)
    assert answer.start_with?("frontier_list: none unfiled — ")
    assert_includes answer, "frontier_list filed=true lists it"
  end

  # ── the cap, the overflow and the ONE cursor law ──────────────────────

  def test_the_cap_carries_the_list_cursor_and_the_honest_overflow
    plant_frontier
    tool = build_tool("frontier_list", config: default_config.merge("ui.listing_cap.frontier" => 2))

    lines = execute_tool(tool).lines.map(&:chomp)
    assert_equal 3, lines.size
    assert_equal "(capped at 2 rows — resume with after:\"Q2\"; ordering is principled, never " \
                 "shuffled) (+1 more)", lines[2],
                 "the list tool's cap note (the question alias, the line's first token) " \
                 "plus the honest (+N more)"
  end

  def test_the_cursor_resumes_after_the_named_row
    plant_frontier

    assert_equal ["Q2 (K2) a heavy filed question (u4 r5 mass20) " \
                  "[beside ch.2 \"the hinge chapter\" · root]",
                  "Q1 (K1) a light unfiled question (u3 r3 mass9) [unfiled · map root]"],
                 list(after: "Q3").lines.map(&:chomp)

    # a K cursor still resolves the open question whose subject claim is that K
    assert_equal list(after: "Q3").lines, list(after: "K3").lines,
                 "the pre-I48 K cursor keeps working"

    # the cursor addresses the FILTERED listing
    assert_equal ["Q1 (K1) a light unfiled question (u3 r3 mass9) [unfiled · map root]"],
                 list(after: "Q3", filed: false).lines.map(&:chomp)
  end

  def test_a_cursor_past_the_last_row_says_the_listing_ended
    plant_frontier

    assert_equal "frontier_list: end of listing — after:\"Q1\" is the last row this listing issued",
                 list(after: "Q1")
  end

  def test_a_cursor_that_addresses_no_listed_row_refuses_through_the_one_cursor_law
    plant_frontier
    entry(seq: 7, need: "a closed question", u: 5, r: 5, state: "closed")

    # a closed entry's alias, an unknown alias, and another listing's letter
    %w[Q7 K42 E1].each do |cursor|
      assert_refusal("list", "invalid-cursor",
                     slots: {cursor: cursor, takes: TAKES_Q}, planted: [cursor]) do
        list(after: cursor)
      end
    end

    # an alias the filter excludes did not come from this listing
    assert_refusal("list", "invalid-cursor", slots: {cursor: "Q2", takes: TAKES_Q},
                   planted: ["Q2"]) do
      list(after: "Q2", filed: false)
    end
  end

  def test_the_cursor_refusal_has_no_second_copy
    assert_equal %w[filed-invalid question-mode unknown-question],
                 Kquest::Tools::Texts.refusal_classes("frontier_list"),
                 "the tool owns its own classes; the CURSOR line is list's frozen one, borrowed " \
                 "(it is not a frontier_list section at all)"
    refute_includes Kquest::Tools::Texts.refusal_classes("frontier_list"), "invalid-cursor"
  end

  # ── the registration ──────────────────────────────────────────────────

  def test_the_tool_is_registered_builds_and_does_not_mutate
    assert_includes Kquest::Tools::INVENTORY, "frontier_list"
    assert_includes Kquest::Tools::TOOL_CLASSES.keys, "frontier_list"
    assert_instance_of Kquest::Tools::FrontierList, @tool
    assert_equal false, @tool.mutates?, "a listing writes nothing"
    assert @tool.description.start_with?("{}"), "the description opens with the canonical call"
    assert_equal %w[after filed question], @tool.parameters.fetch("properties").keys.sort,
                 "named for what they accept (DR-14's law)"
    assert_equal "FILED-INVALID", Kquest::Tools::Texts.error_class("frontier_list", "filed-invalid")
  end

  def test_the_tool_rides_the_phase_surface
    assert_includes Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE, "frontier_list",
                    "a tool absent from the phase surface is not callable in a phase"
  end
end
