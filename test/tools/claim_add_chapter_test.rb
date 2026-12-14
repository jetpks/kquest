# frozen_string_literal: true

require_relative "../support/tool_rig"

# I25 `build-provenance` (I01 DR-30 — ruling B′, β): `claim_add
# chapter_position=` records WHICH QUESTION the builder was answering when it
# minted the claim — `claims.built_for_chapter_id`, provenance, never the
# association. The chapter is resolved and validated BEFORE the dedup probe
# and the insert; omitted, the row is byte-identical to before.
class ClaimAddChapterTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @tool = build_tool("claim_add")
  end

  def chapter(position:, state: "active", title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  def claims = conn[:claims].where(quest_id: @quest_id)

  def test_chapter_position_stamps_the_claim_with_its_question
    ch = chapter(position: 2, title: "the hinge question")

    answer = execute_tool(@tool, text: "a claim minted for chapter 2", chapter_position: 2)

    row = claims.first
    assert_equal ch[:id], row[:built_for_chapter_id], "β: which question the builder was answering"
    assert_includes answer, "K1 created"
    assert_includes answer, 'built for ch.2 "the hinge question"'
    assert_empty conn[:chapter_claims].where(quest_id: @quest_id).to_a,
                 "provenance, NEVER the association — chapter_claims untouched (ruling B′)"
  end

  def test_omitted_the_row_is_null_byte_identical_to_before
    chapter(position: 1)

    answer = execute_tool(@tool, text: "a claim minted outside any question")

    assert_nil claims.first[:built_for_chapter_id]
    refute_includes answer, "built for", "the landed answer line carries nothing new"
  end

  def test_unknown_chapter_refuses_before_the_write
    chapter(position: 1)

    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(@tool, text: "a claim for a chapter that does not exist", chapter_position: 9)
    end

    assert_equal "UNKNOWN-CHAPTER", err.error_class
    assert_equal Kquest::Tools::Texts.refusal("frontier_file", "unknown-chapter", chapter: "9"), err.message,
                 "byte-identical to frontier_file's line"
    assert_empty claims.to_a, "refused BEFORE the insert"
  end

  def test_retired_chapter_refuses_before_the_write
    chapter(position: 3, state: "retired", title: "a retired question")

    err = assert_raises(Kquest::Engine::Error) do
      execute_tool(@tool, text: "a claim for a retired chapter", chapter_position: 3)
    end

    assert_equal "CHAPTER-RETIRED", err.error_class
    assert_equal Kquest::Tools::Texts.refusal("frontier_file", "chapter-retired",
                                              position: 3, title: "a retired question", state: "retired"), err.message
    assert_empty claims.to_a
  end

  # I60 D9 re-aims this pin BY NAME: the `basis` parameter joins claim_add's
  # advertised schema — the shorthand terminal:"<T>" needs a top-level basis
  # (the natural shape the finding measured; the shorthand refuses without
  # it). chapter_position stays the ONE structural key.
  def test_the_parameter_is_structural_and_advertised
    assert_equal %w[basis chapter_position terminal text], @tool.parameters.fetch("properties").keys.sort
    assert_equal ["text"], @tool.parameters.fetch("required")
    assert_equal %w[chapter_position], Kquest::Tools::Fields::RESERVED.fetch("claim_add"),
                 "a structural key — never a claim field value (LEGAL_FIELDS untouched)"
    assert_equal %w[text terminal], Kquest::Tools::Fields::LEGAL_FIELDS.fetch("claim")
  end

  def test_a_string_chapter_position_is_read_as_its_integer
    chapter(position: 2)
    execute_tool(@tool, text: "a claim whose position arrived as a string", chapter_position: "2")
    assert_equal 2, conn[:chapters].where(id: claims.first[:built_for_chapter_id]).first[:position]
  end
end
