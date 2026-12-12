# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# THE TURN GATE (I58 `pen-turn-and-fold`, ENTRY 2): OperatorWrite.write!
# refuses an operator write unless it is the operator's turn — through the
# REAL write!, the real tools, the real reader (BriefingTranscript over the
# landed shared-sink stub, the four-file precedent), the real enqueue_turn!.
# The predicate reads exactly two things: the session's `enqueued`
# briefing_turns rows, and its last PAGE line through for_session(…, cap: 1)
# — never the raw blob's last type (a tool-call-only `final` is the agent
# still working), never the quest's transcript. The refusal teaches from the
# frozen fixture (Texts.refusal / Texts.error_class — no copy here), returns
# WITHOUT an audit row beside WriteGuard, and the agent's own tools never
# pass write! at all. The ENTRY 3 carve-out (dispose on `proposed` while an
# orchestrator session is live) is NOT here — case 10 is the test it flips.
class OperatorWriteTurnTest < Minitest::Test
  # the open-session door bound a phase read on another connection
  non_transactional! "the open-session door bound a phase read on another connection"

  def setup
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    # the shared sink (the four-file precedent): the ledger instance the
    # probes append through and the reader read through see the SAME blobs
    @sink = Kquest::Engine::TranscriptLedger::MemorySink.new
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:turn_gate_original_build_sink,
                                                                  :build_sink)
    sink = @sink
    Kquest::Engine::TranscriptLedger.singleton_class.define_method(:build_sink) { sink }
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:build_sink,
                                                                  :turn_gate_original_build_sink)
    Kquest::Engine::TranscriptLedger.singleton_class.remove_method(:turn_gate_original_build_sink)
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
    OrchestratorFixtures.cleanup(conn, user_id: @inert_user_id) if @inert_user_id
    puts format("TURN_GATE_WALL %-58s %.3fs", name, Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def user = {id: @tenancy[:user_id], username: "operator-fixture"}

  def quest = @quest ||= conn[:quests].where(id: @tenancy[:quest_id]).first

  def open_briefing
    Kquest::Ui::OperatorWrite.open_session!(conn, user: user, quest: quest, purpose: "briefing")
  end

  def open_inert
    tenancy = OrchestratorFixtures.mint_tenancy(conn, topic: "the one-off door's quest")
    @inert_user_id = tenancy[:user_id]
    Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: tenancy[:user_id], username: "one-off"},
      quest: conn[:quests].where(id: tenancy[:quest_id]).first, purpose: "operator_write"
    )
  end

  # the web tree's only `enqueued` writer, then the worker's consume arm
  # (briefing_executor.rb:70–85 + :100) — the row flip and the operator
  # transcript line the exchange lands, WITHOUT the runner: the proof reads
  # the SESSION's state, and the runner's own round is the rigs' (§S1.5).
  def enqueue_and_consume(session_row, body: "go")
    seq = Kquest::Ui::OperatorWrite.enqueue_turn!(conn, session: session_row, body: body)
    row = conn[:briefing_turns].where(session_id: session_row.fetch(:id), seq: seq).first
    conn[:briefing_turns].where(id: row.fetch(:id), state: "enqueued")
                         .update(state: "consumed", consumed_at: Time.now)
    ledger_for(session_row).append_operator!(body: row.fetch(:body))
    row
  end

  # ONE ledger instance per session (record_tool_result! only buffers — a
  # second instance's append_turn flushes only its own buffer).
  def ledger_for(session_row)
    @ledgers ||= {}
    @ledgers[session_row.fetch(:id)] ||=
      Kquest::Engine::TranscriptLedger.new(conn: conn, session: session_row)
  end

  def tool_round(session_row)
    ledger = ledger_for(session_row)
    ledger.record_tool_result!(tool: "search", args: {q: "rum"}, content: "three hits",
                               is_error: false)
    # the gem's tool-turn terminal: a `final` whose message carries only a
    # tool_use block — assistant_text reads "" and the reader drops it
    ledger.append_turn(final: {"content" => [{"type" => "tool_use", "id" => "t1",
                                              "name" => "search", "input" => {}}]},
                       turn: 1, stop_reason: "tool_use")
  end

  def reply(session_row, text: "the reply")
    ledger_for(session_row).append_turn(final: {"content" => [{"type" => "text", "text" => text}]},
                                        turn: 2, stop_reason: "end_turn")
  end

  def write(session_row, tool_name:, args:)
    Kquest::Ui::OperatorWrite.write!(conn, session: session_row, tool_name: tool_name, args: args)
  end

  def propose_args
    {question: "where does the rum come from?", title: "rum origins", expansion: "aspect",
     reason: "the guide's first chapter", actor: "operator"}
  end

  def audits(session_row) = conn[:tool_calls].where(session_id: session_row.fetch(:id))

  def chapters = conn[:chapters].where(quest_id: @tenancy[:quest_id])

  def page_kinds(session_row, cap: 10)
    Kquest::Ui::BriefingTranscript.for_session(conn, session_row, cap: cap)
                                  .fetch(:lines).map { |l| l[:kind] }
  end

  # ── 1. the defect, then the law ─────────────────────────────────────

  def test_a_consumed_turn_with_its_operator_line_is_refused_and_writes_nothing
    session = open_briefing
    enqueue_and_consume(session)

    outcome = write(session, tool_name: "propose", args: propose_args)

    refute outcome.fetch(:ok)
    assert_equal "TURN-GUARD", outcome.fetch(:error_class)
    assert_equal Kquest::Tools::Texts.refusal("harness", "turn-guard",
                                              why: "the agent's reply is not in yet"),
                 outcome.fetch(:outcome), "byte-equal to Texts.refusal with the reply why"
    assert_equal ["operator"], page_kinds(session), "the agent is working"
    assert_empty chapters, "the chapters count is unchanged"
    assert_empty audits(session), "NO tool_calls row — the refusal is the record"
  end

  # ── 2. the queued window ────────────────────────────────────────────

  def test_an_enqueued_turn_refuses_even_after_a_reply
    session = open_briefing
    enqueue_and_consume(session)
    reply(session)
    assert_equal "final", page_kinds(session).last
    Kquest::Ui::OperatorWrite.enqueue_turn!(conn, session: session, body: "and now this")

    outcome = write(session, tool_name: "propose", args: propose_args)

    refute outcome.fetch(:ok)
    assert_equal "TURN-GUARD", outcome.fetch(:error_class)
    assert_equal Kquest::Tools::Texts.refusal("harness", "turn-guard",
                                              why: "your turn is still enqueued"),
                 outcome.fetch(:outcome), "byte-equal to Texts.refusal with the queued why"
    assert_empty audits(session), "no audit row"
  end

  # ── 3. after the reply it lands ─────────────────────────────────────

  def test_after_the_reply_the_write_lands_with_one_ok_audit_row
    session = open_briefing
    enqueue_and_consume(session)
    reply(session)

    outcome = write(session, tool_name: "propose", args: propose_args)

    assert outcome.fetch(:ok), outcome.fetch(:outcome)
    assert_nil outcome.fetch(:error_class)
    assert_equal 1, chapters.count, "the chapter row landed"
    rows = audits(session).to_a
    assert_equal 1, rows.size, "one audit row"
    assert_equal true, rows.first.fetch(:ok)
    assert_nil rows.first.fetch(:error_class), "the I01 shape law: ok ⇒ error_class nil"
  end

  # ── 4. a fresh session with nothing enqueued lands, for both purposes ──

  def test_a_fresh_session_lands_for_both_purposes
    # the reopened briefing's shape: a minted `briefing` session with no
    # page lines of its own — `edit` lands (briefing_exchange_test.rb:388–394)
    session = open_briefing
    conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                           position: 1, title: "one", state: "active")
    outcome = write(session, tool_name: "edit", args: {position: 1, title: "renamed"})
    assert outcome.fetch(:ok), outcome.fetch(:outcome)
    assert_equal "renamed", chapters.first.fetch(:title)

    # the one-off door's shape: a minted inert `operator_write` session —
    # `frontier_add` lands (creation_door_exchange_test.rb:186–195)
    inert = open_inert
    PipelineFixtures.mint_claim(conn, user_id: @inert_user_id,
                                quest_id: inert.fetch(:quest_id), seq: 1, text: "a claim")
    outcome = write(inert, tool_name: "frontier_add",
                     args: {claim: "K1", need: "a need", uncertainty: 4, relevance: 5})
    assert outcome.fetch(:ok), outcome.fetch(:outcome)
    assert_equal 1, conn[:frontier_entries].where(quest_id: inert.fetch(:quest_id)).count
  end

  # ── 5. a tool-call-only `final` is not the reply ────────────────────

  def test_a_tool_call_only_final_is_still_the_agent_working
    session = open_briefing
    enqueue_and_consume(session)
    tool_round(session)
    location = Kquest::BlobUploader.location_for(:transcript, session_id: session.fetch(:id))
    raw_last = @sink.read(location).split("\n").filter_map { |l| (JSON.parse(l) rescue nil) }.last
    assert_equal "final", raw_last.fetch("type"), "the RAW blob's last type"
    assert_equal "tool_result", page_kinds(session).last, "the READER's last page line"

    outcome = write(session, tool_name: "propose", args: propose_args)

    refute outcome.fetch(:ok)
    assert_equal "TURN-GUARD", outcome.fetch(:error_class)
    assert_equal Kquest::Tools::Texts.refusal("harness", "turn-guard",
                                              why: "the agent's reply is not in yet"),
                 outcome.fetch(:outcome)
    assert_empty audits(session)
  end

  # ── 6. every verb is gated before the tool is built ─────────────────

  def test_every_verb_and_an_unknown_name_are_gated_before_the_build
    session = open_briefing
    enqueue_and_consume(session)

    %w[edit dispose propose frontier_add report_draft report_bind no-such-tool].each do |name|
      outcome = write(session, tool_name: name, args: {})
      refute outcome.fetch(:ok), "#{name}: expected the gate"
      assert_equal "TURN-GUARD", outcome.fetch(:error_class), "#{name}: the gate's class"
      assert_includes outcome.fetch(:outcome), "the agent's reply is not in yet"
      # at the base the unknown name raised KeyError from Kquest::Tools.build
      # (measured at e007dc9); under the gate it never reaches the build.
    end
    assert_empty audits(session), "nothing was built, nothing audited"
    assert_empty chapters
  end

  # ── 7. the six callers pass exactly the six verbs ───────────────────

  def test_the_six_callers_carry_exactly_six_write_sites_with_the_six_verbs
    root = File.expand_path("../..", __dir__)
    callers = {
      "slices/quest/actions/briefing_edit.rb" => "edit",
      "slices/quest/actions/briefing_dispose.rb" => "dispose",
      "slices/quest/actions/briefing_propose.rb" => "propose",
      "slices/graph/actions/frontier_add.rb" => "frontier_add",
      "slices/reports/actions/report_draft.rb" => "report_draft",
      "slices/reports/actions/report_bind.rb" => "report_bind"
    }
    code_of = ->(path) { File.read(File.join(root, path)).gsub(/^\s*#.*/, "") }
    sites = Dir.glob("{slices,app,lib}/**/*.rb", base: root).sum do |rel|
      code_of.call(rel).scan(/OperatorWrite\.write!\(/).size
    end
    assert_equal 6, sites, "the funnel has six call sites (the action comments name it too — comment lines stripped)"
    callers.each do |path, verb|
      code = code_of.call(path)
      assert_equal 1, code.scan(/OperatorWrite\.write!\(/).size, "#{path}: one site"
      assert_equal verb, code[/tool_name:\s*"([a-z_]+)"/, 1], "#{path}: its verb"
    end
  end

  # ── 8. the agent's own tools are untouched ──────────────────────────

  def test_the_agents_own_propose_lands_mid_turn_without_the_funnel
    session = open_briefing
    enqueue_and_consume(session)

    tool = Kquest::Tools.build("propose", conn: conn, session: session,
                              ledger: ledger_for(session), config: Kquest::Tools.config(conn))
    result = tool.execute(**propose_args)

    assert result, result.inspect
    assert_equal 1, chapters.count, "the agent staged through its own path"
    assert_equal "proposed", chapters.first.fetch(:state)
  end

  # ── 9. the WriteGuard keeps its precedence (D16) ────────────────────

  def test_a_different_live_holder_is_refused_writeguard_before_the_turn_gate
    session = open_briefing # `launch` claims the operator's own session (session_supervisor.rb:95)
    enqueue_and_consume(session) # off-turn too: either gate could refuse
    # D16 — release the caller's own liveness claim BEFORE claiming the other
    # holder: `live_holder` answers the FIRST live row of an unordered scan
    # (:158–163) and `write_guard_for` skips a holder whose id is the
    # caller's own without scanning on (:176–182) — with both live the
    # outcome is physical row order (measured 2 of 8 cold runs at the
    # synthetic tip). The operator's own row stays open and stays the row
    # `write!` writes through.
    Kquest::Engine::SessionSupervisor.new(conn:).live_sessions.delete(session.fetch(:id))
    holder = conn[:sessions].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    phase_id: session.fetch(:phase_id), mode: "autonomous",
                                    driver: "orchestrator", model: "test-model")
    Kquest::Engine::SessionSupervisor.registry << holder
    assert_equal holder, Kquest::Engine::SessionSupervisor.new(conn:).live_holder(quest.fetch(:id)).fetch(:id),
                 "the scan now resolves to the OTHER holder deterministically"

    outcome = write(session, tool_name: "propose", args: propose_args)

    refute outcome.fetch(:ok)
    assert_equal "WriteGuard", outcome.fetch(:error_class), "the more specific diagnosis first"
    assert_equal Kquest::Engine::SessionSupervisor.new(conn:).write_guard_refusal(
      quest_id: @tenancy[:quest_id], session_id: holder, driver: "orchestrator"
    ), outcome.fetch(:outcome), "the frozen FM-16 text"
    assert_empty audits(session)
  end

  # ── 10. THE CARVE-OUT LANDED (I59 `rivals` §S1.7 — the ONE exception the
  # ENTRY 3 seam carried): the pen's own dispose door is lawful MID-TURN for
  # a disposal of a staged row — the turn gate's one early return admits it
  # (keyed on the verb and the disposition only), the funnel audits it, and
  # every other verb is still gated (the cases above are untouched).
  def test_dispose_of_a_proposed_row_mid_turn_lands_the_one_exception
    session = open_briefing
    enqueue_and_consume(session)
    conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                           position: 1, title: "staged", state: "proposed")

    outcome = write(session, tool_name: "dispose", args: {position: 1, disposition: "accept"})

    assert outcome.fetch(:ok), outcome.fetch(:outcome)
    assert_nil outcome.fetch(:error_class)
    assert_equal "active", chapters.first.fetch(:state), "the disposal landed"
    rows = audits(session).to_a
    assert_equal 1, rows.size, "the funnel's record is the audit row"
    assert_equal true, rows.first.fetch(:ok)
  end
end

Minitest.after_run { puts "TURN_GATE_OK" }
