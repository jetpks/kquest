# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/mock_completions_server"
require "stringio"
require "kernel/sync"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/briefing_contract"
require_relative "../../lib/kquest/orchestrator/repair_contract"
require_relative "../../lib/kquest/orchestrator/launcher"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/queries/briefing_state"

# THE OPERATOR'S FLOW, END TO END, THROUGH THE REAL DOORS (I53 `creation-door`,
# Spec §S3.2; AC2 and AC4(b)).
#
# AC2 is the bug's own reproduction: the create door's form, the operator's
# `go`, and ONE `PhaseRunner#run_next` step against the landed
# `MockCompletionsServer` wire. It was measured dead at base — turn
# `enqueued`, verdict `:operator_hold`, `tool_calls` 0 — because the door
# labelled its briefing `operator_write`, whose session the launcher never
# selects and the runner never serves.
#
# AC4(b) is the operator's own recovery turned into a guarantee: a REAL door
# (`frontier_add`) opens an inert `operator_write` session and never ends it,
# the operator's `go` lands in it, the quest is not selected — and then the
# briefing door's ADOPT `POST` flips that SAME row's purpose, after which one
# `run_next` step consumes the ALREADY-QUEUED turn. No SQL, no restart; the
# measured live recovery (`turns consumed:1`, `tool_calls 3`, ~45 s).
#
# The runner drives the engine in reactor fibers beside its own queries (the
# landed `briefing_exchange_test.rb` mechanism), so this class runs without
# the transactional wrapping.
class CreationDoorExchangeTest < Minitest::Test
  non_transactional! "the runner's briefing exchange drives the engine in reactor fibers beside its own queries"

  include ActionTestHelper

  TOPIC = "why momentum decays"
  QUESTION = "what makes momentum decay?"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    @stderr = StringIO.new
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    # `setup_db` FIRST (the house order: it deletes `users`, which every fixture
    # row references), then the tenancy.
    setup_db
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    OmniAuth.config.test_mode = true
    sign_in_as_owner
    mint_rig
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    @completions&.stop
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id]) if @tenancy
  end

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  # The landed wire rig (`briefing_purpose_test.rb:53-64`): ONE provider row
  # pointing at the mock — registry data, never code.
  def mint_rig
    @completions = MockCompletionsServer.new.start
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "door-test-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "door-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
  end

  def runner
    @runner ||= Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: @supervisor,
                                                      stderr: @stderr)
  end

  def state = @state ||= Kquest::Queries::BriefingState.new(conn: conn)

  # The scripted turn: ONE `propose` tool call (a root chapter — the tool's
  # `question` + `title` shape), then the closing text the loop finishes on.
  def script_propose
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "p1", name: "propose",
                                      arguments: {question: QUESTION, title: QUESTION,
                                                  expansion: "refinement",
                                                  reason: "the topic's first cut"}}]},
      {type: :text, content: "Proposed the first chapter — refine anything?"}
    ])
  end

  # The instructions the wire actually received (the system message IS the
  # contract's assembled context — `build_chat` applies it verbatim).
  def served_instructions
    body = @completions.captured_requests.first
    messages = Array(body["messages"])
    system = messages.find { |m| m["role"] == "system" } || messages.first
    Array(system["content"]).map { |c| c.is_a?(Hash) ? c["text"].to_s : c.to_s }.join("\n")
  end

  # `Launcher#quests_with_work`'s own composition (`workers_to_boot` filters on
  # `state == "active"` alone — the WORK filter is `quest_ids_with_work`).
  def workers_booted_for(quest_id)
    rows = conn[:quests].where(id: quest_id).select(:id, :state).to_a
    with_work = state.quest_ids_with_work([quest_id])
    Kquest::Orchestrator::Launcher
      .workers_to_boot(quests: rows.select { |q| with_work.include?(q.fetch(:id)) }, live: [])
      .map { |q| q.fetch(:id) }
  end

  def open_session_row(quest_id)
    conn[:sessions].where(quest_id: quest_id, driver: "operator", ended_at: nil).first
  end

  # ── AC2: form → `go` → consumed → tool calls > 0 ───────────────────────

  def test_the_creation_flow_serves_the_operators_go
    status, headers, = post("/quests", params: {topic: TOPIC, web_call_budget: 16,
                                                token_budget: 1_000_000, spend_budget_usd: "1"})
    assert_equal 302, status
    quest = conn[:quests].where(topic: TOPIC).first
    refute_nil quest
    assert_equal "/quests/#{quest[:id]}/briefing", headers["location"]
    quest_id = quest.fetch(:id)

    session = open_session_row(quest_id)
    assert_equal "briefing", session.fetch(:purpose),
                 "the creation door opens a CONVERSATION (the token, re-derived from the row)"
    assert_equal [quest_id], state.quest_ids_with_work([quest_id]),
                 "the launcher's reader selects it — no worker, no exchange"

    # THE OPERATOR'S SECOND ACT: one message, through the turn door.
    status, = post("/quests/#{quest_id}/briefing/turns", params: {body: "go"})
    assert_equal 302, status
    turn = conn[:briefing_turns].where(session_id: session.fetch(:id)).first
    refute_nil turn, "the turn door landed the operator's message"
    assert_equal "enqueued", turn.fetch(:state)

    # …and the ONE runner step the worker would take.
    script_propose
    verdict = Sync { runner.run_next(quest_id) }

    assert_equal :briefing_ran, verdict,
                 "the runner SERVES the creation door's session (:operator_hold was the stop)"
    turn = conn[:briefing_turns].where(id: turn.fetch(:id)).first
    assert_equal "consumed", turn.fetch(:state), "the worker consumed the operator's turn"
    refute_nil turn.fetch(:consumed_at)

    audited = conn[:tool_calls].where(session_id: session.fetch(:id)).select_map(:tool)
    refute_empty audited, "the live symptom was ZERO tool calls"
    assert_includes audited, "propose"
    chapter = conn[:chapters].where(quest_id: quest_id, state: "proposed").first
    refute_nil chapter, "the propose call landed a chapter row"
    assert_equal QUESTION, chapter.fetch(:intent)

    instructions = served_instructions
    assert_includes instructions, "TOPIC: #{TOPIC}",
                    "the briefing names its subject verbatim"
    refute_includes instructions, Kquest::Orchestrator::RepairContract::REPAIR_PROMPT_LAW,
                    "a briefing carries no repair law — this is not a repair"
    assert_equal 1, conn[:sessions].where(quest_id: quest_id).count,
                 "the exchange served the door's OWN session — no second session"
  end

  # ── AC4(b): the operator's adopt click makes the stuck quest run ───────

  def test_the_adopt_click_makes_the_stuck_quest_run
    # A REAL door that opens an inert `operator_write` session and never ends
    # it: the frontier hand-add, on a quest with the one claim it needs.
    quest_id = OrchestratorFixtures.mint_quest(conn, user_id: @tenancy[:user_id],
                                               topic: TOPIC, state: "active")
    PipelineFixtures.mint_claim(conn, user_id: @tenancy[:user_id], quest_id: quest_id, seq: 1,
                                text: "the hand-added claim's target")

    status, = post("/quests/#{quest_id}/frontier/add",
                   params: {claim: "K1", need: "a primary (authors, year, venue)",
                            uncertainty: "4", relevance: "5"})
    assert_equal 302, status
    session = open_session_row(quest_id)
    refute_nil session, "the graph door opened the write gate"
    assert_equal "operator_write", session.fetch(:purpose), "…and labelled it inert"

    # The operator's `go` lands in the inert session (the turn door has no
    # purpose filter — Grounds §G6, left alone by this iteration).
    status, = post("/quests/#{quest_id}/briefing/turns", params: {body: "go"})
    assert_equal 302, status
    turn = conn[:briefing_turns].where(session_id: session.fetch(:id)).first
    assert_equal "enqueued", turn.fetch(:state)

    # THE STOP, asserted: the launcher's reader does not select the quest, so
    # the queued turn would sit there forever (the live symptom).
    refute_includes state.quest_ids_with_work([quest_id]), quest_id,
                    "an inert session has no conversation for a worker to serve"
    assert_empty workers_booted_for(quest_id)

    # THE ADOPT: the page's control, as the door it posts to.
    status, = post("/quests/#{quest_id}/briefing/session")
    assert_equal 302, status
    assert_equal 1, conn[:sessions].where(quest_id: quest_id).count,
                 "the inert row was ADOPTED — no second session"
    adopted = open_session_row(quest_id)
    assert_equal session.fetch(:id), adopted.fetch(:id), "the SAME session, one column"
    assert_equal "briefing", adopted.fetch(:purpose)

    # …and the machine now selects it.
    assert_includes state.quest_ids_with_work([quest_id]), quest_id
    assert_equal [quest_id], workers_booted_for(quest_id)

    # ONE runner step consumes the turn that was ALREADY queued.
    before = conn[:tool_calls].where(session_id: adopted.fetch(:id)).count
    script_propose
    verdict = Sync { runner.run_next(quest_id) }

    assert_equal :briefing_ran, verdict
    turn = conn[:briefing_turns].where(id: turn.fetch(:id)).first
    assert_equal "consumed", turn.fetch(:state), "the pre-existing turn was served"
    refute_nil turn.fetch(:consumed_at)
    audited = conn[:tool_calls].where(session_id: adopted.fetch(:id)).select_map(:tool)
    assert_includes audited, "propose",
                    "the adopt's turn did inference (the frontier_add audit row was already there)"
    assert_operator conn[:tool_calls].where(session_id: adopted.fetch(:id)).count, :>, before
    refute_nil conn[:chapters].where(quest_id: quest_id, state: "proposed").first
    assert_equal "active", conn[:quests].where(id: quest_id).get(:state),
                 "the adopt writes no lifecycle"
  end
end
