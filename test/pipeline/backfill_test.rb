# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"

# The pre-fix sources' sweep (plan-20261129T052210Z-chunk-chain ENTRY 1 §3):
# additive-only job-minting for sources with no chunks and no live chunk
# job, plus the stale-pending re-push. Sources are staged DIRECTLY here (the
# pre-fix shape — rows without a fetch-door chunk mint); the sweep must make
# them chunkable without re-fetch. Under the Inline processor the minted
# jobs run in-request, so the chunks materialize inside the sweep.
#
# The chunk-embed leg's model stays the frozen bge-m3 default here: the
# minted embed jobs fail LOUDLY at the key resolution (pre-wire, no network)
# and land as ledgered failed rows — this class pins the SWEEP's laws (mint/
# skip/re-push lists + chunk materialization), not the embed body.
class BackfillTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def strategy_id = @strategy_id ||= PipelineFixtures.mint_strategy(conn)

  # A pre-fix source: the source row + blob + membership, minted DIRECTLY —
  # exactly the shape the live quest's ~28 staged sources are in.
  def stage_prefix_source(quest_id:, urn_tag:, text:)
    require "digest"
    require "stringio"
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(text)
    Kquest::BlobUploader.store(StringIO.new(text), kind: :snapshot, user: @user_id,
                               source_urn: urn)
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://fixture.example/#{urn_tag}",
      canonical_url: "https://fixture.example/#{urn_tag}", urn: urn,
      title: "Pre-fix #{urn_tag}", role: "citable", fetched_at: Time.now.floor(6),
      snapshot_sha256: sha, raw_sha256: sha, snapshot_byte_count: text.bytesize
    )
    conn[:quest_sources].insert(quest_id: quest_id, source_id: source_id, user_id: @user_id)
    source_id
  end

  def sweep = Kquest::Pipeline::Backfill.new(conn: conn).sweep

  def test_unchunked_membership_ed_source_mints_exactly_one_chunk_job_and_chunks_materialize
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    source_id = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-one",
                                    text: "paragraph one. " * 40 + "\nparagraph two. " * 40 + "\n")

    result = sweep

    assert_equal 1, result[:minted].size, "exactly one chunk job minted for the source"
    job = conn[:embed_jobs].where(id: result[:minted].first).first
    assert_equal "chunk", job[:kind]
    assert_equal "chunk:#{strategy_id}:src:#{source_id}", job[:idem_key]
    assert_equal tenancy[:quest_id], job[:quest_id]
    assert_equal tenancy[:phase_id], job[:phase_id]
    assert_equal source_id, job[:source_id]
    # Under the Inline processor the minted job RAN in-request: the chunks
    # materialized without any hand-minted anything.
    assert_equal "complete", job[:state]
    assert_operator conn[:chunks].where(source_id: source_id, strategy_id: strategy_id).count,
                    :>=, 2
    assert_empty result[:repushed], "nothing stale to re-push on a fresh ledger"
  end

  def test_re_running_the_sweep_mints_nothing_new
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-idem",
                        text: "idempotent paragraphs. " * 60 + "\n")

    first = sweep
    assert_equal 1, first[:minted].size
    second = sweep
    assert_empty second[:minted], "J-IDEM: the chunked source mints nothing new"
    assert_empty second[:repushed]
  end

  def test_a_source_with_chunks_is_not_reminted
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    source_id = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-chunked",
                                    text: "already chunked body. " * 60 + "\n")
    conn[:chunks].insert(source_id: source_id, user_id: @user_id, strategy_id: strategy_id,
                         ordinal: 1, text: "already chunked body.",
                         byte_start: 0, byte_end: "already chunked body.".bytesize,
                         snapshot_byte_count: source_bytesize(source_id))

    result = sweep
    assert_empty result[:minted], "a source WITH chunks is not re-minted"
  end

  def test_a_source_with_a_live_chunk_job_is_not_reminted
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    source_id = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-live",
                                    text: "in-flight chunking body. " * 60 + "\n")
    PipelineFixtures.mint_embed_job(conn, user_id: @user_id, quest_id: tenancy[:quest_id],
      phase_id: tenancy[:phase_id], kind: "chunk", strategy_id: strategy_id,
      source_id: source_id, idem_key: "chunk:#{strategy_id}:src:#{source_id}",
      state: "pending")

    result = sweep
    assert_empty result[:minted], "a source with a pending chunk job is not re-minted"
  end

  def test_a_quest_with_no_sessioned_phase_is_skipped_then_picked_up
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    # A SECOND quest of the same user with NO session at all.
    bare_quest = conn[:quests].insert(user_id: @user_id, topic: "sessionless quest",
      web_call_budget: 8, token_budget: 1000, spend_budget_usd: 1.0)
    source_id = stage_prefix_source(quest_id: bare_quest, urn_tag: "backfill-sessionless",
                                    text: "sessionless body. " * 60 + "\n")

    result = sweep
    assert_empty result[:minted], "no sessioned phase → skipped on this pass (self-healing)"

    # Once a session exists, the next pass picks the source up.
    bare_phase = conn[:phases].insert(user_id: @user_id, quest_id: bare_quest, kind: "descent")
    PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: bare_quest,
                                  phase_id: bare_phase)
    picked = sweep
    assert_equal 1, picked[:minted].size, "the skipped source is picked up once a session exists"
    assert_equal bare_phase, conn[:embed_jobs].where(id: picked[:minted].first).first[:phase_id]
    assert_equal source_id, conn[:embed_jobs].where(id: picked[:minted].first).first[:source_id]
  end

  def test_a_stale_pending_job_is_repushed_while_a_fresh_one_is_not
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    stale_source = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-stale",
                                       text: "stale pending body. " * 60 + "\n")
    stale_id = PipelineFixtures.mint_embed_job(conn, user_id: @user_id,
      quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id], kind: "chunk",
      strategy_id: strategy_id, source_id: stale_source,
      idem_key: "chunk:#{strategy_id}:src:#{stale_source}", state: "pending")
    conn[:embed_jobs].where(id: stale_id).update(created_at: Time.now - 600)

    # A fresh pending job (created_at now): far inside the window.
    fresh_source = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-fresh",
                                       text: "fresh pending body. " * 60 + "\n")
    fresh_id = PipelineFixtures.mint_embed_job(conn, user_id: @user_id,
      quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id], kind: "chunk",
      strategy_id: strategy_id, source_id: fresh_source,
      idem_key: "chunk:#{strategy_id}:src:#{fresh_source}", state: "pending")

    result = sweep
    assert_equal [stale_id], result[:repushed],
                 "the stale pending job is re-pushed; the fresh one is not"
    refute_includes result[:repushed], fresh_id
    assert_empty result[:minted], "both sources have live chunk jobs — mint duty skips"
    # The re-pushed job RAN in-request (the Inline processor): the sweep's
    # re-push is a real dispatch, not a bookkeeping touch.
    assert_equal "complete", conn[:embed_jobs].where(id: stale_id).first[:state]
    assert_equal "pending", conn[:embed_jobs].where(id: fresh_id).first[:state]
  end

  def test_zero_strategy_rows_raise_loud
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-nostrat",
                        text: "no strategy body. " * 60 + "\n")
    rows = conn[:chunk_strategies].all
    conn[:chunk_strategies].delete
    begin
      error = assert_raises(Kquest::Pipeline::Error) { sweep }
      assert_includes error.message, "chunk_strategies"
    ensure
      # Ordering-hardened restore (the seed-contract delete+insert shape):
      # the ORIGINAL rows, original uuids, before any teardown runs.
      rows.each { |row| conn[:chunk_strategies].insert(row) }
    end
  end

  def source_bytesize(source_id)
    conn[:sources].where(id: source_id).get(:snapshot_byte_count)
  end
end
