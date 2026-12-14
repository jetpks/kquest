# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/mock_exa_server"

# The MISSING production-path chain class (plan-20261129T052210Z-chunk-chain
# ENTRY 1 §4): the whole fetch→chunk→embed chain driven through the REAL
# ingestion door alone — ZERO hand-minted jobs anywhere in this class (the
# gate greps for hand-mint calls; the chain here is whatever the running
# system does by itself). Under HANAMI_ENV=test the Inline processor runs the
# whole chain synchronously: the fetch door's chunk mint (pushed after the
# ingestion transaction commits) runs the chunk body in-request, whose
# completion mints the chunk-embed job, whose body writes the vectors — so
# the assertions below observe the END state of the self-driven chain.
#
# The `tools.chunk_embedding_model` config line is pointed at the test's OWN
# mock-served registry row (the landed set_tool_config +
# PipelineFixtures.register_test_model precedent — config data, never code).
class ProductionChainTest < Minitest::Test
  # production_chain — the tool door's web_fetch budget echo queries beside the wire call
  non_transactional! "the tool door's web_fetch budget echo queries beside the wire call"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @mock = MockEmbeddingsServer.new.start
  end

  def teardown
    @mock&.stop
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  SNAPSHOT = ["Paragraph one of the production chain fixture text.",
    "Paragraph two of the production chain fixture text.",
    "Paragraph three of the production chain fixture text.",
    "Paragraph four of the production chain fixture text."]
    .map { |p| (p + " " + "filler " * 60 + "\n") }.join

  def point_chunk_model_at_the_mock
    PipelineFixtures.register_test_model(conn, @mock)
    conn[:tool_config].where(key: "tools.chunk_embedding_model").delete
    conn[:tool_config].insert(key: "tools.chunk_embedding_model",
                              text_value: PipelineFixtures::MINILM_MODEL_ID,
                              provenance: "test-minted config data")
  end

  def script_vectors(count)
    @mock.script([{type: :embeddings,
      vectors: Array.new(count) { [0.0] + Array.new(PipelineFixtures::MINILM_DIMS - 1, 0.0) },
      usage: {prompt_tokens: count, total_tokens: count}}])
  end

  # The chunk list is deterministic from the snapshot + the strategy ROW's
  # data (the landed determinism law) — precomputing it here scripts the
  # mock with EXACTLY the vector count the chain's single wire call needs.
  def expected_chunk_count(snapshot)
    strategy = conn[:chunk_strategies].where(name: "para-800", version: 1).first
    Kquest::Pipeline::Chunker.call(snapshot,
      target_bytes: strategy[:target_bytes],
      overlap_bytes: strategy[:overlap_bytes],
      paragraph_aligned: strategy[:paragraph_aligned]).size
  end

  def test_the_fetch_door_drives_the_whole_chain_with_zero_hand_mints
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    point_chunk_model_at_the_mock
    script_vectors(expected_chunk_count(SNAPSHOT))

    # The REAL ingestion door, fixture-injected snapshot (the network leg is
    # the web ops' — ENTRY 3's — seam; this body never touches a key).
    fetched = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: "https://fixture.example/production-chain",
      title: "Production chain fixture", role: "citable",
      snapshot_text: SNAPSHOT, raw_body: "raw:production-chain",
      quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id], conn: conn
    )
    source_id = fetched.fetch(:source_id)
    strategy_id = PipelineFixtures.mint_strategy(conn) # the sole seeded para-800 row

    # 1. The chunk job row exists and is COMPLETE — minted by the door, key
    #    `chunk:<strategy>:src:<source_id>`.
    chunk_job = conn[:embed_jobs].where(kind: "chunk", source_id: source_id).first
    refute_nil chunk_job, "the fetch door minted the source's chunk job"
    assert_equal "complete", chunk_job[:state]
    assert_equal "chunk:#{strategy_id}:src:#{source_id}", chunk_job[:idem_key]
    assert_equal tenancy[:quest_id], chunk_job[:quest_id]
    assert_equal tenancy[:phase_id], chunk_job[:phase_id]

    # 2. Chunk rows with BYTE coordinates that slice the snapshot exactly.
    chunks = conn[:chunks].where(source_id: source_id, strategy_id: strategy_id)
      .order(:ordinal).all
    assert_operator chunks.size, :>=, 2, "the multi-paragraph fixture yields several chunks"
    chunks.each do |chunk|
      assert_operator chunk[:byte_start], :>=, 0
      assert_operator chunk[:byte_end], :>, chunk[:byte_start]
      assert_operator chunk[:byte_end], :<=, SNAPSHOT.bytesize
      assert_equal SNAPSHOT.byteslice(chunk[:byte_start], chunk[:byte_end] - chunk[:byte_start]),
                   chunk[:text], "the row byte-slices the stored snapshot exactly"
    end

    # 3. The chunk-embed job exists and is COMPLETE — minted by the chunk
    #    body's completion path, PER-SOURCE key (a family row pins its
    #    idem key forever and never embeds a later fetch).
    embed_job = conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
                                        strategy_id: strategy_id).first
    refute_nil embed_job, "chunk completion minted the chunk-embed job"
    assert_equal "complete", embed_job[:state]
    assert_equal "embed:#{PipelineFixtures::MINILM_MODEL_ID}:chunk:#{strategy_id}:src:#{source_id}",
                 embed_job[:idem_key]
    assert_equal source_id, embed_job[:source_id]

    # 4. Vector rows for EVERY chunk, embedded_text byte-equal to chunks.text.
    vectors = conn[PipelineFixtures::MINILM_TABLE.to_sym].where(job_id: embed_job[:id])
      .order(:chunk_id).all
    assert_equal chunks.size, vectors.size, "every chunk got a vector"
    by_chunk_id = vectors.to_h { |v| [v[:chunk_id], v] }
    chunks.each do |chunk|
      vector = by_chunk_id.fetch(chunk[:id])
      assert_equal chunk[:text], vector[:embedded_text], "L1 survives the chain"
      assert_equal "chunk", vector[:target_kind]
    end

    # 5. The spend row rides the D10 chain (user→quest→phase→session).
    spend = conn[:usage_events].where(id: embed_job[:usage_event_id]).first
    refute_nil spend, "the embed completion wrote its J-SPEND row"
    assert_equal "embedding", spend[:kind]
    assert_equal @user_id, spend[:user_id]
    assert_equal tenancy[:quest_id], spend[:quest_id]
    assert_equal tenancy[:phase_id], spend[:phase_id]
    assert_equal tenancy[:session_id], spend[:session_id]
  end

  # THE LATE-FETCH REGRESSION (2026-11-29 concurrency fix — the design hole
  # the live boot exposed): a chunk landing AFTER the quest's first
  # source-embed completed must still get vectors. The family-shaped idem
  # key (embed:<model>:chunk:<strategy>) PINS forever on its complete row —
  # find_or_create no-ops, no new row — so under the family shape every
  # post-first-fetch source stayed chunked-but-unembedded and `retrieve`
  # went permanently blind to it. The per-source key makes every fetch's
  # chain self-contained: its chunk job's completion mints ITS OWN embed.
  def test_a_late_fetch_still_gets_vectors_after_the_first_source_embed_completed
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    point_chunk_model_at_the_mock
    strategy_id = PipelineFixtures.mint_strategy(conn)
    # ONE script queue, TWO replies — mock#script REPLACES the queue (a
    # second call would strand the first embed on the 1-vector default).
    count = expected_chunk_count(SNAPSHOT)
    @mock.script([count, count].map { |n|
      {type: :embeddings,
       vectors: Array.new(n) { [0.0] + Array.new(PipelineFixtures::MINILM_DIMS - 1, 0.0) },
       usage: {prompt_tokens: n, total_tokens: n}}
    })

    first = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: "https://fixture.example/late-fetch-first",
      title: "Late fetch first", role: "citable",
      snapshot_text: SNAPSHOT, raw_body: "raw:first",
      quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id], conn: conn
    )
    first_embed = conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
      strategy_id: strategy_id, source_id: first.fetch(:source_id)).first
    assert_equal "complete", first_embed[:state], "the first source's embed completed"

    late = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: "https://fixture.example/late-fetch-second",
      title: "Late fetch second", role: "citable",
      snapshot_text: SNAPSHOT, raw_body: "raw:second",
      quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id], conn: conn
    )
    late_source_id = late.fetch(:source_id)

    late_embed = conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
      strategy_id: strategy_id, source_id: late_source_id).first
    refute_nil late_embed, "the LATE fetch minted its own per-source embed job"
    assert_equal "complete", late_embed[:state]
    assert_equal "embed:#{PipelineFixtures::MINILM_MODEL_ID}:chunk:#{strategy_id}:src:#{late_source_id}",
                 late_embed[:idem_key]
    refute_equal first_embed[:id], late_embed[:id], "a fresh row — not the pinned family key"

    late_chunks = conn[:chunks].where(source_id: late_source_id, strategy_id: strategy_id)
    late_vectors = conn[PipelineFixtures::MINILM_TABLE.to_sym].where(job_id: late_embed[:id])
    assert_equal late_chunks.count, late_vectors.count, "every LATE chunk got a vector"
  end

  # The SAME chain through the TOOL door — web_fetch against the mock web
  # wire: the door the live quest actually uses. The tool call must end with
  # chunks + vectors with no hand-minted anything.
  def test_the_tool_door_web_fetch_drives_the_same_chain
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    point_chunk_model_at_the_mock

    web = MockExaServer.new.start
    begin
      conn[:web_providers].where(name: "chain-provider").delete
      conn[:web_providers].insert(name: "chain-provider", base_url: web.url, api_key_ref: nil)
      conn[:tool_config].where(key: "tools.web_provider").delete
      conn[:tool_config].insert(key: "tools.web_provider", text_value: "chain-provider",
                                provenance: "test-minted config data")
      # I60 D11 (§G6): the chain's door is the REAL one — a scripted search
      # mints SR1 (the ledger the alias reads — I62: no longer a gate), then
      # web_fetch result:"SR1"; the reply regex admits the `SR<n> → ` prefix.
      web.script([{type: :results, results: [{url: "https://example.test/production-chain-page",
                                              title: "Production chain page",
                                              text: SNAPSHOT}]}])
      session = {id: tenancy[:session_id], user_id: tenancy[:user_id],
                 quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id],
                 model: "test-model", driver: "orchestrator"}
      search = Kquest::Tools.build("web_search", conn: conn, session: session,
                                   ledger: nil, config: Kquest::Tools.config(conn))
      Sync { search.execute(query: "the production chain page") }

      web.script([{type: :results, results: [{url: "https://example.test/production-chain-page",
                                              title: "Production chain page",
                                              text: SNAPSHOT}]}])
      script_vectors(expected_chunk_count(SNAPSHOT))

      tool = Kquest::Tools.build("web_fetch", conn: conn,
        session: {id: tenancy[:session_id], user_id: tenancy[:user_id],
                  quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id],
                  model: "test-model", driver: "orchestrator"},
        ledger: nil, config: Kquest::Tools.config(conn))
      answer = Sync { tool.execute(result: "SR1") }
      assert_match(/\Aweb_fetch: SR1 → saved C\d+/, answer, "the tool door answered through the alias")

      source = conn[:sources].where(user_id: @user_id).first
      refute_nil source, "the tool door registered the source"
      strategy_id = PipelineFixtures.mint_strategy(conn)
      chunks = conn[:chunks].where(source_id: source[:id], strategy_id: strategy_id)
        .order(:ordinal).all
      assert_operator chunks.size, :>=, 2, "the tool door's source is chunked"

      embed_job = conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
                                          strategy_id: strategy_id).first
      refute_nil embed_job, "the chain minted the chunk-embed job through the tool door"
      assert_equal "complete", embed_job[:state]
      vectors = conn[PipelineFixtures::MINILM_TABLE.to_sym].where(job_id: embed_job[:id]).all
      assert_equal chunks.size, vectors.size, "every chunk got a vector through the tool door"
      assert_equal chunks.map { |c| c[:text] }.sort, vectors.map { |v| v[:embedded_text] }.sort
    ensure
      web&.stop
    end
  end
end
