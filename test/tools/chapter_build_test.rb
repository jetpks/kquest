# frozen_string_literal: true

require_relative "../support/tool_rig"

# I25 `build-provenance` (I01 DR-30 — ruling B′, γ; I05 DR-17): `chapter_build
# chapter_position=<N> note=<one sentence>` = "this round worked question N".
# One append-only `chapter_builds` row per chapter per phase; the idempotent
# re-declare; the three teaching refusals; the answer's coverage line.
class ChapterBuildTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @tool = build_tool("chapter_build")
  end

  def chapter(position:, state: "active", title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  def builds = conn[:chapter_builds].where(quest_id: @quest_id)

  def declare(**args)
    execute_tool(@tool, **{chapter_position: 2, note: "worked question 2: one claim minted"}.merge(args))
  end

  def test_the_declaration_writes_one_row_in_the_calling_phase
    ch = chapter(position: 2, title: "the second question")

    answer = declare

    assert_equal 1, builds.count
    row = builds.first
    assert_equal ch[:id], row[:chapter_id]
    assert_equal @session[:phase_id], row[:phase_id], "phase = the calling session's phase"
    assert_equal "worked question 2: one claim minted", row[:note]
    assert_equal "chapter_build: chapter 2 (\"the second question\") declared built this round — " \
                 "worked question 2: one claim minted", answer.lines.first.chomp
  end

  def test_the_answer_ends_with_the_coverage_reading
    chapter(position: 2)
    answer = declare
    lines = answer.lines.map(&:chomp)
    assert_equal 2, lines.size
    assert_equal "built: yes — declared ×1 · built-for claims ×0 · filed needs ×0 · chapter_claims links ×0", lines.last
  end

  def test_a_second_declaration_in_the_same_phase_is_idempotent_and_keeps_the_first_note
    chapter(position: 2)
    declare
    answer = declare(note: "a second try with a different note")

    assert_equal 1, builds.count, "one row per chapter per phase"
    assert_equal "worked question 2: one claim minted", builds.first[:note], "the note is NOT rewritten"
    assert_includes answer, "chapter 2 (\"chapter 2\") was already declared this round — worked question 2: one claim minted"
    assert_match(/built: yes — declared ×1/, answer.lines.last)
  end

  def test_a_new_phase_declares_again_the_history_is_per_round
    ch = chapter(position: 2)
    declare
    next_phase = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                      round_no: 2, attempt_no: 1, state: "pending")
    @session[:phase_id] = next_phase
    declare(note: "round two worked it again")

    assert_equal 2, builds.where(chapter_id: ch[:id]).count
  end

  def test_note_empty_refuses_before_any_write
    chapter(position: 2)
    err = assert_raises(Kquest::Engine::Error) { declare(note: "   ") }
    assert_equal "NOTE-EMPTY", err.error_class
    assert_empty builds.to_a
  end

  def test_unknown_chapter_refuses_before_any_write
    chapter(position: 1)
    err = assert_raises(Kquest::Engine::Error) { declare(chapter_position: 7) }
    assert_equal "UNKNOWN-CHAPTER", err.error_class
    assert_equal Kquest::Tools::Texts.refusal("frontier_file", "unknown-chapter", chapter: "7"), err.message
    assert_empty builds.to_a
  end

  def test_retired_chapter_refuses_before_any_write
    chapter(position: 2, state: "further_work")
    err = assert_raises(Kquest::Engine::Error) { declare }
    assert_equal "CHAPTER-RETIRED", err.error_class
    assert_empty builds.to_a
  end

  def test_the_tool_is_registered_mutates_and_rides_the_phase_surface
    assert_equal "ChapterBuild", Kquest::Tools::TOOL_CLASSES.fetch("chapter_build")
    assert_includes Kquest::Tools::Texts.tool_names, "chapter_build"
    assert @tool.mutates?
    assert_equal %w[chapter_position note], @tool.parameters.fetch("properties").keys.sort
    assert_equal %w[chapter_position note], @tool.parameters.fetch("required")
    assert_includes Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE, "chapter_build",
                    "a tool absent from the phase surface is not callable in a phase"
    assert_includes @tool.description, '"chapter_position": 3', "the fixture canonical call IS the description (T-CALL)"
  end
end
