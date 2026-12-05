# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"

# The caller-side mint: the seed's example key forms, idempotency, the
# failed-key exemption, and the full Inline round.
class EnqueueTest < Minitest::Test
  # enqueue — the concurrent mint race adopts winners on a second connection
  non_transactional! "the concurrent mint race adopts winners on a second connection"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @mock = MockEmbeddingsServer.new.start
  end

  def teardown
    @mock&.stop
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def test_mint_determinism_and_idempotent_re_enqueue
    @tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @tenancy[:quest_id], seq: 1, text: "one claim")
    PipelineFixtures.register_test_model(conn, @mock)
    @mock.script([{type: :embeddings, vectors: [vec0], usage: {prompt_tokens: 1, total_tokens: 1}}])

    model = PipelineFixtures::MINILM_MODEL_ID
    qid = @tenancy[:quest_id]
    first = Kquest::Pipeline::Enqueue.embed(model_id: model, target_kind: "claim", quest_id: qid,
      user_id: @user_id, phase_id: @tenancy[:phase_id])
    assert_equal :created, first[:status]

    # The seed's example key form, verbatim.
    assert_equal 1, conn[:embed_jobs].where(idem_key: "embed:#{model}:claim:quest:#{qid}").count

    again = Kquest::Pipeline::Enqueue.embed(model_id: model, target_kind: "claim", quest_id: qid,
      user_id: @user_id, phase_id: @tenancy[:phase_id])
    assert_equal :noop, again[:status] # the first enqueue COMPLETED it in-request
    assert_equal first[:id], again[:id]
    assert_equal 1, conn[:embed_jobs].where(user_id: @user_id, kind: "embed").count

    # The chunk-family key forms, verbatim: quest- and src-scoped.
    strategy_id = PipelineFixtures.mint_strategy(conn)
    source = Kquest::Pipeline::FetchBody.call(user_id: @user_id, url: "https://fixture.example/enqueue-src",
      title: "Enqueue src fixture", role: "citable", snapshot_text: "chunkable text\n",
      raw_body: "raw", quest_id: qid, conn: conn)
    quest_chunk = Kquest::Pipeline::Enqueue.chunk(strategy_id: strategy_id, quest_id: qid, user_id: @user_id)
    assert_equal :created, quest_chunk[:status]
    assert conn[:embed_jobs].where(idem_key: "chunk:#{strategy_id}:quest:#{qid}").first
    src_chunk = Kquest::Pipeline::Enqueue.chunk(strategy_id: strategy_id, quest_id: qid, user_id: @user_id,
      source_id: source[:source_id])
    # SUPERVISOR-RULED AMENDMENT 2026-11-29 (chunk-chain I04 wiring): the fetch
    # door now AUTO-mints the source's chunk job (idem key
    # `chunk:<strategy>:src:<sid>`) and the Inline processor completes it
    # in-request — the hand-mint below is the idem noop (J-IDEM), which is the
    # new law working, not a regression.
    assert_equal :noop, src_chunk[:status]
    assert conn[:embed_jobs].where(idem_key: "chunk:#{strategy_id}:src:#{source[:source_id]}").first
    # need-family form (frontier_need) via the embed mint:
    need = Kquest::Pipeline::Enqueue.embed(model_id: model, target_kind: "frontier_need", quest_id: qid,
      user_id: @user_id, phase_id: @tenancy[:phase_id])
    assert_equal :created, need[:status]
    assert conn[:embed_jobs].where(idem_key: "embed:#{model}:need:quest:#{qid}").first
  end

  def test_failed_attempts_do_not_pin_the_key
    @tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @tenancy[:quest_id], seq: 1, text: "retry claim")
    PipelineFixtures.register_test_model(conn, @mock)
    @mock.script([{type: :embeddings, vectors: [vec0], usage: {prompt_tokens: 1, total_tokens: 1}}])
    model = PipelineFixtures::MINILM_MODEL_ID
    key = "embed:#{model}:claim:quest:#{@tenancy[:quest_id]}"

    # The seed's j08→j07 law: a failed row sharing the key does not block.
    failed_id = PipelineFixtures.mint_embed_job(conn, user_id: @user_id, quest_id: @tenancy[:quest_id],
      phase_id: @tenancy[:phase_id], kind: "embed", model_id: model, target_kind: "claim",
      idem_key: key, state: "failed")
    assert_equal "failed", conn[:embed_jobs].where(id: failed_id).first[:state]

    retry_result = Kquest::Pipeline::Enqueue.embed(model_id: model, target_kind: "claim",
      quest_id: @tenancy[:quest_id], user_id: @user_id, phase_id: @tenancy[:phase_id])

    assert_equal :created, retry_result[:status]
    refute_equal failed_id, retry_result[:id]
    assert_equal 2, conn[:embed_jobs].where(idem_key: key).count # failed + the new attempt
    assert_equal "complete", conn[:embed_jobs].where(id: retry_result[:id]).first[:state]
  end

  def test_enqueue_through_the_inline_queue_completes_end_to_end
    @tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @tenancy[:quest_id], seq: 1,
      text: "the full enqueue-queue-runner-wire-ledger round")
    PipelineFixtures.register_test_model(conn, @mock)
    @mock.script([{type: :embeddings, vectors: [vec0], usage: {prompt_tokens: 4, total_tokens: 4}}])

    result = Kquest::Pipeline::Enqueue.embed(model_id: PipelineFixtures::MINILM_MODEL_ID,
      target_kind: "claim", quest_id: @tenancy[:quest_id], user_id: @user_id,
      phase_id: @tenancy[:phase_id])

    assert_equal :created, result[:status]
    job = conn[:embed_jobs].where(id: result[:id]).first
    assert_equal "complete", job[:state] # the Inline processor ran it in-request
    assert_equal 1, conn[PipelineFixtures::MINILM_TABLE.to_sym].where(job_id: job[:id]).count
    spend = conn[:usage_events].where(id: job[:usage_event_id]).first
    refute_nil spend
    assert_equal 4, spend[:input_tokens]
    assert_equal 1, @mock.captured_requests.size
  end

  # The push seam (plan-20261129T052210Z-chunk-chain ENTRY 1 §1): `push:
  # false` performs the find-or-create and returns WITHOUT queueing — the row
  # stays pending and nothing consumed it; the caller's later Enqueue.push
  # runs it. (The fetch door's ingestion transaction mints exactly this way:
  # the push lands only after the transaction commits.)
  def test_push_false_mints_without_queueing_and_the_later_push_runs_it
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    strategy_id = PipelineFixtures.mint_strategy(conn)
    source_id = stage_source_directly(quest_id: tenancy[:quest_id], text: "push seam body. " * 40 + "\n")

    result = Kquest::Pipeline::Enqueue.chunk(strategy_id: strategy_id, quest_id: tenancy[:quest_id],
      user_id: @user_id, phase_id: tenancy[:phase_id], source_id: source_id,
      conn: conn, push: false)
    assert_equal :created, result[:status]
    assert_equal "pending", conn[:embed_jobs].where(id: result[:id]).first[:state],
                 "push: false queues NOTHING — the row stays pending"
    assert_empty conn[:chunks].where(source_id: source_id), "no body ran"

    Kquest::Pipeline::Enqueue.push(result[:id], status: Kquest::Pipeline::Enqueue::RESULT_CREATED)
    assert_equal "complete", conn[:embed_jobs].where(id: result[:id]).first[:state],
                 "the caller's later push runs the body"
    assert_operator conn[:chunks].where(source_id: source_id).count, :>=, 1
  end

  # A directly staged source (row + blob + membership) — no fetch door, no
  # auto-mint: the push seam is exercised in isolation.
  def stage_source_directly(quest_id:, text:)
    require "digest"
    require "stringio"
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(text)
    Kquest::BlobUploader.store(StringIO.new(text), kind: :snapshot, user: @user_id,
                               source_urn: urn)
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://fixture.example/#{urn}",
      canonical_url: "https://fixture.example/#{urn}", urn: urn,
      title: "Push seam fixture", role: "citable", fetched_at: Time.now.floor(6),
      snapshot_sha256: sha, raw_sha256: sha, snapshot_byte_count: text.bytesize
    )
    conn[:quest_sources].insert(quest_id: quest_id, source_id: source_id, user_id: @user_id)
    source_id
  end

  # PER-SOURCE chunk keys (2026-11-29 concurrency fix): the chain's chunk
  # leg mints one embed row per (model, strategy, SOURCE); the quest-wide
  # family key stays reachable for direct mints (source_id: nil).
  def test_chunk_embed_keys_are_per_source_and_the_family_form_survives
    @tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    PipelineFixtures.register_test_model(conn, @mock)
    strategy_id = PipelineFixtures.mint_strategy(conn)
    model = PipelineFixtures::MINILM_MODEL_ID
    source_id = stage_source_directly(quest_id: @tenancy[:quest_id],
                                      text: "per-source key fixture body. " * 20 + "\n")

    per_source = Kquest::Pipeline::Enqueue.embed(model_id: model, target_kind: "chunk",
      quest_id: @tenancy[:quest_id], user_id: @user_id, phase_id: @tenancy[:phase_id],
      strategy_id: strategy_id, source_id: source_id, push: false)
    assert_equal :created, per_source[:status]
    row = conn[:embed_jobs].where(id: per_source[:id]).first
    assert_equal "embed:#{model}:chunk:#{strategy_id}:src:#{source_id}", row[:idem_key]
    assert_equal source_id, row[:source_id]

    family = Kquest::Pipeline::Enqueue.embed(model_id: model, target_kind: "chunk",
      quest_id: @tenancy[:quest_id], user_id: @user_id, phase_id: @tenancy[:phase_id],
      strategy_id: strategy_id, push: false)
    assert_equal :created, family[:status]
    frow = conn[:embed_jobs].where(id: family[:id]).first
    assert_equal "embed:#{model}:chunk:#{strategy_id}", frow[:idem_key]
    assert_nil frow[:source_id]
  end

  # THE MINT RACE (2026-11-29 concurrency fix, live-exposed at first boot):
  # two concurrent mints of one key race find_or_create's check-then-insert
  # window; the loser's UniqueViolation must ADOPT THE WINNER'S ROW — never
  # raise into the minting body (a raw escape marked a healthy chunk job
  # failed). Deterministic: the winner's insert stays UNCOMMITTED (the
  # loser's find can't see it under READ COMMITTED), the loser's insert
  # BLOCKS on the uncommitted unique-index entry, and the winner's commit
  # releases the block straight into the violation.
  def test_a_concurrent_mint_race_adopts_the_winners_row_instead_of_raising
    @tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    PipelineFixtures.register_test_model(conn, @mock)
    strategy_id = PipelineFixtures.mint_strategy(conn)
    model = PipelineFixtures::MINILM_MODEL_ID
    source_id = stage_source_directly(quest_id: @tenancy[:quest_id],
                                      text: "race fixture body. " * 20 + "\n")
    key = "embed:#{model}:chunk:#{strategy_id}:src:#{source_id}"

    other = Sequel.connect(ENV["DATABASE_URL"])
    begin
      winner_id = nil
      racer = Thread.new do
        other.transaction do
          winner_id = other[:embed_jobs].insert(
            user_id: @user_id, quest_id: @tenancy[:quest_id],
            phase_id: @tenancy[:phase_id], kind: "embed", model_id: model,
            target_kind: "chunk", strategy_id: strategy_id, source_id: source_id,
            state: "pending", idem_key: key)
          sleep 0.4 # hold the uncommitted unique-index entry open
        end # commit — releases the loser's blocked insert into its violation
      end
      sleep 0.2 # let the uncommitted insert land before the loser's find

      loser = Kquest::Pipeline::Enqueue.embed(model_id: model, target_kind: "chunk",
        quest_id: @tenancy[:quest_id], user_id: @user_id, phase_id: @tenancy[:phase_id],
        strategy_id: strategy_id, source_id: source_id, push: false)

      racer.join
      assert_equal :resumed, loser[:status], "the loser adopted the winner's pending row"
      assert_equal winner_id, loser[:id]
      assert_equal 1, conn[:embed_jobs].where(idem_key: key).count,
                   "exactly one row — the idem key held under the race"
    ensure
      racer&.join
      other.disconnect
    end
  end

  def vec0
    @vec0 ||= [0.0] + Array.new(PipelineFixtures::MINILM_DIMS - 1, 0.0)
  end
end
