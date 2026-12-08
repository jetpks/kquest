# frozen_string_literal: true

require_relative "../support/tool_rig"

# EVERY FILING CARRIES THE STANCE IT CHOSE (I56 `stop-dial-conformance`;
# Spec §S7, AC6) — proved through the REAL tools and read back through the
# GRAPH instrument (§S7.5): ONE SQL statement, per quest, counting the stance
# by EDGE SHAPE — `root_chapter` (chapters.expansion_*), `root_filing`
# (frontier_entries with chapter_id SET and parent_id NULL), `descent`
# (parent_id SET) — grouped by `expansion_kind` and `expansion_set_by`. The
# test plants one of each through the real `propose` / `frontier_add` /
# `dispose` and asserts the tally, and asserts the descent and root-chapter
# arms read exactly as at base. NO reader object is created (a query object
# with no production caller would violate the one-reader rule — the
# instrument is SQL in a test, §G7 D11). All keyless.
class RootFilingStanceTest < Minitest::Test
  include ToolRig

  # The instrument (§S7.5): stance by edge shape, per quest, grouped by kind
  # and setter — ONE statement over the graph, never a reader object.
  INSTRUMENT = <<~SQL.freeze
    SELECT 'root_chapter' AS edge_shape, expansion_kind, expansion_set_by, count(*) AS n
      FROM chapters WHERE quest_id = :quest_id AND expansion_kind IS NOT NULL
     GROUP BY expansion_kind, expansion_set_by
    UNION ALL
    SELECT CASE WHEN parent_id IS NOT NULL THEN 'descent' ELSE 'root_filing' END,
           expansion_kind, expansion_set_by, count(*)
      FROM frontier_entries WHERE quest_id = :quest_id AND expansion_kind IS NOT NULL
     GROUP BY 1, expansion_kind, expansion_set_by
    UNION ALL
    SELECT 'stanceless', NULL, NULL, count(*)
      FROM frontier_entries WHERE quest_id = :quest_id AND expansion_kind IS NULL
     GROUP BY 1, 2, 3
  SQL

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    mint
    # the mover's session drives the setter (§S7.2c): the operator's door
    @session[:driver] = "operator"
    conn[:phases].where(id: @session[:phase_id]).update(kind: "settle")
  end

  def tally
    conn.fetch(INSTRUMENT, quest_id: @quest_id).to_a
        .map { |r| [r[:edge_shape], r[:expansion_kind], r[:expansion_set_by], r[:n]] }
        .sort
  end

  def propose_chapter(title: "the moved chapter")
    tool = build_tool("propose")
    Sync { tool.execute(question: "what does the sample prove?", title: title,
                        expansion: "refinement", reason: "the mover sharpens the question") }
    conn[:chapters].where(quest_id: @quest_id).order(:position).last
  end

  # one of each, through the REAL tools (§S7.5): a root CHAPTER (propose), a
  # ROOT FILING (frontier_add with chapter_position= + expansion= + reason=),
  # a DESCENT (frontier_add with parent=), and an operator OVERRIDE on the
  # staged filing (dispose accept with expansion= + reason=).
  def plant_all_three_shapes
    propose_chapter
    Sync { build_tool("dispose").execute(position: 1, disposition: "accept") }
    Sync { build_tool("propose").execute(question: "a root question beside the chapter",
                                         chapter_position: 1, expansion: "aspect",
                                         reason: "the facet the chapter's answer hinges on") }
    staging = conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").first
    Sync { build_tool("dispose").execute(question: alias_of(staging), disposition: "accept",
                                         expansion: "rival",
                                         reason: "the operator reads it as a rival line") }
    descent = Sync { build_tool("frontier_add").execute(
      parent: alias_of(conn[:frontier_entries].where(quest_id: @quest_id, state: "open", parent_id: nil)
                                       .first),
      need: "the descent the path requires", uncertainty: 2, relevance: 4,
      expansion: "refinement", reason: "the sharper form of the parent's question"
    ) }
    [staging, descent]
  end

  def alias_of(entry)
    "Q#{conn[:v_question].where(id: entry[:id]).first[:question_seq]}"
  end

  def test_the_instrument_tallies_one_of_each_shape_through_the_real_tools
    plant_all_three_shapes

    rows = tally
    assert_includes rows, ["root_chapter", "refinement", "model", 1],
                    "the root CHAPTER's triple (propose, the actor the mover named)"
    assert_includes rows, ["root_filing", "rival", "operator", 1],
                    "the ROOT FILING carries the operator's override (dispose, set_by=operator)"
    assert_includes rows, ["descent", "refinement", "operator", 1],
                    "the DESCENT's triple, the setter the session's driver names"
    stanceless = rows.select { |r| r[0] == "stanceless" }.sum { |r| r[3] }
    assert_equal 0, stanceless, "every filing on this quest carries its stance"
  end

  def test_the_descent_and_root_chapter_arms_read_exactly_as_at_base
    # the landed shapes, unchanged by the third arm: a descent all-set, a root
    # chapter all-set — direct inserts proving the CHECK's arms byte-kept
    root = conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                          need: "a landed root #{SecureRandom.hex(3)}",
                                          uncertainty: 3, relevance: 3, state: "open",
                                          spawned_by_phase_id: @session[:phase_id])
    child = conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                           need: "a landed descent #{SecureRandom.hex(3)}",
                                           uncertainty: 3, relevance: 3, state: "open",
                                           spawned_by_phase_id: @session[:phase_id],
                                           parent_id: root, expansion_kind: "aspect",
                                           expansion_set_by: "model", expansion_reason: "why")
    chapter_id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 9,
                                        title: "a landed chapter", state: "active", source: "test",
                                        expansion_kind: "aspect", expansion_set_by: "operator",
                                        expansion_reason: "why")
    assert_equal "aspect", conn[:frontier_entries].where(id: child).get(:expansion_kind)
    assert_equal "aspect", conn[:chapters].where(id: chapter_id).get(:expansion_kind)

    assert_raises(Sequel::CheckConstraintViolation, "a descent without a triple is still refused") do
      conn.transaction(savepoint: true) do
        conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                       need: "a bare descent #{SecureRandom.hex(3)}",
                                       uncertainty: 3, relevance: 3, state: "open",
                                       spawned_by_phase_id: @session[:phase_id], parent_id: root)
      end
    end
    assert_raises(Sequel::CheckConstraintViolation, "a map root with a triple is still refused") do
      conn.transaction(savepoint: true) do
        conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                       need: "a stanced map root #{SecureRandom.hex(3)}",
                                       uncertainty: 3, relevance: 3, state: "open",
                                       spawned_by_phase_id: @session[:phase_id],
                                       expansion_kind: "aspect", expansion_set_by: "model",
                                       expansion_reason: "why")
      end
    end
  end

  def test_an_agent_driver_session_records_model_as_the_setter
    propose_chapter
    Sync { build_tool("dispose").execute(position: 1, disposition: "accept") }
    @session[:driver] = "orchestrator" # the agent's door
    Sync { build_tool("propose").execute(question: "the agent's root question",
                                         chapter_position: 1, expansion: "aspect",
                                         reason: "the facet the agent proposes") }
    staged = conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").first
    assert_equal "aspect", staged[:expansion_kind]
    assert_equal "model", staged[:expansion_set_by],
                 "the setter is the session's driver, not a literal (§S7.2c)"
  end
end

Minitest.after_run { puts "ROOT_FILING_STANCE_OK" }
