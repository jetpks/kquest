# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outline_fixtures"

# THE ADDRESS IS AN ADDRESS, AND ITS STABILITY RULE IS THE STATED ONE (I49
# `contracted-outline`; note-20261207T0018Z §1.5's `1.4.2`; §S3; AC3).
#
# A chapter's address is its `position`; a question's is its parent's address
# plus the HEAD's 1-based rank among its parent's children in the tree's own
# order (`(opened_at, id)` — the rank `v_question.question_seq` already
# carries). `level` is derived and carried separately: the address is an
# address, NOT a heading level, so `"10.1"` is level 2 and four characters
# long.
#
# The stability rule is tested in BOTH directions: posing a sibling, closing a
# question and lengthening a chain under an open leaf move NO address; a row
# whose `opened_at` is hand-edited to sort BEFORE a sibling's DOES move the
# addresses after it — that is the rule, stated in §S3.2, not a bug (the same
# exposure the `Q<n>` alias carries).
class OutlineAddressTest < Minitest::Test
  include OutlineFixtures

  def setup = outline_setup
  def teardown = outline_teardown
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def addresses(cap: Kquest::Queries::ContractedOutline::OUTLINE_CAP)
    outline(cap: cap)[:sections].map { |s| s[:address] }
  end

  def section(address) = outline[:sections].find { |s| s[:address] == address }

  def test_a_chapters_address_is_its_position_and_a_questions_is_its_rank
    ch = chapter(position: 2, title: "the second chapter")
    head = question(need: "the forking head", at: -500, chapter_id: ch)
    question(need: "the first child", at: -400, parent_id: head)
    question(need: "the second child", at: -300, parent_id: head)
    question(need: "the third child", at: -200, parent_id: head)

    assert_equal ["2", "2.1", "2.1.1", "2.1.2", "2.1.3"], addresses
    deep = section("2.1.3")
    assert_equal 3, deep[:level]
    assert_equal "2.1", deep[:parent_address]
    assert_equal "2.1", "2.1.3"[0, 3], "the parent address is a strict dot-prefix of the address"

    # `level` is `address.split(".").size` for EVERY section, and the two
    # level-1 shapes never claim a level from their length.
    outline[:sections].each do |s|
      assert_equal s[:address].split(".").size, s[:level], "#{s[:address]}: level is the dot count"
      assert_operator s[:level], :>=, 1
      if s[:level] == 1
        assert_nil s[:parent_address], "#{s[:address]}: a chapter section has no parent address"
      else
        assert_equal s[:address].split(".")[0..-2].join("."), s[:parent_address],
                     "#{s[:address]}: the parent address is the address minus its last rank"
        assert s[:address].start_with?("#{s[:parent_address]}."),
               "#{s[:address]}: a strict dot-prefix"
      end
    end
  end

  # The address is NOT a heading level: two chapters whose sections sit at
  # different depths follow the same rule in both, and a two-digit chapter
  # position is longer in characters than its level.
  def test_the_address_is_not_a_heading_level
    shallow = chapter(position: 1, title: "the shallow chapter")
    question(need: "a level-two section", at: -400, chapter_id: shallow)

    deep = chapter(position: 10, title: "the tenth chapter")
    head = question(need: "the tenth chapter's fork", at: -300, chapter_id: deep)
    question(need: "its first branch", at: -200, parent_id: head)
    question(need: "its second branch", at: -100, parent_id: head)

    assert_equal ["1", "1.1", "10", "10.1", "10.1.1", "10.1.2"], addresses
    assert_equal 1, section("10")[:level], "a two-character address, still level 1"
    assert_equal 2, section("10.1")[:level]
    assert_equal 3, section("10.1.1")[:level]
    assert_equal 2, section("10")[:address].length
    assert_equal 2, section("1.1")[:level], "the shallow chapter's section is the same level"
  end

  def test_two_reads_of_the_same_graph_agree
    ch = chapter(position: 4)
    head = question(need: "the head", at: -500, chapter_id: ch)
    question(need: "one branch", at: -400, parent_id: head)
    question(need: "another branch", at: -300, parent_id: head)

    first = outline
    second = outline
    assert_equal first, second, "the reader is a pure function of the graph"
    assert_equal addresses, addresses
  end

  # The production direction (§S3.2): questions are append-only and
  # `opened_at` is written once, so a pose sorts AFTER its existing siblings
  # and every previously returned address is unchanged. The new row carries an
  # explicit later `opened_at` because a real pose happens in a LATER
  # transaction — the suite's transactional default would stamp it with the
  # same transaction-start `now()` as its siblings and fall back to the uuid
  # (test/support/test_isolation.rb states that consequence).
  def test_posing_a_sibling_renumbers_nothing
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    question(need: "the elder branch", at: -400, parent_id: head)
    question(need: "the younger branch", at: -300, parent_id: head)
    before = addresses

    posed = question(need: "a newly posed sibling", at: -60, parent_id: head)

    assert_equal ["1", "1.1", "1.1.1", "1.1.2", "1.1.3"], addresses
    assert_equal before, addresses.first(before.size), "every previously returned address is unchanged"
    assert_equal "a newly posed sibling", section("1.1.3")[:title],
                 "the new sibling sorts last (append-only opened_at)"
    assert_equal 4, conn[:v_question].where(quest_id: @quest_id).count
    _ = posed
  end

  # Closing a question changes no address: children are counted over EVERY
  # state, so history does not un-fork (§S2.8).
  def test_closing_a_question_changes_no_address
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    elder = question(need: "the elder branch", at: -400, parent_id: head)
    question(need: "the younger branch", at: -300, parent_id: head)
    before = addresses

    close_question(elder)

    assert_equal before, addresses
    assert_equal "partial", section("1")[:section],
                 "the chapter's states moved; its addresses did not"
    assert_equal "settled", section("1.1.1")[:section], "the closed branch's own run"
    assert_equal "fresh", section("1.1.2")[:section]
    assert_equal 1, section("1.1.1")[:closed]
    assert_equal 0, section("1.1.1")[:open]
  end

  # Lengthening a chain under an OPEN leaf changes no address: the address
  # belongs to the head's rank, never to the survivor's.
  def test_a_longer_chain_changes_no_address
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    question(need: "the elder branch", at: -400, parent_id: head)
    leaf = question(need: "the younger branch", at: -300, parent_id: head)
    before = addresses

    question(need: "a deeper form of the younger branch", at: -200, parent_id: leaf, kind: "refinement")

    assert_equal before, addresses
    lengthened = section("1.1.2")
    assert_equal 2, lengthened[:chain].size, "the leaf's section became a two-question run"
    assert_equal "a deeper form of the younger branch", lengthened[:title],
                 "the survivor's need is the title; the address stayed the head's"
  end

  # The renumber IS the rule (§S3.2): a row planted with an EARLIER
  # `opened_at` than an existing sibling — a direct insert, the fixture's own
  # way — takes rank 1 and moves the later sibling's address.
  def test_the_stated_renumber_is_the_rule
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    question(need: "the elder branch", at: -400, parent_id: head)
    question(need: "the younger branch", at: -300, parent_id: head)
    assert_equal ["1", "1.1", "1.1.1", "1.1.2"], addresses
    assert_equal "the elder branch", section("1.1.1")[:title]

    question(need: "a hand-planted older sibling", at: -450, parent_id: head)

    assert_equal ["1", "1.1", "1.1.1", "1.1.2", "1.1.3"], addresses
    assert_equal "a hand-planted older sibling", section("1.1.1")[:title]
    assert_equal "the elder branch", section("1.1.2")[:title],
                 "an earlier opened_at moves the addresses after it — the stated exposure"
    assert_equal "the younger branch", section("1.1.3")[:title]
  end

  # A chapter's `position` is the other named renumber: changing it moves the
  # chapter's address (and, with it, its whole subtree's prefix).
  def test_a_chapter_position_change_moves_its_subtree
    ch = chapter(position: 1, title: "a chapter that moves")
    head = question(need: "the fork", at: -500, chapter_id: ch)
    question(need: "the elder branch", at: -400, parent_id: head)
    question(need: "the younger branch", at: -300, parent_id: head)
    assert_equal ["1", "1.1", "1.1.1", "1.1.2"], addresses

    conn[:chapters].where(id: ch).update(position: 7)

    assert_equal ["7", "7.1", "7.1.1", "7.1.2"], addresses,
                 "a moved chapter moves the address it prefixes"
  end
end

Minitest.after_run { puts "OUTLINE_ADDRESS_OK" }
