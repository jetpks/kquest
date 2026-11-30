# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"

# The guard-lock rig (the 2026-11-29 guard-lock iteration): a parallel-batch
# regression net for the lock-free write-guard detection scan. The incident
# (notes/incident-20261129T1130Z-graph-invalid-dual-arm.md, §The deadlock
# dig) was a 3–4-way deadlock ring through the quest's open session row —
# the old scan locked the sessions rows FOR UPDATE inside every mutating
# tool call's transaction. With the scan plain, this rig proves the
# production shape still lands cleanly under forced contention: N = 4
# concurrent MUTATING calls through the REAL ToolHarness#invoke with the
# REAL write_guard_for (no LLM wire, no MockCompletionsServer — the rig
# drives ToolHarness#invoke directly, the tool_harness_test pattern),
# parallel fibers on separate pooled connections, all
# contending on the SAME quest (the guard scan surface), the SAME session's
# audit-seq unique index (uq_tool_calls_session_seq — the ledger's
# savepoint-retry resolves them), and the SAME staged source's rows
# (containment/dedup probes over rows the fibers write around).
#
# The calls succeed BY CONSTRUCTION: each fiber writes a pre-allocated
# DISJOINT byte range of the shared source (uq_evidence_quest_range never
# collides). A claim_seq = max+1 race is NEVER a success criterion — that
# was the documented residue of the lock-free guard scan; the 2026-11-30
# allocation-lock fix now owns that family (with_quest_allocation_lock,
# tools.rb — see the allocation_lock_rig_test.rb sibling). Deterministic
# deadlock reproduction is NOT feasible and NOT required: the barrier +
# real PG waits are the contention; the rig never sleeps to force
# interleaving and never asserts lock-free-ness by absence of blocking.
#
# SERIAL-ONLY by the KQUEST_TEST_WORKER marking (lib/tasks/parallel_tests.rake):
# the rig's four fibers each hold a pooled connection under forced contention
# (the DB_POOL=5 budget) — a parallel worker skips it, and the skip still
# counts as a run, so the parallel == serial census parity holds.
class GuardLockRigTest < Minitest::Test
  N_FIBERS = 4 # DB_POOL=5 under fiber_concurrency: 4 fibers + the test fiber

  # The rig's mutating tool: real writes against the shared staged source,
  # the real tools' check order (containment probe → dedup probe → write).
  # Instances are pre-bound to their tenancy and their PRE-ALLOCATED range
  # (with_tools takes instances; the writes JOIN the harness's
  # same-transaction audit through the shared gateway connection).
  class RangeWriter < Fast::Completions::Tool
    description "writes a pre-allocated evidence byte range (a MUTATION)"
    tool_name "range_writer"
    parameters { {"type" => "object", "properties" => {}} }

    def mutates? = true

    def initialize(conn:, user_id:, quest_id:, source_id:, snapshot_bytes:, range:)
      @conn = conn
      @user_id = user_id
      @quest_id = quest_id
      @source_id = source_id
      @snapshot_bytes = snapshot_bytes
      @range = range
    end

    def execute(**_args)
      # the containment probe: the cited range ⊆ the quest's receipts for
      # this source (the same rows all four fibers read — shared reads over
      # the receipt rows the batch writes around)
      covered = @conn[:serve_receipts]
                .where(quest_id: @quest_id, source_id: @source_id).all
                .any? { |r| r[:byte_start] <= @range[0] && @range[1] <= r[:byte_end] }
      unless covered
        raise Kquest::Engine::Error,
              "REFUSAL: RIG-DEFECT: byte range #{@range[0]}..#{@range[1]} is not contained " \
              "by the staged receipts (the rig minted them; this must never fire)"
      end

      # the dedup probe over the shared evidence rows (the fibers' own writes
      # — disjoint pre-allocated ranges make the exact-match check never fire)
      dup = @conn[:evidence].where(quest_id: @quest_id, source_id: @source_id,
                                   byte_start: @range[0], byte_end: @range[1]).first
      if dup
        raise Kquest::Engine::Error,
              "REFUSAL: RIG-DEFECT: byte range #{@range[0]}..#{@range[1]} already cited " \
              "(pre-allocated ranges are disjoint; this must never fire)"
      end

      # the shared source row read (the same snapshot row every fiber reads)
      source = @conn[:sources].where(id: @source_id).first
      raise Kquest::Engine::Error, "REFUSAL: RIG-DEFECT: the staged source vanished" unless source

      # the REAL write: this fiber's pre-allocated disjoint range
      @conn[:evidence].insert(
        user_id: @user_id, quest_id: @quest_id, source_id: @source_id,
        reading: "rig fiber range #{@range[0]}..#{@range[1]}",
        byte_start: @range[0], byte_end: @range[1], snapshot_byte_count: @snapshot_bytes
      )
      {written: "bytes #{@range[0]}..#{@range[1]} of #{source[:urn]}"}
    end
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    # SERIAL-ONLY marking — the FIRST statement, before any fixture minting:
    # a parallel worker runs this file as N skips (skips count as runs, so
    # the parallel == serial census parity holds; minitest prints the skips).
    skip "the guard-lock rig is SERIAL-ONLY: its four fibers each hold a pooled " \
         "connection under forced contention (the DB_POOL=5 connection budget — " \
         "KQUEST_TEST_WORKER marks the parallel workers that must not run it)" if ENV["KQUEST_TEST_WORKER"]

    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @quest_id = tenancy[:quest_id]
    @phase_id = tenancy[:phase_id]
    @session_id = tenancy[:session_id]

    # the REAL supervisor + the session claimed into its liveness registry
    # (the landed pattern — the mint inserts the session row directly)
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session_id)

    # ONE staged source all four fibers contend on: the whole snapshot was
    # served to this quest (the receipt the containment probe demands)
    snapshot_bytes = 8_000
    @source_id = stage_source(snapshot_bytes: snapshot_bytes)

    # pre-allocated DISJOINT ranges — success by construction (allocated
    # BEFORE the barrier, never max+1 inside the transaction)
    @ranges = Array.new(N_FIBERS) { |i| [i * 1_000, (i + 1) * 1_000] }

    # the REAL harness stack: the app gateway connection, the real
    # TranscriptLedger, the engine defaults, and the REAL write guard —
    # never a stub guard
    session = {id: @session_id, user_id: @user_id, quest_id: @quest_id,
               phase_id: @phase_id, model: "test-model"}
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    guard = @supervisor.write_guard_for(session)
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger,
                                               config: config, write_guard: guard)
  end

  def teardown
    return unless @user_id

    conn[:evidence].where(user_id: @user_id).delete
    Kquest::Engine::SessionSupervisor.registry_clear
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── the rig ──────────────────────────────────────────────────────────

  def stage_source(snapshot_bytes:)
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest("the guard-lock rig snapshot")
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://rig.test/#{urn}",
      canonical_url: "https://rig.test/#{urn}", urn: urn,
      title: "Guard-lock rig source", role: "citable", fetched_at: Time.now,
      snapshot_sha256: sha, raw_sha256: sha, snapshot_byte_count: snapshot_bytes
    )
    conn[:quest_sources].insert(quest_id: @quest_id, source_id: source_id, user_id: @user_id)
    conn[:serve_receipts].insert(user_id: @user_id, quest_id: @quest_id,
                                 session_id: @session_id, source_id: source_id,
                                 byte_start: 0, byte_end: snapshot_bytes)
    source_id
  end

  # N = 4 fibers under ONE barrier, concurrent start (never artificially
  # serialized); each fiber's transaction rides its own pooled connection
  # (the fiber_concurrency law) through the full production transaction
  # shape: outer transaction + savepoint + guard_mutation! + audit.
  def run_concurrent_batch
    outcomes = Array.new(N_FIBERS)
    Sync do
      barrier = Async::Barrier.new
      N_FIBERS.times do |i|
        barrier.async do
          tool = RangeWriter.new(conn: conn, user_id: @user_id, quest_id: @quest_id,
                                 source_id: @source_id, snapshot_bytes: 8_000,
                                 range: @ranges[i])
          # every outcome is CAPTURED and inspected — no escape
          outcomes[i] = begin
            @harness.invoke(tool, audit_name: "range_writer")
          rescue StandardError => e
            {rig_error: "#{e.class}: #{e.message}"}
          end
        end
      end
      barrier.wait
    end
    outcomes
  end

  # The rig: four concurrent mutating calls through the REAL harness + the
  # REAL guard, forced contention on the same quest (the guard scan), the
  # same session's audit-seq index, and the same staged source — every call
  # lands, every audit row is ok, zero serialization failures.
  def test_guard_lock_four_concurrent_mutating_calls_all_land_without_serialization_failures
    outcomes = run_concurrent_batch

    # every one of the 4 calls completed — no escape, each succeeded
    assert_equal N_FIBERS, outcomes.size
    outcomes.each_with_index do |outcome, i|
      refute_nil outcome, "fiber #{i} never completed"
      refute outcome.key?(:rig_error), "fiber #{i} escaped: #{outcome[:rig_error].inspect}"
      assert outcome.is_a?(Hash) && outcome[:written],
             "fiber #{i} did not succeed by construction: #{outcome.inspect}"
    end

    # the audit census: exactly 4 tool_calls rows for the session, ALL ok,
    # error_class nil on every row — in particular ZERO serialization
    # failures or deadlock classes anywhere
    rows = conn[:tool_calls].where(session_id: @session_id).all
    assert_equal N_FIBERS, rows.size, "exactly one audit row per call"
    rows.each do |row|
      assert_equal true, row[:ok], "audit row #{row[:seq]} refused: #{row[:result].inspect}"
      assert_nil row[:error_class],
                 "audit row #{row[:seq]} carries #{row[:error_class].inspect} — a serialization " \
                 "failure class here is the deadlock the fix dissolves"
    end
    assert_equal N_FIBERS, rows.map { |r| r[:seq] }.uniq.size,
                 "unique seq values under the uq_tool_calls_session_seq race (gaps legal)"
    assert_equal ["range_writer"], rows.map { |r| r[:tool] }.uniq

    # the 4 intended writes landed — each fiber's pre-allocated disjoint
    # range exactly once
    assert_equal N_FIBERS, conn[:evidence].where(quest_id: @quest_id).count
    landed = conn[:evidence].where(quest_id: @quest_id)
                           .order(:byte_start).select_map([:byte_start, :byte_end])
    assert_equal @ranges.sort, landed, "every pre-allocated range landed exactly once"

    # zero serialization failures / deadlocks in ANY captured outcome (belt
    # to the audit census's suspenders — a raise outside invoke's rescue arm
    # lands here as rig_error)
    refute_match(/SerializationFailure|TRDeadlockDetected|deadlock detected/i,
                 JSON.generate(outcomes))
  end
end
