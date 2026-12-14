# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/identity_fixtures"

# The chunk body: the quest's staged sources, per-chunk REPLACE + durable
# cursor, no usage row. BYTE coordinates (chunk-substrate): rows byte-slice
# the stored snapshot exactly, snapshot_byte_count mirrors the snapshot, and
# the same snapshot + strategy ROW regenerate byte-identical coordinates.
class ChunkBodyTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @mock = MockEmbeddingsServer.new.start
  end

  def teardown
    @mock&.stop
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def paragraph(word, size = 300)
    (([word] * (size / (word.length + 1))).join(" ") + " ") * 1 + "\n"
  end

  def register_source(quest_id:, urn_tag:, paragraphs:, role: "citable")
    Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: "https://fixture.example/#{urn_tag}", title: "Chunk fixture #{urn_tag}",
      role: role, snapshot_text: paragraphs.join, raw_body: "raw:#{urn_tag}",
      quest_id: quest_id, conn: conn
    )
  end

  def mint_chunk_job(strategy_id, quest_id)
    PipelineFixtures.mint_embed_job(conn, user_id: @user_id, quest_id: quest_id,
      phase_id: @phase_id, kind: "chunk", strategy_id: strategy_id,
      idem_key: "chunk:#{strategy_id}:quest:#{quest_id}")
  end

  # The canonical snapshot bytes, re-read from the blob (the end-to-end
  # coordinate base — the same read the serving tools derive receipts from).
  def snapshot_bytes(source_id)
    source = conn[:sources].where(id: source_id).first
    Kquest::Pipeline::ReadSnapshot.call(user_id: source[:user_id], source_urn: source[:urn])
  end

  def test_chunks_the_quest_sources_into_byte_coordinates
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    strategy_id = PipelineFixtures.mint_strategy(conn, name: "para-800")
    snapshot = ["alpha paragraph one.", "alpha paragraph two.", "beta paragraph three."]
      .map { |p| (p + " " + "filler " * 60 + "\n") }
    s1 = register_source(quest_id: tenancy[:quest_id], urn_tag: "chunk-one", paragraphs: snapshot)
    s2 = register_source(quest_id: tenancy[:quest_id], urn_tag: "chunk-agenda",
                         paragraphs: ["agenda filler " * 30 + "\n"], role: "agenda")

    job_id = mint_chunk_job(strategy_id, tenancy[:quest_id])
    Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job_id).first)

    rows = conn[:chunks].where(strategy_id: strategy_id).order(:source_id, :ordinal).all
    expected_snapshot_bytes = conn[:sources].where(id: s1[:source_id]).first[:snapshot_byte_count]
    assert_equal snapshot.join.bytesize, expected_snapshot_bytes
    # Every chunk: byte-exact offsets against the re-read blob, byte-slice
    # equality, bytesize coherence, and the mirrored snapshot_byte_count.
    rows.each do |c|
      blob = snapshot_bytes(c[:source_id])
      assert_equal blob.byteslice(c[:byte_start], c[:byte_end] - c[:byte_start]), c[:text],
                   "L1: the row byte-slices the stored snapshot exactly"
      assert_equal c[:text].bytesize, c[:byte_end] - c[:byte_start], "coherence: bytesize == byte_end - byte_start"
      assert_equal conn[:sources].where(id: c[:source_id]).first[:snapshot_byte_count],
                   c[:snapshot_byte_count], "snapshot_byte_count mirrors the source"
      assert_equal expected_snapshot_bytes, c[:snapshot_byte_count] if c[:source_id] == s1[:source_id]
    end
    assert_operator rows.count, :>=, 3, "multi-paragraph source yields several chunks"
    assert_equal "complete", conn[:embed_jobs].where(id: job_id).first[:state]
    assert_equal rows.count, conn[:embed_jobs].where(id: job_id).first[:done_items]
    assert_equal 0, conn[:usage_events].where(user_id: @user_id).count # no usage row
  end

  def test_resume_from_cursor_replaces_without_duplicates
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    strategy_id = PipelineFixtures.mint_strategy(conn, name: "para-800")
    snapshot = ["p1.", "p2.", "p3.", "p4."].map { |p| (p + " " + "filler " * 60 + "\n") }
    register_source(quest_id: tenancy[:quest_id], urn_tag: "resume-one", paragraphs: snapshot)

    job_id = mint_chunk_job(strategy_id, tenancy[:quest_id])
    body = Kquest::Pipeline::ChunkBody.new(conn: conn)
    body.run(conn[:embed_jobs].where(id: job_id).first)
    expected = conn[:chunks].where(strategy_id: strategy_id).order(:ordinal).select_map(:text)
    assert_operator expected.size, :>=, 3

    # Simulate the kill: cursor rewound to k, the not-yet-written tail
    # removed, the row back to running.
    k = expected.size - 2
    conn[:chunks].where(strategy_id: strategy_id).where { ordinal > k }.delete
    conn[:embed_jobs].where(id: job_id).update(state: "running", done_items: k, ended_at: nil)

    body.run(conn[:embed_jobs].where(id: job_id).first)

    rows = conn[:chunks].where(strategy_id: strategy_id).order(:ordinal).all
    assert_equal expected.size, rows.size, "resume REPLACES, never duplicates"
    assert_equal expected, rows.map { |r| r[:text] }
    assert_equal expected.size, rows.map { |r| r[:ordinal] }.uniq.size
    row = conn[:embed_jobs].where(id: job_id).first
    assert_equal "complete", row[:state]
    assert_equal expected.size, row[:done_items]
    assert_nil conn[:embed_jobs].where(id: job_id).first[:usage_event_id]
  end

  # Determinism (the mooted backfill's replacement, verified on fresh
  # ingest): deleting a source's chunk rows and re-running the chunk job
  # regenerates BYTE-IDENTICAL coordinates from the same snapshot + strategy
  # ROW.
  def test_deleted_chunks_regenerate_byte_identical_coordinates
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    strategy_id = PipelineFixtures.mint_strategy(conn, name: "para-800")
    register_source(quest_id: tenancy[:quest_id], urn_tag: "determinism-one",
                    paragraphs: ["café naïve paragraph one.", "Zürich paragraph two.",
                                 "Ω paragraph three."].map { |p| (p + " " + "filler " * 40 + "\n") })

    job_id = mint_chunk_job(strategy_id, tenancy[:quest_id])
    body = Kquest::Pipeline::ChunkBody.new(conn: conn)
    body.run(conn[:embed_jobs].where(id: job_id).first)
    first_run = conn[:chunks].where(strategy_id: strategy_id).order(:ordinal).all

    conn[:chunks].where(strategy_id: strategy_id).delete
    conn[:embed_jobs].where(id: job_id).update(state: "running", done_items: 0, ended_at: nil)
    body.run(conn[:embed_jobs].where(id: job_id).first)

    second_run = conn[:chunks].where(strategy_id: strategy_id).order(:ordinal).all
    assert_equal first_run.map { |r| [r[:ordinal], r[:text], r[:byte_start], r[:byte_end],
                                      r[:snapshot_byte_count]] },
                 second_run.map { |r| [r[:ordinal], r[:text], r[:byte_start], r[:byte_end],
                                       r[:snapshot_byte_count]] },
                 "the regeneration is byte-identical"
  end

  # Re-running a COMPLETED job is a no-op (the idem/cursor machinery): the
  # Enqueue finds the completed row by idem key and the runner never
  # re-dispatches it.
  def test_reenqueue_of_a_completed_job_is_a_noop
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    strategy_id = PipelineFixtures.mint_strategy(conn, name: "para-800")
    register_source(quest_id: tenancy[:quest_id], urn_tag: "noop-one",
                    paragraphs: ["only one paragraph.\n"])

    result = Kquest::Pipeline::Enqueue.chunk(strategy_id: strategy_id, quest_id: tenancy[:quest_id],
                                             user_id: @user_id, phase_id: @phase_id, conn: conn)
    assert_equal :created, result[:status]
    rows = conn[:chunks].where(strategy_id: strategy_id).order(:ordinal).all
    assert_equal 1, rows.size

    again = Kquest::Pipeline::Enqueue.chunk(strategy_id: strategy_id, quest_id: tenancy[:quest_id],
                                            user_id: @user_id, phase_id: @phase_id, conn: conn)
    assert_equal :noop, again[:status]
    assert_equal rows, conn[:chunks].where(strategy_id: strategy_id).order(:ordinal).all,
                 "the re-enqueue rewrote nothing"
  end

  # ── the production wiring (plan-20261129T052210Z-chunk-chain ENTRY 1 §2):
  # the chunk body's completion path mints the chunk-embed job ──────

  def point_chunk_model_at_the_mock
    PipelineFixtures.register_test_model(conn, @mock)
    conn[:tool_config].where(key: "tools.chunk_embedding_model").delete
    conn[:tool_config].insert(key: "tools.chunk_embedding_model",
                              text_value: PipelineFixtures::MINILM_MODEL_ID,
                              provenance: "test-minted config data")
  end

  # The chunk list is deterministic from the snapshot + the strategy ROW —
  # precomputed to script the mock with EXACTLY the vector count the minted
  # embed job's single wire call needs.
  def expected_chunk_count(text)
    strategy = conn[:chunk_strategies].where(name: "para-800", version: 1).first
    Kquest::Pipeline::Chunker.call(text,
      target_bytes: strategy[:target_bytes],
      overlap_bytes: strategy[:overlap_bytes],
      paragraph_aligned: strategy[:paragraph_aligned]).size
  end

  def script_vectors(count)
    @mock.script([{type: :embeddings,
      vectors: Array.new(count) { [0.0] + Array.new(PipelineFixtures::MINILM_DIMS - 1, 0.0) },
      usage: {prompt_tokens: count, total_tokens: count}}])
  end

  def test_completing_a_chunk_job_mints_the_chunk_embed_job
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    strategy_id = PipelineFixtures.mint_strategy(conn, name: "para-800")
    snapshot = ["mint paragraph one.", "mint paragraph two."]
      .map { |p| (p + " " + "filler " * 60 + "\n") }
    register_source(quest_id: tenancy[:quest_id], urn_tag: "mint-embed",
                    paragraphs: snapshot)
    point_chunk_model_at_the_mock
    script_vectors(expected_chunk_count(snapshot.join))

    job_id = mint_chunk_job(strategy_id, tenancy[:quest_id])
    Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job_id).first)

    embed_job = conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
                                        strategy_id: strategy_id,
                                        model_id: PipelineFixtures::MINILM_MODEL_ID).first
    refute_nil embed_job, "chunk completion minted the chunk-embed job"
    assert_equal "complete", embed_job[:state]
    # PER-SOURCE key (2026-11-29 concurrency fix): the quest-scoped chunk
    # job minted THIS source's embed — a family row minted once per
    # (model, strategy) would PIN its idem key forever and never embed a
    # chunk that lands after it completes.
    source_id = conn[:sources].where(user_id: tenancy[:user_id]).order(:id).first[:id]
    assert_equal "embed:#{PipelineFixtures::MINILM_MODEL_ID}:chunk:#{strategy_id}:src:#{source_id}",
                 embed_job[:idem_key]
    assert_equal source_id, embed_job[:source_id]
    assert_equal tenancy[:phase_id], embed_job[:phase_id]

    # A resumed/re-run chunk job re-mints: find_or_create finds the COMPLETE
    # row — the idem noop, nothing new (J-IDEM holds on every path). The
    # resume rides the durable cursor at the source boundary (done_items ==
    # total: every source's range is already written, nothing re-written —
    # the REPLACE-on-resume never touches chunks that vectors reference).
    total = conn[:embed_jobs].where(id: job_id).first[:done_items]
    conn[:embed_jobs].where(id: job_id).update(state: "running", ended_at: nil)
    Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job_id).first)
    assert_equal total, conn[:embed_jobs].where(id: job_id).first[:done_items]
    assert_equal 1, conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
                                            strategy_id: strategy_id,
                                            model_id: PipelineFixtures::MINILM_MODEL_ID).count
  end

  def test_the_phase_resolution_falls_back_to_the_quests_latest_session
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    strategy_id = PipelineFixtures.mint_strategy(conn, name: "para-800")
    snapshot = ["fallback paragraph one."]
      .map { |p| (p + " " + "filler " * 60 + "\n") }
    register_source(quest_id: tenancy[:quest_id], urn_tag: "phase-fallback",
                    paragraphs: snapshot)
    point_chunk_model_at_the_mock
    script_vectors(expected_chunk_count(snapshot.join))

    # The chunk job carries NO phase — the quest's LATEST session's phase
    # (started_at DESC, id DESC) resolves the D10 chain.
    job_id = PipelineFixtures.mint_embed_job(conn, user_id: @user_id,
      quest_id: tenancy[:quest_id], phase_id: nil, kind: "chunk",
      strategy_id: strategy_id, idem_key: "chunk:#{strategy_id}:quest:#{tenancy[:quest_id]}")
    Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job_id).first)

    embed_job = conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
                                        strategy_id: strategy_id,
                                        model_id: PipelineFixtures::MINILM_MODEL_ID).first
    refute_nil embed_job
    assert_equal tenancy[:phase_id], embed_job[:phase_id],
                 "the embed job carries the quest's latest sessioned phase"
    spend = conn[:usage_events].where(id: embed_job[:usage_event_id]).first
    assert_equal tenancy[:session_id], spend[:session_id], "the D10 chain is total"
  end

  def test_a_quest_with_no_sessioned_phase_raises_loud_never_silent
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    strategy_id = PipelineFixtures.mint_strategy(conn, name: "para-800")
    # A SECOND quest of the same user with NO session at all.
    bare_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "sessionless chunk quest",
      web_call_budget: 8, token_budget: 1000, spend_budget_usd: 1.0)
    register_source(quest_id: bare_quest, urn_tag: "no-session",
                    paragraphs: ["unsponsored paragraph. " * 20 + "\n"])

    job_id = PipelineFixtures.mint_embed_job(conn, user_id: @user_id,
      quest_id: bare_quest, phase_id: nil, kind: "chunk",
      strategy_id: strategy_id, idem_key: "chunk:#{strategy_id}:quest:#{bare_quest}")

    error = assert_raises(Kquest::Pipeline::Error) do
      Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job_id).first)
    end
    assert_includes error.message, "D10", "the raise names the D10 chain requirement"
    # Chunks durable, row failed-with-reason-shape (the mint failed BEFORE
    # mark_complete! — never the complete→failed flip).
    assert_operator conn[:chunks].where(
      strategy_id: strategy_id, user_id: @user_id
    ).count, :>=, 1, "the chunk writes survived the mint failure"
    assert_equal "running", conn[:embed_jobs].where(id: job_id).first[:state]
  end
end
