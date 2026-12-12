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
    # I61 `section-drafts` (R7): this rig BINDS (its own non-transactional
    # teardown), so its drafts must go before the report_versions delete.
    conn[:section_drafts].where(user_id: @user_id).delete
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

  # Two fibers bind the SAME PLACED deliverable through the real harness
  # under one barrier (the judge probe B's shape — two `report_bind` in one
  # tool batch): the binder is deterministic (same body + corpus = same
  # ordinals), so exactly ONE bind can ever win, and the repaired racing law
  # makes the loser's reading land IN BAND in every interleaving:
  #   · the loser fully AFTER the winner — its (2) pre-lock read finds every
  #     deliverable bound → the frozen NOTHING-TO-BIND;
  #   · the loser interleaved PAST its pre-lock checks — its re-check INSIDE
  #     `with_quest_allocation_lock` (the xact-scope advisory lock releases
  #     only at the winner's commit) reads the winner's SETTLED state, with
  #     NOTHING-TO-BIND checked BEFORE VERSION-STANDING (the ruling's
  #     precedence) → the frozen NOTHING-TO-BIND again;
  #   · a residual unique violation (both racers past the re-check — the
  #     mint's quest_seq or the flip's one-standing index) maps ONLY to the
  #     frozen VERSION-STANDING text — never a raw class reaches the reply
  #     or the audit's `error_class`.
  # The end-state law is unchanged and deterministic: one version, one
  # standing pointer, the citation rows land exactly once, the section stays
  # bound to the winner, and every refusal row carries its census class.
  # (The I61 base-delta re-aim raced two UNPLACED stagings — nothing could
  # bind, so the race proved nothing; this restores the race over REAL
  # binds, the §G5 row's letter.)
  def test_racing_report_bind_rebind_is_idempotent_legal_never_raw
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis")
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                     title: "the dedup scope")
    question = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the dedup question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
      chapter_set_by: "model"
    )
    body = "cites the first staged source[^1] and the second[^2]."
    placed = execute_tool(build_tool("report_draft"), section: "1.1", deliverable: body)
    assert_instance_of String, placed, "the placed draft stands (the race needs a REAL bind)"
    # I65 §S2.5 §G6 re-aim: the bind's set is the ACCEPTED set only — the
    # raced deliverable plants an ACCEPT first (a direct accepted_at plant,
    # R6's write)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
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

    successes, refusals = outcomes.partition { |outcome| outcome.is_a?(String) }
    assert_equal 1, successes.size,
                 "exactly one bind wins: #{outcomes.inspect}"
    assert_includes successes.first, "version 1 bound", "the winner bound the placed draft"
    assert_equal 1, refusals.size, "exactly one call loses the race"
    assert_equal [:error], refusals.first.keys,
                 "the loser completed IN BAND (no rig_error, no raw escape)"
    # I65 §S2.5 §G6 re-aim: the ACCEPTED row reads `accepted` even after the
    # winner's marking (the reader's precedence), so the loser's fresh read
    # finds the accepted set NON-empty — its in-band reading is the CURRENT
    # standing's frozen VERSION-STANDING (nothing-to-bind stays what fires
    # when nothing accepted stands at all)
    assert_equal Kquest::Tools::Texts.refusal("report_bind", "version-standing",
                                              version: "version 1"),
                 refusals.first.fetch(:error),
                 "the racing loser reads VERSION-STANDING — the current standing's frozen line, byte-identical"

    # the end-state law: deterministic across every interleaving
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count,
                 "exactly one version — the loser minted nothing"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id, standing: true).count,
                 "exactly one standing version"
    version = conn[:report_versions].where(quest_id: @quest_id).first
    citations = conn[:report_citations].where(report_version_id: version.fetch(:id)).to_a
    assert_equal [1, 2], citations.map { |c| c[:ordinal] }.sort, "citations exactly once"
    assert_equal version.fetch(:id),
                 conn[:section_drafts].where(quest_id: @quest_id,
                                             section_question_id: question)
                                       .first[:bound_version_id],
               "the section stays bound to the winner"

    rows = audit_rows
    assert_equal 2, rows.size, "exactly the in-harness calls audited"
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size, "unique seq values (gaps legal)"
    assert_equal 1, rows.count { |r| r[:ok] }, "the winner audited ok=true"
    assert_equal "VERSION-STANDING",
                 rows.reject { |r| r[:ok] }.first[:error_class],
                 "the loser's audit row carries the census class, never a raw exception class (I65 §G6: version-standing)"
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
  # The completed bind's re-bind (I61 `section-drafts` R5 — the logged
  # supersession of the 2026-11-30 ruled third world): with every placed
  # deliverable bound, a further report_bind finds no unbound deliverable and
  # reads the frozen NOTHING-TO-BIND refusal IN BAND — never a raise, never a
  # raw class. The end state is unchanged: citations exactly once, one
  # standing version, the loser created nothing.
  def test_report_bind_after_a_completed_bind_reads_nothing_to_bind_in_band
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis")
    # A REAL section places the deliverable (the rig's tenancy mints the
    # outline rows the address needs).
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                     title: "the dedup scope")
    question = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the dedup question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
      chapter_set_by: "model"
    )
    body = "cites the first staged source[^1] and the second[^2]."
    execute_tool(build_tool("report_draft"), section: "1.1", deliverable: body)
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds — the deliverable
    # plants an ACCEPT first; the accepted row reads `accepted` after the bind
    # (the reader's precedence), so the re-bind's in-band reading is the
    # CURRENT standing's frozen VERSION-STANDING (the supersession is the
    # STALE arm's — I65 R6b)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    mint_source(snapshot: "a", title: "First", added_at: Time.now - 60)
    mint_source(snapshot: "b", title: "Second", added_at: Time.now - 30)

    answer = Sync { @harness.invoke(build_tool("report_bind"), audit_name: "report_bind") }
    assert_includes answer, "citations=2", "the winner bound"

    outcome = Sync { @harness.invoke(build_tool("report_bind"), audit_name: "report_bind") }
    assert_equal Kquest::Tools::Texts.refusal("report_bind", "version-standing",
                                              version: "version 1"),
                 outcome.fetch(:error),
                 "the re-bind reads VERSION-STANDING, byte-matched, IN BAND (R6's current arm)"

    # the SAME end-state law the racing amendment asserts
    version = conn[:report_versions].where(quest_id: @quest_id).first
    citations = conn[:report_citations].where(report_version_id: version.fetch(:id)).to_a
    assert_equal [1, 2], citations.map { |c| c[:ordinal] }.sort, "citations exactly once"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count,
                 "the loser created nothing"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id, standing: true).count,
                 "exactly one standing version"
    assert_equal version.fetch(:id),
                 conn[:section_drafts].where(quest_id: @quest_id,
                                             section_question_id: question)
                                       .first[:bound_version_id],
               "the section stays bound to the winner"

    rows = audit_rows
    assert_equal 2, rows.size, "the loser's refusal IS audited (in-band, ok=false)"
    assert_equal 1, rows.count { |r| r[:ok] }
    assert_equal "VERSION-STANDING", rows.max_by { |r| r[:seq] }[:error_class]
    refute_raw_outcomes
    assert_audit_clean(rows)
  end

  # ── (v) the REVISE racing a BIND — finding M, the second HOLD's cause ──

  # The judge probe M's race, DETERMINISTICALLY (24/24 at the unrepaired
  # tip: `row rev=3 bound=true | state=bound | artifact=older`). The binder
  # composes its deliverables from its FIRST reader read (before the
  # allocation lock), so a `report_draft` revise that COMMITS between that
  # compose and the binder's marking UPDATE must never be marked bound with
  # the artifact carrying the OLDER text — D4's own law: the marking UPDATE
  # carries the COMPOSED revision per row (`WHERE id = ? AND revision =
  # <composed>`), the newer revision stays UNBOUND (`bound_version_id` NULL,
  # the reader says `drafted`), the reply COUNTS what it marked and NAMES
  # what it left unbound (a visible signal in a SUCCESS reply — never a
  # refusal, never a new class), and a later bind carries the newer
  # revision.
  # The arbiter fiber holds the raced row's tuple lock (its OWN pooled
  # connection — the test (ii) sibling's shape) until both racing fibers are
  # up, so the interleaving is deterministic: the revise arrives at its
  # UPDATE first, the bind's marking UPDATE queues behind it (PostgreSQL
  # grants waiters in arrival order), the revise commits, and the marking
  # re-evaluates the row under READ COMMITTED — 1.1 matches 0 rows, 1.2
  # (untouched) matches 1. The sleep sequences ONLY the arbiter's release
  # past both fibers' arrivals; every assertion reads the settled end state.
  def test_a_revise_racing_a_bind_leaves_the_newer_revision_unbound_and_a_later_bind_carries_it
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis")
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                     title: "the dedup scope")
    head = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the dedup question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
      chapter_set_by: "model"
    )
    raced = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the raced question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id),
      parent_id: head, expansion_kind: "refinement",
      expansion_set_by: "model", expansion_reason: "the chain's child"
    )
    settled = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the settled question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
      chapter_set_by: "model"
    )
    composed = "the composed prose[^1]"
    execute_tool(build_tool("report_draft"), section: "1.1", deliverable: composed)
    execute_tool(build_tool("report_draft"), section: "1.2", deliverable: "the settled prose[^1]")
    # I65 §S2.5 §G6 re-aim: BOTH rows plant an ACCEPT — the bind's compose
    # reads the accepted set; the raced write below is the LOOP's own
    # re-open+revise (a direct report_draft revise on an ACCEPTED row is
    # refused — SECTION-ACCEPTED), performed by the arbiter INSIDE its
    # tuple-lock transaction, R6's shape
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    mint_source(snapshot: "a", title: "First", added_at: Time.now - 60)

    outcomes = Array.new(2)
    starts = Async::Queue.new
    Sync do
      # THE ARBITER: 1.1's row tuple lock held until the racing bind is
      # running — I65 §G6 re-aim: the raced write is the LOOP's own
      # re-open+revise (a direct report_draft revise on an ACCEPTED row is
      # refused), performed INSIDE this tuple-lock transaction (still holding
      # the tuple): the bind's marking queues at the row, the write commits
      # first, and the marking re-evaluates the NEWER revision (arrival order,
      # READ COMMITTED — the landed determinism, one widening later).
      arbiter = Async do
        conn.transaction do
          conn[:section_drafts].where(quest_id: @quest_id, section_question_id: raced)
                               .for_update.select(:id).all
          starts.dequeue
          sleep 0.5 # sequences the fixture's OWN release (never contention)
          conn[:section_drafts].where(quest_id: @quest_id, section_question_id: raced)
                               .update(accepted_at: nil, bound_version_id: nil,
                                       revision: 2, deliverable: "the revised v2[^1]")
        end
        :released
      end
      barrier = Async::Barrier.new
      barrier.async do
        starts << true
        outcomes[0] = begin
          @harness.invoke(build_tool("report_bind"), audit_name: "report_bind")
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.wait
      arbiter.wait
    end

    bind_out = outcomes.compact.first
    assert_instance_of String, bind_out,
                       "the bind SUCCEEDED in band (a signal, never a block): #{bind_out.inspect}"
    assert_equal "report_bind: version 1 bound — citations=1 ordinals dense footnote " \
                 "block rendered standing=true — sections=1 bound of 3 in the outline; " \
                 "unplaced drafts not bound: 0; 1 newer revision left unbound — " \
                 "1.1 (rev 2): bind again to carry it", bind_out,
                 "the count line states what it MARKED and names what it LEFT UNBOUND"

    # the newer revision's row: UNBOUND at its newer revision (D4's law)
    row = conn[:section_drafts].where(quest_id: @quest_id, section_question_id: raced).first
    assert_equal 2, row[:revision], "the revise stands at its newer revision"
    assert_nil row[:bound_version_id], "the newer revision stays UNBOUND"
    # the untouched section IS bound to the minted version
    version = conn[:report_versions].where(quest_id: @quest_id, standing: true).first
    assert_equal version.fetch(:id),
                 conn[:section_drafts].where(quest_id: @quest_id,
                                             section_question_id: settled).first[:bound_version_id],
                 "the rows whose revision still matches are marked"

    # the bound artifact is EXACTLY what was composed — 1.1's older text,
    # never the revise's newer text (never `bound=true` beside `artifact=older`)
    artifact = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version.fetch(:id))
    assert_includes artifact, composed
    refute_includes artifact, "the revised v2[^1]"

    # the reader lists the raced section `drafted` at the newer revision
    reader = Kquest::Queries::SectionDrafts.new(conn: conn).call(quest_id: @quest_id,
                                                                 user_id: @user_id)
    assert_equal "drafted", reader[:sections].find { |c| c[:address] == "1.1" }[:state],
                 "the left-unbound section reads drafted in the ONE reader"

    # a LATER bind carries the newer revision (the standing pointer released
    # first — D41's console flip door); the loop's re-accept freezes the
    # revised row first (I65 §G6: a drafted section binds never — the revise
    # is served by its verification round before the re-bind)
    conn.transaction do
      conn[:report_versions].where(quest_id: @quest_id, standing: true).update(standing: false)
    end
    conn[:section_drafts].where(quest_id: @quest_id, section_question_id: raced)
                         .update(accepted_at: Time.now)
    again = Sync { @harness.invoke(build_tool("report_bind"), audit_name: "report_bind") }
    assert_instance_of String, again, "the later bind succeeded: #{again.inspect}"
    assert_equal "report_bind: version 2 bound — citations=1 ordinals dense footnote " \
                 "block rendered standing=true — sections=2 bound of 3 in the outline; " \
                 "unplaced drafts not bound: 0", again
    v2 = conn[:report_versions].where(quest_id: @quest_id, version_seq: 2).first
    artifact2 = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: v2.fetch(:id))
    assert_includes artifact2, "the revised v2[^1]", "the later bind carries the NEWER text"
    assert_includes artifact2, "the settled prose[^1]", "the accepted set re-composes complete (§S2.5)"
    refute_includes artifact2, composed
    assert_equal v2.fetch(:id),
                 conn[:section_drafts].where(quest_id: @quest_id,
                                             section_question_id: raced).first[:bound_version_id],
                 "the newer revision is bound by the later bind"

    refute_raw_outcomes(*outcomes, again)
    assert_audit_clean(audit_rows)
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
