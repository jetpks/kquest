# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"
require_relative "../../lib/kquest/queries/section_review_arm"

# THE MECHANICAL ARM (I64 `section-review`, AC2): the citation half re-uses
# the landed binder's pass (mask-and-rebind — two planted citations answer
# EXACTLY two rows, the FIRST ordinal first), the warrant half is BLOCK-LEVEL
# with the measured exemptions (§G2/D-W: heading, footnote definition, HTML
# comment, rule blocks carry no assertion; the UNCITED check skips the opener
# and a lead-in). The arm writes NOTHING and never raises — row counts read
# unchanged across every call. The chassis is GradeFixtures (the ONE reader
# of the warrant facts: ClaimGrade#rows).
class SectionReviewArmTest < Minitest::Test
  include GradeFixtures

  def setup
    grade_setup
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
  end

  def teardown
    grade_teardown
  end

  def arm(deliverable)
    Kquest::Queries::SectionReviewArm.new(conn: conn).call(
      user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id, deliverable: deliverable
    )
  end

  # ── the citation half ───────────────────────────────────────────────────

  def test_two_planted_citations_answer_exactly_two_rows_in_order
    source # one staged corpus source: ordinals 1..1
    list = arm("alpha claims a thing[^7] and beta claims another[^9].")
    assert_equal %w[citation citation], list.map { |d| d[:kind] }
    assert_includes list[0][:text], "[^7] does not resolve"
    assert_includes list[1][:text], "[^9] does not resolve"
    # the teaching names the corpus the pass holds and the manifest
    assert_includes list[0][:text], "holds 1 sources"
  end

  def test_the_hash_and_the_alias_markers_are_citation_defects
    list = arm("the deliverable transcribes a kb:AbC123 hash.")
    assert_equal 1, list.size
    assert_equal "citation", list[0][:kind]
    assert_equal Kquest::Queries::SectionReviewArm::HASH_LINE, list[0][:text]

    list = arm("an assertion names its claim [^E3] instead of citing.")
    assert_equal 1, list.size
    assert_equal "citation", list[0][:kind]
    assert_equal Kquest::Queries::SectionReviewArm::ALIAS_LINE
                   .gsub("%{alias}", "E3"), list[0][:text]
  end

  def test_a_resolved_ordinal_is_no_citation_defect
    src = source
    settled = claim("a settled claim", terminal: "primary-empirical")
    anchor(settled, src)
    assert_empty arm("the staged source is cited[^1] and resolves with a warrant.")
  end

  # ── the warrant half ────────────────────────────────────────────────────

  def test_the_three_warrant_defects_name_their_block
    src = source
    # UNANCHORED: a cited block whose source anchors no claim
    list = arm("A cited block[^1] whose source anchors no claim of this quest.")
    assert_equal 1, list.size
    assert_equal %w[warrant], list.map { |d| d[:kind] }
    assert_includes list[0][:text], "[^1] (A cited block[^1] whose source anchors no"
    assert_includes list[0][:text], "anchor no claim"

    # OPEN-only: the source's only anchored claim grades open
    bare = claim("a bare claim")
    anchor(bare, src)
    list = arm("A block whose only anchor[^1] is an open claim.")
    assert_equal 1, list.size
    assert_includes list[0][:text], "anchor only OPEN claims"

    # UNCITED: a NON-opener block with no citation (the opener is exempt)
    establish = claim("a settled claim", terminal: "primary-empirical")
    anchor(establish, src)
    body = "The opener restates the question.\n\nA bare assertion stands alone with no citation."
    list = arm(body)
    assert_equal 1, list.size
    assert_equal "warrant", list[0][:kind]
    assert_includes list[0][:text], "assertion 2 (A bare assertion stands alone"
    assert_includes list[0][:text], "carries no citation"
  end

  def test_a_block_anchored_on_a_non_open_claim_is_warranted
    src = source
    settled = claim("a settled claim", terminal: "primary-empirical")
    anchor(settled, src)
    body = "The opener restates the question.\n\nThe settled claim[^1] carries the section."
    assert_empty arm(body), "a block anchored on a non-open claim needs no defect"
  end

  def test_the_measured_exemptions_flag_nothing
    src = source
    settled = claim("a settled claim", terminal: "primary-empirical")
    anchor(settled, src)
    {
      "heading"        => "# The section heading\n\nThe settled claim[^1] carries the section.",
      "footnote def"   => "[^1]: the urn — the title, the url, fetched 2026-12-09",
      "html comment"   => "<!-- a working note, never bound -->",
      "rule"           => "---",
      "opener"         => "The opener restates the section's question.",
      "lead-in"        => "Three lines decide it:\n\nThe settled claim[^1] carries the section."
    }.each do |shape, body|
      assert_empty arm(body), "the #{shape} exemption flags nothing (D-W)"
    end
  end

  def test_the_arm_writes_nothing_and_never_raises
    src = source
    bare = claim("a bare claim")
    anchor(bare, src)
    body = "A cited block[^1] whose source anchors no claim of this quest.\n\n" \
           "A second, uncited assertion stands alone."
    tables = %w[section_drafts report_versions report_citations claims evidence
                evidence_edges claim_derivations section_defects]
    before = tables.to_h { |t| [t, conn[t.to_sym].count] }
    # an empty deliverable, a nil, and a flagged body: none raise, none write
    assert_empty arm("")
    assert_empty arm(nil)
    list = arm(body)
    assert_equal 2, list.size
    after = tables.to_h { |t| [t, conn[t.to_sym].count] }
    assert_equal before, after, "the arm writes nothing (row counts unchanged)"
  end

  def test_the_kind_constants_are_the_frozen_vocabulary
    a = Kquest::Queries::SectionReviewArm
    assert_equal %w[citation warrant rival intent prose consistency], a::KINDS
    assert_equal %w[citation warrant], a::MACHINE_KINDS
    assert_equal %w[rival intent prose consistency], a::MODEL_KINDS
  end
end
