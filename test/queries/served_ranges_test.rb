# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"

# Kquest::Queries::ServedRanges — the ONE read-receipt containment
# implementation (ENTRY 2): merged-interval containment (two reads may
# jointly cover one citation; touching intervals are contiguous) +
# nearest_served determinism (greatest overlap → closest distance →
# earliest byte_start; no receipts → nil).
class ServedRangesTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @source = mint_source(snapshot: "the fixture snapshot for the containment guard\n")
  end

  def query = @query ||= Kquest::Queries::ServedRanges.new(conn: conn)

  def source_id = @source.fetch(:id)

  def receipt(start_off, end_off, quest: @quest_id, session: @session.fetch(:id))
    conn[:serve_receipts].insert(
      user_id: @user_id, quest_id: quest, session_id: session,
      source_id: source_id, byte_start: start_off, byte_end: end_off
    )
  end

  def test_covered_by_one_receipt
    receipt(0, 100)
    assert query.covered?(quest_id: @quest_id, source_id: source_id, byte_start: 10, byte_end: 90)
  end

  def test_uncovered_inside_a_gap
    receipt(0, 50)
    receipt(60, 100)
    refute query.covered?(quest_id: @quest_id, source_id: source_id, byte_start: 55, byte_end: 58),
           "a gap between receipts is not coverage"
  end

  def test_touching_receipts_merge_into_contiguous_coverage
    receipt(0, 50)
    receipt(50, 100)
    assert query.covered?(quest_id: @quest_id, source_id: source_id, byte_start: 0, byte_end: 100),
           "two reads may jointly cover one citation — touching ranges are the union"
  end

  def test_overlapping_receipts_merge
    receipt(0, 60)
    receipt(40, 100)
    assert query.covered?(quest_id: @quest_id, source_id: source_id, byte_start: 10, byte_end: 95)
  end

  def test_receipts_of_another_quest_never_cover
    # a SECOND quest of the SAME user (the receipt FKs pin the user to both
    # the quest and the source): its receipts never cover this quest
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "another fixture quest",
                                       web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0)
    other_phase = conn[:phases].insert(user_id: @user_id, quest_id: other_quest, kind: "decompose")
    other_session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: other_quest,
                                                  phase_id: other_phase)
    receipt(0, 100, quest: other_quest, session: other_session)
    refute query.covered?(quest_id: @quest_id, source_id: source_id, byte_start: 0, byte_end: 10),
           "another quest's receipts are not this quest's knowledge"
  end

  def test_receipts_of_any_session_of_this_quest_count
    other_session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                  phase_id: @session.fetch(:phase_id))
    receipt(0, 100, session: other_session)
    assert query.covered?(quest_id: @quest_id, source_id: source_id, byte_start: 0, byte_end: 10),
           "the quest's receipts are quest-scoped, never session-scoped"
  end

  def test_no_receipts_is_nil_and_uncovered
    assert_nil query.nearest_served(quest_id: @quest_id, source_id: source_id,
                                    byte_start: 0, byte_end: 10)
    refute query.covered?(quest_id: @quest_id, source_id: source_id, byte_start: 0, byte_end: 10)
  end

  def test_nearest_served_prefers_the_greatest_overlap
    receipt(0, 50)
    receipt(60, 200) # overlaps the cited [150, 190) by 40; the other by 0
    assert_equal [60, 200], query.nearest_served(quest_id: @quest_id, source_id: source_id,
                                                 byte_start: 150, byte_end: 190)
  end

  def test_zero_overlap_prefers_the_closest_by_distance
    receipt(0, 50)    # gap 10 below the cited range
    receipt(150, 200) # gap 50 above
    assert_equal [0, 50], query.nearest_served(quest_id: @quest_id, source_id: source_id,
                                               byte_start: 60, byte_end: 100)
  end

  def test_distance_ties_resolve_to_the_earliest_byte_start
    receipt(0, 50)   # gap 10 below the cited range
    receipt(110, 160) # gap 10 above — same distance, later byte_start
    assert_equal [0, 50], query.nearest_served(quest_id: @quest_id, source_id: source_id,
                                               byte_start: 60, byte_end: 100)
  end

  def test_merged_intervals_are_what_nearest_reports
    receipt(0, 50)
    receipt(50, 120)
    assert_equal [0, 120], query.nearest_served(quest_id: @quest_id, source_id: source_id,
                                                byte_start: 130, byte_end: 140),
                 "the merged interval renders, never the raw receipt rows"
  end
end
