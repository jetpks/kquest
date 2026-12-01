# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../tools/texts_test"

# The allocation-lock rig (the 2026-11-30 display-race fix): batch tool
# calls run as CONCURRENT fibers, each in its own transaction on its own
# pooled connection. The live incident: five concurrent evidence_adds in
# one model batch each counted only COMMITTED rows for the E-ordinal dense
# rank and ALL reported E158 while the rows saved correctly — the model's
# bookkeeping was poisoned (it narrated "probably E152–E157 were created").
# The same race family: claims' quest_seq max+1 (the guard-lock rig's
# documented residue — uq_claims_quest_seq would blow RAW, the harness's
# rescue arms own only CHECK violations), edge_add's derivation position,
# and report_draft's version_seq — since I09 the range/canonical dedup
# guards are conflict-idempotent (ON CONFLICT DO NOTHING + survivor
# re-read; the duplicate-edge guard and the allocation ordinals stay the
# funnel's own). The fix:
# `with_quest_allocation_lock` (tools.rb) — the transaction-scope advisory
# funnel (`pg_advisory_xact_lock` keyed on the quest) around every write
# tool's ALLOCATION+WRITE phase (NEVER a quests-row lock — the TRUE-law
# lattice, session_supervisor's lattice comment; never around wire
# probes — the holds are pure-DB, milliseconds).
#
# The rig drives the REAL evidence_add + claim_add through the REAL
# ToolHarness#invoke (the guard-lock rig's pattern — no LLM wire), N = 4
# fibers under one barrier on separate pooled connections, and asserts the
# outcomes the lock owes:
#   · the E-ids reported back are DISTINCT and CONSECUTIVE (the display race)
#   · the claims' quest_seqs are distinct (the residue, now owned)
#   · fibers adding the SAME canonical concurrently: exactly one row, the
#     rest in-band DUPLICATE-LABEL refusals — zero raw constraint blows
#     (the check-then-insert guard is atomic under the lock).
#
# SERIAL-ONLY by the KQUEST_TEST_WORKER marking (the guard-lock rig's own
# law): four fibers each hold a pooled connection under forced contention
# (the DB_POOL=5 budget) — a parallel worker skips, skips count as runs,
# and the parallel == serial census parity holds.
class AllocationLockRigTest < Minitest::Test
  include ToolRig

  N_FIBERS = 4 # DB_POOL=5 under fiber_concurrency: 4 fibers + the test fiber

  def setup
    # SERIAL-ONLY marking — the FIRST statement, before any fixture minting.
    skip "the allocation-lock rig is SERIAL-ONLY: its four fibers each hold a " \
         "pooled connection under forced contention (the DB_POOL=5 budget — " \
         "KQUEST_TEST_WORKER marks the parallel workers that must not run it)" if ENV["KQUEST_TEST_WORKER"]

    mint
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    guard = @supervisor.write_guard_for(@session)
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config, write_guard: guard)
  end

  def teardown
    # The never-raw sweep (I15 G1, BACKLOG H0 — the operator-ruled I15 fold-in):
    # this teardown predates ToolRig's and never called `super`, so the
    # suite-wide sweep did not run in this rig. BEFORE the deletes.
    assert_never_raw_audit(conn[:tool_calls].where(user_id: @user_id, ok: false).to_a) if @user_id

    return unless @user_id

    # the tenancy's evidence/claims first (fk order — the guard-lock rig's
    # own teardown law: evidence references sources, cleanup drops sources)
    conn[:evidence_edges].where(user_id: @user_id).delete
    conn[:evidence].where(user_id: @user_id).delete
    conn[:claims].where(user_id: @user_id).delete
    Kquest::Engine::SessionSupervisor.registry_clear
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── the display race itself ─────────────────────────────────────────

  def test_concurrent_evidence_adds_report_distinct_consecutive_e_ids
    snapshot = "allocation rig snapshot line #{SecureRandom.hex(4)} — " * 2_000
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])
    ranges = Array.new(N_FIBERS) { |i| [i * 5_000, (i + 1) * 5_000] }

    results = run_concurrent_batch do |i|
      tool = build_tool("evidence_add")
      @harness.invoke(tool, audit_name: "evidence_add",
                      src: "C1", byte_start: ranges[i][0], byte_end: ranges[i][1],
                      reading: "rig fiber #{i}")
    end

    ids = results.map { |r| r.is_a?(String) ? r[/\AE(\d+)/, 1] : nil }
    assert ids.compact.size == N_FIBERS,
           "every concurrent evidence_add succeeds and reports an E-id: #{results.inspect}"
    assert_equal N_FIBERS, ids.uniq.size,
                 "the reported E-ids are DISTINCT (the live race: five fibers all reported E158)"
    assert_equal (1..N_FIBERS).map(&:to_s).sort, ids.sort,
                 "the reported E-ids are the consecutive dense ordinals of the committed rows"
    assert_equal N_FIBERS, conn[:evidence].where(quest_id: @quest_id).count,
                 "the rows themselves all landed"
  end

  # ── the documented residue, now owned ────────────────────────────────

  def test_concurrent_claim_adds_allocate_distinct_quest_seqs
    results = run_concurrent_batch do |i|
      tool = build_tool("claim_add")
      @harness.invoke(tool, audit_name: "claim_add",
                      text: "a distinct rig claim #{i} — #{SecureRandom.hex(4)}")
    end

    seqs = results.map { |r| r.is_a?(String) ? r[/\AK(\d+)/, 1] : nil }
    assert seqs.compact.size == N_FIBERS,
           "every concurrent claim_add succeeds and reports a K-alias: #{results.inspect}"
    assert_equal N_FIBERS, seqs.uniq.size,
                 "the quest_seq allocations are DISTINCT (the max+1 residue — uq_claims_quest_seq)"
    assert_equal (1..N_FIBERS).map(&:to_s).sort, seqs.sort,
                 "the quest_seqs are the consecutive allocations 1..N"
    assert_equal N_FIBERS, conn[:claims].where(quest_id: @quest_id).count
  end

  # ── the check-then-insert guard under fire ───────────────────────────

  def test_concurrent_same_canonical_refuses_in_band_never_raw
    text = "the same canonical claim raced by every fiber at once"
    results = run_concurrent_batch do |_i|
      tool = build_tool("claim_add")
      @harness.invoke(tool, audit_name: "claim_add", text: text)
    end

    created = results.count { |r| r.is_a?(String) && r.include?("created") }
    refused = results.count do |r|
      r.is_a?(Hash) && r[:error].to_s.include?("DUPLICATE-LABEL")
    end
    assert_equal 1, created, "exactly one fiber's insert wins the canonical"
    assert_equal N_FIBERS - 1, refused,
                "the losers refuse in-band (duplicate-label teaching), never a raw UniqueViolation"
    assert_equal 1, conn[:claims].where(quest_id: @quest_id).count,
                 "exactly one claim row landed"
  end

  private

  # N fibers under ONE barrier, concurrent start (never artificially
  # serialized); each fiber's transaction rides its own pooled connection
  # through the full production shape: outer transaction + savepoint +
  # guard_mutation! + audit (the guard-lock rig's own law).
  def run_concurrent_batch
    outcomes = Array.new(N_FIBERS)
    Sync do
      barrier = Async::Barrier.new
      N_FIBERS.times do |i|
        barrier.async do
          outcomes[i] = yield(i)
        end
      end
      barrier.wait
    end
    outcomes
  end
end
