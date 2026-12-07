# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../support/tool_rig"

# The dedup-idempotency rig (I09): the conflict-path gate for the converted
# check-then-insert dedup guards. The conversion made the five named guards
# conflict-idempotent (`ON CONFLICT DO NOTHING` against their existing unique
# arbiters + a survivor re-read rendering the SAME frozen refusal the probe
# path renders, byte-identical, slots derived from the survivor row) so a raw
# UniqueViolation — which the harness's rescue arms do not own — is
# unreachable from them in every world, funnel or not.
#
# The rig drives the REAL tools through the REAL ToolHarness#invoke (the
# write-funnel rig's pattern — no LLM wire): real harness over the app
# gateway connection, real TranscriptLedger, engine defaults, the REAL
# supervisor.write_guard_for — never a stub guard; the session is claimed
# into the liveness registry. It runs under BOTH suites with NO skip marking
# of any kind (a conflict-path gate the parallel gate skips is ungated — the
# incident's own aggravating-blindness finding): the conflict-path outcomes
# are deterministic — the survivor's located values are committed-visible by
# the verified arbiter-wait semantics (an uncommitted sibling makes the
# loser's insert BLOCK on the arbiter; after the sibling COMMITS the loser's
# re-read SEES the committed survivor).
#
# Timing honesty: the rig never sleeps to force contention among the
# SYSTEM's fibers. The ONE sanctioned sleep sequences the fixture sibling's
# OWN commit in the concurrent duplicate-range test (the sibling is the
# rig's own fixture, never the system under test), and the assertions are
# timing-immune by design: the pre-check path and the conflict path render
# the same bytes from the same survivor row, so ANY interleaving passes the
# same assertions.
#
# Pool budget: at most 2 concurrent fibers per test beyond the test fiber
# (2 + 1 = 3 ≤ DB_POOL=5, the fiber_concurrency law).
#
# GREEN = every captured outcome inspected (no escape), zero
# Sequel::SerializationFailure / PG::TRDeadlockDetected /
# Sequel::UniqueConstraintViolation / PG::UniqueViolation anywhere (outcomes
# AND audit rows), every refusal render BYTE-IDENTICAL to Texts.refusal with
# the slots derived from the survivor row, every audit row landed with a
# unique seq (gaps legal — the ledger's law) carrying its census rule-id,
# and the refusal-creates-nothing row counts asserted. A conflict that blows
# a raw violation or loses a call is a rig FINDING about the conversion —
# never a tolerance to loosen.
class DedupIdempotencyTest < Minitest::Test
  # dedup_idempotency — concurrent dedup writers on separate connections (nfields/cmd_tuples for nil)
  non_transactional! "concurrent dedup writers on separate connections (nfields/cmd_tuples for nil)"

  include ToolRig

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
    return unless @user_id

    # the tenancy's rows first (fk order — the write-funnel rig's own
    # teardown law: evidence references sources, cleanup drops sources;
    # the report rows FK onto quests/sessions — ToolRig's own teardown
    # deletes them before the sweep's quests/users deletes)
    conn[:report_citations].where(user_id: @user_id).delete
    conn[:report_versions].where(user_id: @user_id).delete
    conn[:evidence_edges].where(user_id: @user_id).delete
    conn[:evidence].where(user_id: @user_id).delete
    # the frontier entries FK onto claims — swept before the claims delete
    # (the sweep's own reverse-FK law, at the rig's tenancy scope)
    conn[:frontier_entries].where(user_id: @user_id).delete
    conn[:claims].where(user_id: @user_id).delete
    Kquest::Engine::SessionSupervisor.registry_clear
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── (i) the fused-leg canonical dup ────────────────────────────────────

  # The fused legs carry NO dedup pre-check: a fused claim whose canonical
  # already exists is the one converted path LIVE under the funnel. The
  # whitespace variant proves the normalizer (canonicalize is the generated
  # column's mirror). The refusal raises inside the funnel block — the
  # savepoint rolls back and the already-inserted evidence row dies with it:
  # a refusal creates nothing.
  def test_fused_leg_canonical_dup_refuses_in_band_and_creates_nothing
    snapshot = "dedup rig snapshot line #{SecureRandom.hex(4)} — " * 1_000
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])
    committed = "the fused canonical target claim"
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                text: committed)

    # the invoke rides a reactor (the deadline watchdog needs Async::Task.current
    # — ToolRig#execute_tool's own Sync law, the single-fiber shape here)
    outcome = Sync do
      @harness.invoke(build_tool("evidence_add"), audit_name: "evidence_add",
                      src: "C1", byte_start: 1_000, byte_end: 2_000,
                      reading: "the fused dup's reading",
                      supports_new: [{"text" => "the  fused   canonical target claim "}])
    end

    assert_instance_of Hash, outcome
    assert_equal [:error], outcome.keys, "the loser refuses in-band, never a raw blow"
    assert_equal Kquest::Tools::Texts.refusal("claim_add", "duplicate-label",
                                              existing: "K1"),
                 outcome.fetch(:error),
                 "byte-matched against the runtime-parsed frozen fixtures/claim_add.md line"

    # a refusal creates nothing: the evidence row the call had already
    # inserted died with the savepoint; no claim, no edge
    assert_equal 0, conn[:evidence].where(quest_id: @quest_id).count, "no evidence row"
    assert_equal 1, conn[:claims].where(quest_id: @quest_id).count, "only the committed claim"
    assert_equal 0, conn[:evidence_edges].where(quest_id: @quest_id).count, "no edge"

    # the audit census: one row, the census rule-id, unique seq, zero raw classes
    rows = audit_rows
    assert_equal 1, rows.size
    assert_equal false, rows[0][:ok]
    assert_equal "DUPLICATE-LABEL", rows[0][:error_class],
                 "the refusal row carries its census rule-id"
    assert_equal "evidence_add", rows[0][:tool]
    refute_raw_outcomes(outcome)

    assert_audit_clean(rows)
  end

  # ── (ii) the concurrent duplicate-range conflict ───────────────────────

  # Fiber A (the RIG'S OWN fixture — a plain direct insert on its own pooled
  # connection, NO funnel) inserts the conflicting evidence row UNCOMMITTED,
  # signals, sleeps a fraction of a second, then commits. Fiber B runs
  # evidence_add for the same range through the REAL harness: its pre-check
  # reads before the sibling committed (sees nothing), its insert BLOCKS on
  # the arbiter, A commits, B's insert returns no row, B re-reads the
  # committed survivor and refuses the frozen DUPLICATE-RANGE with the
  # located E-ordinal — the same bytes the pre-check path renders, so the
  # assertions are timing-immune. Exactly ONE evidence row exists.
  def test_concurrent_duplicate_range_conflict_refuses_in_band_from_the_survivor
    snapshot = "dedup rig snapshot line #{SecureRandom.hex(4)} — " * 2_000
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])

    started = Async::Notification.new
    outcome = nil
    sibling = nil
    Sync do
      fixture = Async do
        begin
          conn.transaction do
            conn[:evidence].insert(
              user_id: @user_id, quest_id: @quest_id, source_id: source.fetch(:id),
              snapshot_byte_count: snapshot.bytesize,
              byte_start: 10_000, byte_end: 11_000, reading: "the sibling's fixture reading",
              created_session_id: @session.fetch(:id), created_at: Time.now
            )
            started.signal
            sleep 0.3 # the ONE sanctioned sleep: sequences the fixture's OWN commit
          end
          :committed
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      started.wait
      outcome = begin
        @harness.invoke(build_tool("evidence_add"), audit_name: "evidence_add",
                        src: "C1", byte_start: 10_000, byte_end: 11_000,
                        reading: "the racing loser's reading")
      rescue StandardError => e
        {rig_error: "#{e.class}: #{e.message}"}
      end
      sibling = fixture.wait
    end

    # every captured outcome inspected — no escape on either fiber
    refute sibling.is_a?(Hash) && sibling.key?(:rig_error),
           "the fixture sibling committed cleanly: #{sibling.inspect}"
    assert_instance_of Hash, outcome
    assert_equal [:error], outcome.keys, "the loser refuses in-band, never a raw blow"

    # byte-identity with the slots derived from the SURVIVOR row (the
    # located E-ordinal — the dense rank of the sibling's committed row)
    survivor = conn[:evidence].where(quest_id: @quest_id, source_id: source.fetch(:id),
                                     byte_start: 10_000, byte_end: 11_000).first
    assert survivor, "the sibling's row survived as the dedup arbiter's winner"
    rank = conn[:evidence].where(quest_id: @quest_id)
                          .where(Sequel.lit("(created_at, id) <= (?, ?)",
                                            survivor.fetch(:created_at), survivor.fetch(:id))).count
    assert_equal Kquest::Tools::Texts.refusal(
      "evidence_add", "duplicate-range",
      located: "E#{rank} on C1, bytes 10000–11000"
    ), outcome.fetch(:error),
       "byte-matched against the runtime-parsed frozen fixtures/evidence_add.md line"

    # refusal-creates-nothing: exactly ONE evidence row (the sibling's)
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count

    # the audit census: one row, the census rule-id, unique seq, zero raw classes
    rows = audit_rows
    assert_equal 1, rows.size
    assert_equal false, rows[0][:ok]
    assert_equal "DUPLICATE-RANGE", rows[0][:error_class],
                 "the refusal row carries its census rule-id"
    assert_equal "evidence_add", rows[0][:tool]
    refute_raw_outcomes(outcome)

    assert_audit_clean(rows)
  end

  # ── (iii) the frontier closed-need re-pose ─────────────────────────────

  # The single-threaded raw blow this conversion closes: re-posing a need
  # whose entry is CLOSED passes both open-state pre-checks and lands on
  # uq_frontier_need (ANY state). Post-conversion the loser triages by
  # re-read — no open entry for the re-posing claim, so the any-state need
  # row supplies the located alias — and refuses DUPLICATE-NEED in-band.
  def test_frontier_closed_need_repose_refuses_in_band_never_raw
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                text: "the closed-need claim")
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 2,
                                text: "the re-posing claim")
    # the closure law (closing the LAST open entry must leave the claim
    # satisfying something) — the fixture grants K1 a terminal (fixture-side
    # data, not the system under test)
    conn[:claims].where(quest_id: @quest_id, quest_seq: 1)
                 .update(terminal_type: "primary-empirical", terminal_basis: "fixture terminal")
    need = "the closed need string (authors, year, venue)"

    _opened, _closed, outcome = Sync do
      [@harness.invoke(build_tool("frontier_add"), audit_name: "frontier_add",
                       claim: "K1", need: need, uncertainty: 4, relevance: 5),
       @harness.invoke(build_tool("frontier_close"), audit_name: "frontier_close", claim: "K1"),
       @harness.invoke(build_tool("frontier_add"), audit_name: "frontier_add",
                       claim: "K2", need: need, uncertainty: 3, relevance: 3)]
    end

    assert_instance_of Hash, outcome
    assert_equal [:error], outcome.keys, "the closed-need re-pose refuses in-band, never raw"
    assert_equal Kquest::Tools::Texts.refusal("frontier_add", "duplicate-need",
                                              located: "\"#{need}\" on K1"),
                 outcome.fetch(:error),
                 "byte-matched against the runtime-parsed frozen fixtures/frontier_add.md line"

    # exactly ONE frontier row: the closed entry — the re-pose created nothing
    entries = conn[:frontier_entries].where(quest_id: @quest_id).to_a
    assert_equal 1, entries.size
    assert_equal "closed", entries[0][:state]

    # the audit census: three rows, the re-pose refusal carrying its rule-id
    rows = audit_rows
    assert_equal 3, rows.size
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size, "unique seq values (gaps legal)"
    assert_equal [true, true, false], rows.map { |r| r[:ok] }
    assert_equal "DUPLICATE-NEED", rows[2][:error_class]
    refute_raw_outcomes(outcome)

    assert_audit_clean(rows)
  end

  # ── (iv) claim_set's canonical collision + the exclude-self control ────

  # ON CONFLICT is insert-only, so the UPDATE path got a PRE-WRITE guard
  # (placed before the update, after the byte cap — the file's "all BEFORE
  # any write" law): rewriting one claim's text onto ANOTHER claim's
  # canonical (whitespace variant proves the normalizer) refuses the
  # borrowed duplicate-label in-band, the target claim's text UNCHANGED.
  def test_claim_set_canonical_collision_refuses_in_band_and_updates_nothing
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                text: "the collision target claim")
    target = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 2,
                                         text: "the rewriting claim")

    outcome = Sync do
      @harness.invoke(build_tool("claim_set"), audit_name: "claim_set",
                      node: "K2", text: "the  collision  target claim")
    end

    assert_instance_of Hash, outcome
    assert_equal [:error], outcome.keys, "the collision refuses in-band, never raw"
    assert_equal Kquest::Tools::Texts.refusal("claim_add", "duplicate-label",
                                              existing: "K1"),
                 outcome.fetch(:error),
                 "byte-matched against the runtime-parsed frozen fixtures/claim_add.md line"

    # the claim's own text is unchanged (a refusal creates nothing)
    assert_equal "the rewriting claim", conn[:claims].where(id: target).first[:text]
    assert_equal 2, conn[:claims].where(quest_id: @quest_id).count, "zero new rows"

    rows = audit_rows
    assert_equal 1, rows.size
    assert_equal false, rows[0][:ok]
    assert_equal "DUPLICATE-LABEL", rows[0][:error_class]
    assert_equal "claim_set", rows[0][:tool]
    refute_raw_outcomes(outcome)

    assert_audit_clean(rows)
  end

  # The guard EXCLUDES the node itself: an unchanged-own-text update (here a
  # whitespace variant of the claim's own text — the same canonical) still
  # succeeds.
  def test_claim_set_own_text_reupdate_still_succeeds
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: 1,
                                text: "the self-excluded claim")

    answer = Sync do
      @harness.invoke(build_tool("claim_set"), audit_name: "claim_set",
                      node: "K1", text: "the  self-excluded  claim ")
    end

    assert_instance_of String, answer, "the self-excluded update lands, never refuses"
    assert_includes answer, "K1 updated"
    assert_equal "the  self-excluded  claim ",
                 conn[:claims].where(quest_id: @quest_id, quest_seq: 1).first[:text]
    assert_audit_clean(audit_rows)
  end

  # ── (v) the racing report_bind re-bind ─────────────────────────────────

  # Two fibers bind the SAME draft version through the real harness under
  # one barrier: the deterministic binder produces the same ordinals from
  # the same body + corpus, so the racing citation inserts degrade to
  # idempotent-legal (the loser's DO NOTHING drops nothing real) and the
  # end state is deterministic — the citation rows land exactly once and
  # exactly one standing version. THREE deterministic interleavings exist,
  # all timing-immune, all gated (the third is the supervisor-ruled
  # amendment of 2026-11-30 — the I09 rig ruled only two):
  #   · BOTH SUCCEED — the loser's body read predates the winner's bound-body
  #     blob store: the loser's citation inserts ride the converted arbiter
  #     (no-op on conflict), the standing flip updates the same row, and both
  #     answers are the same bytes (the byte-identity here).
  #   · THE LOSER REFUSES IN-BAND — the loser's body read POSTDATES the
  #     winner's store (the test :store is in-process Memory, so the bound
  #     body's footnote block — which embeds the sources' kb: urns — is
  #     visible mid-race): the loser's hash scan fires BEFORE any binding
  #     write (the scan's own law) and renders the frozen hash-transcription
  #     refusal byte-identical, creating nothing. In-band, zero raw classes.
  #   · THE LOSER RAISES OUT-OF-BAND — the loser's body read predates the
  #     winner's store (the hash scan misses, world-1 shape) BUT the winner's
  #     bind stamps the draft's `bound_at` BEFORE the loser's draft lookup
  #     (`report_bind` filters `bound_at: nil` on the session's own drafts):
  #     the loser finds no draft version to bind and raises
  #     `ArgumentError: report_bind: no draft version to bind`, which
  #     ToolHarness#invoke deliberately RE-RAISES (a dispatch-boundary defect
  #     is terminal) — the rig captures it as a rig_error OUTSIDE the
  #     harness's own outcome shape. RULED WORLD, not an escape: the message
  #     is byte-pinned, the raise precedes every loser write (the loser
  #     created nothing), and the end state satisfies the SAME law as the
  #     other two worlds.
  # All three worlds satisfy the same end-state law; the first store REQUIRES
  # a successful bind, so at least one fiber succeeds in every interleaving.
  def test_racing_report_bind_rebind_is_idempotent_legal_never_raw
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis")
    body = "cites the first staged source[^1] and the second[^2]."
    execute_tool(build_tool("report_draft"), section: "findings/one", body: body)
    mint_source(snapshot: "a", title: "First", added_at: Time.now - 60)
    mint_source(snapshot: "b", title: "Second", added_at: Time.now - 30)

    outcomes = Array.new(2)
    Sync do
      barrier = Async::Barrier.new
      2.times do |i|
        barrier.async do
          outcomes[i] = begin
            @harness.invoke(build_tool("report_bind"), audit_name: "report_bind")
          rescue StandardError => e
            {rig_error: "#{e.class}: #{e.message}"}
          end
        end
      end
      barrier.wait
    end

    # every captured outcome inspected — no escape, zero raw classes, and
    # every outcome is one of the THREE deterministic worlds
    successes = []
    refusals = []
    escapes = []
    outcomes.each_with_index do |outcome, i|
      case outcome
      when String
        assert_includes outcome, "citations=2",
                        "the deterministic binder's set: #{outcome.inspect}"
        successes << outcome
      when Hash
        if outcome.key?(:rig_error)
          # The RULED THIRD WORLD (supervisor ruling 2026-11-30): the loser's
          # draft lookup lost the bound_at race and the harness's
          # ArgumentError arm re-raised. Ruled, never tolerated: the message
          # is the exact raise (byte-pinned — anything else is a rig
          # FINDING), and the raise carried no audit row (it left the
          # harness's transaction before audit!) and wrote nothing.
          assert_equal "ArgumentError: report_bind: no draft version to bind",
                       outcome.fetch(:rig_error),
                       "fiber #{i} escaped the harness with an UNRULED error: #{outcome.inspect}"
          escapes << outcome
        else
          assert_equal [:error], outcome.keys,
                       "fiber #{i} escaped the harness: #{outcome.inspect}"
          assert_equal Kquest::Tools::Texts.refusal("report_bind", "hash-transcription"),
                       outcome.fetch(:error),
                       "the loser's in-band refusal is the frozen line, byte-identical"
          refusals << outcome
        end
      else
        flunk "fiber #{i} never completed: #{outcome.inspect}"
      end
    end
    refute_empty successes, "the first store requires a successful bind — at least one lands"
    assert_equal 2, successes.size + refusals.size + escapes.size, "every call completed"
    assert_equal 1, successes.uniq.size, "the successes render identical bytes"
    assert_operator escapes.size, :<=, 1,
                   "at most one fiber can lose the bound_at race (the winner stamps it once)"

    # the citation rows are the deterministic set exactly once (ALL THREE
    # worlds): citations exactly once, exactly one standing version, and the
    # loser created nothing — one draft version total, two citation rows.
    version = conn[:report_versions].where(quest_id: @quest_id).first
    citations = conn[:report_citations].where(report_version_id: version.fetch(:id)).to_a
    assert_equal [1, 2], citations.map { |c| c[:ordinal] }.sort, "each ordinal exactly once"
    assert_equal 2, citations.size, "the loser created no citation row of its own"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count,
                 "the loser created no version row of its own"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id, standing: true).count,
                 "exactly one standing version"

    # the audit census: one row per COMPLETED call, unique seq (the ledger's
    # savepoint-retry owns the audit seq race — gaps legal), the ok count
    # matching the success count in whichever world ran. The ruled third
    # world's loser lands NO row: its ArgumentError re-raise left the
    # harness's transaction before audit! (the dispatch-boundary arm).
    rows = audit_rows
    assert_equal successes.size + refusals.size, rows.size,
                 "exactly the in-harness calls audited (the ruled escape lands none)"
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size, "unique seq values (gaps legal)"
    assert_equal successes.size, rows.count { |r| r[:ok] },
                 "exactly the successful binds audited ok: #{rows.inspect}"
    refute_raw_outcomes(*outcomes)

    assert_audit_clean(rows)
  end

  # The ruled third world, DETERMINISTICALLY (supervisor ruling 2026-11-30,
  # bound 2's "cover the third interleaving totally"): once a bind has
  # stamped the draft's `bound_at`, a further report_bind call on the same
  # session finds NO unbound draft — the exact end-state the racing loser's
  # bound_at-lost lookup lands in — and raises the byte-pinned ArgumentError
  # OUT of the harness (the dispatch-boundary arm re-raises). The end state
  # is unchanged: citations exactly once, one standing version, the loser
  # created nothing, zero raw classes anywhere.
  def test_report_bind_after_a_completed_bind_raises_the_ruled_third_world_loudly
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis")
    body = "cites the first staged source[^1] and the second[^2]."
    execute_tool(build_tool("report_draft"), section: "findings/one", body: body)
    mint_source(snapshot: "a", title: "First", added_at: Time.now - 60)
    mint_source(snapshot: "b", title: "Second", added_at: Time.now - 30)

    answer = Sync { @harness.invoke(build_tool("report_bind"), audit_name: "report_bind") }
    assert_includes answer, "citations=2", "the winner bound"

    error = assert_raises(ArgumentError) do
      Sync { @harness.invoke(build_tool("report_bind"), audit_name: "report_bind") }
    end
    assert_equal "report_bind: no draft version to bind", error.message,
                 "the ruled third world's raise, byte-pinned (the harness re-raises it)"

    # the SAME end-state law the racing amendment asserts
    version = conn[:report_versions].where(quest_id: @quest_id).first
    citations = conn[:report_citations].where(report_version_id: version.fetch(:id)).to_a
    assert_equal [1, 2], citations.map { |c| c[:ordinal] }.sort, "citations exactly once"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count,
                 "the loser created nothing"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id, standing: true).count,
                 "exactly one standing version"

    rows = audit_rows
    assert_equal 1, rows.size, "the loser's raise lands no audit row (it left before audit!)"
    assert_equal 1, rows.count { |r| r[:ok] }
    refute_raw_outcomes
    assert_audit_clean(rows)
  end

  private

  # The zero-raw-class law over the captured outcomes: no serialization
  # failure, deadlock, or unique violation anywhere in what the fibers
  # captured — EXTENDED by the I15 never-raw law (G1): the generic
  # TOOL-FAILURE backstop is likewise absent (a rig that owns its seams
  # never sees it). Nothing weakened: the I09 pin stands unchanged.
  def refute_raw_outcomes(*outcomes)
    refute_match(/SerializationFailure|TRDeadlockDetected|UniqueViolation/i,
                 JSON.generate(outcomes))
    assert_never_raw_outcomes(*outcomes)
  end

  # The session's audit rows for these calls.
  def audit_rows
    conn[:tool_calls].where(session_id: @session.fetch(:id)).order(:seq).all
  end

  # The zero-raw-class law: no serialization failure, deadlock, or unique
  # violation class anywhere in the audit rows — a raw class here is a rig
  # FINDING about the conversion, never a tolerance to loosen. EXTENDED by
  # the I15 never-raw law (G1): every not-ok row's error_class must also be
  # neither a resolvable exception class nor a :: path. Nothing weakened.
  def assert_audit_clean(rows)
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size,
                 "every audit row landed with a unique seq (gaps legal — the ledger's law)"
    rows.each do |row|
      refute_match(/Unique|Serialization|Deadlock/i, row[:error_class].to_s,
                   "audit row #{row[:seq]} carries a raw error class — the named guards own theirs")
    end
    refute_match(/SerializationFailure|TRDeadlockDetected|UniqueViolation/i,
                 JSON.generate(rows))
    assert_never_raw_audit(rows)
  end
end
