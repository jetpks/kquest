# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outline_fixtures"

# `staged:` — THE ONE KEY I51 ADDS TO THE OUTLINE (I51 `briefing-pen`; AC8,
# Spec §S5.1, note §2.8, BRIEF §6 L22). A staged row is not a section, so the
# `proposed` chapters ride BESIDE the document in their own list, in `position`
# order, with their stance — and every other cell of the payload is unchanged
# by their existence (the twice-built identity: the payload computed on a graph
# WITH a staged row equals the same computation without it, except `staged`).
#
# The briefing page renders `sections` through the same component the Report tab
# and the frontier panel mount, and `staged` under its own heading: three
# surfaces, ONE value.
class OutlineStagedTest < Minitest::Test
  include OutlineFixtures

  def setup = outline_setup
  def teardown = outline_teardown
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def staged_chapter(position:, title:, intent: nil, kind: nil, set_by: nil, reason: nil)
    chapter(position: position, title: title, state: "proposed").tap do |id|
      next unless kind

      conn[:chapters].where(id: id).update(intent: intent, expansion_kind: kind,
                                           expansion_set_by: set_by, expansion_reason: reason)
    end
  end

  # ── the key's own shape ────────────────────────────────────────────────

  def test_the_payload_carries_the_staged_chapters_in_position_order_with_their_stance
    chapter(position: 1, title: "the accepted chapter")
    staged_chapter(position: 3, title: "the second staged", intent: "what it asks",
                   kind: "refinement", set_by: "model", reason: "strictly narrower")
    staged_chapter(position: 2, title: "the first staged", intent: "the earlier cut",
                   kind: "aspect", set_by: "operator", reason: "another face of the topic")

    staged = outline.fetch(:staged)

    assert_equal [2, 3], staged.map { |r| r.fetch(:position) },
                 "position order — the same order the document uses"
    assert_equal ["the first staged", "the second staged"], staged.map { |r| r.fetch(:title) }
    assert_equal ["the earlier cut", "what it asks"], staged.map { |r| r.fetch(:intent) }
    assert_equal %w[proposed proposed], staged.map { |r| r.fetch(:state) }
    assert_equal({kind: "aspect", set_by: "operator", reason: "another face of the topic"},
                 staged.first.fetch(:expansion), "the stance rides whole (its why with it)")
  end

  def test_a_staged_row_without_a_stance_carries_nil_not_an_empty_triple
    staged_chapter(position: 1, title: "the staged root")

    assert_nil outline.fetch(:staged).first.fetch(:expansion),
               "NULL means no stance recorded, never a fabricated one"
  end

  def test_an_empty_quest_carries_an_empty_list_never_nil
    assert_equal [], outline.fetch(:staged),
                 "the page can iterate it without a nil guard (the `rollups` convention)"
  end

  # ── the twice-built identity (AC8's method) ────────────────────────────

  # The same graph twice, in two rolled-back savepoints on ONE quest: with and
  # without a staged chapter. Everything but `staged` is JSON-equal.
  def test_a_staged_row_moves_nothing_but_the_staged_key
    clean = conn.transaction(rollback: :always) do
      build_graph
      JSON.generate(outline.reject { |k, _| k == :staged })
    end
    staged = conn.transaction(rollback: :always) do
      build_graph
      staged_chapter(position: 9, title: "the staged root", intent: "the staged question",
                     kind: "aspect", set_by: "model", reason: "the proposer's why")
      JSON.generate(outline.reject { |k, _| k == :staged })
    end

    assert_equal clean, staged,
                 "every cell but `staged` is unchanged — a staged row is not scope (note §2.8)"
  end

  def test_no_staged_row_appears_among_the_sections
    build_graph
    staged_chapter(position: 9, title: "the staged root")

    payload = outline

    refute_includes payload.fetch(:sections).map { |s| s[:title] }, "the staged root"
    refute_includes payload.fetch(:sections).map { |s| s.dig(:chapter, :position) }, 9
    assert_equal 4, payload.fetch(:totals).fetch(:sections),
                 "and no total counts it (two chapters + two question sections)"
  end

  private

  # The accepted-scope graph the identity walks: two chapters, three questions,
  # a warrant and a θ — enough that a staged row would move SOMETHING if the
  # exclusion were missing.
  def build_graph
    c1 = chapter(position: 1, title: "the first chapter")
    c2 = chapter(position: 2, title: "the second chapter")
    root = question(need: "the root-level question", at: -30, chapter_id: c1)
    question(need: "the descent", at: -20, parent_id: root)
    question(need: "the second chapter's question", at: -10, chapter_id: c2)
    claim_built_for(c1, seq: 1)
  end
end

Minitest.after_run { puts "OUTLINE_STAGED_OK" }
