# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outline_fixtures"
require "json"

# THE COVERAGE NUMBER, ITS SIGNAL NAMED, AND ITS HONEST LABEL (I49
# `contracted-outline`; BRIEF §3/§6 L3, §6 L24 named as the owner of what this
# is NOT; I49 G5/G6; §S5; AC5).
#
# The per-section number is the question-graph PROXY: `settled` / `partial` /
# `fresh` from the section's own questions' closure state (`v_question.state`,
# written by `frontier_close`) — the only per-section signal the machine
# holds, because a claim attaches to a CHAPTER and never to a question. So the
# claim-level signal rides at the chapter (`warrant:`, over
# `ChapterCoverage#effective_links` × `v_path_status`), and the payload's
# `label` block says both things in frozen sentences the page renders
# verbatim — the page cannot show the number without its limit.
class OutlineCoverageTest < Minitest::Test
  include OutlineFixtures

  def setup = outline_setup
  def teardown = outline_teardown
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def section(address) = outline[:sections].find { |s| s[:address] == address }

  # The three states from the chain's own question states, plus the chapter
  # rule for an empty chain — and `open`/`closed` counting the chain.
  def test_the_partition_comes_from_the_chains_own_states
    ch = chapter(position: 1)
    settled_head = question(need: "a settled head", at: -900, chapter_id: ch, state: "closed")
    question(need: "the settled head's closed child", at: -850, parent_id: settled_head,
             state: "closed")
    partial_head = question(need: "a partial head", at: -800, chapter_id: ch)
    question(need: "the partial head's closed child", at: -750, parent_id: partial_head,
             state: "closed")
    fresh_head = question(need: "a fresh fork", at: -700, chapter_id: ch)
    question(need: "its first open branch", at: -650, parent_id: fresh_head)
    question(need: "its second open branch", at: -600, parent_id: fresh_head)

    assert_equal "settled", section("1.1")[:section], "every question in the run is closed"
    assert_equal 0, section("1.1")[:open]
    assert_equal 2, section("1.1")[:closed]

    assert_equal "partial", section("1.2")[:section], "some closed, some open"
    assert_equal 1, section("1.2")[:open]
    assert_equal 1, section("1.2")[:closed]

    assert_equal "fresh", section("1.3")[:section], "none closed"
    assert_equal 1, section("1.3")[:open]
    assert_equal 0, section("1.3")[:closed]
    assert_equal "fresh", section("1.3.1")[:section]

    # A chapter's chain is empty, so its value is the sections below it: here
    # one settled, one partial, three fresh ⇒ partial.
    chapter_section = section("1")
    assert_equal [], chapter_section[:chain]
    assert_equal "partial", chapter_section[:section]
  end

  def test_a_chapter_with_nothing_below_it_is_fresh
    chapter(position: 1, title: "an empty chapter")
    assert_equal "fresh", section("1")[:section]
  end

  # The totals: over the WHOLE outline, with `owed` / `with_content` scoped by
  # L3's predicate — the chapters' own `active` state, the same one
  # `ChapterCoverage#unbuilt` reads.
  def test_the_totals_over_an_all_active_outline
    ch = chapter(position: 1)
    settled_head = question(need: "a settled head", at: -900, chapter_id: ch, state: "closed")
    question(need: "the settled head's closed child", at: -850, parent_id: settled_head,
             state: "closed")
    partial_head = question(need: "a partial head", at: -800, chapter_id: ch)
    question(need: "the partial head's closed child", at: -750, parent_id: partial_head,
             state: "closed")
    fresh_head = question(need: "a fresh fork", at: -700, chapter_id: ch)
    question(need: "its first open branch", at: -650, parent_id: fresh_head)
    question(need: "its second open branch", at: -600, parent_id: fresh_head)

    totals = outline[:totals]
    assert_equal 6, totals[:sections], "the chapter, two runs and the fork's three sections"
    assert_equal 1, totals[:settled]
    assert_equal 2, totals[:partial], "the partial run and the chapter above it"
    assert_equal 3, totals[:fresh]
    assert_equal totals[:partial] + totals[:fresh], totals[:owed],
                 "every chapter is active: what is owed is every unsettled section"
    assert_equal totals[:partial] + totals[:settled], totals[:with_content]
    assert_equal 0, totals[:out_of_scope]
  end

  # A `further_work` and a `retired` chapter owe nothing (L3; SettleQueue's
  # words): their sections are in `sections` and in `out_of_scope`, and they
  # move neither `owed` nor `with_content`. Stated as a consequence of the
  # frozen shape: `totals.partial`/`fresh` are whole-outline, `owed` is
  # active-chapter-scoped, so the two agree only when nothing is out of scope.
  def test_out_of_scope_sections_are_counted_and_never_owed
    active = chapter(position: 1)
    settled_head = question(need: "a settled head", at: -900, chapter_id: active, state: "closed")
    question(need: "its closed child", at: -850, parent_id: settled_head, state: "closed")
    question(need: "an unsettled question", at: -820, chapter_id: active)
    later = chapter(position: 2, state: "further_work")
    question(need: "a question owed later", at: -800, chapter_id: later)
    dropped = chapter(position: 3, state: "retired")
    question(need: "a question never owed", at: -700, chapter_id: dropped)

    totals = outline[:totals]
    assert_equal 7, totals[:sections], "chapters 1, 2, 3 plus their sections"
    assert_equal 4, totals[:out_of_scope],
                 "the further_work chapter and the retired one, with their sections"
    assert_equal 2, totals[:owed],
                 "only the ACTIVE chapter's unsettled sections are owed (its own row and the fresh one)"
    assert_equal 2, totals[:with_content], "the settled run and the chapter row above it"
    assert_equal({sections: 7, settled: 1, partial: 1, fresh: 5, owed: 2, with_content: 2,
                  out_of_scope: 4}, totals)
    assert_equal({position: 2, title: "chapter 2", state: "further_work"}, section("2")[:chapter])
    assert_equal "fresh", section("2")[:section], "an out-of-scope section still carries its number"
    assert_equal({position: 3, title: "chapter 3", state: "retired"}, section("3")[:chapter])
  end

  # The chapter warrant: the EFFECTIVE association (`chapter_claims ∪
  # built_for`) × `v_path_status`. A claim minted `built_for` a chapter counts
  # while UNLINKED (and stops double counting once linked); a terminal claim
  # counts in `terminal` and NOT in `open`; a claim whose derivation path
  # closes counts in `path_closed`.
  def test_the_chapter_warrant_is_the_effective_association_tallied
    ch = chapter(position: 1, title: "the warranted chapter")
    bare = chapter(position: 2, title: "a chapter with no claims")
    count_only = chapter(position: 3, title: "a chapter whose claim is linked")

    minted = claim_built_for(ch, seq: 1)                       # built_for, unlinked
    terminal = claim(seq: 2, text: "a terminal claim",
                     terminal: "primary-empirical")            # has_terminal
    link(ch, terminal)
    leaf = claim(seq: 3, text: "a claim that derives to a terminal",
                 terminal: "definitional-mathematical")
    derived = claim(seq: 4, text: "a claim whose path closes")
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id,
                                    claim_id: derived, parent_claim_id: leaf, position: 1)
    link(ch, derived)

    linked_built_for = claim_built_for(count_only, seq: 5)
    link(count_only, linked_built_for)

    assert_equal({claims: 3, terminal: 1, path_closed: 1, open: 1}, section("1")[:warrant],
                 "the built_for claim counts unlinked; the terminal one is not open; " \
                 "the derived one is path_closed, not open")
    assert_equal({claims: 0, terminal: 0, path_closed: 0, open: 0}, section("2")[:warrant],
                 "a chapter with no claims carries the zero shape, never nil")
    assert_equal 1, section("3")[:warrant][:claims],
                 "a built_for claim LINKED once counts once (the union is DISTINCT)"
    _ = minted

    question(need: "a question under the warranted chapter", at: -400, chapter_id: ch)
    assert_nil section("1.1")[:warrant], "a QUESTION section carries no warrant — claims are chapter-scoped"
    _ = minted
  end

  # §S5.5: the labels are the frozen sentences — the server says the words,
  # the page detects nothing. Each names the signal it reports and, where the
  # number is a proxy, who owns the real thing.
  def test_the_labels_are_frozen_and_name_their_limit
    labels = outline[:label]
    assert_equal %i[sections coverage warrant map], labels.keys

    assert_includes labels[:sections], "each surviving question is a section"
    assert_includes labels[:sections], "contracted to its deepest question"
    assert_includes labels[:sections], "BRIEF §6 L22", "the law it serves is named"

    coverage = labels[:coverage]
    assert_includes coverage, "frontier_entries.state", "the SIGNAL is named"
    assert_includes coverage, "settled"
    assert_includes coverage, "partial"
    assert_includes coverage, "fresh"
    assert_includes coverage, "PROXY", "the limit is on the surface, not in prose"
    assert_includes coverage, "V4", "the real owner is named"
    assert_includes coverage, "L24"
    assert_includes coverage, "not a draft count"

    warrant = labels[:warrant]
    assert_includes warrant, "CHAPTER"
    assert_includes warrant, "claims.built_for_chapter_id"
    assert_includes warrant, "chapter_claims"
    assert_includes warrant, "never to a question"
    assert_includes warrant, "fabrication"

    assert_includes labels[:map], "map"
    assert_includes labels[:map], "not owed"

    # No label is a placeholder and none has trailing whitespace (the page
    # renders them verbatim, so a stray newline would be visible).
    labels.each do |key, sentence|
      assert_kind_of String, sentence
      refute_empty sentence.strip
      assert_equal sentence.rstrip, sentence, "#{key}: no trailing whitespace"
    end
    # The labels survive the JSON round trip the request stack applies —
    # byte for byte, key for key.
    assert_equal labels.transform_keys(&:to_s), JSON.parse(JSON.generate(labels))
  end
end

Minitest.after_run { puts "OUTLINE_COVERAGE_OK" }
