# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"
require_relative "../../lib/kquest/queries/chapter_coverage"
require_relative "../../lib/kquest/queries/chapter_map"
require_relative "../../lib/kquest/queries/claim_grade"
require_relative "../support/identity_fixtures"

# I25 `build-provenance` (I01 DR-30): the ONE reader of the coverage signals
# and of the EFFECTIVE association (`chapter_claims ∪ built_for` — the link
# wins, no double count). The four signals each alone make an active chapter
# built; the per-chapter rollups (ChapterMap, ClaimGrade#by_chapter) read the
# union so the skeleton has a shape DURING the build.
class ChapterCoverageTest < Minitest::Test
  include GradeFixtures

  def setup
    grade_setup
    @coverage = Kquest::Queries::ChapterCoverage.new(conn: conn)
  end

  def teardown
    grade_teardown
  end

  def built_for(claim_id, chapter_id)
    conn[:claims].where(id: claim_id).update(built_for_chapter_id: chapter_id)
  end

  def declare_phase_id
    @phase_id ||= conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                       round_no: 1, attempt_no: 1, state: "pending")
  end

  def declare(chapter_id, phase_id: declare_phase_id, note: "worked it")
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 phase_id: phase_id, note: note)
  end

  # ── the effective association ─────────────────────────────────────────

  def test_effective_links_union_linked_and_unlinked_built_for
    c1 = chapter(position: 1)
    c2 = chapter(position: 2)
    linked = claim("linked under 1")
    link(linked, c1)
    minted = claim("minted for 2")
    built_for(minted, c2)
    claim("neither")

    pairs = @coverage.effective_links(quest_id: @quest_id)

    assert_equal [[c1, linked], [c2, minted]], pairs.map { |l| [l[:chapter_id], l[:claim_id]] }
    assert_equal %w[link built_for], pairs.map { |l| l[:via] }
  end

  def test_a_linked_claim_counts_once_even_when_also_built_for_the_same_chapter
    c1 = chapter(position: 1)
    id = claim("both")
    link(id, c1, role: "intended")
    built_for(id, c1)

    pairs = @coverage.effective_links(quest_id: @quest_id)

    assert_equal 1, pairs.size, "no double count"
    assert_equal "link", pairs.first[:via], "the link wins"
    assert_equal "intended", pairs.first[:role]
  end

  def test_a_built_for_claim_linked_elsewhere_is_the_links_alone
    c1 = chapter(position: 1)
    c2 = chapter(position: 2)
    id = claim("minted for 1, later linked under 2")
    built_for(id, c1)
    link(id, c2)

    pairs = @coverage.effective_links(quest_id: @quest_id)

    assert_equal [[c2, id]], pairs.map { |l| [l[:chapter_id], l[:claim_id]] },
                 "once linked, the link wins and built_for adds nothing under its own chapter"
  end

  # ── the four signals and the predicate ────────────────────────────────

  def test_signals_count_each_fact_per_chapter
    c1 = chapter(position: 1)
    c2 = chapter(position: 2)
    declare(c1)
    id = claim("minted for 1")
    built_for(id, c1)
    link(claim("linked under 2"), c2)
    need = claim("a posed question")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: need, need: "the underlying study",
                                   uncertainty: 3, relevance: 3, state: "open", spawned_by_phase_id: declare_phase_id,
                                   chapter_id: c2, chapter_set_by: "model", chapter_reason: "hinge")

    s = @coverage.signals(quest_id: @quest_id)

    assert_equal({declared: 1, built_for: 1, filed: 0, linked: 0}, s[c1])
    assert_equal({declared: 0, built_for: 0, filed: 1, linked: 1}, s[c2])
  end

  def test_each_signal_alone_makes_an_active_chapter_built
    c1 = chapter(position: 1)
    assert_equal 1, @coverage.count(quest_id: @quest_id)
    declare(c1)
    assert_equal 0, @coverage.count(quest_id: @quest_id), "a declaration alone"

    c2 = chapter(position: 2)
    assert_equal 1, @coverage.unbuilt(quest_id: @quest_id).size
    built_for(claim("for 2"), c2)
    assert_equal 0, @coverage.count(quest_id: @quest_id), "a built_for claim alone"

    c3 = chapter(position: 3)
    claim_id = claim("for the posed need")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id, need: "a filed gap",
                                   uncertainty: 2, relevance: 2, state: "open", spawned_by_phase_id: declare_phase_id,
                                   chapter_id: c3, chapter_set_by: "model", chapter_reason: "hinge")
    assert_equal 0, @coverage.count(quest_id: @quest_id), "a filed need alone"

    c4 = chapter(position: 4)
    link(claim("linked only"), c4)
    assert_equal 0, @coverage.count(quest_id: @quest_id), "a chapter_claims link alone"
  end

  def test_unbuilt_lists_the_active_chapters_with_no_signal_in_position_order
    chapter(position: 1, title: "first")
    chapter(position: 2, title: "second")
    chapter(position: 3, title: "third")
    declare(chapter(position: 2, title: "second"))

    unbuilt = @coverage.unbuilt(quest_id: @quest_id)

    assert_equal [[1, "first"], [3, "third"]], unbuilt.map { |c| [c[:position], c[:title]] }
    assert_equal 2, @coverage.count(quest_id: @quest_id)
  end

  def test_a_retired_chapter_with_nothing_is_never_unbuilt_and_no_chapters_reads_zero
    chapter(position: 1, state: "retired")
    assert_equal 0, @coverage.count(quest_id: @quest_id)
    assert_empty @coverage.unbuilt(quest_id: conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "empty",
                                                                  web_call_budget: 16, token_budget: 1_000_000,
                                                                  spend_budget_usd: 1.0)), "no skeleton → nothing unbuilt"
  end

  # ── the rollups read the union ────────────────────────────────────────

  def test_the_chapter_map_rollup_counts_built_for_claims_while_unlinked
    c1 = chapter(position: 1)
    c2 = chapter(position: 2)
    c3 = chapter(position: 3)
    link(claim("linked under 1"), c1)
    both = claim("both")
    link(both, c1)
    built_for(both, c1)
    built_for(claim("minted for 2"), c2)
    claim("neither")
    built_for(claim("minted for 3"), c3)
    link(conn[:claims].where(quest_id: @quest_id, built_for_chapter_id: c3).first[:id], c1)

    chapters = Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)[:chapters]

    assert_equal [3, 1, 0], chapters.map { |c| c[:claims] }, "chapter 1: two links + the both-claim once; chapter 3's claim is linked under 1 — the link wins, nothing under 3"
    assert_equal [0, 0, 0], chapters.map { |c| c[:intended] }
    assert_equal [3, 1, 0], chapters.map { |c| c[:open] }, "every fixture claim is open (no terminal, no path)"
  end

  def test_the_grade_counts_by_chapter_read_the_same_union
    c1 = chapter(position: 1)
    c2 = chapter(position: 2)
    link(claim("linked under 1"), c1)
    built_for(claim("minted for 2"), c2)
    claim("neither")

    grades = Kquest::Queries::ClaimGrade.new(conn: conn).by_chapter(quest_id: @quest_id)

    assert_equal 1, grades[c1].values.sum
    assert_equal 1, grades[c2].values.sum, "the built-for claim is graded under its chapter"
    assert_equal grades[c1].keys, Kquest::Queries::ClaimGrade::GRADES
  end

  def test_status_line_is_the_gates_vocabulary
    c1 = chapter(position: 1)
    declare(c1)
    assert_equal "built: yes — declared ×1 · built-for claims ×0 · filed needs ×0 · chapter_claims links ×0",
                 @coverage.status_line(quest_id: @quest_id, chapter: conn[:chapters].where(id: c1).first)
  end
end
