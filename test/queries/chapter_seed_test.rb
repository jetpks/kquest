# frozen_string_literal: true

require_relative "../tools/texts_test"
require_relative "../../lib/kquest/queries/chapter_seed"

# ChapterSeed — the skeleton seeded from the briefing's topic_questions (stage
# 1 step (2)): one chapter per question in order, the whole question the
# intent and its first sentence the title; idempotent per quest.
class ChapterSeedTest < Minitest::Test
  include ToolRig

  Q1 = "Which fields study text-as-evidence as their own object? Rank them, and say what each contributes."
  Q2 = "Is there a non-mathematical analogue of QED for textual claims: the end of justification, " \
       "the negative criterion, graded bands — and where each tradition stops."
  Q3 = "Short."

  def setup
    mint
    @seeder = Kquest::Queries::ChapterSeed.new(conn: conn)
  end

  def record_topic_questions(*questions)
    conn[:phases].where(id: @session[:phase_id])
                 .update(result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                                            JSON.generate("topic_questions" => questions)))
  end

  def test_title_is_the_first_sentence_capped
    assert_equal "Which fields study text-as-evidence as their own object?",
                 Kquest::Queries::ChapterSeed.title_for(Q1), "sentence end before a capital cuts"
    assert_equal "Is there a non-mathematical analogue of QED for textual claims",
                 Kquest::Queries::ChapterSeed.title_for(Q2), "a lead-in colon cuts and its colon is stripped"
    assert_equal "Short.", Kquest::Queries::ChapterSeed.title_for(Q3)
    assert_equal "Which fields study \"deriving truth\"",
                 Kquest::Queries::ChapterSeed.title_for("Which fields study \"deriving truth\" — epistemology, hermeneutics, law"),
                 "an em-dash lead-in cuts"
    assert_equal "When does the text-vs-observation distinction (own-content vs. description) hold as a basis?",
                 Kquest::Queries::ChapterSeed.title_for("When does the text-vs-observation distinction (own-content vs. description) " \
                                       "hold as a basis? And where does it break"),
                 "vs. does not cut (lowercase follows); a capital after ? does"
    long = "x" * 200 + ". rest"
    title = Kquest::Queries::ChapterSeed.title_for(long)
    assert_operator title.length, :<=, Kquest::Queries::ChapterSeed::TITLE_MAX
    assert title.end_with?("…")
    assert_equal "", Kquest::Queries::ChapterSeed.title_for(nil)
  end

  def test_plan_is_empty_without_topic_questions
    assert_equal [], @seeder.plan(quest_id: @quest_id)
    assert_equal({skipped: :no_topic_questions, chapters: 0},
                 @seeder.seed!(quest_id: @quest_id, user_id: @user_id))
    assert_equal 0, conn[:chapters].where(quest_id: @quest_id).count
  end

  def test_seed_writes_one_chapter_per_question_in_order
    record_topic_questions(Q1, Q2, Q3)
    plan = @seeder.plan(quest_id: @quest_id)
    assert_equal [1, 2, 3], plan.map { |r| r[:position] }
    assert_equal "topic_questions[0]", plan.first[:source]
    assert_equal @session[:phase_id], plan.first[:phase_id]

    res = @seeder.seed!(quest_id: @quest_id, user_id: @user_id)
    assert_equal({chapters: 3}, res)
    rows = conn[:chapters].where(quest_id: @quest_id).order(:position).to_a
    assert_equal ["Which fields study text-as-evidence as their own object?",
                 "Is there a non-mathematical analogue of QED for textual claims", "Short."],
                 rows.map { |r| r[:title] }
    assert_equal [Q1, Q2, Q3], rows.map { |r| r[:intent] }, "the intent keeps the whole question"
    assert_equal %w[active active active], rows.map { |r| r[:state] }
    assert_equal ["topic_questions[0]", "topic_questions[1]", "topic_questions[2]"],
                 rows.map { |r| r[:source] }
    assert @seeder.seeded?(quest_id: @quest_id)
  end

  def test_seed_is_idempotent_and_never_overwrites
    record_topic_questions(Q1, Q2)
    @seeder.seed!(quest_id: @quest_id, user_id: @user_id)
    conn[:chapters].where(quest_id: @quest_id, position: 1).update(title: "operator's edit", state: "retired")

    res = @seeder.seed!(quest_id: @quest_id, user_id: @user_id)
    assert_equal({skipped: :already_seeded, chapters: 0}, res)
    assert_equal 2, conn[:chapters].where(quest_id: @quest_id).count
    assert_equal "operator's edit", conn[:chapters].where(quest_id: @quest_id, position: 1).first[:title]
    assert_equal "retired", conn[:chapters].where(quest_id: @quest_id, position: 1).first[:state]
  end

  def test_seed_scopes_to_its_quest
    record_topic_questions(Q1)
    other = PipelineFixtures.mint_tenancy(conn)
    conn[:phases].where(id: other[:phase_id])
                 .update(result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                                            JSON.generate("topic_questions" => [Q3])))
    @seeder.seed!(quest_id: @quest_id, user_id: @user_id)
    @seeder.seed!(quest_id: other[:quest_id], user_id: other[:user_id])
    assert_equal ["Which fields study text-as-evidence as their own object?"],
                 conn[:chapters].where(quest_id: @quest_id).select_map(:title)
    assert_equal ["Short."], conn[:chapters].where(quest_id: other[:quest_id]).select_map(:title)
  ensure
    PipelineFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end
end
