# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"
require_relative "../../lib/kquest/queries/claim_grade"
require_relative "../../lib/kquest/ui/claim_grades"

# The grade query on fixtures (quest restructure stage 2, I22 `report-view`;
# AC (1) "every grade; the independence collapse; the retired-chapter case"):
# every grade of the frozen vocabulary is reachable from a fixture, the
# decision order is the frozen one, a declared dependence collapses two
# sources into ONE channel (circular), the D18 union counts a derived root's
# OWN anchor as a line (and reports the leaf-only count beside it), the
# per-chapter counts cover every chapter state and reconcile with the map's
# linked-claim count, and the vocabulary names every grade — no drift.
class ClaimGradeTest < Minitest::Test
  include GradeFixtures

  def setup
    grade_setup
  end

  def teardown
    grade_teardown
  end

  def test_every_grade_is_reachable_from_a_fixture
    s1 = source
    s2 = source
    established = terminal_claim("a report", sources: [s1])
    attested = terminal_claim("an attested claim", sources: [s1, s2])
    residual = terminal_claim("an unknown", sources: [s1], type: "residual-uncertainty")
    bare = claim("a bare claim")
    circular = terminal_claim("a copied witness", sources: [s1, source(independence_kind: "derives-from", independence_of: s1[:id])])
    single = derived_claim("a thin synthesis", kind: "synthesis", parents: [s1])
    synthesis = derived_claim("a structure", kind: "synthesis", parents: [s1, s2])
    assert_equal "established", grade_of(established)
    assert_equal "independent-attested", grade_of(attested)
    assert_equal "residual", grade_of(residual)
    assert_equal "open", grade_of(bare)
    assert_equal "circular", grade_of(circular)
    assert_equal "single-source", grade_of(single)
    assert_equal "synthesis", grade_of(synthesis)
    rows = grade_rows
    assert_equal %w[circular established independent-attested open residual single-source synthesis],
                 rows.map { |r| r[:grade] }.uniq.sort
    assert_equal({}, Kquest::Queries::ClaimGrade::GRADES.to_h { |g| [g, rows.count { |r| r[:grade] == g }] }
                       .reject { |_, n| n.positive? }, "every grade of the vocabulary appears")
  end

  def test_the_decision_order_residual_then_open_then_circular_then_channels
    # residual wins over everything: a residual terminal on two sources is residual, not attested
    s1 = source
    residual = terminal_claim("an attested unknown", sources: [s1, source], type: "residual-uncertainty")
    assert_equal "residual", grade_of(residual)
    # open wins over channels: a bare claim carrying an edge is not closed
    anchored_bare = claim("bare but edged")
    anchor(anchored_bare, s1)
    row = grade_rows.find { |r| r[:claim_id] == anchored_bare }
    assert_equal 1, row[:channels]
    assert_equal "open", row[:grade]
    # circular wins over the arm: two sources in one channel read circular, terminal or derived
    copied = source(independence_kind: "same-sphere", independence_of: s1[:id])
    assert_equal "circular", grade_of(terminal_claim("a terminal copy", sources: [s1, copied]))
    assert_equal "circular", grade_of(derived_claim("a derived copy", kind: "accumulation", parents: [s1, copied]))
    # one channel: the arm decides — established (terminal) vs single-source (derived)
    assert_equal "established", grade_of(terminal_claim("one anchor", sources: [s1]))
    assert_equal "single-source", grade_of(derived_claim("one line", kind: "restatement", parents: [s1]))
  end

  def test_the_independence_collapse_is_undirected_and_a_cycle_is_one_channel
    a = source
    b = source(independence_kind: "derives-from", independence_of: a[:id])
    c = source
    conn[:sources].where(id: a[:id]).update(independence_kind: "derives-from", independence_of: b[:id])
    attested = terminal_claim("two witnesses", sources: [b, c])
    row = grade_rows.find { |r| r[:claim_id] == attested }
    assert_equal 2, row[:sources]
    assert_equal 2, row[:channels], "b (→ a → b: one channel) and c (unknown, apart) are two channels"
    assert_equal "independent-attested", row[:grade]
    assert_equal "circular", grade_of(terminal_claim("a ring", sources: [a, b])), "a ↔ b is one channel"
  end

  def test_an_unknown_source_stands_apart_and_only_supports_edges_reach
    s1 = source
    s2 = source
    contested = terminal_claim("a contradicted report", sources: [s1])
    anchor(contested, s2, relation: "contradicts")
    row = grade_rows.find { |r| r[:claim_id] == contested }
    assert_equal 1, row[:channels], "a contradicts edge is not a line"
    assert_equal "established", row[:grade], "the rival set is an attribute, never a grade"
    assert_equal 1, row[:rivals]
    assert_equal "contradicts", row[:rival_set].first[:relation]
    assert_equal s2[:id], row[:rival_set].first[:source_id]
  end

  def test_d18_a_derived_roots_own_anchor_is_a_line_and_the_leaf_count_is_reported
    s1 = source
    s2 = source
    # the root's own anchor reaches a SECOND source the leaf does not → two channels
    root = derived_claim("a restatement with its own anchor", kind: "restatement", parents: [s1], own: [s2])
    row = grade_rows.find { |r| r[:claim_id] == root }
    assert_equal 1, row[:leaf_channels], "the CorroborateQueue's count (leaves only) stays one"
    assert_equal 1, row[:own_channels]
    assert_equal 2, row[:channels], "the view counts the root's own anchor as a line (K140)"
    assert_equal "independent-attested", row[:grade]
    assert row[:derived_arm] && row[:path_closed]
    assert_equal "restatement", row[:kind]
    # the root's own anchor re-reaching the leaf's source is the SAME witness
    same = derived_claim("a re-anchored restatement", kind: "restatement", parents: [s1], own: [s1])
    row2 = grade_rows.find { |r| r[:claim_id] == same }
    assert_equal [1, 1, 1], row2.values_at(:leaf_channels, :own_channels, :channels)
    assert_equal "single-source", row2[:grade]
  end

  def test_a_derivation_kind_decides_synthesis_versus_independent_attested
    s1 = source
    s2 = source
    assert_equal "synthesis", grade_of(derived_claim("a structure", kind: "synthesis", parents: [s1, s2]))
    assert_equal "independent-attested", grade_of(derived_claim("a pile", kind: "accumulation", parents: [s1, s2]))
    assert_equal "independent-attested", grade_of(derived_claim("a wide restatement", kind: "restatement", parents: [s1], own: [s2]))
    # channels come first: a one-channel synthesis is single-source (owed by depth)
    assert_equal "single-source", grade_of(derived_claim("a thin structure", kind: "synthesis", parents: [s1]))
  end

  def test_an_open_derivation_and_an_unanchored_closure_read_open
    s1 = source
    # a derivation whose leaf is pending (an open frontier entry on the leaf)
    root = claim("a pending derivation")
    leaf = claim("the leaf")
    derive(root, leaf, position: 1, kind: "restatement")
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "descent", round_no: 1)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: leaf,
                                   need: "the leaf's question", uncertainty: 3, relevance: 3,
                                   spawned_by_phase_id: phase_id)
    assert_equal "open", grade_of(root)
    # a cycle has no leaves and no closure
    a = claim("cycle a")
    b = claim("cycle b")
    derive(a, b, position: 1, kind: "restatement")
    derive(b, a, position: 1, kind: "restatement")
    row = grade_rows.find { |r| r[:claim_id] == a }
    assert row[:cyclic]
    assert_equal "open", row[:grade]
    # a terminal with no anchor is closed in form only — zero channels read open
    unanchored = claim("a typed terminal", terminal: "primary-empirical")
    row = grade_rows.find { |r| r[:claim_id] == unanchored }
    assert row[:has_terminal]
    assert_equal 0, row[:channels]
    assert_equal "open", row[:grade]
    # a derivation closed on unanchored typed leaves
    unanchored_root = derived_claim("a structure on nothing", kind: "synthesis", parents: [nil, nil])
    assert_equal "open", grade_of(unanchored_root)
  end

  def test_residual_leaves_are_counted_on_the_root
    s1 = source
    root = claim("a structure over an unknown")
    p1 = terminal_claim("a parent", sources: [s1])
    p2 = terminal_claim("a recorded unknown", sources: [source], type: "residual-uncertainty")
    derive(root, p1, position: 1, kind: "synthesis")
    derive(root, p2, position: 2, kind: "synthesis")
    row = grade_rows.find { |r| r[:claim_id] == root }
    assert_equal 1, row[:residual_leaves]
    assert_equal "synthesis", row[:grade]
  end

  def test_per_chapter_counts_cover_every_chapter_state_and_reconcile_with_the_map
    s1 = source
    s2 = source
    active = chapter(position: 1, state: "active")
    retired = chapter(position: 2, state: "retired", title: "the retired one")
    e1 = terminal_claim("report one", sources: [s1])
    e2 = terminal_claim("report two", sources: [s1])
    attested = terminal_claim("attested", sources: [s1, s2])
    link(e1, active)
    link(e2, active)
    link(attested, retired)
    link(e1, retired) # a claim under two chapters counts once in each
    by = Kquest::Queries::ClaimGrade.new(conn: conn).by_chapter(quest_id: @quest_id)
    assert_equal 2, by[active]["established"]
    assert_equal 0, by[active]["independent-attested"]
    assert_equal 1, by[retired]["established"], "the map SHOWS what is linked under a retired chapter"
    assert_equal 1, by[retired]["independent-attested"]
    assert_equal 2, by[active].values.sum
    map = Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)
    map[:chapters].each do |ch|
      assert_equal ch[:claims], by.fetch(ch[:id], Kquest::Queries::ClaimGrade::EMPTY).values.sum,
                   "the grade counts sum to the map's linked-claim count under #{ch[:title]}"
    end
    # a chapter with no linked claims is honest zeros
    empty = chapter(position: 3, title: "the empty one")
    assert_equal 0, by.fetch(empty, Kquest::Queries::ClaimGrade::EMPTY).values.sum
  end

  def test_the_distribution_is_quest_wide_and_scoped_to_the_quest
    s1 = source
    terminal_claim("a report", sources: [s1])
    claim("a bare claim")
    other = OrchestratorFixtures.mint_quest(conn, user_id: @user_id, topic: "the second question")
    terminal_claim("elsewhere", sources: [source(quest_id: other)], quest_id: other)
    dist = Kquest::Queries::ClaimGrade.new(conn: conn).distribution(quest_id: @quest_id)
    assert_equal({ "established" => 1, "open" => 1 }, dist.reject { |_, n| n.zero? })
    assert_equal 2, grade_rows.size, "another quest's claims never appear"
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if other
  end

  def test_the_vocabulary_names_every_grade_with_a_reading
    grades = Kquest::Queries::ClaimGrade::GRADES
    assert_equal grades.sort, Kquest::Ui::ClaimGrades::LABEL.keys.sort
    assert_equal grades.sort, Kquest::Ui::ClaimGrades::READING.keys.sort
    props = Kquest::Ui::ClaimGrades.props
    assert_equal grades, props.map { |p| p[:grade] }, "the vocabulary's order is the query's"
    assert props.all? { |p| p[:label].is_a?(String) && p[:reading].is_a?(String) }
    assert_match(/warranted view of the graph, not a demonstration/, Kquest::Ui::ClaimGrades::VOICE)
  end
end
