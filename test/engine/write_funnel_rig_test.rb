# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../support/tool_rig"

# The write-funnel rig (I08, the 2026-11-30T0215Z deadlock-ring dig): the
# TRULY-PARALLEL regression gate for the allocation-exclusion class. The
# incident: the per-quest allocation lock was a QUESTS-row tuple lock held
# to the outer COMMIT, and FK checks, audit writes, and PG's own tuple-lock
# queue touch that row by accident — six parallel evidence_adds deadlocked
# twice in the live shakedown (notes/incident-20261130T0215Z-allocation-
# lock-deadlock-ring.md). The fix moved the exclusion onto the advisory
# funnel: `with_quest_allocation_lock` (tools.rb) takes a transaction-scope
# `pg_advisory_xact_lock` keyed on the quest (ALLOCATION_LOCK_NAMESPACE +
# the crc32 of the quest uuid) — a lock object NO other machinery touches —
# so the ring's third ingredient (weak-mode accessors queued behind the row
# waiters) is structurally impossible. This rig is the class gate the two
# serial-only rigs could not be: it runs under BOTH suites with NO skip
# marking of any kind (a concurrency fix gated by a test the parallel gate
# skips is ungated — the incident's own aggravating-blindness finding).
#
# The rig drives the REAL evidence_add + claim_add through the REAL
# ToolHarness#invoke (the allocation rig's pattern — no LLM wire): real
# harness over the app gateway connection, real TranscriptLedger, engine
# defaults, the REAL supervisor.write_guard_for — never a stub guard; the
# session is claimed into the liveness registry. N = 4 fibers under ONE
# Async barrier, concurrent start (never artificially serialized — the
# barrier plus real PG waits ARE the contention; the rig never sleeps to
# force interleaving), each fiber's transaction on its own pooled
# connection through the full production shape: outer transaction +
# savepoint + guard_mutation! + audit (N = 4 pins the DB_POOL=5
# fiber_concurrency budget: 4 fibers + the test fiber = 5).
#
# The MIXED BATCH carries both dedup-target families the funnel exists for:
#   · the evidence batch on ONE shared staged source — two fibers cite the
#     SAME exact byte range (exactly one lands, the loser refuses in-band
#     DUPLICATE-RANGE, byte-identical to the frozen fixture line), one
#     fiber cites a DISJOINT range (lands), one fiber cites an
#     overlapping-but-distinct range over a PRE-PLANTED committed row
#     (lands with the §3.9 overlap note — never a refusal; the pre-planted
#     row makes the note's named ordinal deterministic under any lock
#     order);
#   · the claim batch — two fibers add the SAME canonical text (exactly one
#     row lands, the loser refuses in-band DUPLICATE-LABEL), two fibers add
#     DISTINCT texts (both land).
# GREEN = every call completed (no escape), zero
# Sequel::SerializationFailure / PG::TRDeadlockDetected anywhere (outcomes
# AND audit rows), the successful evidence_adds report DISTINCT CONSECUTIVE
# E-ids and the successful claim_adds DISTINCT CONSECUTIVE quest_seqs (the
# dense ordinals of the committed rows — the display-race pin), every audit
# row landed with a unique seq, and the in-band refusals are BYTE-IDENTICAL
# to the frozen refusal rendered through Texts.refusal with the slots
# derived from the survivor row. A collision that blows a raw
# UniqueViolation or loses a call is a rig FINDING about the funnel — never
# a tolerance to loosen.
class WriteFunnelRigTest < Minitest::Test
  # write_funnel_rig — the funnel's concurrent writers on separate connections (nfields/cmd_tuples for nil)
  non_transactional! "the funnel's concurrent writers on separate connections (nfields/cmd_tuples for nil)"

  include ToolRig

  N_FIBERS = 4 # DB_POOL=5 under fiber_concurrency: 4 fibers + the test fiber

  def setup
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

  # ── the evidence batch: collision + disjoint + overlap on ONE source ──

  def test_mixed_evidence_batch_lands_collision_disjoint_and_overlap_without_deadlocks
    snapshot = "write funnel rig snapshot line #{SecureRandom.hex(4)} — " * 4_000
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])
    # The PRE-PLANTED committed row (E1): committed BEFORE the batch, so the
    # overlapping fiber's §3.9 note names a deterministic ordinal under any
    # funnel lock order (a row landing mid-batch would make the note's
    # named ordinal order-dependent).
    conn[:evidence].insert(
      user_id: @user_id, quest_id: @quest_id, source_id: source.fetch(:id),
      snapshot_byte_count: snapshot.bytesize,
      byte_start: 0, byte_end: 1_000, reading: "the planted base reading",
      created_session_id: @session.fetch(:id), created_at: Time.now
    )

    results = run_concurrent_batch do |i|
      tool = build_tool("evidence_add")
      case i
      when 0, 1 # the duplicate-range collision: the SAME exact byte range
        @harness.invoke(tool, audit_name: "evidence_add",
                        src: "C1", byte_start: 10_000, byte_end: 11_000,
                        reading: "the colliding range, fiber #{i}")
      when 2 # a DISJOINT range — lands
        @harness.invoke(tool, audit_name: "evidence_add",
                        src: "C1", byte_start: 20_000, byte_end: 21_000,
                        reading: "a disjoint range")
      else # overlapping-but-distinct over the planted row — lands with the note
        @harness.invoke(tool, audit_name: "evidence_add",
                        src: "C1", byte_start: 500, byte_end: 1_500,
                        reading: "an overlapping-but-distinct range")
      end
    end

    # every one of the 4 calls completed — no escape, each outcome inspected
    assert_equal N_FIBERS, results.size
    results.each_with_index do |outcome, i|
      refute_nil outcome, "fiber #{i} never completed"
      refute outcome.is_a?(Hash) && outcome.key?(:rig_error),
             "fiber #{i} escaped the harness: #{outcome.is_a?(Hash) ? outcome[:rig_error].inspect : outcome.inspect}"
    end

    landed = results.select { |r| r.is_a?(String) }
    refused = results.select { |r| r.is_a?(Hash) && r.keys == [:error] }
    assert_equal 3, landed.size, "three of the four fibers land: #{results.inspect}"
    assert_equal 1, refused.size, "exactly the colliding loser refuses: #{results.inspect}"

    # the successful evidence_adds report DISTINCT, CONSECUTIVE E-ids — the
    # dense ordinals of the committed rows (planted E1, the batch's three
    # successes E2..E4 in lock order): the display-race pin
    ids = landed.map { |r| r[/\AE(\d+)/, 1] }
    assert_equal %w[2 3 4], ids.sort,
                 "the reported E-ids are the distinct consecutive dense ordinals: #{landed.inspect}"

    # exactly the expected evidence rows landed: the planted row + the three
    # batch successes (the colliding loser's savepoint rolled back — no row)
    assert_equal 4, conn[:evidence].where(quest_id: @quest_id).count

    # the overlapping-but-distinct fiber landed with the §3.9 overlap note —
    # a SUCCESS note, never a refusal — naming the planted row deterministically
    overlap_answer = landed.find { |r| r.include?("overlaps") }
    assert overlap_answer,
           "the overlapping-but-distinct fiber landed with the §3.9 overlap note: #{landed.inspect}"
    assert_includes overlap_answer, "(overlaps E1, bytes 0–1000 —"

    # the in-band refusal is BYTE-IDENTICAL to the frozen fixture line with
    # the slots derived from the survivor row (the located E-ordinal)
    survivor = conn[:evidence].where(quest_id: @quest_id, source_id: source.fetch(:id),
                                     byte_start: 10_000, byte_end: 11_000).first
    assert survivor, "the colliding range's survivor row landed"
    rank = conn[:evidence].where(quest_id: @quest_id)
                          .where(Sequel.lit("(created_at, id) <= (?, ?)",
                                            survivor.fetch(:created_at), survivor.fetch(:id))).count
    assert_equal Kquest::Tools::Texts.refusal(
      "evidence_add", "duplicate-range",
      located: "E#{rank} on C1, bytes 10000–11000"
    ), refused[0][:error],
       "byte-matched against the runtime-parsed frozen fixtures/evidence_add.md line"

    # the audit census: one row per call, unique seq (gaps legal), ok on the
    # successes, the refusal row carrying its census rule-id — and ZERO
    # serialization-failure / deadlock classes anywhere
    rows = conn[:tool_calls].where(session_id: @session.fetch(:id)).all
    assert_equal N_FIBERS, rows.size, "exactly one audit row per call"
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size,
                 "unique seq values under the uq_tool_calls_session_seq race (gaps legal)"
    assert_equal N_FIBERS - 1, rows.count { |r| r[:ok] }, "every success audited ok: true"
    refusal_row = rows.find { |r| !r[:ok] }
    assert_equal "DUPLICATE-RANGE", refusal_row[:error_class],
                 "the refusal row carries its census rule-id: #{refusal_row.inspect}"
    rows.each do |row|
      refute_match(/Unique|Serialization|Deadlock/i, row[:error_class].to_s,
                   "audit row #{row[:seq]} carries a raw error class — the harness owns nothing raw here")
    end
    refute_match(/SerializationFailure|TRDeadlockDetected|deadlock detected/i,
                 JSON.generate(results))
    refute_match(/SerializationFailure|TRDeadlockDetected|deadlock detected/i, JSON.generate(rows))
  end

  # ── the claim batch: same-canonical collision + distinct texts ────────

  def test_mixed_claim_batch_dedups_same_canonical_in_band_and_allocates_consecutive_seqs
    colliding = "the same canonical claim raced by two funnel fibers"
    results = run_concurrent_batch do |i|
      tool = build_tool("claim_add")
      case i
      when 0, 1 # the duplicate-label collision: the SAME canonical text
        @harness.invoke(tool, audit_name: "claim_add", text: colliding)
      else # DISTINCT texts — both land
        @harness.invoke(tool, audit_name: "claim_add",
                        text: "a distinct funnel-rig claim #{i} — #{SecureRandom.hex(4)}")
      end
    end

    # every one of the 4 calls completed — no escape, each outcome inspected
    assert_equal N_FIBERS, results.size
    results.each_with_index do |outcome, i|
      refute_nil outcome, "fiber #{i} never completed"
      refute outcome.is_a?(Hash) && outcome.key?(:rig_error),
             "fiber #{i} escaped the harness: #{outcome.is_a?(Hash) ? outcome[:rig_error].inspect : outcome.inspect}"
    end

    landed = results.select { |r| r.is_a?(String) }
    refused = results.select { |r| r.is_a?(Hash) && r.keys == [:error] }
    assert_equal 3, landed.size, "three of the four fibers land: #{results.inspect}"
    assert_equal 1, refused.size, "exactly the canonical loser refuses: #{results.inspect}"
    assert refused[0][:error].to_s.include?("DUPLICATE-LABEL"),
           "the loser refuses in-band (duplicate-label), never a raw UniqueViolation"

    # the successful claim_adds allocate DISTINCT, CONSECUTIVE quest_seqs
    seqs = landed.map { |r| r[/\AK(\d+)/, 1] }
    assert_equal %w[1 2 3], seqs.sort,
                 "the quest_seqs are the consecutive allocations 1..N: #{landed.inspect}"
    assert_equal 3, conn[:claims].where(quest_id: @quest_id).count,
                 "exactly one row per distinct canonical"

    # the in-band refusal is BYTE-IDENTICAL to the frozen fixture line with
    # the slot derived from the survivor row (the existing K-alias)
    survivor = conn[:claims].where(quest_id: @quest_id, text: colliding).first
    assert survivor, "the colliding canonical's survivor row landed"
    assert_equal Kquest::Tools::Texts.refusal(
      "claim_add", "duplicate-label", existing: "K#{survivor.fetch(:quest_seq)}"
    ), refused[0][:error],
       "byte-matched against the runtime-parsed frozen fixtures/claim_add.md line"

    # the audit census: one row per call, unique seq (gaps legal), ok on the
    # successes, the refusal row carrying its census rule-id — and ZERO
    # serialization-failure / deadlock classes anywhere
    rows = conn[:tool_calls].where(session_id: @session.fetch(:id)).all
    assert_equal N_FIBERS, rows.size, "exactly one audit row per call"
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size,
                 "unique seq values under the uq_tool_calls_session_seq race (gaps legal)"
    assert_equal N_FIBERS - 1, rows.count { |r| r[:ok] }, "every success audited ok: true"
    refusal_row = rows.find { |r| !r[:ok] }
    assert_equal "DUPLICATE-LABEL", refusal_row[:error_class],
                 "the refusal row carries its census rule-id: #{refusal_row.inspect}"
    rows.each do |row|
      refute_match(/Unique|Serialization|Deadlock/i, row[:error_class].to_s,
                   "audit row #{row[:seq]} carries a raw error class — the harness owns nothing raw here")
    end
    refute_match(/SerializationFailure|TRDeadlockDetected|deadlock detected/i,
                 JSON.generate(results))
    refute_match(/SerializationFailure|TRDeadlockDetected|deadlock detected/i, JSON.generate(rows))
  end

  private

  # N fibers under ONE barrier, concurrent start (never artificially
  # serialized); each fiber's transaction rides its own pooled connection
  # through the full production shape: outer transaction + savepoint +
  # guard_mutation! + audit (the guard-lock rig's own law). Every outcome
  # is CAPTURED and inspected — no escape.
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
