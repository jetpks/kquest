# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outline_fixtures"

# THE CONTRACTION IS A READER (I49 `contracted-outline`; BRIEF §3's skeleton
# bullet, §6 L22; note-20261207T0018Z §1.5; §S1–§S2; AC1). ONE object computes
# the quest's contracted outline from the question tree at read time: a unary
# chain is ONE section (the run visible as its `chain`, the deepest question
# its title, the HEAD's rank its address), a fork is headings, a chapter is
# always a section (the chapter edge is the FILING relation, not an expansion
# edge), the map is never a section, document order is pre-order in the tree's
# own sibling order, and the cap is honest. Nothing here is stored — the
# derivedness proof is the next file.
class ContractedOutlineTest < Minitest::Test
  include OutlineFixtures

  def setup = outline_setup
  def teardown = outline_teardown
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def sections = outline[:sections]
  def addresses = sections.map { |s| s[:address] }
  def at(address) = sections.find { |s| s[:address] == address }

  # §S1.3's payload, field for field: the surfaces and the pages agree on
  # exactly this, so the shape is a contract, not an implementation detail.
  def test_the_payload_is_the_frozen_shape
    chapter(position: 1, title: "the hinge chapter")
    # I51 `briefing-pen` (§S5.1): the payload gains exactly ONE key, `staged` —
    # the `proposed` chapters beside the document, never in it (a staged row is
    # not a section, note §2.8). No other cell moves: AC8's twice-built identity
    # proves the rest byte-identical.
    assert_equal %i[quest_id cap sections more totals map label staged].sort, outline.keys.sort
    assert_equal Kquest::Queries::ContractedOutline::OUTLINE_CAP, outline[:cap]

    document = outline
    assert_equal({sections: 1, settled: 0, partial: 0, fresh: 1, owed: 1, with_content: 0,
                  out_of_scope: 0}, document[:totals])
    assert_equal({open: 0}, document[:map])
    assert_equal %i[sections coverage warrant map].sort, document[:label].keys.sort

    chapter_row = document[:sections].first
    assert_equal %i[address level parent_address kind title chapter chain section open closed
                    theta warrant].sort,
                 chapter_row.keys.sort
    assert_equal({position: 1, title: "the hinge chapter", state: "active"}, chapter_row[:chapter])
    assert_equal %i[value set_by reason set_on inherited].sort, chapter_row[:theta].keys.sort
    assert_equal({claims: 0, terminal: 0, path_closed: 0, open: 0}, chapter_row[:warrant])
    assert_equal [], chapter_row[:chain]
    assert_equal 1, chapter_row[:level]
    assert_nil chapter_row[:parent_address]
  end

  # §S2.4: a run of questions each holding exactly one child collapses to
  # its deepest question — the CHAIN keeps all three (θ and work state live
  # on the questions; only the writing collapses) and the address is the
  # HEAD's.
  def test_a_unary_chain_is_one_section
    ch = chapter(position: 1, title: "the hinge chapter")
    root = question(need: "the root question", at: -400, chapter_id: ch)
    kid = question(need: "the sharper form of it", at: -350, parent_id: root, kind: "refinement")
    grandkid = question(need: "the sharpest form of it", at: -300, parent_id: kid, kind: "aspect")

    document = outline
    assert_equal 2, document[:sections].size, "a chapter plus ONE section — never a stack trace"
    assert_equal ["1", "1.1"], addresses

    section = at("1.1")
    assert_equal "question", section[:kind]
    assert_equal "the sharpest form of it", section[:title], "the SURVIVOR's need is the title"
    assert_equal 2, section[:level]
    assert_equal "1", section[:parent_address]
    assert_equal [root, kid, grandkid],
                 section[:chain].map { |s| conn[:v_question].where(question_seq: s[:question_seq]).get(:id) },
                 "the chain names all three, root→deepest"
    assert_equal [1, 2, 3], section[:chain].map { |s| s[:depth] }
    assert_equal [nil, "refinement", "aspect"], section[:chain].map { |s| s[:expansion_kind] }
    assert_equal 3, section[:open]
    assert_equal 0, section[:closed]
  end

  # §S2.3/§S2.5: a fork is the only thing that makes a heading.
  def test_a_fork_is_headings_and_nothing_else
    ch = chapter(position: 1)
    head = question(need: "the question that forks", at: -400, chapter_id: ch)
    question(need: "the first branch", at: -300, parent_id: head)
    question(need: "the second branch", at: -200, parent_id: head)

    sub = sections.select { |s| s[:address].start_with?("1.1") }
    assert_equal ["1.1", "1.1.1", "1.1.2"], sub.map { |s| s[:address] }
    assert_equal "the question that forks", at("1.1")[:title],
                 "a forking question is its own survivor and gets its own heading"
    assert_equal ["the first branch", "the second branch"], sub.drop(1).map { |s| s[:title] }
    assert_equal 1, sub.drop(1).map { |s| s[:chain].size }.max, "each branch is a one-element chain"
    assert_equal 4, sections.size, "the chapter, the fork, and exactly two headings"
  end

  # G4: the chapter is the operator's ROOT. A chapter with exactly one
  # question is a chapter plus one section — the `chapter_id` edge is the
  # FILING relation, never an expansion edge, so it never contracts.
  def test_a_chapter_with_one_question_is_two_sections
    ch = chapter(position: 3, title: "one question, one chapter")
    question(need: "the chapter's only question", at: -400, chapter_id: ch)

    assert_equal ["3", "3.1"], addresses
    chapter_row = at("3")
    assert_equal "chapter", chapter_row[:kind]
    assert_equal "one question, one chapter", chapter_row[:title]
    assert_equal [], chapter_row[:chain], "a chapter section carries no chain"
    assert_equal "the chapter's only question", at("3.1")[:title]
  end

  # §S2.2/§S5.4: the map is a state of QUESTIONS, not a synonym for them.
  def test_the_map_is_not_the_outline
    ch = chapter(position: 1)
    question(need: "the filed question", at: -400, chapter_id: ch)
    question(need: "a map question", at: -300)
    map_root = question(need: "a map root", at: -250)
    question(need: "a descent on the map", at: -200, parent_id: map_root)

    document = outline
    assert_equal ["1", "1.1"], document[:sections].map { |s| s[:address] },
                 "no map question appears in any section, at any depth"
    assert_equal ["the filed question"], document[:sections].drop(1).map { |s| s[:title] }
    assert_equal 3, document[:map][:open], "every open map question counts (any depth)"
    assert_equal 2, document[:totals][:sections], "the chapter and its one filed question"
  end

  # §S2.6: document order is pre-order — a chapter, then its sections
  # depth-first in sibling order. Sibling order is the tree's own
  # (`question_seq`, the rank by (opened_at, id)), NOT insertion order and
  # never mass.
  def test_document_order_is_pre_order_in_the_trees_own_sibling_order
    ch = chapter(position: 1)
    head = question(need: "the forking head", at: -500, chapter_id: ch)
    first = question(need: "the first fork", at: -400, parent_id: head)
    question(need: "the first fork's own child", at: -380, parent_id: first)
    question(need: "the first fork's other child", at: -360, parent_id: first)
    question(need: "the second fork", at: -200, parent_id: head)

    # The address sequence the §S2 rule produces for this graph. (A section at
    # `x.y.1` implies a sibling at `x.y.2` — a forking survivor always has two
    # or more children — so this is the minimal three-level shape.)
    assert_equal ["1", "1.1", "1.1.1", "1.1.1.1", "1.1.1.2", "1.1.2"], addresses
    assert_equal ["the forking head", "the first fork", "the first fork's own child",
                  "the first fork's other child", "the second fork"],
                 sections.drop(1).map { |s| s[:title] }
  end

  # §S2.7/L15: the cap truncates the PRE-ORDER list (so a shown section's
  # ancestors are always shown) and the overflow is counted, not swallowed.
  # `cap: 2` — the constant (200) is not reachable in a fixture.
  def test_the_cap_is_honest
    (1..5).each { |position| chapter(position: position) }
    capped = outline(cap: 2)
    assert_equal 2, capped[:cap]
    assert_equal %w[1 2], capped[:sections].map { |s| s[:address] }
    assert_equal 3, capped[:more], "five sections, two shown"
    assert_equal 5, capped[:totals][:sections], "the totals read the WHOLE outline"
    assert_equal 5, capped[:totals][:fresh]

    whole = outline
    assert_equal 0, whole[:more]
    assert_equal %w[1 2 3 4 5], whole[:sections].map { |s| s[:address] }
  end

  # An empty skeleton is a legitimate document (the page's empty state is the
  # server's fact, never a client guess).
  def test_an_empty_skeleton_still_answers
    document = outline
    assert_equal [], document[:sections]
    assert_equal 0, document[:more]
    assert_equal({sections: 0, settled: 0, partial: 0, fresh: 0, owed: 0, with_content: 0,
                  out_of_scope: 0}, document[:totals])
    assert_equal({open: 0}, document[:map])
  end
end

Minitest.after_run { puts "OUTLINE_CONTRACTION_OK" }
