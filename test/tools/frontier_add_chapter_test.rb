# frozen_string_literal: true

require_relative "../support/tool_rig"

# I24 `map-visibility` (I05 DR-16) — frontier_add's `chapter_position=`:
# the one-call pose-and-file form. The entry is opened ALREADY FILED beside
# the chapter (the three columns `frontier_file` writes), the chapter
# resolved and validated BEFORE the write in the `frontier_file` order;
# omitted, the row is unfiled exactly as before; the re-add / duplicate-need
# laws are untouched.
class FrontierAddChapterTest < Minitest::Test
  include ToolRig

  def setup
    mint
    # I50 `proposal-unit` (§S4.1's door table): a ROOT-LEVEL filing beside a
    # chapter is the OPERATOR's own hand now — the agent proposes
    # (`propose chapter_position=`) and the operator disposes. This file tests
    # the FILING's shape, so it drives the door whose session that shape is
    # legal in; the agent-side refusal is `frontier_add_proposal_test.rb`'s.
    @session[:driver] = "operator"
    @claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                         seq: 1, text: "a posed claim")
    @tool = build_tool("frontier_add")
  end

  def chapter(position:, state: "active", title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  def entries = conn[:frontier_entries].where(quest_id: @quest_id).to_a

  def pose(**args)
    execute_tool(@tool, **{claim: "K1", need: "the underlying study", uncertainty: 4,
                           relevance: 5}.merge(args))
  end

  # ── the one-call filing ───────────────────────────────────────────────

  def test_chapter_position_opens_the_entry_already_filed
    ch = chapter(position: 2, title: "the hinge chapter")

    answer = pose(chapter_position: 2)

    assert_equal 1, entries.size
    row = entries.first
    assert_equal ch[:id], row[:chapter_id], "the same column frontier_file writes"
    assert_equal "model", row[:chapter_set_by]
    assert_equal "posed beside chapter 2", row[:chapter_reason],
                 "the provenance sentence names the pose when no reason is given"
    assert_equal "open", row[:state]
    # I48: the answer now names the question's OWN alias and its position; the
    # filing it performed is still announced.
    assert_includes answer, "frontier entry opened: Q1 (K1) — root, " \
                            "beside ch.2 \"the hinge chapter\"",
                    "the reply names Q<n> and the position (BRIEF §3)"
    assert_includes answer, "uncertainty=4 relevance=5 mass=20"
  end

  def test_reason_is_the_filings_audit_trail_when_given
    chapter(position: 3, title: "the third chapter")

    pose(chapter_position: 3, reason: "  the chapter's answer hinges on this study  ")

    assert_equal "the chapter's answer hinges on this study", entries.first[:chapter_reason],
                 "stripped — the reason is the filing's audit trail (frontier_file's law)"
  end

  def test_omitted_the_row_is_unfiled_exactly_as_before
    chapter(position: 2)
    answer = pose

    row = entries.first
    assert_nil row[:chapter_id]
    assert_nil row[:chapter_set_by]
    assert_nil row[:chapter_reason]
    assert_equal "frontier entry opened: Q1 (K1) — root, unfiled map — " \
                 "uncertainty=4 relevance=5 mass=20", answer,
                 "the landed answer's facts (scores/mass) plus the alias and the position"
  end

  def test_a_whitespace_reason_is_no_reason
    chapter(position: 1)

    pose(chapter_position: 1, reason: "   ")

    assert_equal "posed beside chapter 1", entries.first[:chapter_reason]
  end

  # ── the two chapter refusals — BEFORE any write ───────────────────────

  def test_unknown_chapter_refuses_before_the_write
    chapter(position: 2)

    assert_refusal("frontier_add", "unknown-chapter", slots: {chapter: "7"}, planted: ["7"]) do
      pose(chapter_position: 7)
    end
    assert_empty entries, "nothing written"
  end

  def test_a_non_integer_chapter_position_is_an_unknown_chapter
    assert_refusal("frontier_add", "unknown-chapter", slots: {chapter: "two"}, planted: ["two"]) do
      pose(chapter_position: "two")
    end
    assert_empty entries
  end

  def test_a_retired_chapter_refuses_before_the_write
    chapter(position: 3, state: "retired", title: "the old chapter")
    chapter(position: 4, state: "further_work", title: "the parked chapter")

    assert_refusal("frontier_add", "chapter-retired",
                   slots: {position: 3, title: "the old chapter", state: "retired"},
                   planted: ["the old chapter"]) do
      pose(chapter_position: 3)
    end
    assert_refusal("frontier_add", "chapter-retired",
                   slots: {position: 4, title: "the parked chapter", state: "further_work"},
                   planted: ["the parked chapter"]) do
      pose(chapter_position: 4)
    end
    assert_empty entries, "nothing written by either refusal"
  end

  def test_the_chapter_refusal_precedes_the_open_state_pre_checks
    chapter(position: 3, state: "retired", title: "the old chapter")
    pose(need: "a first need") # K1 now has an OPEN entry

    # frontier_file's order: the chapter is the structural referent, first
    error = assert_raises(Kquest::Engine::Error) do
      pose(need: "a second need", chapter_position: 3)
    end
    assert_equal "CHAPTER-RETIRED", Kquest::Tools::Texts.error_class("frontier_add", "chapter-retired")
    assert_equal error.message,
                 Kquest::Tools::Texts.refusal("frontier_add", "chapter-retired",
                                              position: 3, title: "the old chapter", state: "retired"),
                 "the chapter refusal fires before frontier-re-add"
    assert_equal 1, entries.size
  end

  def test_the_two_chapter_lines_are_the_frontier_file_lines
    %w[unknown-chapter chapter-retired].each do |class_id|
      assert_equal Kquest::Tools::Texts.frozen_refusal("frontier_file", class_id),
                   Kquest::Tools::Texts.frozen_refusal("frontier_add", class_id),
                   "#{class_id}: byte-identical to frontier_file's line (the order and the texts)"
    end
  end

  # ── the landed laws are untouched when a chapter is named ─────────────

  def test_the_re_add_law_is_untouched
    chapter(position: 2)
    pose(need: "a first need")

    assert_refusal("frontier_add", "frontier-re-add", slots: {alias: "K1"}, planted: ["K1"]) do
      pose(need: "a second need", chapter_position: 2)
    end
    assert_equal 1, entries.size
    assert_nil entries.first[:chapter_id], "the first pose was unfiled and stays so"
  end

  def test_the_duplicate_need_law_is_untouched
    chapter(position: 2)
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 2,
                                text: "another claim")
    execute_tool(@tool, claim: "K2", need: "the same open need string", uncertainty: 3,
                 relevance: 3, chapter_position: 2)

    assert_refusal("frontier_add", "duplicate-need",
                   slots: {located: "\"the same open need string\" on K2"},
                   planted: ["the same open need string", "K2"]) do
      pose(need: "the same open need string", chapter_position: 2)
    end
    assert_equal 1, entries.size
  end

  def test_the_conflict_triage_refuses_in_band_when_the_pre_checks_miss
    chapter(position: 2)
    # a CLOSED entry for the same claim and the same need: the open-only
    # pre-checks pass, the insert lands on uq_frontier_need, the triage
    # refuses — the I09 insurance, now with the filing columns on the insert.
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: @claim, need: "the underlying study",
      uncertainty: 2, relevance: 2, state: "closed", closed_at: Time.now, closure_type: "internal",
      spawned_by_phase_id: @session.fetch(:phase_id)
    )

    assert_refusal("frontier_add", "duplicate-need",
                   slots: {located: "\"the underlying study\" on K1"},
                   planted: ["the underlying study", "K1"]) do
      pose(chapter_position: 2)
    end
    assert_equal 1, entries.size
    assert_nil entries.first[:chapter_id], "the closed row was not touched"
  end

  def test_chapter_position_and_reason_are_the_tools_structural_keys
    assert_equal %w[claim need uncertainty relevance chapter_position reason],
                 Kquest::Tools::Fields::RESERVED.fetch("frontier_add")
  end
end
