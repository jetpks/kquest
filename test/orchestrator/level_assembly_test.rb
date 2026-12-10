# frozen_string_literal: true

require "json"
require "stringio"
require_relative "../test_helper"
require_relative "../support/tool_rig"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/queries/section_reopen"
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

  # The phase's section_review state (read as TEXT and JSON-parsed — the
  # jsonb→ruby typing varies by connection; the loop proof's idiom).
  def section_state(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    text && JSON.parse(text)["section_review"] || {}
  end

  # The tool's own recorded verdict slice — the walk plants it onto the
  # re-run level rounds (the harness is bound to the cell's first phase).
  def recorded_slice(phase_id)
    section_state(phase_id).slice("verdict", "verdict_level", "level_defects")
  end

  def plant_verdict!(phase_id, slice)
    conn[:phases].where(id: phase_id).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb", JSON.generate("section_review" => slice))
    )
  end

  def newest_note(quest_id = @quest_id)
    conn[:quest_lifecycle_events].where(quest_id: quest_id)
                                 .order(Sequel.desc(:occurred_at)).first&.fetch(:note)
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

  # ── R1/D13: the level cap — the LEVEL_ESCALATE pause at a real boundary ──
  # (I65 judge hold F2: no landed test named `level-escalate`, LEVEL_ESCALATE
  # or `v_level_defect_rounds` before the hold — the cap leg through the REAL
  # evaluator at a REAL boundary, the judge's probe cell A. Un-named-only
  # defects verdicts, the FIRST recorded by the REAL tool through the
  # harness, the re-run rounds carrying the tool's own recorded slice.)
  def test_the_level_cap_pauses_with_the_level_escalate_note
    questions, = plant_material(1 => %w[first second])
    rows = questions.map { |q| draft_row_for(q, "the accepted prose.", accepted: true) }
    current = level_carrier!(level: "chapter", chapter: "1", assembled: assembled_of(rows))
    exits = []
    final_verdict = nil
    final_exit = nil
    slice = nil
    6.times do |i|
      round = i + 1
      if round == 1
        invoke_section_review(level: "chapter", verdict: "defects",
                              defects: [{kind: "intent", text: "the un-named defect 1"}])
        slice = recorded_slice(current[:id])
      else
        plant_verdict!(current[:id], section_state(current[:id]).merge(slice)
                                      .merge("level_defects" => [{"kind" => "intent",
                                                                  "text" => "the un-named defect #{round}"}]))
      end
      complete_phase!(current[:id])
      verdict, exit_label, newest, = run_boundary!(@quest_id, current[:id])
      exits << exit_label
      final_verdict = verdict
      final_exit = exit_label
      break if verdict == :paused || newest[:id] == current[:id]
      if exit_label == "level-redraft"
        # the redraft round completes → the level RE-RUNS (chapter-assemble)
        complete_phase!(newest[:id])
        v2, _, rerun, = run_boundary!(@quest_id, newest[:id])
        break if v2 == :paused || rerun[:id] == newest[:id]

        current = rerun
      else
        current = newest
      end
    end
    assert_equal %w[level-redraft level-redraft level-escalate], exits,
                 "the un-named-only rounds redraft twice, the cap pauses (the judge's cell A)"
    assert_equal :paused, final_verdict, "the cap PAUSES the quest"
    assert_equal "level-escalate", final_exit, "the cap's own exit"
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state)
    note = newest_note
    assert note.start_with?("PROCESS_STOP: level-escalate"),
           "the ledgered pause names the cap's route: #{note&.slice(0, 80).inspect}"
    assert_includes note, "(cap 3)",
                    "the cap prints as prose `3` — the landed section_escalate_reason idiom " \
                    "(`cap = cap.to_i`): a BigDecimal renders 0.3e1 (F2)"
    assert_includes note, '"quest.section_review_max_rounds": 4',
                    "the raise-to slot prints as prose `4` — never 0.4e1 (F2)"
    assert_equal 0, conn[:quest_lifecycle_events].where(quest_id: @quest_id, to_state: "complete").count,
                 "zero completions — the cap pauses, never quest-done"
  end

  # ── R7/§G8 Q9: the REPORT round's ORDERED boundary — each arm proven ──
  # (I65 judge hold F6: both arms measured CORRECT by the judge's cells D/E
  # and unproven by any landed test — these two land the proof; the arms'
  # bytes are asserted as measured.)

  # The report round's carrier + the accept recorded by the REAL tool.
  def report_round_with_accept!
    questions, = plant_material(1 => %w[first second])
    rows = questions.map { |q| draft_row_for(q, "the accepted prose.", accepted: true) }
    current = level_carrier!(level: "report", chapter: nil, assembled: assembled_of(rows))
    invoke_section_review(level: "report", verdict: "accept")
    [rows, current]
  end

  def test_the_report_round_s_unclean_audit_pauses_never_quest_done_never_redraft
    _rows, current = report_round_with_accept!
    # the retained machinery's UNCLEAN result, in the shape the machinery
    # writes (result.verification — the verification_clean? guard's read)
    conn[:phases].where(id: current[:id]).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                         JSON.generate("verification" => {
                           "clean" => false, "dangling" => ["kb:src:x"],
                           "spot_check" => {"findings" => ["a reading not faithful"]}
                         }))
    )
    complete_phase!(current[:id])
    verdict, exit_label, newest, = run_boundary!(@quest_id, current[:id])

    assert_equal :paused, verdict, "the unclean audit PAUSES for the operator (§S3's arm (2))"
    assert_nil exit_label, "no transition row matched — the loud fallback"
    assert_equal current[:id], newest[:id], "no round was minted past the unclean audit"
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state)
    note = newest_note
    assert_includes note.to_s, "PROCESS_BOUNDARY", "the loud fallback note (P-NOREPORT)"
    assert_includes note.to_s, "P-NOREPORT"
    assert_equal 0, conn[:quest_lifecycle_events].where(quest_id: @quest_id, to_state: "complete").count,
                 "zero completions — never quest-done"
    refute_includes %w[quest-done level-redraft], exit_label,
                    "an unclean audit never reads quest-done, never level-redraft"
  end

  def test_a_report_accept_with_a_stale_standing_version_routes_report_bind_at_the_boundary
    # (E-stale) a STANDING version in which NO accepted placed section is
    # bound (R6b arm b) → the stale-standing re-bind row (§S3 row 86)
    rows, current = report_round_with_accept!
    plant_version!(standing: true)
    version = conn[:report_versions].where(quest_id: @quest_id, standing: true)
                                    .order(Sequel.desc(:version_seq)).first
    refute_nil version[:bound_at], "the standing version stands BOUND (staleness is its CONTENT, never a timestamp)"
    _ = version
    complete_phase!(current[:id])
    verdict, exit_label, newest, = run_boundary!(@quest_id, current[:id])

    assert_equal :entered, verdict
    assert_equal "report-bind", exit_label,
                 "a report accept with a STALE standing version routes the re-bind (AC7's last sentence)"
    assert_equal "synthesis", newest[:kind], "a synthesis round minted (the bind's own phase)"
    assert_equal "pending", newest[:state]
    refute rows.any? { |r| conn[:section_drafts].where(id: r[:id]).first[:bound_version_id] },
           "the stale reading: no accepted placed row is bound in the standing version (arm b)"

    # (E-current control) every accepted row bound in the standing version →
    # CURRENT → never report-bind (the loud fallback in this rig — no
    # machinery result serves row 86's successor; the judge's reading). Its
    # own tenancy — the judge's cell E ran one cell per fresh rig.
    fresh_rig
    rows2, current2 = report_round_with_accept!
    plant_version!(standing: true)
    current_version = conn[:report_versions].where(quest_id: @quest_id, standing: true)
                                           .order(Sequel.desc(:version_seq)).first
    conn[:section_drafts].where(id: rows2.map { |r| r[:id] })
                         .update(bound_version_id: current_version[:id])
    complete_phase!(current2[:id])
    verdict2, exit_label2, = run_boundary!(@quest_id, current2[:id])

    refute_equal "report-bind", exit_label2, "a CURRENT standing version never routes the re-bind"
    assert_nil exit_label2, "in the rig the CURRENT control reads the loud fallback (no machinery result)"
    assert_equal :paused, verdict2
  end

  # ── I65-R21: the latch — the cap's pause PRE-MINTS the level's next ──
  # round (D5's order: the first owed section's scoped revise, else the
  # un-named redraft); the resume runs it — never a second pause before
  # that round has run (the live library latch the section arm's own
  # comment names). RED-first: today the pause mints nothing, so the
  # resume's run_next re-evaluates the SAME complete level phase and
  # re-pauses without a round.

  # The REAL resume door's transition (paused → active, ONE ledgered row —
  # console_resume's own shape; the landed section_loop proof's helper —
  # the budget raise rides the same door's process_config merge).
  def resume!(quest_id = @quest_id)
    quest = conn[:quests].where(id: quest_id).for_update.first
    conn[:quests].where(id: quest_id).update(state: "active")
    conn[:quest_lifecycle_events].insert(
      user_id: quest[:user_id], quest_id: quest_id, from_state: "paused",
      to_state: "active", actor: "operator", occurred_at: Time.now,
      note: "console resume — paused → active (the ledgered door)"
    )
  end

  # The provider + the phase task the REAL attempt drive reads (the
  # crossing rig's provider parts): the resume's run_next runs the
  # pre-minted round through the REAL run_phase_attempt against the mock
  # completions server — the classification and the boundary stay real.
  def wire_provider!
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
  end

  def script_turn!(text = "the level's answer — the round's summary")
    @completions.script([{type: :text, content: text}])
  end

  # The rig's harness session leaves the SHARED in-process liveness registry
  # before the resume: a paused quest's writer is gone, and the resumed
  # attempt is the ONE live writer — the write-guard refuses a second live
  # holder (E8/D16, the refusal names the holder). The landed teardown's
  # registry_clear sweeps the rest.
  def bank_rig_session!
    Kquest::Engine::SessionSupervisor.registry.delete(@session.fetch(:id))
  end

  def pending_phase
    conn[:phases].where(quest_id: @quest_id, state: "pending")
                 .order(Sequel.desc(:id)).first
  end

  # The UN-NAMED walk to the cap (the F2 test's walk, reusable): every
  # round is un-named-only; below the cap each redraft completes and the
  # level re-runs. Returns [exits, the tool's recorded slice].
  def walk_un_named_to_cap!
    questions, = plant_material(1 => %w[first second])
    rows = questions.map { |q| draft_row_for(q, "the accepted prose.", accepted: true) }
    current = level_carrier!(level: "chapter", chapter: "1", assembled: assembled_of(rows))
    exits = []
    slice = nil
    6.times do |i|
      round = i + 1
      if round == 1
        invoke_section_review(level: "chapter", verdict: "defects",
                              defects: [{kind: "intent", text: "the un-named defect 1"}])
        slice = recorded_slice(current[:id])
      else
        plant_verdict!(current[:id], section_state(current[:id]).merge(slice)
                                      .merge("level_defects" => [{"kind" => "intent",
                                                                  "text" => "the un-named defect #{round}"}]))
      end
      complete_phase!(current[:id])
      verdict, exit_label, newest, = run_boundary!(@quest_id, current[:id])
      exits << exit_label
      break if verdict == :paused || newest[:id] == current[:id]

      if exit_label == "level-redraft"
        complete_phase!(newest[:id])
        v2, _, rerun, = run_boundary!(@quest_id, newest[:id])
        break if v2 == :paused || rerun[:id] == newest[:id]

        current = rerun
      else
        current = newest
      end
    end
    _ = rows
    [exits, slice]
  end

  # The NAMED walk to the cap (the judge's probe cell B): every round names
  # the accepted 1.1 — below the cap the named loop walks revise → recheck
  # → re-accept → the level re-runs (the enumeration proof's row-11 walk);
  # at the cap the pause WINS over another revise (R20). Returns [exits,
  # the named section's row].
  def walk_named_to_cap!
    questions, = plant_material(1 => %w[first second])
    rows = questions.map { |q| draft_row_for(q, "the accepted prose.", accepted: true) }
    row1 = rows[0]
    current = level_carrier!(level: "chapter", chapter: "1", assembled: assembled_of(rows))
    exits = []
    slice = nil
    6.times do |i|
      round = i + 1
      if round == 1
        invoke_section_review(level: "chapter", verdict: "defects",
                              defects: [{kind: "consistency", text: "the named defect", section: "1.1"}])
        slice = recorded_slice(current[:id])
      else
        live = conn[:section_drafts].where(id: row1[:id]).first
        Kquest::Queries::SectionReopen.call(
          conn: conn, user_id: @user_id, quest_id: @quest_id, phase_id: current[:id],
          row: live, entries: [{kind: "consistency", text: "the named defect #{round}"}]
        )
        plant_verdict!(current[:id], section_state(current[:id]).merge(slice))
      end
      complete_phase!(current[:id])
      verdict, exit_label, newest, = run_boundary!(@quest_id, current[:id])
      exits << exit_label
      break if verdict == :paused || newest[:id] == current[:id] || exit_label != "level-reopen"

      conn[:section_drafts].where(id: row1[:id])
                           .update(revision: 1 + round, deliverable: "the revised prose #{round}.",
                                   updated_at: Time.now)
      complete_phase!(newest[:id])
      _, _, recheck, recheck_state = run_boundary!(@quest_id, newest[:id])
      conn[:section_drafts].where(id: row1[:id]).update(accepted_at: Sequel.lit("now()"))
      recheck_state["verdicts"] = {**(recheck_state["verdicts"] || {}), "1.1" => "accept"}
      recheck_state["verdict"] = "accept"
      recheck_state["verdict_section"] = "1.1"
      conn[:phases].where(id: recheck[:id]).update(
        result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                           JSON.generate("section_review" => recheck_state))
      )
      complete_phase!(recheck[:id])
      _, _, rerun, = run_boundary!(@quest_id, recheck[:id])
      break if rerun[:id] == recheck[:id]

      current = rerun
    end
    [exits, row1]
  end

  # The UN-NAMED shape: the pending round is the level-redraft synthesis
  # carrying the list; the resume RUNS it — never a second pause before
  # that round has run.
  def test_the_level_escalate_pause_pre_mints_the_un_named_redraft_and_the_resume_runs_it
    exits, slice = walk_un_named_to_cap!
    assert_equal %w[level-redraft level-redraft level-escalate], exits, "the walk reaches the cap"
    pending = pending_phase
    assert pending, "the cap's pause PRE-MINTS the level's next round (I65-R21) — " \
                    "never a silent no-round pause"
    assert_equal "synthesis", pending[:kind]
    state = section_state(pending[:id])
    assert_equal "chapter", state["level"], "the level's own service round"
    assert_equal "1", state["chapter"]
    assert_equal [{"kind" => "intent", "text" => "the un-named defect 3"}], state["level_defects"],
                 "the pending round is the level-redraft synthesis carrying the un-named list"
    _ = slice

    # THE RESUME through the landed door runs it — never a second pause
    # before that round has run (the latch). The standing version satisfies
    # the landed finisher's law for the resumed synthesis round's text end
    # (the crossing rig's own shape — its version comes from the real bind,
    # this rig's from the plant helper; the finish law reads existence).
    wire_provider!
    plant_version!(standing: true)
    bank_rig_session!
    resume!
    script_turn!
    verdict = Sync { @runner.run_next(@quest_id) }
    assert_equal :entered, verdict,
                 "the resume's run_next RUNS the pre-minted round — never a second pause " \
                 "before it has run (the latch; resumed row: #{conn[:phases].where(id: pending[:id]).get(:state).inspect})"
    assert_equal "complete", conn[:phases].where(id: pending[:id]).get(:state),
                 "the pre-minted round is no longer pending — it RAN"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "no second pause before the pre-minted round has run"
  end

  # The NAMED-at-cap shape under R20: a verdict naming an accepted section
  # at the cap → paused with THAT section's scoped level-reopen revise
  # pending — never the unbounded re-open loop (the judge's cell B measured
  # six named rounds without a pause under the frozen order).
  def test_a_named_section_at_the_cap_pauses_with_its_scoped_revise_pending
    exits, = walk_named_to_cap!
    assert_equal %w[level-reopen level-reopen level-escalate], exits,
                 "the named loop runs twice below the cap; at the cap the pause WINS over " \
                 "another revise (R20's first-match order) — never the unbounded re-open loop"
    pending = pending_phase
    assert pending, "the cap's pause pre-mints the owed section's scoped revise (I65-R21)"
    state = section_state(pending[:id])
    assert_equal "1.1", state["section"], "the pending round is the OWED section's scoped revise"
    assert state["reopened_by"].is_a?(Hash), "the revise carries the re-open's provenance (S2.4)"
    assert_equal "chapter", state.dig("reopened_by", "level")
  end

  # ONE cycle per resume: the resumed round runs; when the level defects
  # AGAIN still at/over the cap, ONE more pause mints ITS OWN pre-minted
  # round — a second resume runs that one. Never two pauses in one resume.
  def test_one_cycle_per_resume_a_further_cap_defect_pauses_again_with_its_own_round
    exits, row1 = walk_named_to_cap!
    assert_equal %w[level-reopen level-reopen level-escalate], exits
    first_pending = pending_phase
    assert first_pending, "the first pause pre-mints (I65-R21)"
    wire_provider!
    plant_version!(standing: true) # the finisher's law for the resumed round's text end
    bank_rig_session!
    resume!
    script_turn!
    assert_equal :entered, Sync { @runner.run_next(@quest_id) },
                 "resume #1 runs the pre-minted revise (its boundary mints the recheck)"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "no second pause before the resumed round has run"
    recheck = pending_phase
    assert_equal "verification", recheck[:kind],
                 "the resumed revise's boundary re-arms the section (row 76: a scoped synthesis " \
                 "completing rechecks — first-match, before the re-enter row)"

    # the loop's walk to the re-accept: the recheck's accept returns → the
    # level re-runs → defect AGAIN (named, staged through the ONE module),
    # still at/over the cap → ONE more pause with its OWN pre-minted round
    conn[:section_drafts].where(id: row1[:id]).update(accepted_at: Sequel.lit("now()"))
    recheck_state = section_state(recheck[:id])
    recheck_state["verdicts"] = {**(recheck_state["verdicts"] || {}), "1.1" => "accept"}
    recheck_state["verdict"] = "accept"
    recheck_state["verdict_section"] = "1.1"
    conn[:phases].where(id: recheck[:id]).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                         JSON.generate("section_review" => recheck_state))
    )
    complete_phase!(recheck[:id])
    _, exit3, rerun, rerun_state = run_boundary!(@quest_id, recheck[:id])
    assert_equal "section-review-return", exit3, "the re-accept returns"
    assert_equal "verification", rerun[:kind], "the level re-runs"
    Kquest::Queries::SectionReopen.call(
      conn: conn, user_id: @user_id, quest_id: @quest_id, phase_id: rerun[:id],
      row: conn[:section_drafts].where(id: row1[:id]).first,
      entries: [{kind: "consistency", text: "the named defect 4"}]
    )
    plant_verdict!(rerun[:id], rerun_state.merge(
      "verdict" => "defects", "verdict_level" => "chapter"
    ))
    complete_phase!(rerun[:id])
    verdict, exit4, = run_boundary!(@quest_id, rerun[:id])
    assert_equal :paused, verdict, "a further defects at/over the cap pauses again"
    assert_equal "level-escalate", exit4
    second_pending = pending_phase
    assert second_pending && second_pending[:id] != first_pending[:id],
                 "the second pause mints ITS OWN pre-minted round — one cycle per resume"
    assert_equal "1.1", section_state(second_pending[:id])["section"],
                 "the second pre-mint is the OWED section's scoped revise again"
    resume!
    script_turn!
    assert_equal :entered, Sync { @runner.run_next(@quest_id) },
                 "resume #2 runs the second pre-minted round — one cycle per resume"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
  end

  # Raise-the-cap-and-resume: the pending round runs and later boundaries
  # do NOT pause under the new cap (the door's process_config raise — the
  # WEB_BUDGET_RAISE generalization's only-raise shape).
  def test_raise_the_cap_and_resume_the_pending_round_runs_and_no_boundary_pauses_under_it
    exits, = walk_un_named_to_cap!
    assert_equal %w[level-redraft level-redraft level-escalate], exits
    pending = pending_phase
    assert pending, "the pause pre-mints (I65-R21)"
    # the door's process_config raise (console_resume's apply_config_merges!
    # writes the same key — the rig writes the merged shape the door leaves)
    quest = conn[:quests].where(id: @quest_id).for_update.first
    conn[:quests].where(id: @quest_id).update(
      process_config: Sequel.lit("?::jsonb", JSON.generate(
        (quest.fetch(:process_config) || {}).merge("quest.section_review_max_rounds" => 5)
      ))
    )
    wire_provider!
    plant_version!(standing: true) # the finisher's law for the resumed round's text end
    bank_rig_session!
    resume!
    script_turn!
    assert_equal :entered, Sync { @runner.run_next(@quest_id) },
                 "the pending round runs under the raised cap"
    rerun = pending_phase
    assert_equal "verification", rerun[:kind], "the level re-runs"

    # a further defect (round 4 — over the OLD cap 3, under the NEW cap 5)
    # routes the redraft, never a pause: later boundaries do not pause
    # under the new cap
    plant_verdict!(rerun[:id], section_state(rerun[:id]).merge(
      "verdict" => "defects", "verdict_level" => "chapter",
      "level_defects" => [{"kind" => "intent", "text" => "the un-named defect 4"}]
    ))
    complete_phase!(rerun[:id])
    verdict, exit_label, = run_boundary!(@quest_id, rerun[:id])
    assert_equal :entered, verdict, "round 4 is under the raised cap — no pause"
    assert_equal "level-redraft", exit_label, "the level's service continues under the new cap"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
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

