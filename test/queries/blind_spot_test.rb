# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outline_fixtures"
require_relative "../../lib/kquest/queries/blind_spot"

# THE BLIND-SPOT METRIC (I59 `rivals` §S1.5; AC4, BRIEF §6 L23 as amended):
# one reader, the sections in document order, the map's own row, and the
# quest's sum (Σ sections + map = the quest's two numbers, by construction).
# A closed rival counts as considered (its closure is the record); a STAGED
# rival does not (a staged row is not scope — accepting it flips the number).
# A capped document is read WHOLE. The read writes nothing; the public
# surface is `call` alone.
class BlindSpotTest < Minitest::Test
  include OutlineFixtures

  def setup
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    outline_setup
  end

  def teardown
    outline_teardown
    puts format("BLIND_SPOT_WALL %-57s %.3fs", name,
                Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0)
  end
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def reader = @reader ||= Kquest::Queries::BlindSpot.new(conn: conn)

  def read(outline: nil) = reader.call(quest_id: @quest_id, outline: outline)

  # A CLOSED rival root-level filing beside a chapter (the chapter's rival
  # child — `chapter_id`, `parent_id NULL`, the rival stance triple whole).
  def rival_filing(chapter_id:, need:, at: 0, state: "closed")
    id = question(need: need, at: at, chapter_id: chapter_id, state: state)
    conn[:frontier_entries].where(id: id).update(
      expansion_kind: "rival", expansion_set_by: "model", expansion_reason: "an alternative reading"
    )
    id
  end

  # THE §G7 FIXTURE: chapter 1 with question A (an OPEN rival and a CLOSED
  # refinement under it), question B closed beside it; chapter 2 with a CLOSED
  # rival filing beside it; a map root with a STAGED rival under it.
  def build_rivals_graph
    ch1 = chapter(position: 1, title: "chapter one")
    ch2 = chapter(position: 2, title: "chapter two")
    a = question(need: "the question A", at: -50, chapter_id: ch1)
    question(need: "the open rival of A", at: -40, parent_id: a, kind: "rival")
    question(need: "the closed refinement of A", at: -30, parent_id: a,
             kind: "refinement", state: "closed")
    question(need: "the question B", at: -20, chapter_id: ch1, state: "closed")
    rival_filing(chapter_id: ch2, need: "the rival of chapter two", at: -10)
    map_root = question(need: "the map root", at: -5)
    question(need: "the staged rival of the map root", at: -4, parent_id: map_root,
             kind: "rival", state: "proposed")
  end

  # ── the §G7 numbers ────────────────────────────────────────────────────

  def test_the_quest_the_sections_and_the_map_read_the_fixture
    build_rivals_graph

    payload = read

    assert_equal({questions: 8, without_rival: 6, considered: 2}, payload.fetch(:quest))
    assert_equal %w[1 1.1 1.1.1 1.1.2 1.2 2 2.1],
                 payload.fetch(:sections).map { |s| s.fetch(:address) },
                 "the sections in document order"
    assert_equal({"1" => 1, "1.1" => 0, "1.1.1" => 1, "1.1.2" => 1, "1.2" => 1,
                  "2" => 0, "2.1" => 1},
                 payload.fetch(:sections).to_h { |s| [s.fetch(:address), s.fetch(:without_rival)] })
    assert_equal({questions: 1, without_rival: 1}, payload.fetch(:map))
    # Σ sections + map = the quest's two numbers
    assert_equal payload.fetch(:quest).fetch(:questions),
                 payload.fetch(:sections).sum { |s| s.fetch(:questions) } + payload.fetch(:map).fetch(:questions)
    assert_equal payload.fetch(:quest).fetch(:without_rival),
                 payload.fetch(:sections).sum { |s| s.fetch(:without_rival) } + payload.fetch(:map).fetch(:without_rival)
    assert_equal payload.fetch(:quest).fetch(:questions) -
                 payload.fetch(:quest).fetch(:without_rival),
                 payload.fetch(:quest).fetch(:considered)
  end

  def test_a_closed_rival_counts_and_a_staged_one_does_not_until_accepted
    build_rivals_graph

    assert_equal 2, read.fetch(:quest).fetch(:considered),
                 "the open rival under A and the closed filing beside ch.2 — the staged one not"

    conn[:frontier_entries].where(need: "the staged rival of the map root").update(state: "open")
    accepted = read

    assert_equal({questions: 9, without_rival: 6, considered: 3}, accepted.fetch(:quest),
                 "the accepted rival is a question in scope without a rival of its own")
    assert_equal({questions: 2, without_rival: 1}, accepted.fetch(:map),
                 "the map root became considered; the accepted rival rides under map")
  end

  def test_a_capped_document_is_read_whole
    build_rivals_graph

    whole = read
    capped_payload = Kquest::Queries::ContractedOutline.new(conn: conn)
                                                   .call(quest_id: @quest_id, cap: 2)
    assert_operator capped_payload.fetch(:more), :>, 0, "the fixture was capped for real"
    capped = read(outline: capped_payload)

    assert_equal whole.fetch(:quest), capped.fetch(:quest),
                 "the metric is whole or it is not the metric"
    assert_equal whole.fetch(:sections), capped.fetch(:sections)
    assert_equal whole.fetch(:map), capped.fetch(:map)
  end

  def test_the_read_writes_nothing
    build_rivals_graph
    before = {questions: conn[:frontier_entries].where(quest_id: @quest_id).count,
              chapters: conn[:chapters].where(quest_id: @quest_id).count}

    read

    assert_equal before,
                 {questions: conn[:frontier_entries].where(quest_id: @quest_id).count,
                  chapters: conn[:chapters].where(quest_id: @quest_id).count},
                 "the metric is derived, never stored (L17)"
  end

  def test_the_public_surface_is_call_alone
    assert_equal [:call], Kquest::Queries::BlindSpot.public_instance_methods(false),
                 "no gate, no route, no second entry point"
  end

  def test_the_label_names_what_the_number_is
    build_rivals_graph
    payload = read
    assert_equal Kquest::Queries::BlindSpot::LABEL, payload.fetch(:label)
    assert_includes payload.fetch(:label), "counted, never refused"
  end
end

Minitest.after_run { puts "BLIND_SPOT_OK" }
