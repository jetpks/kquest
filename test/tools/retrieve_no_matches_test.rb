# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/mock_embeddings_server"

# I24 `map-visibility` (I05 DR-16) — retrieve's zero-match answer. Two fresh
# quests' sessions called `retrieve kinds=["frontier_need"]` and were shown
# the EMPTY STRING with ok=true: needs ride the dense leg only and their
# embeddings are written by embed jobs `frontier_add` never mints, so the
# join was empty and `hits.map {…}.join("\n")` rendered "" as success. The
# repair of that path is a BACKLOG item; this file pins the honest render —
# the frozen `### answer: no-matches` segment (the source_grep zero-matches
# law, I15), located with the call's own kinds and naming the listing route.
class RetrieveNoMatchesTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @mock = MockEmbeddingsServer.new.start
    mock_registry_config(@mock)
    @tool = build_tool("retrieve")
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                text: "a posed claim")
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "an unfiled question",
      claim_id: conn[:claims].where(quest_id: @quest_id).first[:id],
      uncertainty: 4, relevance: 5, state: "open", spawned_by_phase_id: @session.fetch(:phase_id)
    )
  end

  def teardown
    super
    @mock&.stop
  end

  def test_a_need_only_search_with_no_need_embeddings_answers_never_the_empty_string
    @mock.script([{type: :embeddings, vectors: [Array.new(384, 0.5)]}])

    answer = execute_tool(@tool, query: "the open questions", kinds: ["frontier_need"])

    refute_equal "", answer, "the empty string read as a broken tool — the recorded defect"
    assert_equal "retrieve: no matches among frontier_need in this quest — nothing was served " \
                 "(no receipt); widen or reword the query, or use the listing tools: " \
                 "frontier_list for open questions (they are listed, never retrieved), list for " \
                 "claims and evidence, source_grep for a passage", answer
  end

  def test_the_answer_is_the_frozen_segment_with_the_calls_kinds_located
    @mock.script([{type: :embeddings, vectors: [Array.new(384, 0.5)]}])

    answer = execute_tool(@tool, query: "anything", kinds: %w[chunk claim])

    template = Kquest::Tools::Texts.answer_segment("retrieve", "no-matches")
    assert_equal template % {kinds: "chunk, claim"}, answer,
                 "the runtime-parsed frozen segment, the kinds slot located"
    assert_includes answer, "retrieve: no matches among chunk, claim"
  end

  def test_a_matching_search_still_renders_its_hit_lines
    source = mint_source(snapshot: "the momentum passage about transaction costs\n")
    strategy = PipelineFixtures.mint_strategy(conn)
    chunk_id = conn[:chunks].insert(
      source_id: source[:id], user_id: @user_id, strategy_id: strategy, ordinal: 1,
      text: "the momentum passage about transaction costs", byte_start: 0,
      byte_end: 44, snapshot_byte_count: source[:text].bytesize
    )
    vec = Array.new(384, 0.5)
    @mock.script([{type: :embeddings, vectors: [vec]}])
    job = PipelineFixtures.mint_embed_job(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], kind: "embed",
                                          model_id: PipelineFixtures::MINILM_MODEL_ID,
                                          target_kind: "chunk", idem_key: "embed:test:nm1")
    conn[:emb_minilm_ab_384].insert(
      model_id: PipelineFixtures::MINILM_MODEL_ID, model_status: "active", user_id: @user_id,
      target_kind: "chunk", chunk_id: chunk_id,
      embedding: "[#{vec.join(',')}]", embedded_text: "the momentum passage", job_id: job
    )

    @mock.rearm!
    @mock.script([{type: :embeddings, vectors: [vec]}])
    answer = execute_tool(@tool, query: "momentum passage", kinds: ["chunk"])
    assert_match(/\A\[chunk\] \S+ \[#{Regexp.escape(source[:urn])}\] bytes 0–44 rrf=/, answer,
                 "the non-empty path is byte-identical to the landed line law")
  end
end
