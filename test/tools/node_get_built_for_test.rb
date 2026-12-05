# frozen_string_literal: true

require_relative "../support/tool_rig"

# I25 `build-provenance` (I01 DR-30 — β rendered): `node_get` carries
# `built for ch.N "<title>"` on a claim minted for a question, and nothing
# on a claim minted outside any question.
class NodeGetBuiltForTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @tool = build_tool("node_get")
  end

  def chapter(position:, title: "the hinge question")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  def test_a_built_for_claim_renders_its_question
    ch = chapter(position: 4, title: "What is the cost of key recovery")
    id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                     text: "a claim minted for chapter 4")
    conn[:claims].where(id: id).update(built_for_chapter_id: ch[:id])

    node = JSON.parse(execute_tool(@tool, node: "K1"))

    assert_equal 'built for ch.4 "What is the cost of key recovery"', node["built_for"]
  end

  def test_a_claim_without_a_question_carries_no_key
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1, text: "an unquestioned claim")

    node = JSON.parse(execute_tool(@tool, node: "K1"))

    refute node.key?("built_for"), "absent, never a null placeholder"
    assert_equal "claim", node["label"]
  end
end
