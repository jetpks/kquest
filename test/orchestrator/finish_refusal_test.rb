# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/loop_driver"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE IN-TURN FINISH REFUSAL (I56 `stop-dial-conformance`; Spec §S5, AC4)
# through the REAL LoopDriver over the mock completions server and the real
# PhaseRunner: a synthesis round that ends its turn with no standing bound
# version is REFUSED INSIDE THE TURN — the frozen line rides the seam as the
# next request's last USER message (byte-equal), lands a durable `teaching`
# line and an `assurance_alert` (`signal = terminal_remediation`), and the
# loop CONTINUES. The scripted `report_draft` + `report_bind` calls run the
# REAL tools; the next text-only ending is ACCEPTED — the synthesis phase row
# reads `complete` (never `failed`), the `mark_phase!` backstop unreachable
# on the tested path, and the boundary runs (a verification round minted,
# the clean report's citation coverage holding). The refusal is UNBOUNDED
# (the context window is the bound), fires BEFORE the zeros cap (with
# `phase.repair_teach_cap = 0` and a red graph), never fires for
# `verification` or a work kind, and is silent when a standing bound version
# already exists. `mark_phase!`'s own refusal still raises for a direct call
# (the landed tests keep pinning it). Keyless.
class FinishRefusalTest < Minitest::Test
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
  end

  def mint_rig(kind: "synthesis", process_config: {}, red_graph: false)
    t = OrchestratorFixtures.mint_tenancy(conn, process_config: process_config)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                                     round_no: 1, attempt_no: 1, state: "running",
                                     started_at: Time.now)
    # I61 `section-drafts` (§S2.6): the scripted report_draft calls address
    # the chapter's position — chapter 1 joins the rig's quest.
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                           title: "the finish rig's scope")
    # I65 §S2.5 §G6 re-aim: the bind's set is the ACCEPTED set only, so the
    # rig plants an ACCEPTED section (a direct accepted_at plant — the
    # section_review accept arm's own write, R6) beside the chapter; the
    # scripted REAL report_bind binds it (the drafted chapter-keyed row the
    # script's report_draft writes never binds — it stays on the frontier).
    if kind == "synthesis"
      ch1 = conn[:chapters].where(quest_id: @quest_id, position: 1).get(:id)
      q1 = conn[:frontier_entries].insert(
        user_id: @user_id, quest_id: @quest_id, need: "the accepted question",
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: @phase_id, chapter_id: ch1,
        chapter_set_by: "model", chapter_reason: "the finish rig's section"
      )
      conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                   section_question_id: q1,
                                   deliverable: "the accepted prose of the finish rig.",
                                   revision: 1, accepted_at: Time.now)
    end
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "finish-test-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "finish-test-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
    # the phase task text row is config data the cleanup sweep empties — the
    # tests mint their own (the terminal_guard_test.rb law)
    conn[:tool_config].where(key: "phase_task_text.#{kind}").delete
    conn[:tool_config].insert(key: "phase_task_text.#{kind}",
                              text_value: kind == "synthesis" ? "Write the report FROM THE GRAPH." : "Do the work.",
                              provenance: "test-minted config data")
    OrchestratorFixtures.seed_preamble(conn)
    @session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                         phase_id: @phase_id, mode: "autonomous",
                                         driver: "orchestrator", model: "finish-test-model")
    plant_red_graph if red_graph
  end

  # a dual-arm claim (the terminal_guard rig's shape): the zeros are RED.
  def plant_red_graph
    from = conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: 1,
                                text: "dual arm",
                                urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
                                terminal_type: "primary-empirical", terminal_basis: "b")
    to = conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: 2,
                              text: "ground",
                              urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
                              terminal_type: "definitional-mathematical", terminal_basis: "b")
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: from,
                                    parent_claim_id: to, position: 1)
    snapshot = "fixture snapshot bytes for anchoring"
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source.fetch(:id), reading: "r",
                                         byte_start: 0, byte_end: 6,
                                         snapshot_byte_count: snapshot.bytesize)
    [from, to].each_with_index do |cid, i|
      conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id,
                                   evidence_id: evidence_id, relation: "supports",
                                   claim_id: cid, position: i + 1)
    end
  end

  def build_driver(process_config: {})
    row = conn[:llm_providers].where(name: "finish-test-provider").first
    session = {id: @session_id, user_id: @user_id, quest_id: @quest_id,
               phase_id: @phase_id, model: row.fetch(:model_id)}
    desk = Kquest::Engine::ProviderDesk.new(conn: conn, provider_row: row, session: session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    config = {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
              process: process_config, model_config: {},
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
                phase_id: @phase_id, model: "finish-test-model"}, config: config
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
    [driver, ledger]
  end

  def phase_contract(process_config: {})
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: {id: @session_id, user_id: @user_id, quest_id: @quest_id,
                phase_id: @phase_id, model: "finish-test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: process_config, model_config: {},
               stop_rules: conn[:stop_rules].order(:rule_id).to_a}
    )
  end

  def teaching_lines(ledger)
    ledger.sink.blobs.values.join.split("\n").map { |l| JSON.parse(l) }
          .select { |l| l["type"] == "teaching" }
  end

  def assurance_alerts
    @alerts.select { |t, _| t == "assurance_alert" }
  end

  def run_and_complete(process_config: {})
    driver, ledger = build_driver(process_config: process_config)
    verdict = Sync { driver.run }
    [verdict, ledger]
  end

  # ── §S5.3 (1) refused → satisfied → accepted; the backstop unreachable ──

  def test_refused_then_satisfied_by_the_real_tools_then_accepted
    mint_rig(kind: "synthesis")
    # ONE tool call per turn: the tool batch runs its calls as concurrent
    # children on the shared connection, so a batch of two would race.
    @completions.script([
      {type: :text, content: "an early read-flavoured ending"},             # turn 0: not terminal
      {type: :tool_use, tool_calls: [
        {id: "fr1", name: "report_draft", arguments: {section: "1", deliverable: "The body of the section."}}
      ]},                                                                   # turn 1: REFUSED, then the REAL draft
      {type: :tool_use, tool_calls: [
        {id: "fr2", name: "report_bind", arguments: {version: "draft"}}
      ]},                                                                   # the REAL bind
      {type: :text, content: "the phase summary — the version is bound"}    # turn 3: ACCEPTED
    ])
    verdict, ledger = run_and_complete

    assert_equal :terminal, verdict, "the loop CONTINUED through the refusal and ended clean"
    requests = @completions.captured_requests
    assert_equal 4, requests.size, "read → refusal → the real tools → accepted"
    refusal = requests[1]["messages"].last
    assert_equal "user", refusal["role"], "the refusal rides as a USER message"
    assert_equal Kquest::Tools::Texts.refusal("report_bind", "finish-requires-bound-version"),
                 refusal["content"].to_s,
                 "byte-equal to the frozen fixture line"
    assert_match(/\AREFUSAL: FINISH-REQUIRES-BOUND-VERSION: finish requires a standing bound version/, refusal["content"].to_s)

    teaching = teaching_lines(ledger)
    assert_equal 1, teaching.size, "one durable teaching line"
    assert_includes teaching.first["body"], "FINISH-REQUIRES-BOUND-VERSION"
    alert = assurance_alerts.find { |_, d| d["signal"] == "terminal_remediation" }
    refute_nil alert, "the assurance alert published"

    # the REAL tools landed a standing bound version
    assert_equal true,
                 Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
                                                  .standing_bound_version?(quest_id: @quest_id)

    # the completion path: mark_phase! does NOT raise (the backstop is
    # unreachable on this path) and the phase reads complete, never failed
    runner = Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
    phase = conn[:phases].where(id: @phase_id).first
    runner.send(:mark_phase!, phase, state: "complete",
                                     note: "the summary — the version is bound")
    assert_equal "complete", conn[:phases].where(id: @phase_id).get(:state)
    refute_includes conn[:phases].where(id: @phase_id).get(Sequel.lit("result::text")).to_s,
                    "may not be marked complete without its terminal artifact",
                    "no mark_phase! refusal text anywhere"
    refute_includes @stderr.string, "may not be marked complete"

    # the boundary ran: the next phase (verification) is minted
    quest = conn[:quests].where(id: @quest_id).first
    v = runner.evaluate_boundary(quest: quest, phase: conn[:phases].where(id: @phase_id).first,
                                 config: runner.send(:read_config, quest),
                                 event: "phase_complete")
    assert_equal :entered, v, "the boundary ran"
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "verification").first,
               "the clean report's citation coverage holds — verification is minted"
  end

  # ── §S5.3 (2) unbounded: three endings, three refusals ────────────────

  def test_three_consecutive_text_only_endings_produce_three_refusals
    mint_rig(kind: "synthesis")
    @completions.script([
      {type: :text, content: "an early read-flavoured ending"},
      {type: :text, content: "ending 1"},
      {type: :text, content: "ending 2"},
      {type: :tool_use, tool_calls: [{id: "fr3", name: "report_draft",
                                      arguments: {section: "1", deliverable: "B"}}]},
      {type: :tool_use, tool_calls: [{id: "fr4", name: "report_bind",
                                      arguments: {version: "draft"}}]},
      {type: :text, content: "now accepted"}
    ])
    driver, ledger = build_driver
    verdict = Sync { driver.run }
    assert_equal :terminal, verdict
    assert_equal 3, teaching_lines(ledger).size, "one teaching line per refusal, no cap counter"
    # the refusal rides each post-refusal request's LAST USER message (a
    # draft-turn's last is the refusal; a bind-turn's is the draft result)
    refusal_requests = @completions.captured_requests.select do |r|
      r["messages"].last["role"] == "user" &&
        r["messages"].last["content"].to_s.include?("FINISH-REQUIRES-BOUND-VERSION")
    end
    assert_equal 3, refusal_requests.size, "one USER refusal per refused ending"
  end

  # ── §S5.3 (3) priority over the zeros cap ─────────────────────────────

  def test_the_finish_refusal_fires_before_the_zeros_cap
    mint_rig(kind: "synthesis", process_config: {"phase.repair_teach_cap" => 0},
             red_graph: true)
    @completions.script([
      {type: :text, content: "an early read-flavoured ending"},
      {type: :text, content: "ending over the red graph"},
      {type: :tool_use, tool_calls: [
        {id: "fr5", name: "report_draft", arguments: {section: "1", deliverable: "B"}}
      ]},
      {type: :tool_use, tool_calls: [
        {id: "fr6", name: "report_bind", arguments: {version: "draft"}}
      ]},
      {type: :text, content: "bound — accepted despite the red graph at cap 0"}
    ])
    driver, ledger = build_driver(process_config: {"phase.repair_teach_cap" => 0})
    verdict = Sync { driver.run }
    assert_equal :terminal, verdict
    teaching = teaching_lines(ledger)
    assert teaching.any? { |l| l["body"].include?("FINISH-REQUIRES-BOUND-VERSION") },
           "the finish refusal fired although the zeros cap is 0 (the arm precedes the cap)"
    assert_empty teaching.select { |l| l["body"].include?("REMEDIATION: the three-zeros") },
                "the zeros arm never taught (cap 0)"
  end

  # ── §S5.3 (4) the controls ────────────────────────────────────────────

  def test_a_standing_bound_version_planted_before_the_first_terminal_accepts_at_once
    mint_rig(kind: "synthesis")
    @completions.script([{type: :text, content: "the summary — accepted at once"}])
    # a standing bound version exists BEFORE the first terminal
    vid = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: vid, user_id: @user_id, quest_id: @quest_id, version_seq: 1,
      synthesis_phase_id: @phase_id, created_session_id: @session_id,
      model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                               report_handle: vid, version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest("bound"), quest_fingerprint: "a" * 64,
      standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
    )
    driver, ledger = build_driver
    verdict = Sync { driver.run }
    assert_equal :terminal, verdict
    assert_equal 1, @completions.captured_requests.size, "one request — accepted at once"
    assert_empty teaching_lines(ledger), "no teaching line"
  end

  def test_a_verification_phase_text_only_terminal_is_accepted_with_no_finish_refusal
    mint_rig(kind: "verification")
    @completions.script([{type: :text, content: "the verification summary — no finish refusal"}])
    driver, ledger = build_driver
    verdict = Sync { driver.run }
    assert_equal :terminal, verdict
    assert_equal 1, @completions.captured_requests.size, "accepted at the first terminal — no refusal turn"
    assert_empty teaching_lines(ledger)
  end

  def test_a_work_kind_text_only_terminal_is_unchanged
    mint_rig(kind: "decompose")
    @completions.script([{type: :text, content: "the decompose summary"}])
    driver, ledger = build_driver
    verdict = Sync { driver.run }
    assert_equal :terminal, verdict
    assert_equal 1, @completions.captured_requests.size
    assert_empty teaching_lines(ledger), "work kinds have no finish arm"
  end

  # ── §S5.3 (5) the backstop itself stays ───────────────────────────────

  def test_mark_phase_still_raises_for_a_direct_complete_without_a_bound_version
    mint_rig(kind: "synthesis")
    runner = Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
    phase = conn[:phases].where(id: @phase_id).first
    error = assert_raises(Kquest::Engine::Error) do
      runner.send(:mark_phase!, phase, state: "complete")
    end
    assert_includes error.message, "may not be marked complete without its terminal artifact",
                    "the landed message, byte-kept"
    assert_includes error.message, "a standing, bound report version"
    assert_equal "running", conn[:phases].where(id: @phase_id).get(:state),
                 "the refusal raises BEFORE any write"
  end
end

Minitest.after_run { puts "FINISH_REFUSAL_OK" }
