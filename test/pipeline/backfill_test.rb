# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/mock_embeddings_server"
require_relative "../support/identity_fixtures"
require_relative "../support/statement_counter"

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
    bare_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "sessionless quest",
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

  # THE EMBED HEAL (2026-11-29 concurrency fix): the exact wedged shape the
  # first live boot left in the dev DB — a source WITH chunks, its family
  # embed dead (failed/absent), nothing ever re-minting it — must be healed
  # by the sweep, additively, through the running system. The mock-backed
  # model is config data (register_test_model + a scripted wire reply).
  def test_embed_heal_mints_for_a_chunked_source_without_an_active_embed_then_idem_noops
    mock = MockEmbeddingsServer.new.start
    begin
      tenancy = PipelineFixtures.mint_tenancy(conn)
      @user_id = tenancy[:user_id]
      PipelineFixtures.register_test_model(conn, mock)
      conn[:tool_config].where(key: "tools.chunk_embedding_model").delete
      conn[:tool_config].insert(key: "tools.chunk_embedding_model",
                                text_value: PipelineFixtures::MINILM_MODEL_ID,
                                provenance: "test-minted config data")
      source_id = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-heal",
                                      text: "heal body. " * 60 + "\n")
      conn[:chunks].insert(source_id: source_id, user_id: @user_id,
                            strategy_id: strategy_id, ordinal: 1, text: "heal body.",
                            byte_start: 0, byte_end: "heal body.".bytesize,
                            snapshot_byte_count: source_bytesize(source_id))
      mock.script([{type: :embeddings,
        vectors: [[0.0] + Array.new(PipelineFixtures::MINILM_DIMS - 1, 0.0)],
        usage: {prompt_tokens: 1, total_tokens: 1}}])

      result = sweep
      assert_empty result[:minted], "the source has chunks — the mint duty skips"
      assert_equal 1, result[:embedded].size, "the heal duty minted the missing source embed"
      embed = conn[:embed_jobs].where(id: result[:embedded].first).first
      assert_equal "embed:#{PipelineFixtures::MINILM_MODEL_ID}:chunk:#{strategy_id}:src:#{source_id}",
                   embed[:idem_key]
      assert_equal "complete", embed[:state], "the minted embed RAN in-request"
      assert_equal 1, conn[PipelineFixtures::MINILM_TABLE.to_sym].where(job_id: embed[:id]).count

      # J-IDEM: an ACTIVE row (pending/running/complete) mints nothing new.
      assert_empty sweep[:embedded], "the complete row pins the key — nothing re-minted"

      # A FAILED row releases the key (the uq partial index) — the next pass
      # re-mints a fresh row and the chain self-heals (the dev-wedge lesson).
      conn[:embed_jobs].where(id: embed[:id]).update(state: "failed", error_note: "simulated",
                                                    usage_event_id: nil, ended_at: Time.now)
      assert_equal 1, sweep[:embedded].size, "a failed embed row is re-healed"
    ensure
      mock.stop
    end
  end

  def test_embed_heal_skips_a_source_with_a_pending_embed_row
    mock = MockEmbeddingsServer.new.start
    begin
      tenancy = PipelineFixtures.mint_tenancy(conn)
      @user_id = tenancy[:user_id]
      PipelineFixtures.register_test_model(conn, mock)
      conn[:tool_config].where(key: "tools.chunk_embedding_model").delete
      conn[:tool_config].insert(key: "tools.chunk_embedding_model",
                                text_value: PipelineFixtures::MINILM_MODEL_ID,
                                provenance: "test-minted config data")
      source_id = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-heal-pending",
                                      text: "heal pending body. " * 60 + "\n")
      conn[:chunks].insert(source_id: source_id, user_id: @user_id,
                            strategy_id: strategy_id, ordinal: 1, text: "heal pending body.",
                            byte_start: 0, byte_end: "heal pending body.".bytesize,
                            snapshot_byte_count: source_bytesize(source_id))
      PipelineFixtures.mint_embed_job(conn, user_id: @user_id,
        quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id], kind: "embed",
        model_id: PipelineFixtures::MINILM_MODEL_ID, target_kind: "chunk",
        strategy_id: strategy_id, source_id: source_id,
        idem_key: "embed:#{PipelineFixtures::MINILM_MODEL_ID}:chunk:#{strategy_id}:src:#{source_id}",
        state: "pending")

      result = sweep
      assert_empty result[:embedded], "a source with a live per-source embed is not re-minted"
    ensure
      mock.stop
    end
  end

  # THE 2026-12-07 N+1 LAW: the pass is a FIXED handful of statements however
  # many memberships the corpus holds. The dev log had the per-source shape
  # at 1,787 memberships × 3 statements every 60 s (88% of everything the
  # app issued); the triage is now ONE statement per duty and the per-source
  # work is sized by the survivors. This pins it: a steady-state sweep over
  # 9 memberships issues exactly the statements a sweep over 2 does.
  def test_a_steady_state_pass_issues_the_same_statements_for_9_memberships_as_for_2
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    model_id = Kquest::Queries.config_value(conn, "tools.chunk_embedding_model")
    2.times { |i| stage_settled_source(tenancy, "backfill-count-#{i}", model_id) }
    _, two = StatementCounter.around(conn) { sweep }

    7.times { |i| stage_settled_source(tenancy, "backfill-count-more-#{i}", model_id) }
    result, nine = StatementCounter.around(conn) { sweep }

    assert_empty result[:minted]
    assert_empty result[:embedded]
    assert_equal two, nine, "the pass's statement count does not grow with the corpus"
    assert_operator nine.size, :<=, 12,
                   "steady state: a fixed handful of statements (was 3 per membership, plus the survivors')"
    # Both duties' triage ran exactly once each — the membership set is read
    # by ONE statement per duty, never per source.
    assert_equal 1, nine.count { |sql| sql.include?("DISTINCT ON") && sql.include?("NOT (EXISTS (SELECT * FROM \"chunks\"") && sql.include?("\"embed_jobs\".\"kind\" = 'chunk'") }
    assert_equal 1, nine.count { |sql| sql.include?("DISTINCT ON") && sql.include?("\"embed_jobs\".\"kind\" = 'embed'") }
  end

  # The EARLIEST-membership law, now carried by DISTINCT ON (source_id) in
  # the database: a source staged into two quests mints against the quest it
  # joined FIRST (added_at) — whichever order the rows were inserted in —
  # and ties resolve by quest_id, the same order the Ruby-side dedupe had.
  def test_a_source_in_two_quests_mints_against_its_earliest_membership
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    later_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id,
      topic: "later quest", web_call_budget: 8, token_budget: 1000, spend_budget_usd: 1.0)
    later_phase = conn[:phases].insert(user_id: @user_id, quest_id: later_quest, kind: "descent")
    PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: later_quest,
                                  phase_id: later_phase)

    # Inserted LAST but back-dated: the later quest is this source's
    # EARLIEST membership.
    dated = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-dated",
                                text: "dated body. " * 60 + "\n")
    conn[:quest_sources].insert(quest_id: later_quest, source_id: dated, user_id: @user_id,
                                 added_at: Time.now - 3600)
    # Same added_at in both quests: the tie breaks by quest_id (the tenancy
    # quest was inserted first — uuidv7 is time-ordered, so it sorts lower).
    tied = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: "backfill-tied",
                               text: "tied body. " * 60 + "\n")
    same_instant = conn[:quest_sources].where(source_id: tied).get(:added_at)
    conn[:quest_sources].insert(quest_id: later_quest, source_id: tied, user_id: @user_id,
                                 added_at: same_instant)

    result = sweep

    assert_equal 2, result[:minted].size
    jobs = conn[:embed_jobs].where(id: result[:minted]).to_a.to_h { |j| [j[:source_id], j] }
    assert_equal later_quest, jobs.fetch(dated)[:quest_id], "earliest added_at wins over insert order"
    assert_equal later_phase, jobs.fetch(dated)[:phase_id]
    assert_equal tenancy[:quest_id], jobs.fetch(tied)[:quest_id], "an added_at tie resolves by quest_id"
    assert_equal tenancy[:phase_id], jobs.fetch(tied)[:phase_id]
  end

  def source_bytesize(source_id)
    conn[:sources].where(id: source_id).get(:snapshot_byte_count)
  end

  private

  # A source in STEADY state for both duties: a chunk row under the default
  # strategy (mint duty skips) and an active embed job for the configured
  # model (heal duty skips). The per-source work must not run for it.
  def stage_settled_source(tenancy, urn_tag, model_id)
    source_id = stage_prefix_source(quest_id: tenancy[:quest_id], urn_tag: urn_tag,
                                    text: "settled body. " * 60 + "\n")
    conn[:chunks].insert(source_id: source_id, user_id: @user_id, strategy_id: strategy_id,
      ordinal: 1, text: "settled body.", byte_start: 0, byte_end: "settled body.".bytesize,
      snapshot_byte_count: source_bytesize(source_id))
    PipelineFixtures.mint_embed_job(conn, user_id: @user_id, quest_id: tenancy[:quest_id],
      phase_id: tenancy[:phase_id], kind: "embed", model_id: model_id, target_kind: "chunk",
      strategy_id: strategy_id, source_id: source_id,
      idem_key: "embed:#{model_id}:chunk:#{strategy_id}:src:#{source_id}", state: "pending")
    source_id
  end
end
