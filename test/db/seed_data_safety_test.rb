# frozen_string_literal: true

require "securerandom"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures" # (pulls PipelineFixtures)

# The seeds' data-safety rig (I13 AC3, contract item J): the dev shape,
# planted with the suite's own laws — a COMPLETED embed job on the seeded
# bge-m3 model row and the seeded para-800 strategy (its usage_events row:
# ck_embed_jobs_complete_spend demands a session+phase spend), a REAL
# emb_bge_m3_1024 row FK-referencing that job, and a chunks row on the
# seeded para-800 row — then config/db/seeds.rb (the file `hanami db
# prepare`'s seeds step loads) runs TWICE and every planted row must stay
# byte-identical after each load with the para-800 row id unchanged; a
# drifted law column heals to the seed value in one load while quest data
# stays intact and the model row's lifecycle columns (status/retired_at/
# registered_at — fk_emb_bge_m3_1024_model pins status,
# ck_emb_bge_m3_1024_status freezes it at 'active') are never written.
# At base the FIRST load raised PG::ForeignKeyViolation (the seeds deleted
# the model row and its referencing jobs) — this rig is the proof that
# class is dead. PipelineFixtures.mint_tenancy (not the orchestrator one)
# mints the phase+session the spend law requires; no skip marking.
class SeedDataSafetyTest < Minitest::Test
  # emb_bge_m3_1024's CHECK literal pins this uuid — the seeded D4 row.
  BGE_M3_MODEL_ID = "92000000-0000-4000-8000-000000000001"
  CHUNK_TEXT = "the planted data-safety chunk bytes" # ASCII: octets == chars

  def setup
    load_seeds! # order-proof: the seeded rows exist on any worker clone
    @tenancy = PipelineFixtures.mint_tenancy(conn) # user/quest/phase/session
    plant!
    @snapshot = snapshot
  end

  def teardown
    PipelineFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn
    @conn ||= Kquest::App["db.gateway"].connection
  end

  # The seeds file IS what `hanami db prepare`'s seeds step loads
  # (test/db/seed_contract_test.rb's pattern): loading it here is a seeds run.
  def load_seeds!
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def test_two_seed_loads_leave_the_planted_quest_data_byte_identical
    load_seeds!
    assert_snapshot_held("the first load")
    load_seeds!
    assert_snapshot_held("the second load")
  end

  def test_drifted_law_columns_heal_without_touching_quest_data
    conn[:embedding_models].where(id: BGE_M3_MODEL_ID)
                           .update(endpoint: "https://drifted.invalid/api")
    conn[:chunk_strategies].where(name: "para-800", version: 1).update(target_bytes: 999)

    load_seeds!

    healed_model = conn[:embedding_models].where(id: BGE_M3_MODEL_ID).first
    healed_strategy = conn[:chunk_strategies].where(name: "para-800", version: 1).first
    assert_equal @snapshot.dig(:model, :endpoint), healed_model[:endpoint],
                 "a drifted endpoint heals to the seed value"
    assert_equal @snapshot.dig(:strategy, :target_bytes), healed_strategy[:target_bytes],
                 "a drifted target_bytes heals to the seed value"
    assert_snapshot_held("the heal load")

    # The lifecycle columns are never written by the heal: fk_emb_bge_m3_1024_model
    # pins status against the live embeddings; retired_at/registered_at are
    # lifecycle history, not seed law. (One array compare — minitest 6's
    # assert_equal refuses a nil EXPECTATION, and retired_at is nil by law.)
    assert_equal @snapshot[:model].values_at(:status, :retired_at, :registered_at),
                 healed_model.values_at(:status, :retired_at, :registered_at),
                 "the heal never writes status/retired_at/registered_at"
  end

  # --- the planted dev shape -------------------------------------------------

  def plant!
    ids = @tenancy
    strategy_id = conn[:chunk_strategies]
                  .where(name: "para-800", version: 1).first.fetch(:id)
    source = OrchestratorFixtures.mint_source(conn, user_id: ids[:user_id],
                                              quest_id: ids[:quest_id],
                                              snapshot: CHUNK_TEXT)
    usage_event_id = conn[:usage_events].insert(
      user_id: ids[:user_id], quest_id: ids[:quest_id], phase_id: ids[:phase_id],
      session_id: ids[:session_id], kind: "embedding", model: "bge-m3",
      input_tokens: 1, output_tokens: 1
    )
    @job_id = conn[:embed_jobs].insert(
      user_id: ids[:user_id], quest_id: ids[:quest_id], phase_id: ids[:phase_id],
      kind: "embed", model_id: BGE_M3_MODEL_ID, target_kind: "chunk",
      strategy_id: strategy_id, source_id: source[:id], state: "complete",
      idem_key: "seed-data-safety-#{SecureRandom.hex(4)}", total_items: 1,
      done_items: 1, started_at: Time.now, ended_at: Time.now,
      usage_event_id: usage_event_id
    )
    @chunk_id = conn[:chunks].insert(
      source_id: source[:id], user_id: ids[:user_id], strategy_id: strategy_id,
      ordinal: 1, text: CHUNK_TEXT, byte_start: 0, byte_end: CHUNK_TEXT.bytesize,
      snapshot_byte_count: CHUNK_TEXT.bytesize
    )
    conn[:emb_bge_m3_1024].insert(
      model_id: BGE_M3_MODEL_ID, model_status: "active", user_id: ids[:user_id],
      target_kind: "chunk", chunk_id: @chunk_id,
      embedding: "[#{PipelineFixtures.vector(1024).join(',')}]",
      embedded_text: CHUNK_TEXT, job_id: @job_id
    )
  end

  def snapshot
    {
      embedding: conn[:emb_bge_m3_1024].where(job_id: @job_id).first,
      job: conn[:embed_jobs].where(id: @job_id).first,
      chunk: conn[:chunks].where(id: @chunk_id).first,
      strategy: conn[:chunk_strategies].where(name: "para-800", version: 1).first,
      model: conn[:embedding_models].where(id: BGE_M3_MODEL_ID).first
    }
  end

  # Byte-identical after the load: the vector text, the job's state/
  # timestamps/usage id/strategy id, the chunk text, the strategy row (its
  # id IS the quest data's reference — unchanged), and the model row.
  def assert_snapshot_held(label)
    after = snapshot
    assert_equal @snapshot, after, "planted quest data moved during #{label}"
    assert_equal @snapshot.dig(:strategy, :id), after.dig(:strategy, :id),
                 "the para-800 row id is the quest data's reference — never re-inserted"
  end
end
