# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../../lib/kquest/queries/question_tree"

# THE LISTING NAMES THE TREE POSITION (I48 `question-tree`; BRIEF §3, §6
# L17/L20; AC6). Every line opens with the question's own alias (`Q<n>`), its
# subject claim's `K<m>` follows WHEN it has one, and the position cell says
# where the question sits: beside its branch's chapter (root or descent) or on
# the map. The cursor is the line's FIRST TOKEN — a `Q<n>` (a `K<n>` still
# resolves the question whose subject claim is that K); `question=` is the
# TRAIL mode (the ancestry root→self plus the live descendants), exclusive of
# `after=`/`filed=`.
class FrontierListTreeTest < Minitest::Test
  include ToolRig

  CAP = {"ui.listing_cap.frontier" => 50}.freeze

  def setup
    mint
    @tool = build_tool("frontier_list", config: default_config.merge(CAP))
    @tree = Kquest::Queries::QuestionTree.new(conn: conn)
  end

  def chapter(position:, title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def question(need:, u: 3, r: 3, at: 0, chapter_position: nil, parent_id: nil, claim_seq: nil)
    row = {user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: u, relevance: r,
           state: "open", spawned_by_phase_id: @session.fetch(:phase_id),
           opened_at: Time.now + at, parent_id: parent_id}
    if claim_seq
      row[:claim_id] = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                                   seq: claim_seq, text: "claim #{claim_seq}")
    end
    if chapter_position
      row[:chapter_id] = conn[:chapters].where(quest_id: @quest_id, position: chapter_position).first[:id]
      row[:chapter_set_by] = "model"
    end
    if parent_id
      row[:expansion_kind] = "refinement"
      row[:expansion_set_by] = "model"
      row[:expansion_reason] = "why"
    end
    conn[:frontier_entries].insert(row)
  end

  def list(**args) = execute_tool(@tool, **args)

  def alias_of(id) = "Q#{@tree.position(entry_id: id)[:question_seq]}"

  # All four shapes, in mass order: a filed root (25), its descent (16), a map
  # root (9), a map descent (4).
  def plant
    chapter(position: 3, title: "what the signatures prove")
    root = question(need: "the filed root", u: 5, r: 5, at: -400, chapter_position: 3, claim_seq: 7)
    descent = question(need: "its descent", u: 4, r: 4, at: -300, parent_id: root, claim_seq: 8)
    map_root = question(need: "the map root", u: 3, r: 3, at: -200)
    map_descent = question(need: "its map descent", u: 2, r: 2, at: -100, parent_id: map_root)
    [root, descent, map_root, map_descent]
  end

  def test_every_line_opens_with_the_alias_and_carries_the_position_cell
    root, descent, map_root, map_descent = plant
    lines = list.lines.map(&:chomp)

    assert_equal "#{alias_of(root)} (K7) the filed root (u5 r5 mass25) " \
                 "[beside ch.3 \"what the signatures prove\" · root]", lines[0]
    assert_equal "#{alias_of(descent)} (K8) its descent (u4 r4 mass16) " \
                 "[beside ch.3 \"what the signatures prove\" · " \
                 "descent from #{alias_of(root)} (refinement, depth 2)]", lines[1]
    assert_equal "#{alias_of(map_root)} the map root (u3 r3 mass9) [unfiled · map root]", lines[2]
    assert_equal "#{alias_of(map_descent)} its map descent (u2 r2 mass4) " \
                 "[unfiled · descent from #{alias_of(map_root)} (refinement, depth 1)]", lines[3]
  end

  def test_the_filed_filter_reads_the_effective_root
    root, descent, = plant
    filed = list(filed: true).lines.map(&:chomp)
    assert_equal 2, filed.size, "a descent counts as filed because its branch does"
    assert filed.any? { |l| l.start_with?(alias_of(root)) }
    assert filed.any? { |l| l.start_with?(alias_of(descent)) }

    unfiled = list(filed: false).lines.map(&:chomp)
    assert_equal 2, unfiled.size
    assert(unfiled.none? { |l| l.include?("beside ch.") })
  end

  def test_the_q_cursor_resumes_and_a_k_cursor_still_resolves
    root, descent, map_root, = plant
    resumed = list(after: alias_of(descent)).lines.map(&:chomp)
    assert_equal 2, resumed.size
    assert resumed[0].start_with?(alias_of(map_root)), "the Q cursor is the line's first token"

    by_k = list(after: "K8").lines.map(&:chomp)
    assert_equal 2, by_k.size, "a K-cursor resolves the open question whose subject claim is that K"
    assert by_k[0].start_with?(alias_of(map_root))
    _ = root
  end

  def test_the_cap_note_resumes_with_the_q_cursor
    plant
    capped = list_with_cap(2)
    assert_includes capped, "resume with after:\"Q2\"", "the cap note names the alias, not a K"
    assert_includes capped, "(+2 more)"
  end

  def list_with_cap(cap)
    execute_tool(build_tool("frontier_list", config: default_config.merge("ui.listing_cap.frontier" => cap)))
  end

  def test_the_trail_mode_renders_the_ancestry_and_the_live_descendants
    root, descent, = plant
    # a live grandchild and a CLOSED one below the descent: the trail's
    # descendant read is `live: true`, so the closed child is excluded.
    grand = question(need: "a grandchild", u: 1, r: 1, at: -500, parent_id: descent)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, need: "a closed grandchild",
                                   uncertainty: 1, relevance: 1, state: "closed",
                                   closed_at: Time.now, closure_type: "internal",
                                   spawned_by_phase_id: @session.fetch(:phase_id),
                                   opened_at: Time.now - 600, parent_id: descent,
                                   expansion_kind: "rival", expansion_set_by: "model",
                                   expansion_reason: "contested")

    out = list(question: alias_of(descent))
    lines = out.lines.map(&:chomp)
    assert_equal "TRAIL: #{alias_of(root)} \"the filed root\" › #{alias_of(descent)} (refinement)",
                 lines[0]
    assert_match(/\ADESCENDANTS \(1 live\): /, lines[1],
                 "the live subtree below the descent; the closed child is not live")
    assert_includes lines[1], "#{alias_of(grand)} (refinement, depth 3)"
  end

  def test_the_trail_shows_the_whole_branch_from_a_root
    root, descent, = plant
    out = list(question: alias_of(root))
    lines = out.lines.map(&:chomp)
    assert_equal "TRAIL: #{alias_of(root)} \"the filed root\"", lines[0]
    assert_match(/\ADESCENDANTS \(1 live\): #{Regexp.escape(alias_of(descent))} \(refinement, depth 2\)/,
                 lines[1])
  end

  def test_the_trail_mode_is_exclusive_of_the_listing_parameters
    root, = plant
    assert_refusal("frontier_list", "question-mode",
                   slots: {got: "filed:"}, planted: ["filed:", "question="]) do
      list(question: alias_of(root), filed: true)
    end
    assert_refusal("frontier_list", "question-mode", slots: {got: "after:"}, planted: ["after:"]) do
      list(question: alias_of(root), after: "Q1")
    end
  end

  def test_an_unknown_alias_in_the_trail_mode_is_taught
    assert_refusal("frontier_list", "unknown-question", slots: {id: "Q42"}, planted: ["Q42"]) do
      list(question: "Q42")
    end
  end
end

Minitest.after_run { puts "QUESTION_LIST_OK" }
