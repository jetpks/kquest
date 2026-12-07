# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/briefing_contract"
require_relative "../../lib/kquest/orchestrator/repair_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE DOOR DETERMINES THE CONTRACT (I51 `briefing-pen`; AC2, Spec §S1.5, note
# §2.10). The reported defect: `run_next` picked the exchange from `quests.state`
# — an open operator session on an `active` quest was a briefing, on a
# `paused`/`stopped` quest a REPAIR, whose prompt carries no `TOPIC:` line at
# all — so a quest mid-briefing that had been paused ran a stewardship session
# that could not name its own subject (the agent invented one and spent 19 tool
# calls researching Brinson/Hood/Beebower in a quest about piña coladas).
#
# This file is the defect's own gate, on the landed wire rig: the SAME paused
# quest with an unfinished briefing, served once through a `briefing` session
# (the fix) and once through a `repair` session (its law unbroken), plus the
# third shape a session can be — `operator_write`, which has no conversation and
# therefore HOLDS. Keyless (the mock rigs ARE the wires).
class BriefingPurposeTest < Minitest::Test
  TOPIC = "The history of the piña colada"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    @stderr = StringIO.new
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
  end

  def teardown
    @completions&.stop
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def runner
    @runner ||= Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: @supervisor,
                                                      stderr: @stderr)
  end

  # The bug's own shape: a `paused` quest whose briefing never landed — ZERO
  # chapters, and the binding decompose r1 the session mints, still pending and
  # never started (`build_begun?` false, `finalized?` false → in briefing).
  def mint_paused_quest(state: "paused")
    t = OrchestratorFixtures.mint_tenancy(conn, topic: TOPIC, state: state)
    @user_id = t[:user_id]
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: t[:quest_id],
                                    kind: "decompose", round_no: 1, state: "pending")
    [t[:quest_id], phase_id]
  end

  def mint_rig
    @completions = MockCompletionsServer.new.start
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "purpose-test-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "purpose-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
    @completions
  end

  def open_session(quest_id, purpose:)
    quest = conn[:quests].where(id: quest_id).first
    Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @user_id, username: "the-operator"}, quest: quest, purpose: purpose
    )
  end

  def enqueue(quest_id, session_id, body)
    conn[:briefing_turns].insert(user_id: @user_id, quest_id: quest_id,
                                 session_id: session_id, seq: 1, body: body)
  end

  # The instructions the wire actually received (the system message IS the
  # contract's assembled context — `build_chat` applies it verbatim).
  def served_instructions
    body = @completions.captured_requests.first
    messages = Array(body["messages"])
    system = messages.find { |m| m["role"] == "system" } || messages.first
    Array(system["content"]).map { |c| c.is_a?(Hash) ? c["text"].to_s : c.to_s }.join("\n")
  end

  # ── 1. the reported bug is closed ──────────────────────────────────────

  def test_a_paused_quests_briefing_session_runs_a_briefing_with_the_topic_verbatim
    mint_rig
    quest_id, = mint_paused_quest
    session = open_session(quest_id, purpose: "briefing")
    enqueue(quest_id, session.fetch(:id), "where do we start?")
    @completions.script([{type: :text, content: "proposal: ch.1 staged — the origin question"}])

    verdict = Sync { runner.run_next(quest_id) }

    assert_equal :briefing_ran, verdict
    assert_equal "consumed", conn[:briefing_turns].where(session_id: session.fetch(:id)).get(:state),
                 "the queue row is the turn's receipt"
    assert_equal "paused", conn[:quests].where(id: quest_id).get(:state),
                 "nothing about the briefing moves the quest's lifecycle state"

    instructions = served_instructions
    assert_includes instructions, "TOPIC: #{TOPIC}",
                    "the assembled instructions name the subject VERBATIM — the defect was its absence"
    assert_includes instructions, "AGENDA STAGED: none yet",
                    "and state honestly that there is no agenda (the negative clause)"
    assert_includes instructions, "TOPIC QUESTIONS: none proposed yet"
    assert_includes instructions, "STANCE: theta=balanced",
                    "the θ preference rides with the boundary state"
    refute_includes instructions, Kquest::Orchestrator::RepairContract::REPAIR_PROMPT_LAW,
                    "a BRIEFING session carries no repair law — this is the reported bug, inverted"
    refute_includes instructions, "NOT a general quest chat"
    assert_equal 1, conn[:sessions].where(quest_id: quest_id).count,
                 "the exchange served the OPERATOR session — no second session"
  end

  def test_a_paused_quests_repair_session_still_repairs
    mint_rig
    quest_id, = mint_paused_quest
    session = open_session(quest_id, purpose: "repair")
    enqueue(quest_id, session.fetch(:id), "K9 is terminal — clear it")
    @completions.script([{type: :text, content: "repair summary: K9 cleared — resumeability: green"}])

    verdict = Sync { runner.run_next(quest_id) }

    assert_equal :repair_ran, verdict
    assert_equal "consumed", conn[:briefing_turns].where(session_id: session.fetch(:id)).get(:state)
    assert_includes served_instructions, Kquest::Orchestrator::RepairContract::REPAIR_PROMPT_LAW,
                    "the repair law is the repair door's, unbroken"
  end

  # ── 2. no STATE chooses the contract ───────────────────────────────────

  def test_the_same_paused_quest_serves_the_two_conversations_by_purpose_alone
    mint_rig
    quest_id, = mint_paused_quest

    briefing = open_session(quest_id, purpose: "briefing")
    enqueue(quest_id, briefing.fetch(:id), "a briefing turn")
    @completions.script([{type: :text, content: "briefing reply"}])
    assert_equal :briefing_ran, Sync { runner.run_next(quest_id) },
                 "a `briefing` row on a PAUSED quest is served as a briefing"
    assert_includes served_instructions, "TOPIC: #{TOPIC}"

    @supervisor.bank_session!(session_id: briefing.fetch(:id))
    repair = open_session(quest_id, purpose: "repair")
    enqueue(quest_id, repair.fetch(:id), "a repair turn")
    @completions.rearm!
    assert_equal :repair_ran, Sync { runner.run_next(quest_id) },
                 "and a `repair` row on the SAME quest is served as a repair — the row decides"
    assert_includes served_instructions, Kquest::Orchestrator::RepairContract::REPAIR_PROMPT_LAW
  end

  def test_an_active_quests_briefing_session_serves_the_briefing_byte_preserved
    quest_id, = mint_paused_quest(state: "active")
    session = open_session(quest_id, purpose: "briefing")

    assert_equal :briefing_hold, runner.run_next(quest_id),
                 "the ACTIVE briefing path is byte-preserved: it holds with nothing enqueued"
    assert_empty conn[:tool_calls].where(quest_id: quest_id).to_a
    assert_equal 1, conn[:sessions].where(quest_id: quest_id).count
    _ = session
  end

  # ── 3. a session with no conversation HOLDS ────────────────────────────

  def test_an_operator_write_session_holds_on_an_active_quest_with_zero_evidence
    quest_id, = mint_paused_quest(state: "active")
    session = open_session(quest_id, purpose: "operator_write")
    enqueue(quest_id, session.fetch(:id), "a turn nothing may serve")

    verdict = runner.run_next(quest_id)

    assert_equal :operator_hold, verdict
    assert_hold_wrote_nothing(quest_id, session)
  end

  def test_an_operator_write_session_holds_on_a_paused_quest_with_zero_evidence
    quest_id, = mint_paused_quest
    session = open_session(quest_id, purpose: "operator_write")
    enqueue(quest_id, session.fetch(:id), "a turn nothing may serve")

    verdict = runner.run_next(quest_id)

    assert_equal :operator_hold, verdict
    assert_hold_wrote_nothing(quest_id, session)
  end

  def test_the_worker_stays_alive_on_the_hold
    quest_id, = mint_paused_quest
    open_session(quest_id, purpose: "operator_write")
    redis = OrchestratorFixtures.redis_client
    begin
      worker = Kquest::Orchestrator::QuestWorker.new(
        conn: conn, quest_id: quest_id,
        registry: Kquest::Orchestrator::WorkerRegistry.new(
          redis: redis, kind: "quest", prefix: OrchestratorFixtures.redis_prefix
        ),
        supervisor: @supervisor, runner: runner, sleeper: ->(_s) {}
      )

      assert worker.send(:continue?, :operator_hold),
             "exiting would only have the launcher re-spawn it into the same hold (S1.6)"
    ensure
      Sync { redis.close }
    end
  end

  private

  def assert_hold_wrote_nothing(quest_id, session)
    assert_equal "enqueued", conn[:briefing_turns].where(session_id: session.fetch(:id)).get(:state),
                 "a hold consumes NOTHING — the queue is untouched"
    assert_empty conn[:tool_calls].where(quest_id: quest_id).to_a
    assert_empty conn[:usage_events].where(quest_id: quest_id).to_a
    assert_empty conn[:claims].where(quest_id: quest_id).to_a
    assert_nil conn[:sessions].where(id: session.fetch(:id)).get(:ended_at),
               "and the session stays open — the operator still holds the gate"
  end
end

Minitest.after_run { puts "BRIEFING_PURPOSE_OK" }
