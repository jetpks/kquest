# frozen_string_literal: true

require_relative "../test_helper"
require "json"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# The re-open door's resume proof (I18 `reopen`; I02 DR-18): the mint is
# NECESSARY and SUFFICIENT. A completed quest whose latest phase is a clean
# `verification` bounces straight back to complete when a bare UPDATE
# activates it (the only path the old law left — the resume path evaluates
# phase_complete from the LATEST phase, so `verification → quest-done` fires
# again); through the door (`OperatorWrite.reopen!`) the quest runs THE
# MINTED PHASE instead. The rig drives the REAL machinery: a real
# PhaseRunner over a real SessionSupervisor; the ONLY seam double is
# drive_session — a singleton-method double whose block runs with self = THE
# RUNNER (@ivar assignment lands on the runner, never on the test), so the
# handed phase id is recorded into a LOCAL the block closes over and a
# test-defined sentinel raises.
class ReopenResumeTest < Minitest::Test
  SENTINEL = Class.new(StandardError)

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, state: "complete")
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      stderr: @stderr
    )
    # resolve_provider needs an llm_providers row (the cleanup sweep empties
    # the table — minted here, the finisher_turn_cap_test.rb law).
    conn[:llm_providers].insert(name: "reopen-rig-provider", base_url: "http://localhost:9",
                                api_key_ref: nil, model_id: "reopen-rig-model",
                                context_window: 8192, max_tokens: 512, reasoning: false)
    # The descent attempt's assembly text (config data the sweep empties —
    # minted, the terminal_guard_test.rb law).
    conn[:tool_config].where(key: "phase_task_text.descent").delete
    conn[:tool_config].insert(key: "phase_task_text.descent",
                              text_value: "Run the descent FROM THE GRAPH.",
                              provenance: "test-minted config data")
    plant_completed_ladder
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # The completed quest's ladder — explicit, STRICTLY EARLIER created_at
  # (latest_phase orders by created_at DESC, round_no DESC; now() is the
  # transaction start, so same-transaction rows tie). The verification row
  # carries result.verification.clean = true — the `verification →
  # quest-done` transition row's gate; without it nothing matches and
  # run_next pauses instead of completing the quest.
  def plant_completed_ladder
    base = Time.now - 600
    %w[decompose descent synthesis verification].each_with_index do |kind, i|
      created = base + i * 60
      conn[:phases].insert(
        user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: 1,
        state: "complete", started_at: created + 20, ended_at: created + 40,
        created_at: created,
        result: kind == "verification" ? clean_verification_result : nil
      )
    end
  end

  def clean_verification_result
    Sequel.lit("?::jsonb", JSON.generate(verification: {clean: true}))
  end

  def script_sentinel_on_drive_session(captured)
    @runner.define_singleton_method(:drive_session) do |**kwargs|
      captured << kwargs.fetch(:session).fetch(:phase_id)
      raise ReopenResumeTest::SENTINEL, "the scripted sentinel"
    end
  end

  def reopen_door_phase
    Kquest::Ui::OperatorWrite.reopen!(conn, user: {id: @user_id, username: "the-operator"},
                                      quest_id: @quest_id, kind: "descent")
  end

  def quest_state = conn[:quests].where(id: @quest_id).get(:state)

  def ledger_rows
    conn[:quest_lifecycle_events].where(quest_id: @quest_id).all
  end

  # ── the positive proof: the mint is SUFFICIENT ────────────────────────

  def test_the_reopened_quest_runs_the_minted_phase_instead_of_bouncing_to_quest_done
    assert_equal "verification", @runner.send(:latest_phase, @quest_id)[:kind],
                 "the bounce precondition: a completed quest's latest phase is verification"
    captured = []
    script_sentinel_on_drive_session(captured)
    minted = reopen_door_phase
    assert_equal "descent", minted.fetch(:kind)
    assert_equal 2, minted.fetch(:round_no), "the door minted descent round 2"

    error = assert_raises(SENTINEL) { @runner.run_next(@quest_id) }
    assert_includes error.message, "the scripted sentinel"
    assert_equal [minted.fetch(:id)], captured,
                 "the runner reached drive_session FOR THE MINTED PHASE — not a bounce"
    assert_equal "active", quest_state, "the quest is active, NOT back to complete"
    assert_equal 5, conn[:phases].where(quest_id: @quest_id).count,
                 "exactly ONE new phase row"
    row = conn[:phases].where(id: minted.fetch(:id)).first
    refute_nil row.fetch(:started_at), "the attempt started"
    refute_equal "complete", row.fetch(:state)
    sessions = conn[:sessions].where(phase_id: minted.fetch(:id)).all
    assert_equal 1, sessions.size, "exactly ONE session bound to the minted phase"
    assert_equal "autonomous", sessions.first[:mode]
    assert_equal "orchestrator", sessions.first[:driver]
    rows = ledger_rows
    assert_equal 1, rows.size, "the ledger holds ONLY the door's row"
    assert_equal "complete", rows.first[:from_state]
    assert_equal "active", rows.first[:to_state]
    assert_equal "operator", rows.first[:actor]
  end

  # ── the mint is the LATEST phase ──────────────────────────────────────

  def test_the_minted_phase_is_the_latest_phase
    minted = reopen_door_phase
    assert_equal minted.fetch(:id), @runner.send(:latest_phase, @quest_id)[:id]
  end

  # ── the negative control: the mint is NECESSARY ───────────────────────

  def test_without_the_door_an_activated_completed_quest_bounces_back_to_quest_done
    conn[:quests].where(id: @quest_id).update(state: "active") # the old law's only path
    verdict = @runner.run_next(@quest_id)
    assert_equal :quest_done, verdict
    assert_equal "complete", quest_state, "the quest bounced straight back to complete"
    assert_equal 4, conn[:phases].where(quest_id: @quest_id).count, "NO phase was minted"
    assert_equal 0, conn[:sessions].where(quest_id: @quest_id).count, "NO session was launched"
    rows = ledger_rows
    assert_equal 1, rows.size, "the ledger's only row is the orchestrator's completion"
    assert_equal "active", rows.first[:from_state]
    assert_equal "complete", rows.first[:to_state]
    assert_equal "orchestrator", rows.first[:actor]
  end
end
