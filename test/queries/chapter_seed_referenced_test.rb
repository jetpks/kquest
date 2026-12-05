# frozen_string_literal: true

require_relative "../tools/texts_test"
require_relative "../../lib/kquest/queries/chapter_seed"

# I25 `build-provenance` (I01 DR-30): `ChapterSeed#referenced?` learns the
# builder's two production-time facts — a `chapter_builds` declaration (γ)
# and a claim minted for the chapter (`claims.built_for_chapter_id`, β) — so
# a revised agenda can never replace a chapter the build already worked.
class ChapterSeedReferencedTest < Minitest::Test
  include ToolRig

  Q1 = "Which fields study text-as-evidence as their own object? Rank them, and say what each contributes."
  Q2 = "Is there a non-mathematical analogue of QED for textual claims?"

  def setup
    mint
    @seeder = Kquest::Queries::ChapterSeed.new(conn: conn)
  end

  def record_topic_questions(*questions)
    conn[:phases].where(id: @session[:phase_id])
                 .update(result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                                            JSON.generate("topic_questions" => questions)))
  end

  def seed_two_then_revise
    record_topic_questions(Q1, Q2)
    @seeder.seed!(quest_id: @quest_id, user_id: @user_id, resync: true)
    record_topic_questions(Q1, Q2, "Short.")
    conn[:chapters].where(quest_id: @quest_id, position: 2).first[:id]
  end

  def test_a_declaration_makes_the_chapter_referenced
    ch = seed_two_then_revise
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: ch,
                                 phase_id: @session[:phase_id], note: "worked question 2")

    assert @seeder.referenced?(quest_id: @quest_id), "γ: a chapter_builds row references the chapter"
    assert_equal({skipped: :referenced, chapters: 0},
                 @seeder.seed!(quest_id: @quest_id, user_id: @user_id, resync: true))
    assert_equal 2, conn[:chapters].where(quest_id: @quest_id).count, "the revised agenda did not replace it"
  end

  def test_a_built_for_claim_makes_the_chapter_referenced
    ch = seed_two_then_revise
    claim_id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                           text: "a claim minted for chapter 2")
    conn[:claims].where(id: claim_id).update(built_for_chapter_id: ch)

    assert @seeder.referenced?(quest_id: @quest_id), "β: a built_for claim references the chapter"
    assert_equal({skipped: :referenced, chapters: 0},
                 @seeder.seed!(quest_id: @quest_id, user_id: @user_id, resync: true))
    assert_equal 2, conn[:chapters].where(quest_id: @quest_id).count
  end

  def test_without_either_the_revision_still_replaces
    seed_two_then_revise
    refute @seeder.referenced?(quest_id: @quest_id)
    assert_equal({chapters: 3, resynced: true},
                 @seeder.seed!(quest_id: @quest_id, user_id: @user_id, resync: true))
  end

  def test_another_quests_declaration_does_not_reference_this_one
    seed_two_then_revise
    other = conn[:quests].insert(user_id: @user_id, topic: "another quest", web_call_budget: 16,
                                 token_budget: 1_000_000, spend_budget_usd: 1.0)
    other_ch = conn[:chapters].insert(user_id: @user_id, quest_id: other, position: 1, title: "x", state: "active")
    other_phase = conn[:phases].insert(user_id: @user_id, quest_id: other, kind: "decompose", round_no: 1, attempt_no: 1, state: "pending")
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: other, chapter_id: other_ch,
                                 phase_id: other_phase, note: "elsewhere")
    refute @seeder.referenced?(quest_id: @quest_id), "scoped to the quest"
  end
end
