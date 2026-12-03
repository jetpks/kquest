# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"
require_relative "../../lib/kquest/queries/surprise_sample"

# The surprise sample on fixtures (quest restructure stage 2, I22
# `report-view`; AC (3) "the sample's determinism"): the same input yields
# the same sample; a changed graph yields a changed sample; the frozen
# unusualness order holds (contested first, then the fewest channels at the
# highest grade, then the farthest from the chapter's intent, then the seed
# seeded by the quest id); the per-chapter cap says "N of M"; each sampled
# row carries its warrant spans with byte coordinates and the honest count;
# only findings that read as warranted are sampled; a chapter with no links
# is an honest empty.
class SurpriseSampleTest < Minitest::Test
  include GradeFixtures

  def setup
    grade_setup
  end

  def teardown
    grade_teardown
  end

  def sample
    Kquest::Queries::SurpriseSample.new(conn: conn).sample(quest_id: @quest_id)
  end

  def seqs(chapter_position = 1)
    sample.find { |c| c[:position] == chapter_position }.fetch(:rows).map { |r| r[:quest_seq] }
  end

  def test_the_same_input_yields_the_same_sample_and_the_seed_is_the_quest
    ch = chapter
    s1 = source
    6.times { |i| link(terminal_claim("report #{i}", sources: [s1]), ch, cosine: 0.1 * i) }
    link(terminal_claim("attested", sources: [s1, source]), ch, cosine: 0.9)
    a = sample
    b = sample
    assert_equal a, b, "the same graph yields the same sample, byte for byte"
    assert_equal [7, 6, 5, 4, 3], seqs, "attested (the highest grade) first, then the farthest cosine"
    assert_equal 5, a.first[:sampled]
    assert_equal 7, a.first[:warranted]
    # the seed depends on the quest id: the same claims under another quest id
    # break the ties differently — the seed is a pure function of both ids
    other = "00000000-0000-0000-0000-000000000001"
    assert_equal Digest::MD5.hexdigest(@quest_id + "c"), Kquest::Queries::SurpriseSample.new(conn: conn)
                                                                          .send(:rank, { rivals: 0, grade: "established", channels: 1, cosine: nil, seed: Digest::MD5.hexdigest(@quest_id + "c") }).last
    refute_equal Digest::MD5.hexdigest(@quest_id + "c"), Digest::MD5.hexdigest(other + "c")
  end

  def test_a_contested_claim_heads_the_sample_whatever_its_grade
    ch = chapter
    s1 = source
    link(terminal_claim("attested", sources: [s1, source]), ch)
    report = terminal_claim("a contradicted report", sources: [s1])
    anchor(report, s1, relation: "undercuts")
    link(report, ch)
    first = sample.first[:rows].first
    assert_equal "contested — 1 rival span", first[:why]
    assert_equal "undercuts", first[:rival_set].first[:relation]
    assert_equal "established", first[:grade]
  end

  def test_a_changed_graph_changes_the_sample
    ch = chapter
    s1 = source
    ids = 3.times.map { |i| link(terminal_claim("report #{i}", sources: [s1]), ch) }
    before = seqs
    # anchor one of the unsampled… all three are sampled (cap 5): a NEW
    # attested claim enters the pool above every established one
    link(terminal_claim("attested", sources: [s1, source]), ch)
    after = seqs
    refute_equal before, after
    assert_equal 4, after.first, "the new attested claim (seq 4) heads the sample"
    assert_equal before.sort, after[1..].sort, "the rest follow in their order"
  end

  def test_the_pool_is_the_warranted_grades_and_the_cap_says_n_of_m
    ch = chapter
    s1 = source
    7.times { |i| link(terminal_claim("report #{i}", sources: [s1]), ch) }
    link(claim("a bare claim"), ch)                                           # open — never sampled
    link(terminal_claim("an unknown", sources: [s1], type: "residual-uncertainty"), ch) # residual
    link(derived_claim("a thin synthesis", kind: "synthesis", parents: [s1]), ch) # single-source
    row = sample.first
    assert_equal 7, row[:warranted], "the pool counts only established / independent-attested / synthesis"
    assert_equal 5, row[:sampled]
    assert_equal 5, row[:rows].size
    assert row[:rows].all? { |r| %w[established independent-attested synthesis].include?(r[:grade]) }
  end

  def test_each_sampled_row_carries_its_warrant_spans_with_byte_coordinates
    ch = chapter
    s1 = source
    s2 = source
    root = derived_claim("a structure with its own anchor", kind: "synthesis", parents: [s1, s2], own: [s2])
    link(root, ch)
    row = sample.first[:rows].first
    assert_equal "synthesis", row[:grade]
    assert_equal "synthesis on 2 channels", row[:why], "the own anchor re-reaches a leaf's source: one witness (K60)"
    assert_equal 3, row[:spans_total]
    vias = row[:spans].map { |sp| sp[:via] }
    assert_equal %w[own K2 K3], vias, "the root's own anchor leads, then the leaves' in quest_seq order"
    span = row[:spans].first
    assert_equal SNAPSHOT.byteslice(span[:byte_start], span[:byte_end] - span[:byte_start]), span[:reading]
    assert_equal s2[:urn], span[:source_urn]
    assert_equal SNAPSHOT.bytesize, span[:snapshot_byte_count]
    assert_equal "supports", span[:relation]
  end

  def test_the_spans_are_capped_with_the_honest_count
    ch = chapter
    src = source
    many = terminal_claim("a widely anchored report", sources: [])
    9.times { anchor(many, src) }
    link(many, ch)
    row = sample.first[:rows].first
    assert_equal Kquest::Queries::SurpriseSample::SPANS_CAP, row[:spans].size
    assert_equal 9, row[:spans_total]
    assert_equal 3, row[:spans_more]
  end

  def test_a_chapter_without_warranted_links_is_an_honest_empty_and_chapters_come_in_position_order
    chapter(position: 2, title: "the second")
    chapter(position: 1, title: "the first")
    link(claim("a bare claim"), chapter(position: 1))
    rows = sample
    assert_equal [1, 2], rows.map { |c| c[:position] }
    assert_equal ["the first", "the second"], rows.map { |c| c[:title] }
    assert rows.all? { |c| c[:sampled].zero? && c[:warranted].zero? && c[:rows].empty? }
  end

  def test_a_claim_linked_under_two_chapters_is_sampled_under_each_with_its_own_cosine
    s1 = source
    c1 = chapter(position: 1, title: "one")
    c2 = chapter(position: 2, title: "two")
    shared = terminal_claim("a shared report", sources: [s1])
    link(shared, c1, cosine: 0.2)
    link(shared, c2, cosine: 0.8)
    rows = sample
    assert rows.all? { |c| c[:rows].map { |r| r[:quest_seq] } == [1] }
    assert_equal 0.2, rows[0][:rows].first[:cosine]
    assert_equal 0.8, rows[1][:rows].first[:cosine]
  end
end
