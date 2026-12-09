# frozen_string_literal: true

require "json"
require "stringio"
require_relative "../test_helper"
require_relative "../support/tool_rig"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/loop_driver"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE RUNNER-LEVEL PROOFS (I65 `ladder-assembly`, AC5/AC6/AC7/AC12; the gates
# `reopen-through-runner` and `budget-crossing-bind`): a re-open through the
# REAL tool + runner stages the defect rows FIRST then ONE update clears both
# columns; the loop runs and the chapter round re-runs after the return; the
# crossing with an accepted section binds and PAUSES (never reportless); the
# crossing with zero accepted pauses with the R11 note (the coverage and the
# frontier in the SAME note); a stale standing version is superseded inside
# the mint (`superseded version N` + the audit row) while a current one
# refuses `version-standing` byte-for-byte; the levels run at the terminus in
# outline order (never at a crossing); the mixed verdict is served in full
# (named loops first, then the redraft, each counted once); the re-open is
# legible from the minted revise's `reopened_by` and the verbatim reply in
# the audit row (L13).
class LevelAssemblyTest < Minitest::Test
  non_transactional! "the tests walk real mints across steps; cleanup by user in teardown"
  include ToolRig

  def setup
    @all_users = []
    fresh_rig
  end

  def teardown
    @all_users.each do |uid|
      assert_never_raw_audit(conn[:tool_calls].where(user_id: uid, ok: false).to_a)
      OrchestratorFixtures.cleanup(conn, user_id: uid)
    end
    Kquest::Engine::SessionSupervisor.registry_clear
    @completions&.stop
  end

  # The tenancy + the harness (the levels rig's mint) + the runner.
  def fresh_rig
    mint
    @all_users << @user_id
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: StringIO.new
    )
  end

  def plant_material(chapters_with_questions)
    snapshot = "a" * 64
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(snapshot)
    Kquest::BlobUploader.store(StringIO.new(snapshot), kind: :snapshot, user: @user_id,
                               source_urn: urn)
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}",
      canonical_url: "https://example.test/#{urn}", urn: urn, title: "assembly source",
      role: "citable", fetched_at: Time.now, snapshot_sha256: sha, raw_sha256: sha,
      snapshot_byte_count: snapshot.bytesize
    )
    conn[:quest_sources].insert(quest_id: @quest_id, source_id: source_id, user_id: @user_id,
                                added_at: Time.now - 30)
    questions = chapters_with_questions.flat_map do |position, needs|
      ch = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                                  title: "chapter #{position}", state: "active", source: "asm")
      needs.each_with_index.map do |need, i|
        conn[:frontier_entries].insert(
          user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: 3, relevance: 3,
          state: "open", spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: ch,
          chapter_set_by: "model", opened_at: Time.now - (100 - i)
        )
      end
    end
    # the settled, anchored warrant the arm reads (ClaimGrade: established)
    seq = (conn[:claims].where(quest_id: @quest_id).max(:quest_seq) || 0) + 1
    claim_id = conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                                    text: "assembly warrant ##{seq}",
                                    urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(
                                      Digest::SHA256.digest(@quest_id.to_s + "assembly warrant ##{seq}")
                                    )[0, 10],
                                    terminal_type: "primary-empirical",
                                    terminal_basis: "assembly fixture")
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source_id, reading: "the reading",
                                         byte_start: 8, byte_end: 16, snapshot_byte_count: 64)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id,
                                 evidence_id: evidence_id, relation: "supports",
                                 claim_id: claim_id, position: 1)
    [questions, source_id]
  end

  def draft_row_for(question_id, deliverable, accepted: false, bound_version: nil)
    id = conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                      section_question_id: question_id,
                                      deliverable: deliverable, revision: 1,
                                      accepted_at: accepted ? Time.now : nil,
                                      bound_version_id: bound_version)
    conn[:section_drafts].where(id: id).first
  end

  def address_of(question)
    position = conn[:chapters].where(id: question[:chapter_id]).get(:position)
    rank = conn[:frontier_entries].where(chapter_id: question[:chapter_id], state: "open")
                                  .order(:opened_at).to_a.index { |q| q[:id] == question[:id] }
    "#{position}.#{rank + 1}"
  end

  # The mint's exact carrier on the cell's session phase.
  def level_carrier!(level:, chapter:, assembled:)
    round = conn[:phases].where(quest_id: @quest_id, kind: "verification").count + 1
    conn[:phases].where(id: @session.fetch(:phase_id))
                 .update(kind: "verification", round_no: round, state: "complete",
                         started_at: Time.now - 10, ended_at: Time.now - 5)
    conn[:phases].where(id: @session.fetch(:phase_id)).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
        level: level, chapter: chapter, assembled: assembled, mechanical: []
      }))
    )
    conn[:phases].where(id: @session.fetch(:phase_id)).first
  end

  def assembled_of(rows)
    rows.map do |r|
      q = conn[:frontier_entries].where(id: r[:section_question_id]).first
      {address: address_of(q), draft_row_id: r[:id], draft_revision: r[:revision],
       title: q[:need]}
    end
  end

  def invoke_section_review(**args)
    Sync { @harness.invoke(build_tool("section_review"), audit_name: "section_review", **args) }
  end

  def invoke_report_bind(**args)
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis")
    Sync { @harness.invoke(build_tool("report_bind"), audit_name: "report_bind", **args) }
  end

  # The REAL boundary over the completed phase — [verdict, exit, newest,
  # state]. `phase_id` nil = the quest's NEWEST phase (the one just driven).
  def run_boundary!(quest_id = @quest_id, phase_id = nil, event: "phase_complete")
    quest = conn[:quests].where(id: quest_id).first
    config = {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
              process: quest.fetch(:process_config) || {}, model_config: {},
              stop_rules: conn[:stop_rules].order(:rule_id).to_a}
    phase = conn[:phases].where(id: phase_id || conn[:phases]
                                                   .where(quest_id: quest_id)
                                                   .order(Sequel.desc(:id)).first[:id]).first
    read = @runner.send(:boundary_read, quest: quest, phase: phase, config: config,
                        event: event, session_id: nil)
    verdict = @runner.evaluate_boundary(quest: quest, phase: phase, config: config,
                                        event: event)
    newest = conn[:phases].where(quest_id: quest_id)
                          .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
    text = conn[:phases].where(id: newest[:id]).get(Sequel.lit("result::text"))
    [verdict, read[:matched_row]&.fetch(:phase_kind_exit), newest,
     text && JSON.parse(text)["section_review"] || {}]
  end

  def complete_phase!(phase_id)
    conn[:phases].where(id: phase_id).update(state: "complete")
  end

  def plant_version!(standing:, bound_at: standing ? Time.now : nil)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis",
                                    round_no: conn[:phases].where(quest_id: @quest_id,
                                                                  kind: "synthesis").count + 1,
                                    attempt_no: 1, state: "complete",
                                    started_at: Time.now - 40, ended_at: Time.now - 30,
                                    created_at: Time.now - 40)
    session_id = conn[:sessions].insert(
      user_id: @user_id, quest_id: @quest_id, phase_id: phase_id, mode: "autonomous",
      driver: "orchestrator", model: "asm-model",
      transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl",
      started_at: Time.now - 30
    )
    handle = IdentityFixtures.handle(:report)
    seq = (conn[:report_versions].where(quest_id: @quest_id).max(:version_seq) || 0) + 1
    conn[:report_versions].insert(
      id: handle, user_id: @user_id, quest_id: @quest_id, version_seq: seq,
      standing: standing, synthesis_phase_id: phase_id, synthesis_phase_kind: "synthesis",
      created_session_id: session_id, model: "asm-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                               report_handle: handle, version_seq: seq),
      body_sha256: Digest::SHA256.hexdigest("the body #{seq}"),
      quest_fingerprint: Digest::SHA256.hexdigest("fingerprint #{seq}"),
      bound_at: bound_at, binding_pass: standing ? "asm-fixture" : nil
    )
  end

  # ── AC5: the re-open through the REAL tool, the other section untouched ──

  def test_a_chapter_defect_naming_a_section_reopens_it_and_the_other_stays_accepted
    questions, = plant_material(1 => %w[question one two].each_slice(1).map(&:first))
    q1, q2 = questions[0], questions[1]
    row1 = draft_row_for(q1, "the accepted prose of 1.1.", accepted: true)
    row2 = draft_row_for(q2, "the accepted prose of 1.2.", accepted: true)
    before2 = conn[:section_drafts].where(id: row2[:id]).first
    level_carrier!(level: "chapter", chapter: "1", assembled: assembled_of([row1, row2]))

    reply = invoke_section_review(level: "chapter", verdict: "defects",
                                  defects: [{kind: "consistency", text: "the two contradict",
                                             section: "1.1"}])
    assert_instance_of String, reply, "the level verdict lands"
    after1 = conn[:section_drafts].where(id: row1[:id]).first
    after2 = conn[:section_drafts].where(id: row2[:id]).first
    assert_nil after1[:accepted_at], "the named section RE-OPENED (accepted_at NULL)"
    assert_nil after1[:bound_version_id], "bound_version_id cleared with it (R6)"
    assert_equal 1, after1[:revision], "the revision KEPT"
    assert_equal row1[:deliverable], after1[:deliverable], "the working container KEPT"
    # the untouched section is BYTE-EQUAL on every column that matters (AC6)
    assert_equal [before2[:accepted_at], before2[:bound_version_id],
                  before2[:revision], before2[:deliverable]],
                 [after2[:accepted_at], after2[:bound_version_id],
                  after2[:revision], after2[:deliverable]],
                 "the other section stays accepted — accepted_at, bound_version_id, " \
                 "revision and container untouched"
    defects = conn[:section_defects].where(section_draft_id: row1[:id], resolved_at: nil)
    assert_equal 1, defects.count, "the level's defect row stands on the re-opened section"
    assert_equal "chapter", JSON.parse(conn[:phases].where(id: @session.fetch(:phase_id))
                                       .get(Sequel.lit("result::text")))["section_review"]["verdict_level"]
    reply
  end

  # ── AC5: the write ORDER is the law — staged FIRST, then the clear ────

  def test_the_reopen_stages_the_defect_first_then_clears
    questions, = plant_material(1 => %w[first second])
    row = draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)

    # the SQL statement order, recorded from the connection's log
    logger = Class.new do
      attr_reader :statements

      def initialize = @statements = []
      def info(msg) = @statements << msg.to_s
      def warn(_) = nil
      def error(_) = nil
    end.new
    conn.loggers << logger
    begin
      Kquest::Queries::SectionReopen.call(
        conn: conn, user_id: @user_id, quest_id: @quest_id,
        phase_id: @session.fetch(:phase_id), row: row,
        entries: [{kind: "consistency", text: "the order probe"}]
      )
    ensure
      conn.loggers.delete(logger)
    end
    insert_at = logger.statements.index { |s| s =~ /INSERT INTO\s+"?section_defects"?/ }
    update_at = logger.statements.index { |s| s =~ /UPDATE\s+"?section_drafts"?/ }
    refute_nil insert_at, "the stage is in the log"
    refute_nil update_at, "the clear is in the log"
    assert insert_at < update_at,
           "the defect rows are STAGED FIRST (INSERT at #{insert_at} precedes the clear at #{update_at})"

    # a FAILED stage leaves accepted_at set: the write rides the caller's
    # transaction, so a raise after the stage rolls BOTH back (the order
    # probe above re-opened the row — the arm plants the accept again)
    conn[:section_drafts].where(id: row[:id]).update(accepted_at: Time.now)
    assert_raises(RuntimeError) do
      conn.transaction do
        Kquest::Queries::SectionReopen.call(
          conn: conn, user_id: @user_id, quest_id: @quest_id,
          phase_id: @session.fetch(:phase_id), row: row,
          entries: [{kind: "intent", text: "the failed stage"}]
        )
        raise "boom after the stage"
      end
    end
    after = conn[:section_drafts].where(id: row[:id]).first
    refute_nil after[:accepted_at],
               "a failed stage leaves accepted_at SET (the atomic one-transaction law)"
    assert_empty conn[:section_defects].where(section_draft_id: row[:id],
                                              text: "the failed stage").to_a,
                 "the failed stage's rows rolled back with it"
  end

  # ── AC5: the loop runs and the chapter round RE-RUNS after the return ──

  def test_the_reopened_loop_runs_and_the_chapter_round_re_runs
    questions, = plant_material(1 => %w[first second])
    row1 = draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    row2 = draft_row_for(questions[1], "the accepted prose of 1.2.", accepted: true)
    level_phase = level_carrier!(level: "chapter", chapter: "1",
                                 assembled: assembled_of([row1, row2]))

    invoke_section_review(level: "chapter", verdict: "defects",
                          defects: [{kind: "consistency", text: "the two contradict",
                                     section: "1.1"}])
    complete_phase!(level_phase[:id])
    verdict, exit_label, minted, mint_state = run_boundary!

    assert_equal :entered, verdict, "the downward route fires"
    assert_equal "level-reopen", exit_label, "the downward route's own row"
    assert_equal "synthesis", minted[:kind], "the loop's scoped revise minted"
    assert_equal "1.1", mint_state["section"], "the re-opened section's loop"

    # the revise lands a new revision; the recheck supersedes; the accept
    conn[:section_drafts].where(id: row1[:id])
                         .update(revision: 2, deliverable: "the revised prose of 1.1.",
                                 updated_at: Time.now)
    complete_phase!(minted[:id])
    verdict, exit_label, recheck, recheck_state = run_boundary!
    assert_equal "section-review-recheck", exit_label, "the revise's recheck"
    assert_equal "verification", recheck[:kind]
    assert_equal "1.1", recheck_state["section"]

    conn[:section_drafts].where(id: row1[:id]).update(accepted_at: Sequel.lit("now()"))
    recheck_state["verdicts"] = {**recheck_state.fetch("verdicts", {}), "1.1" => "accept"}
    recheck_state["verdict"] = "accept"
    recheck_state["verdict_section"] = "1.1"
    conn[:phases].where(id: recheck[:id]).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                         JSON.generate("section_review" => recheck_state))
    )
    complete_phase!(recheck[:id])
    verdict, exit_label, rerun, rerun_state = run_boundary!

    assert_equal :entered, verdict
    assert_equal "chapter", rerun_state["level"],
                 "the chapter round RE-RUNS (owed — its accepted set changed)"
    assert_equal "1", rerun_state["chapter"]
    assert_equal %w[1.1 1.2], rerun_state["assembled"].map { |a| a["address"] },
                 "the re-accepted section is assembled at its NEW revision"
    assert_equal 2, rerun_state["assembled"].first["draft_revision"]
    assert rerun[:id] > level_phase[:id], "a fresh round, minted after the return"
    _ = exit_label
  end

  # ── AC12 shape 1: the crossing with an accepted section binds and pauses ──

  def crossing_rig(accepted:)
    @completions = MockCompletionsServer.new.start
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "asm-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "asm-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
    conn[:tool_config].where(key: "phase_task_text.synthesis").delete
    conn[:tool_config].insert(key: "phase_task_text.synthesis",
                              text_value: "Write the report FROM THE GRAPH.",
                              provenance: "test-minted config data")
    OrchestratorFixtures.seed_preamble(conn)
    questions, = plant_material(1 => %w[first])
    if accepted
      draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    else
      draft_row_for(questions[0], "the drafted prose of 1.1.")
    end
    finisher = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                    round_no: 1, attempt_no: 1, state: "complete",
                                    started_at: Time.now - 600, ended_at: Time.now - 500,
                                    created_at: Time.now - 600)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: finisher, mode: "autonomous",
                                        driver: "orchestrator", model: "asm-model")
    17.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                               seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
    [finisher, questions]
  end

  def drive_synthesis!(phase_id, script)
    row = conn[:llm_providers].where(name: "asm-provider").first
    # the launcher's stamp (the rig drives the LoopDriver directly — a
    # session may only snapshot past start, ck_phases_snapshots_only_after_start)
    conn[:phases].where(id: phase_id).update(started_at: Time.now - 5)
    session = {id: @session[:id], user_id: @user_id, quest_id: @quest_id,
               phase_id: phase_id, model: row.fetch(:model_id)}
    conn[:sessions].where(id: @session[:id]).update(phase_id: phase_id)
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
                                              write_guard: supervisor.write_guard_for(session))
    tools = Kquest::Tools.registry(Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE,
                                   conn: conn, session: session, ledger: ledger,
                                   config: config.fetch(:tools))
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: phase_id).first, session: session, config: config
    )
    chat = Fast::Completions::Chat.new(client: desk.client, model: desk.model)
    context = contract.assemble_context(0)
    chat.with_instructions(context[:instructions]) if context[:instructions]
    Array(context[:messages]).each { |m| chat.add_message(m) }
    @completions.script(script)
    driver = Kquest::Engine::LoopDriver.new(conn: conn, desk: desk, harness: harness,
                                            ledger: ledger, budgeter: budgeter, watch: nil,
                                            governor: governor, supervisor: supervisor,
                                            contract: contract, config: config.fetch(:engine),
                                            tools: tools, chat: chat, publisher: nil,
                                            sleeper: ->(_s) {})
    @last_ledger = ledger
    verdict = Sync { driver.run }
    [verdict, ledger]
  end

  # The zero-accepted drive: nothing can bind, so the loop's in-turn refusal
  # teaches and the script exhausts — the landed FM-01 law ends the attempt
  # LOUDLY (Engine::Error, the attempt cap); the ledger carries the refusals.
  def drive_synthesis_boundless!(phase_id, script)
    verdict, ledger = drive_synthesis!(phase_id, script)
    [verdict, ledger]
  rescue Kquest::Engine::Error => e
    raise unless e.message.include?("empty completion exhausted the phase attempt cap")

    # the worker path's own conversion (run_phase_attempt's rescue): the
    # Engine::Error ends the attempt as FAILED — the rig drives the driver
    # directly, so the attempt's loud end lands the same shape here
    conn[:phases].where(id: phase_id).update(state: "failed", ended_at: Time.now)
    [:attempt_cap, @last_ledger]
  end

  def test_a_crossing_with_an_accepted_section_binds_and_pauses_never_reportless
    finisher, = crossing_rig(accepted: true)
    quest = conn[:quests].where(id: @quest_id).first
    config = @runner.send(:read_config, quest)
    verdict = @runner.evaluate_boundary(quest: quest, phase: conn[:phases].where(id: finisher).first,
                                        config: config, event: "phase_complete")
    assert_equal :entered, verdict, "the crossing routes to synthesis"
    synthesis = conn[:phases].where(quest_id: @quest_id, kind: "synthesis")
                    .order(Sequel.desc(:id)).first

    verdict, = drive_synthesis!(synthesis[:id], [
      {type: :tool_use, tool_calls: [{id: "asm1", name: "report_bind",
                                      arguments: {version: "draft"}}]},
      {type: :text, content: "the accepted set is bound — the phase summary"}
    ])
    assert_equal :terminal, verdict, "the crossing's round completes with its bind"
    assert_equal true, @runner.standing_bound_version?(quest_id: @quest_id),
                 "the REAL bind bound the accepted set + the frame"
    complete_phase!(synthesis[:id])
    verdict, exit_label, = run_boundary!(event: "phase_complete")

    assert_equal :paused, verdict, "the round pauses at its finisher row"
    marker = marker_of(synthesis[:id])
    assert_equal "pause-and-present", marker["route"],
                 "the pause-and-present route (§S2.7 — the table's own row)"
    assert_equal "SR-02", marker["rule_id"], "the budget SR owns the crossing"
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state),
                 "never quest-done without the operator (L14)"
    assert_empty conn[:quest_lifecycle_events].where(quest_id: @quest_id, to_state: "complete").to_a
    _ = exit_label
  end

  # The phase's result stop marker (the walker's idiom).
  def marker_of(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    (text && JSON.parse(text)["stop"]) || {}
  end

  # ── AC12 shape 2: zero accepted — the R11 note carries coverage + frontier ──

  def test_a_crossing_with_zero_accepted_pauses_never_quest_done
    finisher, = crossing_rig(accepted: false)
    quest = conn[:quests].where(id: @quest_id).first
    config = @runner.send(:read_config, quest)
    verdict = @runner.evaluate_boundary(quest: quest, phase: conn[:phases].where(id: finisher).first,
                                        config: config, event: "phase_complete")
    assert_equal :entered, verdict
    synthesis = conn[:phases].where(quest_id: @quest_id, kind: "synthesis")
                    .order(Sequel.desc(:id)).first

    verdict, ledger = drive_synthesis_boundless!(synthesis[:id], [
      {type: :tool_use, tool_calls: [{id: "asm0", name: "report_bind",
                                      arguments: {version: "draft"}}]},
      {type: :text, content: "an ending with nothing bound"},
      {type: :text, content: "still nothing bound — the summary"}
    ])
    assert_equal :attempt_cap, verdict, "nothing can bind at zero accepted — the attempt ends loudly"
    assert_equal false, @runner.standing_bound_version?(quest_id: @quest_id),
                 "zero accepted: NOTHING-ACCEPTED — nothing bound"
    assert_includes ledger.sink.blobs.values.join, "NOTHING-ACCEPTED",
                    "the REAL bind refuses NOTHING-ACCEPTED through the harness"
    assert_includes ledger.sink.blobs.values.join, "FINISH-REQUIRES-BOUND-VERSION",
                    "the round's finish is refused in-turn (§S2.7)"
    # the walker's shape-2 idiom: the budget's atoms are REMOVED before the
    # SR-08 leg (a repeat removes the atoms feeding the counter), so the
    # exhausted attempt's own rule owns the route
    conn[:tool_calls].where(quest_id: @quest_id).delete
    conn[:usage_events].where(quest_id: @quest_id).delete
    conn[:phases].where(id: synthesis[:id]).update(attempt_no: 4)
    verdict, exit_label, = run_boundary!(@quest_id, synthesis[:id], event: "retry_cap_exhausted")

    assert_equal :paused, verdict, "the capped attempt pauses, never routes"
    marker = marker_of(synthesis[:id])
    assert_equal "pause-and-present", marker["route"], "SR-08 owns the retry-cap crossing"
    assert_equal "SR-08", marker["rule_id"]
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state)
    assert_empty conn[:quest_lifecycle_events].where(quest_id: @quest_id, to_state: "complete").to_a,
                 "never done reportless (R5)"
    note = conn[:quest_lifecycle_events].where(quest_id: @quest_id, to_state: "paused")
                    .order(Sequel.desc(:id)).first&.fetch(:note)
    assert note&.include?("PROCESS_STOP: SR-08"), "the loud line: #{note.inspect}"
    # I65-R11: the note carries the coverage and the frontier IN THE SAME
    # note, measured through the ONE reader (the console shows the same payload)
    coverage = Kquest::Queries::SectionCoverage.new(conn: conn)
                   .call(quest_id: @quest_id, user_id: @user_id)
    frontier = coverage[:chapters].flat_map { |ch| ch[:sections] }
                                  .reject { |s| s[:state] == "accepted" }
                                  .map { |s| s[:address] }
    assert note.end_with?(
      " — accepted coverage: #{coverage[:accepted]} of #{coverage[:promised]} — " \
      "frontier: #{frontier.empty? ? "none" : frontier.join(", ")}"
    ), "the SR-08 note carries accepted coverage: 0 of #{coverage[:promised]} " \
       "and the frontier's addresses (R11): #{note.inspect}"
  end

  # ── AC7: the stale standing version is superseded at the bind ─────────

  def test_a_stale_standing_version_is_superseded_at_the_bind
    questions, = plant_material(1 => %w[first])
    row = draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    stale = plant_version!(standing: true)
    # the staleness arm (b): an accepted placed section NOT bound in it
    conn[:section_drafts].where(id: row[:id]).update(bound_version_id: nil)
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis", round_no: 2)

    reply = invoke_report_bind(version: "draft")

    assert_instance_of String, reply
    assert_includes reply, "superseded version 1", "the reply names the supersession (R6)"
    audit = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "report_bind")
                    .order(:seq).last
    assert_equal true, audit[:ok]
    assert_includes audit[:result].to_s, "superseded version 1",
                    "the audit row records it (L13)"
    refute conn[:report_versions].where(id: stale).get(:standing), "the old standing flipped"
    fresh = conn[:report_versions].where(quest_id: @quest_id, standing: true)
                  .exclude(id: stale).first
    refute_nil fresh, "the new version stands"
    refute_nil fresh[:bound_at], "the flip's mint bound the accepted set"
  end

  # ── AC7: a CURRENT standing version refuses version-standing ──────────

  def test_a_current_standing_version_still_refuses_version_standing
    questions, = plant_material(1 => %w[first])
    row = draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    plant_version!(standing: true)
    conn[:section_drafts].where(id: row[:id])
                         .update(bound_version_id: conn[:report_versions]
                                     .where(quest_id: @quest_id, standing: true).get(:id))
    conn[:phases].where(id: @session.fetch(:phase_id)).update(kind: "synthesis", round_no: 2)

    outcome = invoke_report_bind(version: "draft")

    assert_instance_of Hash, outcome, "a refusal through the harness"
    assert_equal Kquest::Tools::Texts.refusal("report_bind", "version-standing",
                                              version: "version 1"),
                 outcome[:error], "byte-for-byte the frozen line"
    row_audit = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "report_bind")
                       .order(:seq).last
    assert_equal false, row_audit[:ok]
    assert_equal Kquest::Tools::Texts.error_class("report_bind", "version-standing"),
                 row_audit[:error_class]
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id, standing: true).count,
                 "the current standing version still stands"
  end

  # ── AC2: the levels run at the terminus, in outline order, never at a crossing ──

  def test_the_levels_run_at_the_terminus_in_outline_order
    questions, = plant_material(1 => %w[first], 2 => %w[second chapter])
    row1 = draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    row2 = draft_row_for(questions[1], "the accepted prose of 2.1.", accepted: true)
    # the sections' ACCEPTING phases (the D6 stamp law — the direct accepted
    # plants carry no verification round, so the stamp reads these)
    plant_section_accept_round!("1.1")
    plant_section_accept_round!("2.1")
    synthesis = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis",
                                     round_no: 1, attempt_no: 1, state: "complete",
                                     started_at: Time.now - 30, ended_at: Time.now - 20,
                                     created_at: Time.now - 30)
    verdict, exit_label, chapter1, state1 = run_boundary!(event: "phase_complete")

    assert_equal :entered, verdict
    assert_equal "chapter-assemble", exit_label, "the terminus row (the sweep silent)"
    assert_equal "chapter", state1["level"]
    assert_equal "1", state1["chapter"], "chapter 1 in OUTLINE order"
    assert_equal %w[1.1], state1["assembled"].map { |a| a["address"] }

    # the chapter accept → the NEXT owed chapter (chapter 2, outline order),
    # else the report round
    record_level_accept!(chapter1[:id], "chapter", "1")
    complete_phase!(chapter1[:id])
    verdict, exit_label, chapter2, state2 = run_boundary!(event: "phase_complete")

    assert_equal :entered, verdict
    assert_equal "chapter-next", exit_label
    assert_equal "chapter", state2["level"], "the next owed chapter assembles"
    assert_equal "2", state2["chapter"], "chapter 2 in OUTLINE order"
    assert_equal %w[2.1], state2["assembled"].map { |a| a["address"] }

    record_level_accept!(chapter2[:id], "chapter", "2")
    complete_phase!(chapter2[:id])
    verdict, exit_label, report_round, state3 = run_boundary!(event: "phase_complete")

    assert_equal :entered, verdict
    assert_equal "chapter-next", exit_label, "no third chapter owed → the report round"
    assert_equal "report", state3["level"]
    assert_equal %w[1.1 2.1], state3["assembled"].map { |a| a["address"] },
                 "the report round assembles EVERY accepted section"
    assert state3["chapter"].nil?, "the report round carries NO chapter"
    _ = row1 && row2 && synthesis
  end

  def record_level_accept!(phase_id, level, chapter)
    state = JSON.parse(conn[:phases].where(id: phase_id).get(Sequel.lit("result::text")))
                .fetch("section_review")
    state["verdict"] = "accept"
    state["verdict_level"] = level
    conn[:phases].where(id: phase_id).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state))
    )
  end

  # The D6 stamp's accepting phase for an address — a completed scoped
  # verification round whose verdicts map accepts it (the direct accepted_at
  # plants carry no verification round, so the terminus's stamp law needs
  # this; the loop's own accepts write the same shape through the tool).
  def plant_section_accept_round!(address)
    pid = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "verification",
                               round_no: conn[:phases].where(quest_id: @quest_id,
                                                             kind: "verification").count + 1,
                               attempt_no: 1, state: "complete",
                               started_at: Time.now - 25, ended_at: Time.now - 20,
                               created_at: Time.now - 25)
    conn[:phases].where(id: pid).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
        "section" => address, "verdict" => "accept", "verdict_section" => address,
        "verdicts" => {address => "accept"}
      }))
    )
  end

  def test_no_level_round_is_minted_when_the_sweep_fires_a_budget_crossing
    questions, = plant_material(1 => %w[first])
    draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    finisher = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                    round_no: 1, attempt_no: 1, state: "complete",
                                    started_at: Time.now - 600, ended_at: Time.now - 500,
                                    created_at: Time.now - 600)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: finisher, mode: "autonomous",
                                        driver: "orchestrator", model: "asm-model")
    17.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                               seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
    quest = conn[:quests].where(id: @quest_id).first
    config = @runner.send(:read_config, quest)
    verdict = @runner.evaluate_boundary(quest: quest, phase: conn[:phases].where(id: finisher).first,
                                        config: config, event: "phase_complete")

    assert_equal :entered, verdict, "the sweep fires FIRST (AC2: never at a crossing)"
    newest = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:id)).first
    assert_equal "synthesis", newest[:kind], "the crossing's synthesis round — never a level round"
    result_text = conn[:phases].where(id: newest[:id]).get(Sequel.lit("result::text"))
    assert_nil result_text && JSON.parse(result_text)["section_review"],
               "no level carrier on the crossing's round"
  end

  # ── AC6: the mixed verdict is served in full before the level re-runs ──

  def test_a_mixed_verdict_is_served_in_full_before_the_level_re_runs
    questions, = plant_material(1 => %w[first second])
    row1 = draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    row2 = draft_row_for(questions[1], "the accepted prose of 1.2.", accepted: true)
    level_phase = level_carrier!(level: "chapter", chapter: "1",
                                 assembled: assembled_of([row1, row2]))

    invoke_section_review(level: "chapter", verdict: "defects",
                          defects: [{kind: "consistency", text: "the named defect",
                                     section: "1.1"},
                                    {kind: "intent", text: "the un-named defect"}])
    complete_phase!(level_phase[:id])
    steps = []
    verdict, exit_label, minted, mint_state = run_boundary!

    steps << (exit_label == "level-reopen" && mint_state["section"] == "1.1" ? "named-loop-first" : exit_label)
    assert_equal "named-loop-first", steps.last, "the named section's loop runs FIRST"

    conn[:section_drafts].where(id: row1[:id])
                         .update(revision: 2, deliverable: "the revised prose of 1.1.",
                                 updated_at: Time.now)
    complete_phase!(minted[:id])
    _, exit2, recheck, recheck_state = run_boundary!
    steps << (exit2 == "section-review-recheck" ? "recheck" : exit2)
    assert_equal "recheck", steps.last
    conn[:section_drafts].where(id: row1[:id]).update(accepted_at: Sequel.lit("now()"))
    recheck_state["verdicts"] = {**recheck_state.fetch("verdicts", {}), "1.1" => "accept"}
    recheck_state["verdict"] = "accept"
    recheck_state["verdict_section"] = "1.1"
    conn[:phases].where(id: recheck[:id]).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                         JSON.generate("section_review" => recheck_state))
    )
    complete_phase!(recheck[:id])
    _, exit3, redraft, redraft_state = run_boundary!
    steps << (exit3 == "section-review-return" &&
              redraft_state["level_defects"] == [{"kind" => "intent",
                                                  "text" => "the un-named defect"}] ? "redraft" : exit3)
    assert_equal "redraft", steps.last,
                 "the un-named list's redraft follows the loop — the list counted ONCE"

    complete_phase!(redraft[:id])
    _, exit4, rerun, rerun_state = run_boundary!
    steps << (%w[chapter report].include?(rerun_state["level"]) &&
              rerun[:id] > redraft[:id] ? "level-re-runs" : exit4)
    assert_equal %w[named-loop-first recheck redraft level-re-runs], steps,
                 "the service order is the frozen one (R1)"
    # the print AC6 names (a PRINTED cell)
    $stdout.puts "MIXED_CELL: #{steps.join(' → ')} (the un-named list served once: " \
                 "[intent] the un-named defect; the level round re-runs as " \
                 "#{rerun_state['level']} #{rerun_state['chapter'].inspect})"
    $stdout.flush
  end

  # ── AC6: the re-open is legible from the minted revise and the audit reply ──

  def test_the_reopen_is_legible_from_the_minted_revise_and_the_audit_reply
    questions, = plant_material(1 => %w[first second])
    row1 = draft_row_for(questions[0], "the accepted prose of 1.1.", accepted: true)
    row2 = draft_row_for(questions[1], "the accepted prose of 1.2.", accepted: true)
    level_phase = level_carrier!(level: "chapter", chapter: "1",
                                 assembled: assembled_of([row1, row2]))

    reply = invoke_section_review(level: "chapter", verdict: "defects",
                                  defects: [{kind: "consistency", text: "the two contradict",
                                             section: "1.1"}])
    complete_phase!(level_phase[:id])
    _, _, minted, mint_state = run_boundary!

    reopened_by = mint_state["reopened_by"]
    assert_instance_of Hash, reopened_by, "the minted revise carries the re-open's provenance"
    assert_equal level_phase[:id], reopened_by["phase_id"]
    assert_equal "chapter", reopened_by["level"]
    assert_equal "1", reopened_by["chapter"]
    defect_ids = reopened_by["defect_ids"]
    assert_instance_of Array, defect_ids
    refute_empty defect_ids
    staged = conn[:section_defects].where(id: defect_ids).to_a
    assert_equal [row1[:id]], staged.map { |d| d[:section_draft_id] }.uniq,
                 "the defect ids point at the re-opened section's rows"
    audit = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "section_review")
                    .order(:seq).last
    result = audit[:result]
    result = JSON.parse(result) if result.is_a?(String)
    reply_body = result["content"] || result[:content] || result
    assert_equal reply, reply_body, "the verbatim reply in the audit row (L13)"
    _ = row2
  end
end

