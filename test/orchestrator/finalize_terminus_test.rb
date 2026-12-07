# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../../lib/kquest/ui/operator_write"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/launcher"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/queries/report_baseline"
require_relative "../../lib/kquest/queries/outline_region"

# FINALIZE IS THE ONLY ACCEPTOR, AND IT WRITES THE SESSION … AND THE PROMISE
# (I51 `briefing-pen`; AC4, Spec §S1.3, note §2.6 — amended by I55
# `frozen-artifact` §S9.2, which this assertion's own comment named as its
# owner). The terminus is a fact on the briefing's own row: `ended_at` (the
# landed Ruby clock, through `bank_session!`), `finalized_at` (the DATABASE's
# `now()`, which is the transaction's start), and the dead letter of that
# session's still-`enqueued` turns. Since I55 it ALSO writes exactly one
# `report_baselines` row and its `v000-baseline-…` artifact — the accepted
# skeleton, empty of content, frozen once (§2.7 is ENTRY 4, and ENTRY 4 is I55).
# NOTHING ELSE moves — no `quests` row, no phase, no chapter, no report VERSION —
# which this file proves by whole-row snapshots, and the count guard is a ZERO,
# never a ceiling (sixty accepted chapters finalize).
class FinalizeTerminusTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    @stderr = StringIO.new
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def mint_quest(state: "active", accepted: 2, staged: 0)
    t = OrchestratorFixtures.mint_tenancy(conn, state: state)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id,
                                     kind: "decompose", round_no: 1, state: "pending")
    accepted.times do |i|
      ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                     position: i + 1, title: "chapter #{i + 1}", state: "active")
    end
    staged.times do |i|
      ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                     position: accepted + i + 1,
                                     title: "staged #{i + 1}", state: "proposed")
    end
    @quest_id
  end

  def open_session(purpose: "briefing")
    conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                           mode: "interactive", driver: "operator", model: "briefing-test",
                           purpose: purpose)
  end

  def user = {id: @user_id, username: "the-operator"}

  def finalize! = Kquest::Ui::OperatorWrite.finalize_briefing!(conn, quest_id: @quest_id, user: user)

  # The whole-row snapshot the AC demands: six tables, every column. The sixth
  # (`report_baselines`) is I55's — the promise — and it is the ONE table a
  # successful Finalize may add to (§S9.2). The five landed tables stay the
  # row-identity law and are compared as `snapshot.except(:report_baselines)`.
  TABLES = %i[quests phases chapters frontier_entries report_versions report_baselines].freeze

  def snapshot
    {quests: conn[:quests].where(id: @quest_id).all,
     phases: conn[:phases].where(quest_id: @quest_id).order(:created_at).all,
     chapters: conn[:chapters].where(quest_id: @quest_id).order(:position).all,
     frontier_entries: conn[:frontier_entries].where(quest_id: @quest_id).order(:created_at).all,
     report_versions: conn[:report_versions].where(quest_id: @quest_id).all,
     report_baselines: conn[:report_baselines].where(quest_id: @quest_id).all}
  end

  # The promise, read back through the ONE reader's own artifact (I55 §S6).
  def promise_payload
    row = Kquest::Queries::ReportBaseline.for_quest(conn, quest_id: @quest_id)
    Kquest::Queries::OutlineRegion.parse(Kquest::Queries::ReportBaseline.artifact(conn, row))
  end

  def live_outline
    Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @quest_id)
  end

  def refusal_of
    error = assert_raises(Kquest::Engine::Error) { yield }
    error.message
  end

  # ── 1. the writes are exactly two stamps plus the dead letter ─────────

  def test_a_successful_finalize_moves_no_row_but_the_session
    mint_quest(accepted: 2, staged: 1)
    session_id = open_session
    enqueued = conn[:briefing_turns].insert(user_id: @user_id, quest_id: @quest_id,
                                            session_id: session_id, seq: 1,
                                            body: "never served")
    before = snapshot
    outline_at_finalize = live_outline

    row = finalize!

    assert_equal before.except(:report_baselines), snapshot.except(:report_baselines),
                 "quests/phases/chapters/frontier_entries/report_versions are ROW-IDENTICAL"
    assert_equal 0, snapshot[:report_versions].size,
                 "no report VERSION and no bound artifact — Finalize accepts the skeleton, it " \
                 "does not write a report"
    assert_equal 0, before[:report_baselines].size, "nothing named the promise before the terminus"
    assert_equal 1, snapshot[:report_baselines].size,
                 "and exactly ONE baseline row (§2.7 is ENTRY 4's — this entry)"
    promise = promise_payload
    assert_equal outline_at_finalize[:sections], promise[:sections],
                 "the promise's payload IS the one reader's outline at the instant of acceptance"
    assert_equal outline_at_finalize[:totals], promise[:totals]
    assert_equal outline_at_finalize[:map], promise[:map]
    assert_equal 0, promise[:totals][:with_content],
                 "and it is empty of content — the skeleton, not the work"
    baseline = snapshot[:report_baselines].first
    assert_equal Digest::SHA256.hexdigest(
      Kquest::Queries::ReportBaseline.artifact(conn, baseline)
    ), baseline[:sha256].strip, "the row's sha is the ARTIFACT's digest, byte for byte"
    assert_equal Kquest::BlobUploader.location_for(
      :baseline, quest_handle: conn[:quests].where(id: @quest_id).get(:handle),
                 baseline_handle: baseline[:id]
    ), baseline[:blob_key], "at the ONE seam's address"

    assert_equal session_id, row.fetch(:id)
    refute_nil row.fetch(:ended_at), "a finalize ENDS the briefing"
    refute_nil row.fetch(:finalized_at), "and ACCEPTS the skeleton"
    assert_operator row.fetch(:finalized_at), :<=, row.fetch(:ended_at),
                    "the two clocks keep their writers and the CHECK proves they cannot invert"
    assert_equal "skipped", conn[:briefing_turns].where(id: enqueued).get(:state),
                 "the dead letter: a finalize is a sign-off, so the queue is dead too"
    assert_equal "briefing", row.fetch(:purpose)
  end

  def test_the_database_refuses_a_finalized_repair_row
    mint_quest
    session_id = open_session(purpose: "repair")

    # The CHECK is the backstop under the door's refusal: a repair session can
    # never be finalized, whatever writes it.
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        conn[:sessions].where(id: session_id).update(ended_at: Sequel.lit("now()"))
        conn[:sessions].where(id: session_id).update(finalized_at: Sequel.lit("now()"))
      end
    end
  end

  # ── 2. the four refusals, each writing nothing ────────────────────────

  def test_the_no_session_refusal_names_the_door
    mint_quest
    before = snapshot

    message = refusal_of { finalize! }

    assert_includes message, "no open briefing session"
    assert_includes message, "/briefing/session", "the fix is a door, named"
    assert_includes message, "never opens one"
    assert_equal before, snapshot, "a refusal commits NOTHING"
  end

  def test_the_repair_session_refusal_sends_the_operator_to_the_briefing_door
    mint_quest
    session_id = open_session(purpose: "repair")

    message = refusal_of { finalize! }

    assert_includes message, "repair session"
    assert_includes message, "stewards the graph"
    assert_includes message, "cannot accept a skeleton"
    assert_nil conn[:sessions].where(id: session_id).get(:ended_at),
               "the repair session is untouched — it is still open"
    assert_nil conn[:sessions].where(id: session_id).get(:finalized_at)
  end

  def test_a_complete_or_archived_quest_refuses_teaching
    %w[complete archived].each do |state|
      OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
      mint_quest(state: state)
      open_session

      message = refusal_of { finalize! }

      assert_includes message, "complete/archived quest has nothing to brief"
      assert_includes message, state.inspect
      assert_nil conn[:sessions].where(quest_id: @quest_id).get(:finalized_at)
    end
  end

  def test_an_empty_accepted_set_is_a_zero_guard_never_a_cap
    mint_quest(accepted: 0, staged: 3)
    open_session

    message = refusal_of { finalize! }

    assert_includes message, "no chapter is accepted"
    assert_includes message, "owes nothing", "the reason is the LAW (BRIEF §6 L3), not a limit"
    assert_nil conn[:sessions].where(quest_id: @quest_id).get(:finalized_at)
    assert_equal 3, conn[:chapters].where(quest_id: @quest_id, state: "proposed").count,
                 "and the staged rows are untouched"
  end

  # …and the twin: SIXTY accepted chapters finalize, so no ceiling exists.
  def test_a_sixty_chapter_skeleton_finalizes
    mint_quest(accepted: 60)
    open_session

    row = finalize!

    refute_nil row.fetch(:finalized_at)
    assert_equal 60, conn[:chapters].where(quest_id: @quest_id, state: "active").count,
                 "every accepted chapter is still accepted and still in scope"
  end

  # ── 3. the wrong doors do not release the pen ─────────────────────────

  def test_the_console_signoff_leaves_the_quest_in_briefing
    mint_quest(accepted: 2, staged: 1)
    session_id = open_session
    # A staged agenda is the OLD hand-off's predicate — the release must not
    # come from it (D4).
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "agenda bytes", role: "agenda")

    Kquest::Ui::OperatorWrite.end_session!(conn, quest_id: @quest_id)

    refute_nil conn[:sessions].where(id: session_id).get(:ended_at), "the sign-off ends it"
    assert_nil conn[:sessions].where(id: session_id).get(:finalized_at),
               "…and accepts nothing — the sign-off is not the terminus"
    runner = Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: @supervisor,
                                                   stderr: @stderr)
    assert_equal :awaiting_briefing, runner.run_next(@quest_id),
                 "the next runner step still awaits a Finalize, staged agenda and all"
    launcher = Kquest::Orchestrator::Launcher.new(conn: conn, registry: nil)
    refute_includes launcher.send(:quests_with_work).map { |q| q.fetch(:id) }, @quest_id,
                    "and no worker is summoned for it"
  end

  def test_the_briefing_turn_door_refuses_to_enqueue_into_a_repair_session
    mint_quest
    open_session(purpose: "repair")

    session = Kquest::Ui::OperatorWrite.current_session(conn, quest_id: @quest_id,
                                                              purpose: "briefing")

    assert_nil session, "the turn door's purpose-scoped read finds no briefing session"
  end

  # ── 4. Finalize on a paused quest is lawful and writes no state ───────

  def test_finalize_on_a_paused_quest_keeps_it_paused
    mint_quest(state: "paused", accepted: 2)
    open_session

    row = finalize!

    refute_nil row.fetch(:finalized_at)
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state),
                 "the resume is what starts the build — Finalize moves no lifecycle state"
    assert_equal true, Kquest::Queries::BriefingState.new(conn: conn).finalized?(quest_id: @quest_id)
  end
end

Minitest.after_run { puts "FINALIZE_OK" }
