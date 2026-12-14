# frozen_string_literal: true

require_relative "../test_helper"

# THE SECTION LOOP'S LAW (I64 `section-review`, AC6/AC7), RE-POINTED AT THE
# I68 CUTOVER: the retired transition table, its rows and the
# (deleted) routing seed TSVs are GONE — the loop's law is
# `Kquest::Routing::RULES`/`Vocabulary` CODE (one Rule per landed row, in the
# landed ordinal order). This file pins the code law (the seven loop labels
# each name exactly one LIVE rule whose legs sit in the Vocabulary, at the
# ordinals the loop landed) plus the seeded cap row (the tool_config rows are
# NOT routing — they survive the cutover untouched).
class SectionReviewRowsTest < Minitest::Test
  # The seven loop exit labels, in §S3 order (the frozen text).
  LOOP_LABELS = %w[section-review-rearm section-escalate section-revise
                   section-review-return section-review-recheck
                   section-revise-reenter section-review-enter].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def test_the_seven_loop_labels_are_live_rules_with_vocabulary_legs
    rules = LOOP_LABELS.map do |label|
      matching = Kquest::Routing::RULES.select { |r| r.exit == label }
      assert_equal(1, matching.size,
                   "#{label}: exactly one LIVE rule carries the loop's exit label")
      matching.first
    end
    rules.each do |rule|
      assert(Kquest::Routing::Vocabulary::FROM_PHASES.include?(rule.from),
             "#{rule.name}: the from leg is vocabulary")
      assert(Kquest::Routing::Vocabulary::TARGETS.include?(rule.to),
             "#{rule.name}: the target is vocabulary")
    end
    assert_equal([76, 77, 78, 79, 81, 82, 83], rules.map(&:ordinal),
                 "the loop's ordinals KEEP their landed numbers (I66 §G6, as code)")
  end

  def test_the_cap_row_is_seeded_at_three_beside_the_remediate_cap
    cap = conn[:tool_config].where(key: "quest.section_review_max_rounds").first
    refute_nil cap, "the cap row exists"
    assert_equal 3, cap[:num_value]
    assert_includes cap[:provenance], "I64 section-review",
                    "the provenance names the entry (R3)"
    assert_includes cap[:provenance], "at most 3 consecutive defect rounds"
    remediate = conn[:tool_config].where(key: "quest.remediate_max_rounds").first
    refute_nil remediate, "the remediate cap row stands beside it"
    assert_equal 4, remediate[:num_value], "a different loop's number, never reused"
  end

  def test_the_code_fallback_mirrors_the_seeded_cap
    cap = conn[:tool_config].where(key: "quest.section_review_max_rounds").first
    refute_nil(cap, "the cap row exists")
    assert_equal(3, Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT,
                 "the code fallback is THREE rounds")
    assert_equal(Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT,
                 cap[:num_value],
                 "the code fallback and the seeded row are two copies of ONE law")
  end

  # The seven rules' ROUTE SHAPES: the loop re-arms and caps at the
  # verification boundary and re-enters from the synthesis boundary; every
  # row's event is the boundary's own phase_complete; the escalate cap row
  # reads the SEEDED cap and precedes the defect route (I65-R20: row order
  # is load-bearing).
  def test_the_seven_loop_rules_route_the_review_loop_through_the_two_kinds
    rules = LOOP_LABELS.map { |label| Kquest::Routing::RULES.find { |r| r.exit == label } }
    assert_equal(
      %w[verification verification verification verification synthesis synthesis synthesis],
      rules.map(&:from), "the loop re-arms at verification and re-enters from synthesis"
    )
    assert_equal(
      %w[verification paused synthesis verification verification synthesis verification],
      rules.map(&:to),
      "the re-arm stays at verification; the cap pauses; the revise re-enters synthesis; " \
      "acceptance returns to verification"
    )
    rules.each do |rule|
      assert_equal("phase_complete", rule.event, "#{rule.name}: the boundary's own event")
      assert_includes(Kquest::Routing::Vocabulary::EXIT_LABELS, rule.exit,
                      "#{rule.name}: the exit is vocabulary")
    end
    assert_equal("section_review_scope AND section_review_stale", rules[0].guard,
                 "the re-arm reads the scoped round's staleness")
    assert_includes(rules[1].guard, ">= quest.section_review_max_rounds",
                    "the escalate row reads the seeded cap")
    assert_operator(rules[1].ordinal, :<, rules[2].ordinal,
                    "the cap row precedes the defect route (I65-R20)")
    assert_includes(rules[2].guard, "section_review_verdict = defects", "the defect route")
    assert_includes(rules[3].guard, "section_review_verdict = accept", "acceptance returns")
  end

  # The accept ladder's seven labels (the I65 widening, as code) — each names
  # exactly one live rule with vocabulary legs, and the RULES list still opens
  # at ordinal 1 and closes at 108 (the landed table's own span).
  def test_the_ladder_labels_are_live_rules_inside_the_vocabulary
    %w[chapter-assemble report-assemble chapter-next level-reopen level-escalate
       level-redraft report-bind].each do |label|
      matching = Kquest::Routing::RULES.select { |r| r.exit == label }
      assert_equal(1, matching.size, "#{label}: exactly one live rule carries it")
      assert_includes(Kquest::Routing::Vocabulary::FROM_PHASES, matching.first.from,
                      "#{label}: the from leg is vocabulary")
      assert_includes(Kquest::Routing::Vocabulary::TARGETS, matching.first.to,
                      "#{label}: the target is vocabulary")
    end
    assert_equal(1, Kquest::Routing::RULES.first.ordinal, "the table opens at ordinal 1")
    assert_equal(108, Kquest::Routing::RULES.last.ordinal, "the last ordinal is 108")
  end

  # NO new phase kind landed with the scoped rounds — the scoped synthesis /
  # verification rounds are the EXISTING kinds (AC12's law, as code).
  def test_no_new_phase_kind_lands_with_the_scoped_rounds
    assert_equal(11, Kquest::Routing::Vocabulary::PHASE_KINDS.size, "the catalog is eleven kinds")
    assert_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "synthesis",
                    "the scoped revise is a synthesis round")
    assert_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "verification",
                    "the scoped review is a verification round")
    refute_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "section-review",
                    "the scoped review is a round of verification, never a kind")
  end
end

Minitest.after_run { puts "SECTION_REVIEW_ROWS_OK" }
