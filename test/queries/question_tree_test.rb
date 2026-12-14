# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/queries/question_tree"

# THE TREE IS WALKABLE (I48 `question-tree`; BRIEF §3, §6 L17; AC3). ONE
# reader of parentage: `Kquest::Queries::QuestionTree` — the position (alias,
# parent, stance, DEPTH, inherited root chapter), the ancestry read
# (root→self) and the live-descendant read (breadth-first, capped with the
# honest overflow). Both walks carry their own guards, so a hand-made cycle —
# the one shape no door can create — terminates instead of hanging a reader.
class QuestionTreeTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle")
    @tree = Kquest::Queries::QuestionTree.new(conn: conn)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def chapter(position:, title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # `opened_at` is pinned: the suite's transactional default stamps every row
  # with the transaction's start, so the alias (a rank over opened_at, id)
  # would tie and fall back to a uuid order.
  def question(need:, at:, parent_id: nil, chapter_id: nil, state: "open", kind: nil,
               claim_id: nil)
    row = {user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: 3, relevance: 3,
           state: state, spawned_by_phase_id: @phase_id, opened_at: Time.now + at,
           parent_id: parent_id, claim_id: claim_id}
    if chapter_id
      row[:chapter_id] = chapter_id
      row[:chapter_set_by] = "model"
    end
    if parent_id
      row[:expansion_kind] = kind || "aspect"
      row[:expansion_set_by] = "model"
      row[:expansion_reason] = "because the parent's answer turns on it"
    end
    if state == "closed"
      row[:closed_at] = Time.now
      row[:closure_type] = "internal"
    end
    conn[:frontier_entries].insert(row)
  end

  def test_a_filed_root_and_its_descent_share_the_branchs_chapter
    ch = chapter(position: 3, title: "what the signatures prove")
    root = question(need: "the root", at: -300, chapter_id: ch)
    kid = question(need: "the descent", at: -200, parent_id: root, kind: "refinement")

    r = @tree.position(entry_id: root)
    k = @tree.position(entry_id: kid)
    assert_equal 1, r[:depth], "a question beside its chapter is depth 1"
    assert_equal 2, k[:depth]
    assert_equal false, k[:on_map], "the descent is FILED because its branch is"
    assert_equal ch, k[:root_chapter_id]
    assert_equal 3, k[:root_position]
    assert_equal "what the signatures prove", k[:root_title]
    assert_equal r[:question_seq], k[:parent_seq], "the parent is named by its own alias"
    assert_equal r[:question_seq], k[:root_seq]
    assert_equal "refinement", k[:expansion_kind]
    assert_equal "model", k[:expansion_set_by]
  end

  def test_a_map_root_and_its_descent_are_both_on_the_map
    root = question(need: "a map root", at: -300)
    kid = question(need: "a map descent", at: -200, parent_id: root, kind: "aspect")

    r = @tree.position(entry_id: root)
    k = @tree.position(entry_id: kid)
    assert_equal 0, r[:depth], "the map's own top-level question is depth 0"
    assert_equal 1, k[:depth]
    assert k[:on_map], "nothing in the branch stands beside a chapter"
    assert r[:on_map]
    assert_nil k[:root_chapter_id]
  end

  def test_by_alias_resolves_a_question_and_nil_for_an_unknown_one
    q = question(need: "a question", at: -100)
    position = @tree.position(entry_id: q)
    assert_equal q, @tree.by_alias(quest_id: @quest_id, ref: "Q#{position[:question_seq]}")[:id]
    assert_nil @tree.by_alias(quest_id: @quest_id, ref: "Q999")
    assert_nil @tree.by_alias(quest_id: @quest_id, ref: "K1")
    assert_nil @tree.position(entry_id: SecureRandom.uuid)
  end

  def test_ancestry_is_root_to_self
    root = question(need: "the root", at: -300)
    mid = question(need: "the middle", at: -200, parent_id: root, kind: "refinement")
    leaf = question(need: "the leaf", at: -100, parent_id: mid, kind: "rival")

    ancestry = @tree.ancestry(entry_id: leaf)
    assert_equal [root, mid, leaf], ancestry[:nodes].map { |n| n[:id] },
                 "root → self, the order a trail is read in"
    refute ancestry[:truncated]
  end

  def test_ancestry_reports_its_cap_honestly
    chain = [question(need: "depth 1", at: -400)]
    3.times { |i| chain << question(need: "depth #{i + 2}", at: -300 + i, parent_id: chain.last) }

    full = @tree.ancestry(entry_id: chain.last, cap: 4)
    assert_equal 4, full[:nodes].size
    refute full[:truncated]

    capped = @tree.ancestry(entry_id: chain.last, cap: 2)
    assert_equal 2, capped[:nodes].size
    assert capped[:truncated], "a truncated tail says so — never silently"
    assert_equal chain.last, capped[:nodes].last[:id], "the SELF end is the one kept"
  end

  def test_descendants_are_breadth_first_and_exclude_a_closed_child
    root = question(need: "the root", at: -400)
    live_a = question(need: "live a", at: -300, parent_id: root)
    closed = question(need: "closed child", at: -250, parent_id: root, state: "closed")
    live_b = question(need: "live b", at: -200, parent_id: root)
    grand = question(need: "a grandchild", at: -100, parent_id: live_a)

    live = @tree.descendants(entry_id: root, live: true)
    assert_equal [live_a, live_b, grand], live[:nodes].map { |n| n[:id] },
                 "breadth-first by (depth, opened_at, id); the closed child is not live"
    assert_equal 0, live[:more]

    all = @tree.descendants(entry_id: root, live: false)
    assert_includes all[:nodes].map { |n| n[:id] }, closed, "live: false includes the history"
  end

  def test_descendants_report_the_overflow_honestly
    root = question(need: "the root", at: -500)
    5.times { |i| question(need: "child #{i}", at: -400 + i, parent_id: root) }

    capped = @tree.descendants(entry_id: root, live: true, cap: 2)
    assert_equal 2, capped[:nodes].size
    assert_equal 3, capped[:more], "the honest (+N more)"
  end

  def test_counts_summarises_the_chapters_and_the_map
    ch1 = chapter(position: 1, title: "one")
    ch2 = chapter(position: 2, title: "two")
    root = question(need: "filed root", at: -300, chapter_id: ch1)
    question(need: "filed descent", at: -200, parent_id: root)
    question(need: "a map root", at: -100)
    question(need: "a closed one", at: -50, chapter_id: ch1, state: "closed")

    counts = @tree.counts(quest_id: @quest_id)
    assert_equal [1, 2], counts[:chapters].map { |c| c[:position] }, "position order"
    assert_equal 2, counts[:chapters][0][:open], "the chapter's WHOLE tree, any depth"
    assert_equal 2, counts[:chapters][0][:max_depth], "the deepest live descent"
    assert_equal 1, counts[:chapters][0][:roots]
    assert_equal 0, counts[:chapters][1][:open]
    assert_equal({open: 1, roots: 1}, counts[:map], "the map's own questions")
  end

  # ── the hand-made cycle (the one shape no door can create) ──────────────

  def test_a_hand_made_cycle_hangs_neither_the_view_nor_the_ancestry_read
    a = question(need: "a", at: -300)
    b = question(need: "b", at: -200, parent_id: a)
    # The cycle: a's parent becomes b, so neither is reachable from any root.
    conn[:frontier_entries].where(id: a).update(parent_id: b, expansion_kind: "rival",
                                                expansion_set_by: "operator",
                                                expansion_reason: "hand-made cycle")
    # The view still answers (the path guard bounds the recursion), and the
    # ancestry read still terminates (the visited-id guard).
    assert_equal 0, conn[:v_question].where(id: [a, b]).count,
                 "a root-anchored walk cannot reach a closed cycle — it does not hang on it"
    assert_equal({nodes: [], truncated: false}, @tree.ancestry(entry_id: b))
    assert_equal 0, @tree.descendants(entry_id: b, live: false)[:nodes].size
  end

  def test_a_cycle_detaches_its_whole_component_and_leaves_the_rest_of_the_tree_intact
    # One parent per question (the DDL) means a cycle can never be REACHABLE
    # from a root: the component simply detaches. The view's `path` guard is
    # what bounds the recursion, and the rows outside the component keep their
    # exact positions.
    root = question(need: "the untouched root", at: -500)
    a = question(need: "a", at: -300)
    b = question(need: "b", at: -200, parent_id: a)
    c = question(need: "a child of the cycle", at: -100, parent_id: a)
    conn[:frontier_entries].where(id: a).update(parent_id: b, expansion_kind: "rival",
                                                expansion_set_by: "operator",
                                                expansion_reason: "hand-made cycle")

    assert_equal [root], conn[:v_question].where(quest_id: @quest_id).select_map(:id),
                 "the cycle and everything under it are unreachable from any root — no row hangs the walk"
    assert_nil @tree.position(entry_id: a), "a detached row is not a tree position (never a hang)"
    assert_equal 0, @tree.position(entry_id: root)[:depth]
    assert_equal 0, conn[:v_question].where(id: [a, b, c]).count
  end
end

Minitest.after_run { puts "QUESTION_WALK_OK" }
