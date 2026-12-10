# frozen_string_literal: true

# I66 continuous-acceptance — THE RAW-CLASS SWEEP for the ONE new class (AC3;
# ruling R5). SECTION-DRAFT-REQUIRED fires IN-TURN for a SCOPED synthesis
# round whose section carries no deliverable: through the REAL LoopDriver
# (the harness runs inside it) the refusal rides as the NEXT request's last
# USER message, BYTE-EQUAL to the frozen fixtures/report_draft.md line with
# the same slots; exactly ONE durable teaching line lands; the assurance
# alert publishes; and the loop CONTINUES — the scripted follow-up writes the
# draft through the REAL tool and the round completes ON it (never failed).
# The census token maps 1:1 (error_class = the class id) — no raw error text.
require "json"
require "stringio"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../support/section_loop_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/loop_driver"
require_relative "../../lib/kquest/engine/session_supervisor"

class SectionLoopRefusalTest < Minitest::Test
  F = SectionLoopFixtures

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @completions = MockCompletionsServer.new.start
    @alerts = []
    @publisher = Object.new
    @publisher.define_singleton_method(:publish_quest) do |qid, type, data|
      @alerts_target << [type, data]
    end
    @publisher.instance_variable_set(:@alerts_target, @alerts)
    @stderr = StringIO.new
  end

  def teardown
    @completions&.stop
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
    Kquest::Engine::SessionSupervisor.registry_clear
  end

  # A SCOPED draft round (the loop's own mint shape): kind synthesis, the
  # section carrier on the phase, the draft row NOT yet written. The provider
  # is the in-process mock; the preamble rides (the I06 §10.1 assembly).
  def rig!
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    chapter_id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                        title: "the sweep's chapter", state: "active", source: "loop")
    @question = F.question(conn, {user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id},
                           state: "closed", at: Time.now - 60)
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis",
                                     round_no: 1, attempt_no: 1, state: "running",
                                     started_at: Time.now,
                                     result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
                                       "section" => "1.1", "return_to" => "settle"
                                     })))
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "sweep-provider", base_url: @completions.url, api_key_ref: nil,
                                model_id: "sweep-model", context_window: 8192, max_tokens: 512,
                                reasoning: false, max_retries: 0)
    conn[:tool_config].where(key: "phase_task_text.synthesis").delete
    conn[:tool_config].insert(key: "phase_task_text.synthesis",
                              text_value: "Write the report FROM THE GRAPH.",
                              provenance: "test-minted config data")
    OrchestratorFixtures.seed_preamble(conn)
    @session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                         phase_id: @phase_id, mode: "autonomous",
                                         driver: "orchestrator", model: "sweep-model")
  end

  def build_driver
    row = conn[:llm_providers].where(name: "sweep-provider").first
    session = {id: @session_id, user_id: @user_id, quest_id: @quest_id,
               phase_id: @phase_id, model: row.fetch(:model_id)}
    desk = Kquest::Engine::ProviderDesk.new(conn: conn, provider_row: row, session: session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    config = {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
              process: {}, model_config: {},
              stop_rules: conn[:stop_rules].order(:rule_id).to_a}
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(session.fetch(:id))
    budgeter = Kquest::Engine::ContextBudgeter.new(conn: conn, session: session, desk: desk,
                                                   config: config.fetch(:engine))
    governor = Kquest::Engine::RetryGovernor.new(conn: conn, config: config.fetch(:engine),
                                                 supervisor: supervisor, sleeper: ->(_s) {})
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger,
                                              config: config.fetch(:engine),
                                              write_guard: supervisor.write_guard_for(session),
                                              budgeter: budgeter)
    tools = Kquest::Tools.registry(Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE,
                                   conn: conn, session: session, ledger: ledger,
                                   config: config.fetch(:tools))
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: {id: @session_id, user_id: @user_id, quest_id: @quest_id,
                phase_id: @phase_id, model: "sweep-model"}, config: config
    )
    chat = Fast::Completions::Chat.new(client: desk.client, model: desk.model)
    context = contract.assemble_context(0)
    chat.with_instructions(context[:instructions]) if context[:instructions]
    Array(context[:messages]).each { |m| chat.add_message(m) }
    driver = Kquest::Engine::LoopDriver.new(conn: conn, desk: desk, harness: harness,
                                            ledger: ledger, budgeter: budgeter, watch: nil,
                                            governor: governor, supervisor: supervisor,
                                            contract: contract, config: config.fetch(:engine),
                                            tools: tools, chat: chat, publisher: @publisher,
                                            sleeper: ->(_s) {})
    [driver, ledger, contract]
  end

  def teaching_lines(ledger)
    ledger.sink.blobs.values.join.split("\n").map { |l| JSON.parse(l) }
          .select { |l| l["type"] == "teaching" }
  end

  def assurance_alerts
    @alerts.select { |t, _| t == "assurance_alert" }
  end

  # ── the sweep: refused → satisfied (the REAL tool) → accepted ─────────

  def test_the_scoped_draft_refusal_is_the_frozen_line_and_the_loop_continues
    rig!
    # ONE tool call per turn: the tool batch runs its calls as concurrent
    # children on the shared connection, so a batch of two would race.
    @completions.script([
      {type: :text, content: "an early read-flavoured ending"},               # turn 0: refused in-turn
      {type: :tool_use, tool_calls: [
        {id: "sr1", name: "report_draft",
         arguments: {section: "1.1", deliverable: "the sweep's prose for 1.1."}}
      ]},                                                                     # the REAL draft
      {type: :text, content: "the section is drafted — the summary."}         # ACCEPTED
    ])
    driver, ledger, contract = build_driver
    # the contract's own door, read BEFORE the loop (the live phase changes
    # once the REAL draft lands — the refusal no longer applies then)
    in_turn = contract.send(:terminal_remediation).to_s
    verdict = Sync { driver.run }

    assert_equal :terminal, verdict, "the loop CONTINUED through the refusal and ended clean"
    requests = @completions.captured_requests
    assert_equal 3, requests.size, "refusal → the real tool → accepted"

    # the refusal rides as the next request's last USER message, byte-equal to
    # the frozen fixture line with the SAME slots (the section and its title —
    # the reader's cell).
    refusal = requests[1]["messages"].last
    assert_equal "user", refusal["role"], "the refusal rides as a USER message"
    title = Kquest::Queries::SectionDrafts.new(conn: conn)
                                           .call(quest_id: @quest_id, user_id: @user_id)
                                           .dig(:sections)&.find { |c| c[:address] == "1.1" }&.fetch(:title)
    frozen = Kquest::Tools::Texts.refusal("report_draft", "section-draft-required",
                                          section: "1.1", title: title)
    assert_equal frozen, refusal["content"].to_s,
                 "byte-equal to the runtime-parsed frozen fixtures/report_draft.md line"
    assert_includes refusal["content"].to_s, "SECTION-DRAFT-REQUIRED"
    assert_includes refusal["content"].to_s, "never report_bind in a section round"

    # the same bytes through the contract's own door (the two doors share ONE text)
    assert_equal frozen, in_turn,
                 "the in-turn remediation is the SAME bytes (one text, two doors)"

    # the durable teaching: exactly ONE line, carrying the census token
    teaching = teaching_lines(ledger)
    assert_equal 1, teaching.size, "one durable teaching line"
    assert_includes teaching.first["body"], "SECTION-DRAFT-REQUIRED"

    # the assurance alert publishes with the remediation signal
    alert = assurance_alerts.find { |_, d| d["signal"] == "terminal_remediation" }
    refute_nil alert, "the assurance alert published"

    # the raw-class sweep's census reading: the class id maps 1:1 (never raw)
    assert_equal "SECTION-DRAFT-REQUIRED",
                 Kquest::Tools::Texts.error_class("report_draft", "section-draft-required"),
                 "the census token is the class id (DR-01)"
    assert_includes Kquest::Tools::Texts.refusal_classes("report_draft"), "section-draft-required"

    # the completion path (finish_refusal's shape): the driver ACCEPTED the
    # terminal; mark_phase! completes the round ON the draft — no refusal text
    # anywhere, never failed
    Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
                                     .send(:mark_phase!, conn[:phases].where(id: @phase_id).first,
                                           state: "complete", note: "the summary — the section is drafted")
    assert_equal "complete", conn[:phases].where(id: @phase_id).get(:state)
    refute Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
                                            .standing_bound_version?(quest_id: @quest_id)
    refute_includes conn[:phases].where(id: @phase_id).get(Sequel.lit("result::text")).to_s,
                    "may not be marked complete"
  end
end
