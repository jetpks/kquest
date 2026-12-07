# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"

# The skeleton tables (stage 1 step (2); migration 20261202040000_add_chapters):
# chapters, chapter_claims, frontier_entries.chapter_id. The house laws under
# test: quest-scoped composite FKs make a cross-quest reference
# unrepresentable; tenancy FKs pin the user; positions are unique per quest;
# states and roles are closed vocabularies; a filed question (chapter_id
# NULL) is legal and an adjacent one (chapter_id set) must name a chapter in
# its OWN quest.
class ChaptersSchemaTest < Minitest::Test
  include ToolRig

  def setup
    mint
  end

  def chapter(quest_id: @quest_id, position: 1, title: "ch", state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: quest_id, position: position).first[:id]
  end

  def second_quest
    @second_quest ||= conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "another quest",
                                            web_call_budget: 16, token_budget: 1_000_000,
                                            spend_budget_usd: 1.0)
  end

  def test_chapter_defaults_and_intended_nullability
    id = chapter
    row = conn[:chapters].where(id: id).first
    assert_equal "active", row[:state]
    assert_nil row[:intent], "intent is prose the operator may state later"
    assert_match(/\A[0-9a-f-]{36}\z/, id)
  end

  def test_positions_are_unique_per_quest
    chapter(position: 1)
    assert_raises(Sequel::UniqueConstraintViolation) { conn.transaction { chapter(position: 1) } }
    chapter(position: 2)
    chapter(quest_id: second_quest, position: 1)
  end

  def test_state_is_a_closed_vocabulary
    assert_raises(Sequel::CheckConstraintViolation) { conn.transaction { chapter(state: "done") } }
    chapter(position: 1, state: "further_work")
    chapter(position: 2, state: "retired")
    # I50 `proposal-unit`: `proposed` joins the vocabulary (a staged root is
    # a real row — §S1.2.1). The list only ever WIDENS.
    chapter(position: 3, state: "proposed")
    assert_equal %w[further_work retired proposed],
                 conn[:chapters].where(quest_id: @quest_id).order(:position).select_map(:state)
  end

  def test_title_must_be_non_blank
    assert_raises(Sequel::CheckConstraintViolation) { conn.transaction { chapter(title: "   ") } }
  end

  def test_tenancy_a_chapter_cannot_name_a_quest_the_user_does_not_own
    other = PipelineFixtures.mint_tenancy(conn)
    assert_raises(Sequel::ForeignKeyConstraintViolation) do
      conn.transaction do
        conn[:chapters].insert(user_id: @user_id, quest_id: other[:quest_id], position: 1, title: "x")
      end
    end
  ensure
    PipelineFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_chapter_claims_rejects_a_cross_quest_claim
    ch = chapter
    foreign_claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: second_quest,
                                                seq: 1, text: "a claim in another quest")
    assert_raises(Sequel::ForeignKeyConstraintViolation) do
      conn.transaction do
        conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: ch,
                                     claim_id: foreign_claim, role: "supporting")
      end
    end
  end

  def test_chapter_claims_rejects_a_cross_quest_chapter
    foreign_chapter = chapter(quest_id: second_quest)
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                        seq: 1, text: "a claim here")
    assert_raises(Sequel::ForeignKeyConstraintViolation) do
      conn.transaction do
        conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: foreign_chapter,
                                     claim_id: claim, role: "supporting")
      end
    end
  end

  def test_chapter_claims_one_role_per_pair_and_roles_are_closed
    ch = chapter
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                        seq: 1, text: "the chapter's target")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: ch,
                                 claim_id: claim, role: "intended")
    assert_raises(Sequel::UniqueConstraintViolation) do
      conn.transaction do
        conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: ch,
                                     claim_id: claim, role: "supporting")
      end
    end
    other = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                        seq: 2, text: "cited under it")
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: ch,
                                     claim_id: other, role: "tangential")
      end
    end
  end

  def test_a_claim_may_serve_two_chapters_with_different_roles
    ch1 = chapter(position: 1)
    ch2 = chapter(position: 2)
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                        seq: 1, text: "one claim, two questions")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: ch1,
                                 claim_id: claim, role: "intended")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: ch2,
                                 claim_id: claim, role: "supporting")
    assert_equal 2, conn[:chapter_claims].where(claim_id: claim).count
  end

  def frontier(claim_id, chapter_id: nil, need: "a question")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: need, uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: @session[:phase_id], chapter_id: chapter_id,
                                   chapter_set_by: chapter_id ? "operator" : nil)
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: claim_id).first[:id]
  end

  def test_a_filed_question_has_no_chapter_and_an_adjacent_one_names_its_own
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                        seq: 1, text: "the question's claim")
    filed = frontier(claim)
    assert_nil conn[:frontier_entries].where(id: filed).first[:chapter_id], "NULL = filed"

    ch = chapter
    adjacent = frontier(PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                                    seq: 2, text: "another"),
                        chapter_id: ch, need: "an adjacent question")
    assert_equal ch, conn[:frontier_entries].where(id: adjacent).first[:chapter_id]
  end

  def test_an_adjacent_question_cannot_name_a_chapter_in_another_quest
    foreign_chapter = chapter(quest_id: second_quest)
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                        seq: 1, text: "here")
    assert_raises(Sequel::ForeignKeyConstraintViolation) do
      conn.transaction do
        frontier(claim, chapter_id: foreign_chapter, need: "adjacent to a foreign chapter")
      end
    end
  end
end
