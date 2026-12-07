# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../support/tool_rig"

# The serve-door single-flight rig (I15 G3, BACKLOG H5): the TRULY-PARALLEL
# regression gate for the chunk-ordinal construction race (the incident: two
# door callers on ONE fresh source both saw zero rows, both constructed, and
# the loser blew a raw uq_chunks_source_strategy_ordinal — or, later, the
# worker's late chunk job re-minted 1392 rows 2.5 min after serving). The
# fix under test: the per-source advisory BUILD lock (single-FLIGHT — the
# loser's re-query under the lock ADOPTS the winner's committed rows), the
# door's `Sequel::UniqueConstraintViolation` rescue (another-writer-won for
# a lockless writer), and the IDEMPOTENT per-source REPLACE (the worker's
# late job skips what the door already built — the served chunk ids stay
# stable).
#
# The write-funnel rig's chassis (verbatim): the REAL harness over the REAL
# SessionSupervisor#write_guard_for, N = 4 fibers under ONE Async::Barrier
# (the DB_POOL=5 budget: 4 fibers + the test fiber), every outcome CAPTURED.
# Runs under BOTH suites with NO skip marking (the write-funnel law). The
# never-raw law rides the ToolRig teardown sweep; this rig also pins the
# audit rows and outcomes directly.
class ServeDoorRaceRigTest < Minitest::Test
  # serve_door_race_rig — racing serve doors on separate connections (nfields/cmd_tuples for nil)
  non_transactional! "racing serve doors on separate connections (nfields/cmd_tuples for nil)"

  include ToolRig

  N_FIBERS = 4 # DB_POOL=5 under fiber_concurrency: 4 fibers + the test fiber

  def setup
    mint
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
    # the embed completion's wire (the worker-skip case runs the embed body
    # through the Inline queue): the LOCAL test model pointed at the mock
    @embed_mock = MockEmbeddingsServer.new.start
    PipelineFixtures.register_test_model(conn, @embed_mock)
    conn[:tool_config].where(key: "tools.chunk_embedding_model").delete
    conn[:tool_config].insert(key: "tools.chunk_embedding_model",
                              text_value: PipelineFixtures::MINILM_MODEL_ID,
                              provenance: "test-minted config data")
  end

  def teardown
    @embed_mock&.stop
    conn[:evidence_edges].where(user_id: @user_id).delete if @user_id
    conn[:evidence].where(user_id: @user_id).delete if @user_id
    Kquest::Engine::SessionSupervisor.registry_clear
    super
  end

  # ── the snapshot factory: ~30 lines, paragraph-padded, NO chunk rows ──

  def race_snapshot
    lines = (1..30).map { |i| "race line #{i}: " + "filler words to pad the paragraph " * 4 }
    lines[14] = "race line 15: the unique Brinson passage lives here"
    lines.join("\n") + "\n"
  end

  # The deterministic list for a source (the worker's own derivation).
  def deterministic_list(source)
    strategy = conn[:chunk_strategies].where(id: PipelineFixtures.mint_strategy(conn)).first
    text = Kquest::Pipeline::ReadSnapshot.call(user_id: @user_id, source_urn: source[:urn])
    Kquest::Pipeline::Chunker.call(text,
      target_bytes: strategy[:target_bytes],
      overlap_bytes: strategy[:overlap_bytes],
      paragraph_aligned: strategy[:paragraph_aligned])
  end

  def script_vectors(count)
    @embed_mock.script([{type: :embeddings,
      vectors: Array.new(count) { [0.0] + Array.new(PipelineFixtures::MINILM_DIMS - 1, 0.0) },
      usage: {prompt_tokens: count, total_tokens: count}}])
  end

  def mint_chunk_job(source)
    Kquest::Pipeline::Enqueue.chunk(
      strategy_id: PipelineFixtures.mint_strategy(conn), quest_id: @quest_id,
      user_id: @user_id, phase_id: @session.fetch(:phase_id),
      source_id: source[:id], push: false, conn: conn
    ).fetch(:id)
  end

  # ── (1) THE RACE ────────────────────────────────────────────────────────

  def test_four_concurrent_door_calls_single_flight_adopt_and_never_raw
    source = mint_source(snapshot: race_snapshot) # C1 — staged, NO chunk rows

    results = run_concurrent_batch do |_i|
      Sync { @harness.invoke(build_tool("source_grep"), audit_name: "source_grep",
                                                        src: "C1", pattern: "Brinson") }
    end

    # every one of the 4 calls completed — no escape, each outcome inspected
    assert_equal N_FIBERS, results.size
    results.each_with_index do |outcome, i|
      refute outcome.is_a?(Hash) && outcome.key?(:rig_error),
             "fiber #{i} escaped the harness: #{outcome.inspect}"
    end

    # zero raw violation text in ANY outcome (the incident's class)
    refute_match(/UniqueConstraintViolation|UniqueViolation|CheckViolation/i,
                 JSON.generate(results))

    # every outcome is a served answer (first line: `chunk <uuid> …`) or a
    # frozen {error:} line — never raw
    lines = results.map { |r| r.is_a?(Hash) ? r[:error].to_s : r.to_s }
    lines.each do |line|
      assert(line.start_with?("chunk ") ||
             line.start_with?("REFUSAL: UNKNOWN-SOURCE") ||
             line.include?("nothing was served") ||
             line.include?("not yet been chunked"),
             "the outcome is served-or-frozen, never raw: #{line[0, 80].inspect}")
    end
    assert lines.any? { |l| l.start_with?("chunk ") },
           "at least one fiber SERVED: #{lines.inspect}"

    # the audit census: one row per call, every row non-raw (the ToolRig
    # teardown sweep re-asserts this — pinned here explicitly)
    rows = conn[:tool_calls].where(session_id: @session.fetch(:id)).all
    assert_equal N_FIBERS, rows.size, "exactly one audit row per call"
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size, "unique seq (gaps legal)"
    assert_never_raw_audit(rows)
    assert_never_raw_outcomes(*results)

    # the source's chunk rows: EXACTLY the deterministic list, ordinals
    # 1..n each ONCE (exactly one ordinal-1 row)
    list = deterministic_list(source)
    chunk_rows = conn[:chunks].where(source_id: source[:id]).order(:ordinal).to_a
    assert_equal list.size, chunk_rows.size,
                 "the deterministic count (no double construction): #{chunk_rows.inspect}"
    assert_equal (1..list.size).to_a, chunk_rows.map { |r| r[:ordinal] },
                 "exactly one ordinal-1 row and no gaps"

    # THE LOSER-ADOPT LAW: every chunk id served in ANY answer still exists
    # in chunks at the end (no stale ids from a re-mint)
    served_ids = results.flat_map { |r| r.to_s.scan(/chunk ([0-9a-f-]{36})/) }.flatten.uniq
      .concat(results.flat_map { |r| r.is_a?(Hash) ? r[:error].to_s.scan(/chunk ([0-9a-f-]{36})/) : [] }.flatten)
      .uniq
    existing_ids = chunk_rows.map { |r| r[:id] }
    refute_empty served_ids & existing_ids, "the served ids are the committed ids"
    (served_ids & existing_ids).size == served_ids.size ||
      flunk("stale chunk ids served: #{(served_ids - existing_ids).inspect}")
  end

  # ── (2) THE WORKER SKIP — the late chunk job adopts, ids stay stable ──

  def test_the_workers_late_chunk_job_skips_the_door_built_rows
    source = mint_source(snapshot: race_snapshot)
    list = deterministic_list(source)

    # the door builds the rows first (ONE serve through the real harness)
    Sync { @harness.invoke(build_tool("source_grep"), audit_name: "source_grep",
                                                      src: "C1", pattern: "Brinson") }
    door_ids = conn[:chunks].where(source_id: source[:id]).order(:ordinal).select_map(:id)
    assert_equal list.size, door_ids.size

    # the worker's chunk job lands AFTER the door built the rows
    job_id = mint_chunk_job(source)
    script_vectors(list.size) # the completion's embed mint+push needs its vectors
    Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job_id).first)

    after_ids = conn[:chunks].where(source_id: source[:id]).order(:ordinal).select_map(:id)
    assert_equal door_ids, after_ids, "the door's chunk IDS are unchanged (the write was skipped)"

    row = conn[:embed_jobs].where(id: job_id).first
    assert_equal "complete", row[:state], "the job completes (the skip is not a wedge)"
    assert_equal row[:total_items], row[:done_items], "the cursor advanced past the skip"

    embed = conn[:embed_jobs].where(kind: "embed", target_kind: "chunk",
                                    strategy_id: row[:strategy_id],
                                    source_id: source[:id]).first
    refute_nil embed, "the source's chunk-embed job row exists (adopted and pushed)"
  end

  # ── (3) THE REPLACE STILL REPLACES — whole, never partial ──────────────

  def test_the_replace_writes_fresh_and_replaces_divergent_rows_whole
    # (a) a source with NO rows: run writes the deterministic list
    fresh = mint_source(snapshot: race_snapshot)
    list = deterministic_list(fresh)
    job_id = mint_chunk_job(fresh)
    script_vectors(list.size)
    Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job_id).first)
    rows = conn[:chunks].where(source_id: fresh[:id]).order(:ordinal).to_a
    assert_equal list.size, rows.size, "no rows → the deterministic list is written"
    assert_equal (1..list.size).to_a, rows.map { |r| r[:ordinal] }

    # (b) a source whose rows DIFFER from the deterministic list (a minted
    # row with a wrong byte_end): run REWRITES them — new ids, the
    # deterministic coordinates
    divergent = mint_source(snapshot: race_snapshot)
    list2 = deterministic_list(divergent)
    stale_ids = mint_chunks(divergent, [[0, 50]]) # one wrong row
    job2 = mint_chunk_job(divergent)
    script_vectors(list2.size)
    Kquest::Pipeline::ChunkBody.new(conn: conn).run(conn[:embed_jobs].where(id: job2).first)
    rows2 = conn[:chunks].where(source_id: divergent[:id]).order(:ordinal).to_a
    assert_equal list2.size, rows2.size, "the divergent source is replaced whole"
    assert_empty stale_ids & rows2.map { |r| r[:id] },
                 "the stale row's id is gone (new ids minted)"
    assert_equal list2.map { |c| [c.byte_start, c.byte_end] },
                 rows2.map { |r| [r[:byte_start], r[:byte_end]] },
                 "the coordinates equal the deterministic list"
    assert_equal (1..list2.size).to_a, rows2.map { |r| r[:ordinal] }
  end

  # ── (4) THE DOOR'S RESCUE — another-writer-won, never raw ──────────────

  def test_a_constructor_unique_violation_is_rescued_to_the_frozen_refusal
    source = mint_source(snapshot: "a chunkless stub-rescue source\n")
    stub = ->(**) do
      raise Sequel::UniqueConstraintViolation,
            "PG::UniqueViolation: ERROR: duplicate key value violates unique constraint " \
            "\"uq_chunks_source_strategy_ordinal\" DETAIL: Key (source_id, strategy_id, ordinal)=(...)"
    end

    produced = nil
    Kquest::Pipeline::ChunkBody.stub(:construct_source!, stub) do
      produced = assert_raises(Kquest::Engine::Error) do
        execute_tool(build_tool("source_grep"), src: "C1", pattern: "x")
      end
    end

    assert_equal "UNCHUNKED-SOURCE", produced.error_class, "never the raw violation"
    assert_equal Kquest::Tools::Texts.refusal("source_read", "unchunked-source",
                                              src: source[:urn]), produced.message
    assert_empty conn[:chunks].where(source_id: source[:id]).to_a,
                 "the rescue path wrote nothing"
  end

  def test_the_adopt_variant_serves_the_other_writers_committed_rows
    source = mint_source(snapshot: "adopt variant: the winner wrote this chunk first\n" +
                                  "filler " * 60)
    winner_id = nil
    chunk_text = "adopt variant: the winner wrote this chunk first"
    stub = lambda do |conn:, source:, strategy_id:, **|
      # a COHERENT row (ck_chunks_len_coherent: bytesize == byte_end - byte_start)
      winner_id = conn[:chunks].insert(
        source_id: source[:id], user_id: source[:user_id], strategy_id: strategy_id,
        ordinal: 1, text: chunk_text,
        byte_start: 0, byte_end: chunk_text.bytesize,
        snapshot_byte_count: source[:snapshot_byte_count]
      )
      raise Sequel::UniqueConstraintViolation,
            "PG::UniqueViolation: duplicate key value violates unique constraint " \
            "\"uq_chunks_source_strategy_ordinal\""
    end

    answer = nil
    Kquest::Pipeline::ChunkBody.stub(:construct_source!, stub) do
      answer = execute_tool(build_tool("source_grep"), src: "C1", pattern: "winner")
    end

    assert_includes answer.to_s, "the winner wrote this chunk first",
                   "the door SERVES the committed rows (the re-query after the rescue)"
    assert_includes answer.to_s, "chunk #{winner_id}",
                   "the winner's chunk id is the served fetch handle"
    refute_includes answer.to_s, "REFUSAL:"
  end

  # ── (5) the lock lattice: the namespace is the funnel's NEIGHBOUR ─────

  def test_the_source_build_lock_namespace_is_its_own_object
    refute_equal Kquest::Pipeline::ChunkBody::SOURCE_BUILD_LOCK_NAMESPACE,
                 Kquest::Tools::Base::ALLOCATION_LOCK_NAMESPACE,
                 "27_506 ≠ 27_505 — a lock object NO other machinery touches"
  end

  # ── (6) the unchunked path through the REAL harness ────────────────────

  def test_through_the_real_harness_the_unchunked_path_audits_its_census_token
    mint_source(snapshot: "no chunk rows for the real-harness leg\n")
    stub = ->(**) { raise Sequel::UniqueConstraintViolation, "PG::UniqueViolation: uq_chunks" }

    outcome = nil
    Kquest::Pipeline::ChunkBody.stub(:construct_source!, stub) do
      outcome = Sync do
        @harness.invoke(build_tool("source_grep"), audit_name: "source_grep",
                                                   src: "C1", pattern: "x")
      end
    end

    assert outcome.is_a?(Hash) && outcome.key?(:error), "the frozen refusal is the outcome"
    row = conn[:tool_calls].where(session_id: @session.fetch(:id)).order(:seq).last
    assert_equal false, row[:ok]
    assert_equal "UNCHUNKED-SOURCE", row[:error_class], "the census token, never raw"
    refute_includes row[:error_class].to_s, "::", "no :: path in the audit"
  end

  private

  # N fibers under ONE barrier, concurrent start; every outcome CAPTURED
  # (verbatim from write_funnel_rig_test.rb#run_concurrent_batch).
  def run_concurrent_batch
    outcomes = Array.new(N_FIBERS)
    Sync do
      barrier = Async::Barrier.new
      N_FIBERS.times do |i|
        barrier.async do
          outcomes[i] = begin
            yield(i)
          rescue StandardError => e
            {rig_error: "#{e.class}: #{e.message}"}
          end
        end
      end
      barrier.wait
    end
    outcomes
  end
end
