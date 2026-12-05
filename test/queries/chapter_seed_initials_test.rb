# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../../lib/kquest/queries/chapter_seed"

# I23 `citation-index` (the ruled title bug) — ChapterSeed::FIRST_SENTENCE
# no longer splits on a single-letter initial: "D.J. Bernstein", "the U.S.
# NIST statement" and "e.g. Bernstein" stay whole. The crypto quest's chapter
# 4 was titled "What are D.J." (operator, 2026-12-04: "fix the chapter 4
# title bug"). The existing title tests (chapter_seed_test.rb) stay green
# byte-identical; the NEW cases live here.
class ChapterSeedInitialsTest < Minitest::Test
  include ToolRig

  TITLE = Kquest::Queries::ChapterSeed

  def setup
    mint
  end

  # ── the boundary: a period after a SINGLE-LETTER token (either case) is
  #    an initial or an abbreviation, never a sentence end ────────────────

  def test_a_capital_initial_stays_whole
    assert_equal "What are D.J. Bernstein's strongest primary skeptical arguments about PQC, and how should those arguments be weighed?",
                 TITLE.title_for("What are D.J. Bernstein's strongest primary skeptical arguments about PQC, and how should those arguments be weighed?")
  end

  def test_a_two_initial_abbreviation_stays_whole_and_the_real_sentence_end_cuts
    assert_equal "Did the U.S. NIST statement change the standard, and when?",
                 TITLE.title_for("Did the U.S. NIST statement change the standard, and when? Later."),
                 "not 'Did the U.S.' — the ? before a capital is the boundary"
  end

  def test_a_lowercase_abbreviation_stays_whole
    assert_equal "Is e.g. Bernstein's argument sound, and why?",
                 TITLE.title_for("Is e.g. Bernstein's argument sound, and why? Next."),
                 "not 'Is e.g.' — the same confusion in lower case"
  end

  def test_a_nested_abbreviation_stays_whole
    assert_equal "Who earned the Ph.D. first, and where?",
                 TITLE.title_for("Who earned the Ph.D. first, and where? Ask.")
  end

  # ── what the rule does NOT change (the declared limits and the old law) ──

  def test_a_word_ending_in_a_period_still_cuts_before_a_capital
    assert_equal "It cost five dollars.", TITLE.title_for("It cost five dollars. Then it rose.")
    assert_equal "Short.", TITLE.title_for("Short.")
    assert_equal ("x" * 119) + "…", TITLE.title_for("x" * 200 + ". rest"), "lowercase follows: no cut — the cap, not a boundary"
  end

  def test_the_declared_limits_hold
    # a sentence that genuinely ends on a one-letter word does not cut
    assert_equal "It was graded a. The next section disagrees.",
                 TITLE.title_for("It was graded a. The next section disagrees. Stop.")
    # a multi-letter honorific still cuts (not an initial)
    assert_equal "Interview with Dr.", TITLE.title_for("Interview with Dr. Bernstein about PQC.")
  end

  def test_the_cap_is_still_applied_after_the_initial_survives
    long = "What are D.J. Bernstein's strongest primary skeptical arguments about PQC, lattice risks, NSA/IETF politics, and the Anthropic claims, and how should those arguments be weighed?"
    title = TITLE.title_for(long)
    assert_operator title.length, :<=, TITLE::TITLE_MAX
    assert title.end_with?("…")
    assert_includes title, "D.J. Bernstein's"
  end

  # ── the fixture: the crypto quest's six chapters (live intents, read-only
  #    2026-12-04) — exactly ONE title changes under the fixed rule ─────────

  CRYPTO_INTENTS = [
    "What quantum-computing capabilities are actually demonstrated in primary experimental sources, and under what explicit resource assumptions would those capabilities threaten RSA, Diffie-Hellman, and elliptic-curve cryptography (including Curve25519)?",
    "What did Anthropic actually claim in its primary announcement, papers, code, and related cryptanalysis artifacts about cryptographic weaknesses or quantum-relevant algorithms, and what is the evidentiary gap between its claims and deployed-system impact?",
    "What did the NSA, NIST, and the directly involved industry actors say in primary statements about the Anthropic-related findings and the need for post-quantum cryptography, and how do those statements' incentives, wording, and timelines align with the underlying technical evidence?",
    "What are D.J. Bernstein's strongest primary skeptical arguments about PQC, lattice risks, NSA/IETF politics, and the Anthropic claims, and how should those arguments be weighed against his history, possible overreach, and the primary technical record?",
    "What is ML-KEM/Kyber, how does its security assumption compare with RSA, Diffie-Hellman, and Curve25519 for readers who know the protocol names but not the underlying math, and what would and would not count as evidence that ML-KEM/Kyber is broken or merely less conservative than assumed?",
    "Given the primary evidence and incentives, what capability is Anthropic most plausibly exercising or overclaiming: LLM-assisted cryptanalysis, a genuine lattice-algorithm advance, a quantum-algorithm proposal, PR/regulatory pressure, or some combination; and what concrete missing artifacts or tests would distinguish these hypotheses?"
  ].freeze

  CRYPTO_TITLES = [
    "What quantum-computing capabilities are actually demonstrated in primary experimental sources, and under what explicit…",
    "What did Anthropic actually claim in its primary announcement, papers, code, and related cryptanalysis artifacts about…",
    "What did the NSA, NIST, and the directly involved industry actors say in primary statements about the Anthropic-related…",
    "What are D.J. Bernstein's strongest primary skeptical arguments about PQC, lattice risks, NSA/IETF politics, and the An…",
    "What is ML-KEM/Kyber, how does its security assumption compare with RSA, Diffie-Hellman, and Curve25519 for readers who…",
    "Given the primary evidence and incentives, what capability is Anthropic most plausibly exercising or overclaiming"
  ].freeze

  def test_the_crypto_quests_six_titles_render_as_the_fixture_table
    assert_equal CRYPTO_TITLES, CRYPTO_INTENTS.map { |q| TITLE.title_for(q) }
    refute_equal "What are D.J.", TITLE.title_for(CRYPTO_INTENTS[3]), "the ruled bug: chapter 4"
  end

  # ── the operator's post-landing step, pinned: a resync replaces the old
  #    title on an untouched, unreferenced seed ────────────────────────────

  def record_topic_questions(*questions)
    conn[:phases].where(id: @session[:phase_id])
                 .update(result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                                            JSON.generate("topic_questions" => questions)))
  end

  def test_a_resync_replaces_the_bugged_title_on_an_untouched_unreferenced_seed
    seeder = Kquest::Queries::ChapterSeed.new(conn: conn)
    record_topic_questions(*CRYPTO_INTENTS)
    owner = conn[:quests].where(id: @quest_id).first[:user_id]
    seeder.seed!(quest_id: @quest_id, user_id: owner)
    # the row as the buggy rule wrote it
    conn[:chapters].where(quest_id: @quest_id, position: 4).update(title: "What are D.J.")
    old_ids = conn[:chapters].where(quest_id: @quest_id).order(:position).map(:id)

    res = seeder.seed!(quest_id: @quest_id, user_id: owner, resync: true)

    assert_equal({chapters: 6, resynced: true}, res, "not :unchanged (a title differs), not :referenced (nothing points at it)")
    rows = conn[:chapters].where(quest_id: @quest_id).order(:position).to_a
    assert_equal CRYPTO_TITLES, rows.map { |r| r[:title] }, "every chapter is re-derived under the fixed rule"
    assert_equal CRYPTO_INTENTS, rows.map { |r| r[:intent] }, "the intents are untouched"
    refute_equal old_ids, rows.map { |r| r[:id] }, "a resync replaces the rows — new chapter ids"
    assert_equal({skipped: :unchanged, chapters: 0},
                 seeder.seed!(quest_id: @quest_id, user_id: owner, resync: true), "and settles")
  end

  def test_a_referenced_skeleton_is_never_re_titled_by_the_seeder
    seeder = Kquest::Queries::ChapterSeed.new(conn: conn)
    record_topic_questions(*CRYPTO_INTENTS)
    owner = conn[:quests].where(id: @quest_id).first[:user_id]
    seeder.seed!(quest_id: @quest_id, user_id: owner)
    conn[:chapters].where(quest_id: @quest_id, position: 4).update(title: "What are D.J.")
    chapter_id = conn[:chapters].where(quest_id: @quest_id, position: 4).first[:id]
    claim_id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                           text: "a claim linked under chapter 4")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 claim_id: claim_id, role: "supporting", set_by: "operator")

    assert_equal({skipped: :referenced, chapters: 0}, seeder.seed!(quest_id: @quest_id, user_id: owner, resync: true))
    assert_equal "What are D.J.", conn[:chapters].where(id: chapter_id).first[:title],
                 "the truth quest's shape (22 filed / 160 links): the operator owns the title from here"
  end
end
