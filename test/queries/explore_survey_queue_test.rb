# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/queries/explore_queue"
require_relative "../../lib/kquest/queries/survey_queue"

# The breadth and library queues on fixtures (quest restructure stage 2, I21
# `explore-survey`; stage-2 note §7 ruling (f), the "unexplored" predicate
# frozen in SurveyQueue): an OPEN need no session ever WORKED since it was
# posed — no write-tool call naming its claim (by K-alias or urn, in any
# argument slot), in a session of a LATER phase than the one that posed it,
# landing at or after the pose. A posed-untouched need is owed (survey: the
# whole map; explore: the entries filed beside a chapter); a worked one is
# not; a READ or a file-beside-chapter is not work; the posing round's own
# calls are not work; a close of the claim's EARLIER entry is not work on a
# re-posed one. Production order is the listing's order. The
# corroborate_queue_test chassis: OrchestratorFixtures tenancy, direct
# inserts, no runner. All keyless.
class ExploreSurveyQueueTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @seq = 0
    @round = 0
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def survey = @survey ||= Kquest::Queries::SurveyQueue.new(conn: conn)
  def explore = @explore ||= Kquest::Queries::ExploreQueue.new(conn: conn)

  def phase(kind, at: Time.now - 600 + (@round += 1) * 10)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: @round,
                         state: "complete", started_at: at, ended_at: at + 1, created_at: at)
  end

  def claim(text: "a posed question's claim")
    seq = (@seq += 1)
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first
  end

  def chapter(position: 1)
    existing = conn[:chapters].where(quest_id: @quest_id, position: position).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "the chapter", state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # An OPEN need on a claim, posed by `spawner`, optionally filed beside a
  # chapter. Returns the entry row.
  def need(spawner:, beside: false, need: "a posed question", state: "open")
    c = claim
    need = "#{need} ##{c[:quest_seq]}" # uq_frontier_need (quest_id, need)
    id = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: c[:id], need: need,
      uncertainty: 3, relevance: 3, state: state, spawned_by_phase_id: spawner,
      closed_at: state == "closed" ? Time.now - 100 : nil,
      closure_type: state == "closed" ? "fetch" : nil,
      chapter_id: beside ? chapter : nil, chapter_set_by: beside ? "operator" : nil
    )
    conn[:frontier_entries].where(id: id).update(created_at: Time.now - 600 + @seq.to_f / 100,
                                                 opened_at: Time.now - 600 + @seq.to_f / 100)
    conn[:frontier_entries].where(id: id).first
  end

  # A session of `phase_id` making one audited tool call with `args`.
  def call(phase_id, tool, args, at: Time.now, ok: true)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: phase_id,
                                        mode: "autonomous", driver: "orchestrator", model: "m",
                                        started_at: at, created_at: at)
    conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id, seq: 1,
                             tool: tool, args: Sequel.lit("?::jsonb", JSON.generate(args)),
                             result: Sequel.lit("'{}'::jsonb"), ok: ok,
                             error_class: ok ? nil : "TEST-REFUSAL", created_at: at)
  end

  def alias_of(entry) = "K#{entry[:claim_seq] || conn[:claims].where(id: entry[:claim_id]).first[:quest_seq]}"
  def urn_of(entry) = conn[:claims].where(id: entry[:claim_id]).first[:urn]

  # ── survey: the whole map's never-worked entries ─────────────────────

  def test_a_posed_untouched_need_is_owed_and_listed
    e = need(spawner: phase("decompose"))
    assert_equal 1, survey.count(quest_id: @quest_id)
    list = survey.list(quest_id: @quest_id, cap: 10)
    assert_equal 1, list.fetch(:count)
    row = list.fetch(:entries).first
    assert_equal e[:id], row[:id]
    assert_equal alias_of(e), "K#{row[:claim_seq]}"
    assert_includes row[:need], "a posed question #"
  end

  def test_a_need_a_later_session_named_with_a_write_tool_is_worked
    spawner = phase("decompose")
    e = need(spawner: spawner)
    later = phase("descent")
    call(later, "frontier_close", {"claim" => alias_of(e)}, ok: false) # a REFUSED close is still work
    assert_equal 0, survey.count(quest_id: @quest_id)
  end

  def test_every_claim_addressing_write_tool_counts_in_every_slot_by_alias_or_urn
    [["claim_set", "node"], ["edge_add", "from"], ["evidence_add", "supports"], ["frontier_add", "claim"]].each do |tool, slot|
      spawner = phase("decompose")
      e = need(spawner: spawner)
      later = phase("descent")
      by = [@seq.even? ? alias_of(e) : urn_of(e)]
      call(later, tool, {slot => by.first})
      assert_equal 0, survey.count(quest_id: @quest_id), "#{tool} via #{slot} by #{by.first.start_with?('K') ? 'alias' : 'urn'}"
    end
  end

  def test_a_read_is_not_work
    spawner = phase("decompose")
    e = need(spawner: spawner)
    later = phase("descent")
    call(later, "node_get", {"node" => alias_of(e)})
    call(later, "neighbors", {"node" => alias_of(e)})
    call(later, "paths", {"node" => alias_of(e)})
    assert_equal 1, survey.count(quest_id: @quest_id)
  end

  def test_a_file_beside_chapter_is_not_work
    spawner = phase("decompose")
    e = need(spawner: spawner)
    call(phase("descent"), "frontier_file", {"claim" => alias_of(e), "chapter_position" => 1, "reason" => "hinges"})
    conn[:frontier_entries].where(id: e[:id]).update(chapter_id: chapter, chapter_set_by: "model")
    assert_equal 1, survey.count(quest_id: @quest_id)
    assert_equal 1, explore.count(quest_id: @quest_id), "filed and untouched → breadth owes it"
  end

  def test_the_posing_rounds_own_calls_are_not_work
    spawner = phase("decompose")
    e = need(spawner: spawner)
    call(spawner, "claim_set", {"node" => alias_of(e)})
    assert_equal 1, @seq
    assert_equal 1, survey.count(quest_id: @quest_id)
  end

  def test_a_later_call_naming_a_different_claim_is_not_work
    spawner = phase("decompose")
    need(spawner: spawner)
    other = need(spawner: spawner)
    call(phase("descent"), "frontier_close", {"claim" => alias_of(other)}, ok: false)
    assert_equal 1, survey.count(quest_id: @quest_id), "only the other need was worked"
  end

  def test_a_close_of_the_claims_earlier_entry_before_the_repose_is_not_work
    spawner = phase("decompose")
    c = claim
    first = conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: c[:id],
                                           need: "the earlier question", uncertainty: 3, relevance: 3,
                                           state: "open", spawned_by_phase_id: spawner,
                                           opened_at: Time.now - 900, created_at: Time.now - 900)
    other_phase = phase("descent")
    call(other_phase, "frontier_close", {"claim" => "K#{c[:quest_seq]}"}, at: Time.now - 800)
    conn[:frontier_entries].where(id: first)
                       .update(state: "closed", closed_at: Time.now - 800, closure_type: "fetch")
    reposed = conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: c[:id],
                                             need: "the re-posed question", uncertainty: 3, relevance: 3,
                                             state: "open", spawned_by_phase_id: spawner,
                                             opened_at: Time.now - 300, created_at: Time.now - 300)
    assert_equal 1, survey.count(quest_id: @quest_id), "the re-posed need is untouched"
    assert_equal reposed, survey.list(quest_id: @quest_id, cap: 10).fetch(:entries).first[:id]
  end

  def test_a_closed_need_is_not_owed
    spawner = phase("decompose")
    need(spawner: spawner, state: "closed")
    assert_equal 0, survey.count(quest_id: @quest_id)
  end

  def test_another_quests_calls_do_not_count
    spawner = phase("decompose")
    e = need(spawner: spawner)
    other = OrchestratorFixtures.mint_tenancy(conn)
    # a session of the OTHER quest, whose tool_calls row names THIS quest's claim
    other_phase = conn[:phases].insert(user_id: other[:user_id], quest_id: other[:quest_id],
                                       kind: "descent", round_no: 1)
    session_id = conn[:sessions].insert(user_id: other[:user_id], quest_id: other[:quest_id],
                                        phase_id: other_phase, mode: "autonomous", driver: "orchestrator",
                                        model: "m")
    conn[:tool_calls].insert(user_id: other[:user_id], quest_id: other[:quest_id], session_id: session_id,
                             seq: 1, tool: "frontier_close",
                             args: Sequel.lit("?::jsonb", JSON.generate("claim" => alias_of(e))),
                             result: Sequel.lit("'{}'::jsonb"), ok: false, error_class: "TEST-REFUSAL")
    assert_equal 1, survey.count(quest_id: @quest_id)
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_the_listing_is_in_production_order
    early_phase = phase("decompose")
    late_phase = phase("descent")
    late_first = need(spawner: late_phase, need: "posed later, first")
    early = need(spawner: early_phase, need: "posed earlier")
    late_second = need(spawner: late_phase, need: "posed later, second")
    ids = survey.list(quest_id: @quest_id, cap: 10).fetch(:entries).map { |r| r[:id] }
    assert_equal [early[:id], late_first[:id], late_second[:id]], ids,
                 "the spawning phase's order, then the entry's opened_at"
  end

  def test_the_listing_caps_with_the_honest_overflow
    spawner = phase("decompose")
    3.times { need(spawner: spawner) }
    list = survey.list(quest_id: @quest_id, cap: 2)
    assert_equal 3, list.fetch(:count)
    assert_equal 2, list.fetch(:entries).size
    assert_equal 1, list.fetch(:more)
    assert_equal 3, survey.count(quest_id: @quest_id), "count == list[:count]"
  end

  def test_an_empty_map_owes_nothing
    assert_equal 0, survey.count(quest_id: @quest_id)
    assert_equal({count: 0, entries: [], more: 0}, survey.list(quest_id: @quest_id, cap: 10))
  end

  # ── explore: the chapter-bound projection ────────────────────────────

  def test_a_filed_untouched_need_is_owed_by_explore
    need(spawner: phase("decompose"), beside: true)
    assert_equal 1, explore.count(quest_id: @quest_id)
    assert_equal 1, survey.count(quest_id: @quest_id)
  end

  def test_a_filed_worked_need_is_the_map_not_owed
    spawner = phase("decompose")
    e = need(spawner: spawner, beside: true)
    call(phase("descent"), "frontier_close", {"claim" => alias_of(e)}, ok: false)
    assert_equal 0, explore.count(quest_id: @quest_id)
    assert_equal 0, survey.count(quest_id: @quest_id)
  end

  def test_an_unfiled_untouched_need_is_the_librarys_not_breadths
    need(spawner: phase("decompose"), beside: false)
    assert_equal 0, explore.count(quest_id: @quest_id)
    assert_equal 1, survey.count(quest_id: @quest_id)
  end

  def test_explore_never_exceeds_survey
    spawner = phase("decompose")
    2.times { need(spawner: spawner, beside: true) }
    3.times { need(spawner: spawner) }
    e = need(spawner: spawner, beside: true)
    call(phase("descent"), "claim_set", {"node" => alias_of(e)})
    assert_operator explore.count(quest_id: @quest_id), :<=, survey.count(quest_id: @quest_id)
    assert_equal 2, explore.count(quest_id: @quest_id)
    assert_equal 5, survey.count(quest_id: @quest_id)
  end

  def test_a_filed_need_under_a_retired_chapter_is_still_owed
    spawner = phase("decompose")
    need(spawner: spawner, beside: true)
    conn[:chapters].where(id: chapter).update(state: "retired")
    assert_equal 1, explore.count(quest_id: @quest_id),
                 "the breadth bound is the filing, not the chapter's state (SettleQueue's needs bound)"
  end
end
