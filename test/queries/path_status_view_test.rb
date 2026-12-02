# frozen_string_literal: true

require_relative "../tools/texts_test"

# v_path_status — the closure predicate for the DERIVED arm of the dual-arm
# law (stage 1 step 1 of the quest restructure; migration
# 20261202030000_add_v_path_status_view). The view must tell the three leaf
# fates apart — terminal closes, dangling is the Q1V violation, pending is a
# posed question on the map — and `path_closed` must be true only for a
# deriving claim with at least one leaf, every leaf terminal. A cycle has no
# leaves and must read `cyclic`, never closed.
class PathStatusViewTest < Minitest::Test
  include ToolRig

  def setup
    mint
  end

  def status(claim_id)
    conn[:v_path_status].where(claim_id: claim_id).first
  end

  def claim(seq, text, terminal: nil)
    id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq, text: text)
    conn[:claims].where(id: id).update(terminal_type: terminal && terminal[:type],
                                       terminal_basis: terminal && terminal[:basis])
    id
  end

  def derive(from, to, position: 1)
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: from,
                                    parent_claim_id: to, position: position)
  end

  def open_frontier(claim_id)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: "an open question", uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: @session[:phase_id])
  end

  T = {type: "primary-empirical", basis: "src"}.freeze

  def test_a_terminal_claim_is_the_terminal_arm_not_the_derived_arm
    t = claim(1, "terminal", terminal: T)
    s = status(t)
    assert s[:has_terminal]
    refute s[:derived_arm], "terminal and derived are exclusive arms"
    refute s[:path_closed], "path_closed is a derived-arm notion"
    refute s[:cyclic]
    assert_equal 0, s[:leaf_count]
  end

  def test_a_bare_claim_is_on_neither_arm_and_not_closed
    b = claim(1, "bare")
    s = status(b)
    refute s[:has_terminal]
    refute s[:derived_arm]
    refute s[:path_closed]
  end

  def test_every_leaf_terminal_closes_the_path
    p1 = claim(1, "parent one", terminal: T)
    p2 = claim(2, "parent two", terminal: T)
    syn = claim(3, "synthesis")
    derive(syn, p1, position: 1)
    derive(syn, p2, position: 2)
    s = status(syn)
    refute s[:has_terminal]
    assert s[:derived_arm]
    assert_equal 2, s[:leaf_count]
    assert_equal 2, s[:terminal_leaf_count]
    assert_equal 0, s[:dangling_count]
    assert_equal 0, s[:pending_count]
    refute s[:cyclic]
    assert s[:path_closed]
  end

  def test_a_dangling_leaf_leaves_the_path_open
    dangling = claim(1, "non-terminal, no derivations, no open frontier")
    syn = claim(2, "synthesis")
    derive(syn, dangling)
    s = status(syn)
    assert s[:derived_arm]
    assert_equal 1, s[:dangling_count], "the I01 Q1V violation shape"
    assert_equal 0, s[:pending_count]
    refute s[:path_closed]
  end

  def test_a_pending_leaf_is_the_map_not_a_violation
    pending = claim(1, "a posed question, not yet answered")
    open_frontier(pending)
    syn = claim(2, "synthesis")
    derive(syn, pending)
    s = status(syn)
    assert_equal 0, s[:dangling_count], "an open frontier entry is not dangling"
    assert_equal 1, s[:pending_count]
    refute s[:path_closed], "a path through a posed-but-unanswered question is open"
  end

  def test_the_walk_is_transitive_and_every_deriving_claim_gets_a_row
    grandparent = claim(1, "grandparent", terminal: T)
    mid = claim(2, "mid")
    derive(mid, grandparent)
    syn = claim(3, "synthesis")
    derive(syn, mid)
    assert_equal 1, status(syn)[:terminal_leaf_count], "two hops to the terminal"
    assert status(syn)[:path_closed]
    assert status(mid)[:path_closed], "mid is itself a deriving claim with a closed path"
    assert_equal 1, status(mid)[:leaf_count]
  end

  def test_a_mixed_path_is_open_and_counts_both_fates
    closed_parent = claim(1, "terminal parent", terminal: T)
    dangling = claim(2, "dangling")
    pending = claim(3, "pending")
    open_frontier(pending)
    syn = claim(4, "synthesis")
    derive(syn, closed_parent, position: 1)
    derive(syn, dangling, position: 2)
    derive(syn, pending, position: 3)
    s = status(syn)
    assert_equal 3, s[:leaf_count]
    assert_equal 1, s[:terminal_leaf_count]
    assert_equal 1, s[:dangling_count]
    assert_equal 1, s[:pending_count]
    refute s[:path_closed]
  end

  def test_a_cycle_has_no_leaves_and_is_cyclic_never_closed
    a = claim(1, "a")
    b = claim(2, "b")
    derive(a, b, position: 1)
    derive(b, a, position: 1)
    sa = status(a)
    assert sa[:derived_arm]
    assert_equal 0, sa[:leaf_count], "a cycle never bottoms out"
    assert sa[:cyclic]
    refute sa[:path_closed]
    sb = status(b)
    assert sb[:cyclic]
    refute sb[:path_closed]
  end

  def test_a_diamond_is_walked_once_per_node
    root = claim(1, "terminal root", terminal: T)
    left = claim(2, "left")
    right = claim(3, "right")
    derive(left, root, position: 1)
    derive(right, root, position: 1)
    syn = claim(4, "synthesis")
    derive(syn, left, position: 1)
    derive(syn, right, position: 2)
    s = status(syn)
    assert_equal 1, s[:leaf_count], "the shared terminal is one leaf, not two"
    assert s[:path_closed]
  end

  # The queue predicate stage 1 step 2 narrows by skeleton membership. The
  # view's job is closure; this pins the composition against the view.
  def test_the_open_set_is_not_has_terminal_and_not_path_closed
    t = claim(1, "terminal", terminal: T)
    p = claim(2, "terminal parent", terminal: T)
    closed = claim(3, "closed synthesis")
    derive(closed, p)
    dangling = claim(4, "dangling leaf")
    open = claim(5, "open synthesis")
    derive(open, dangling)
    rows = conn[:v_path_status].where(quest_id: @quest_id).where(has_terminal: false, path_closed: false)
    assert_equal [dangling, open].sort, rows.select_map(:claim_id).sort,
                 "the terminal claim and the closed synthesis are not open; the dangling leaf and " \
                 "the synthesis through it are"
  end
end
