# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outline_fixtures"

# θ PER SECTION, WITH ITS PROVENANCE (I49 `contracted-outline`; BRIEF §6 L21,
# §4.2; note-20261207T0018Z §2.1; §S4; AC4).
#
# θ lives on the QUEST (the default) and on a CHAPTER (an override) — a
# chapter IS a root question, so per-question θ exists exactly where a
# question is a root. Every non-root section therefore reads the θ in force
# for its BRANCH's root chapter, resolved through the ONE resolver
# (`Kquest::Queries::Theta#chapters`) and carrying both distinctions the page
# must draw: `set_on` (whose row holds the value) and `inherited` (false only
# when THIS section's own row holds it). No θ is invented, no second resolver
# is written, and nothing maps θ to a stance or to a section's inclusion.
class OutlineThetaTest < Minitest::Test
  include OutlineFixtures

  def setup = outline_setup
  def teardown = outline_teardown
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def set_quest_theta(value, set_by: "operator", reason: "the operator set the dial")
    conn[:quests].where(id: @quest_id).update(theta: value, theta_set_by: set_by,
                                              theta_reason: reason)
  end

  def override_chapter(chapter_id, value, set_by: "model", reason: "this chapter needs the other shape")
    conn[:chapters].where(id: chapter_id).update(theta: value, theta_set_by: set_by,
                                                 theta_reason: reason)
  end

  def section(address) = outline[:sections].find { |s| s[:address] == address }

  # A chapter with its own override SETS the value here; a chapter without
  # one READS the quest's, and both carry the provenance of the row that
  # holds it.
  def test_a_chapter_override_and_a_quest_default_are_distinguishable
    own = chapter(position: 1, title: "the chapter with its own theta")
    inherit = chapter(position: 2, title: "the chapter that inherits")
    question(need: "a question under the override", at: -400, chapter_id: own)
    question(need: "a question under the inherited chapter", at: -300, chapter_id: inherit)

    set_quest_theta("balanced", set_by: "operator", reason: "the operator's default")
    override_chapter(own, "depth", set_by: "model", reason: "this chapter descends")

    overridden = section("1")[:theta]
    assert_equal "depth", overridden[:value]
    assert_equal "model", overridden[:set_by]
    assert_equal "this chapter descends", overridden[:reason]
    assert_equal "chapter", overridden[:set_on], "the value is stored on this section's own row"
    assert_equal false, overridden[:inherited], "false ONLY here"

    inherited = section("2")[:theta]
    assert_equal "balanced", inherited[:value]
    assert_equal "operator", inherited[:set_by]
    assert_equal "the operator's default", inherited[:reason]
    assert_equal "quest", inherited[:set_on], "the value is the quest's"
    assert_equal true, inherited[:inherited]
  end

  # A question section NEVER holds its own θ (there is no such column): it
  # reads its branch's root chapter, and `set_on` still says whose value it
  # is.
  def test_every_question_section_reads_its_branch_chapter_and_is_inherited
    own = chapter(position: 1)
    plain = chapter(position: 2)
    head = question(need: "the forking head", at: -500, chapter_id: own)
    question(need: "the elder branch", at: -400, parent_id: head)
    question(need: "the younger branch", at: -300, parent_id: head)
    filed = question(need: "a question beside the plain chapter", at: -200, chapter_id: plain)
    question(need: "its descent", at: -150, parent_id: filed)
    question(need: "its other descent", at: -100, parent_id: filed)

    set_quest_theta("breadth", set_by: "operator", reason: "the operator's default")
    override_chapter(own, "depth")

    question_sections = outline[:sections].reject { |s| s[:kind] == "chapter" }
    assert_equal 6, question_sections.size
    question_sections.each do |s|
      assert_equal true, s[:theta][:inherited], "every question section is inherited (#{s[:address]})"
    end

    assert_equal "depth", section("1.1")[:theta][:value], "beside the override: the chapter's"
    assert_equal "chapter", section("1.1")[:theta][:set_on]
    assert_equal "model", section("1.1")[:theta][:set_by]
    assert_equal "breadth", section("2.1")[:theta][:value], "beside the plain chapter: the quest's"
    assert_equal "quest", section("2.1")[:theta][:set_on]
    assert_equal "operator", section("2.1")[:theta][:set_by]
    assert_equal "breadth", section("2.1.1")[:theta][:value],
                 "a descent inherits its branch's resolution"
  end

  # The reader does not resolve θ itself: its values ARE the ONE resolver's,
  # at every admitted value (the guard test's "the guard IS the reader's
  # count" pattern).
  def test_the_sections_theta_is_the_one_resolvers
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    question(need: "one branch", at: -400, parent_id: head)
    question(need: "another branch", at: -300, parent_id: head)

    Kquest::Queries::Theta::THETAS.each do |theta|
      set_quest_theta(theta, set_by: "operator", reason: "the #{theta} dial")
      resolved = Kquest::Queries::Theta.new(conn: conn).chapters(quest_id: @quest_id).first
      document = outline
      chapter_section = document[:sections].find { |s| s[:kind] == "chapter" }
      assert_equal resolved[:theta], chapter_section[:theta][:value], "at theta=#{theta}"
      assert_equal resolved[:set_by], chapter_section[:theta][:set_by]
      assert_equal resolved[:reason], chapter_section[:theta][:reason]
      assert_equal resolved[:inherited], chapter_section[:theta][:inherited]
      assert_equal theta, chapter_section[:theta][:value], "the section rows follow the dial"
      assert_equal theta, section("1.1")[:theta][:value], "and so do the question sections"
    end
  end

  # §S4's last line / note §2.5's ∀θ ruling: nothing maps θ to a stance or to
  # a section's inclusion — a `rival`-stanced child is a section at every θ.
  def test_no_stance_or_inclusion_decision_reads_theta
    ch = chapter(position: 1)
    head = question(need: "a premise that will be contested", at: -500, chapter_id: ch)
    Kquest::Queries::Theta::THETAS.each_with_index do |theta, i|
      set_quest_theta(theta)
      %w[aspect refinement rival].each do |stance|
        question(need: "a #{stance} at #{theta}", at: -400 + i * 10 + i, parent_id: head,
                                                   kind: stance)
      end
    end

    Kquest::Queries::Theta::THETAS.each do |theta|
      set_quest_theta(theta)
      document = outline
      addresses = document[:sections].map { |s| s[:address] }
      assert_equal ["1", "1.1", "1.1.1", "1.1.2", "1.1.3", "1.1.4", "1.1.5", "1.1.6", "1.1.7",
                    "1.1.8", "1.1.9"], addresses,
                   "the outline's SHAPE is theta-free at theta=#{theta}"
      assert_includes document[:sections].map { |s| s[:title] }, "a rival at #{theta}",
                      "a rival-stanced child is a section at every theta"
    end
  end
end

Minitest.after_run { puts "OUTLINE_THETA_OK" }
