# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require "json"

# THE CARVE-OUT (I59 `rivals` §S1.7; AC6, AC7 — the ENTRY 3 amendment):
# `dispose` with `disposition=accept|reject` on a `proposed` row is lawful
# while an orchestrator session is live — through the audited funnel, by the
# gate-free arm (`dispose_staged!`) or by the turn gate's ONE early return
# (the pen's own door mid-turn) — and every OTHER operator write keeps both
# gates. Through the REAL funnel, the real tools, I58's case-9 plant for the
# live orchestrator session.
#
# THE SHAPES ARE THE DETERMINISTIC ONES ONLY (the D16 ground): the operator
# row is either absent or present-but-UNCLAIMED (inserted directly, never
# `open_session!`), so the orchestrator's is the one live row; no test here
# asserts on scan order.
class OperatorWriteDisposalTest < Minitest::Test
  include ActionTestHelper

  non_transactional! "the liveness registry and the session rows it reads live across connections"

  def setup
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    # the shared sink (the four-file precedent): the ledger instances the
    # probes append through and the reader reads through see the SAME blobs
    @sink = Kquest::Engine::TranscriptLedger::MemorySink.new
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:disposal_original_build_sink,
                                                                  :build_sink)
    sink = @sink
    Kquest::Engine::TranscriptLedger.singleton_class.define_method(:build_sink) { sink }
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:build_sink,
                                                                  :disposal_original_build_sink)
    Kquest::Engine::TranscriptLedger.singleton_class.remove_method(:disposal_original_build_sink)
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
    OrchestratorFixtures.cleanup(conn, user_id: @other_user_id) if @other_user_id
    puts format("DISPOSAL_WALL %-56s %.3fs", name,
                Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def user = {id: @tenancy[:user_id], username: "operator-fixture"}

  def quest = @quest ||= conn[:quests].where(id: @tenancy[:quest_id]).first

  def sup = Kquest::Engine::SessionSupervisor.new(conn:)

  # I58's case-9 plant: a live ORCHESTRATOR row claimed in the registry.
  def plant_live_orchestrator
    phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    kind: "decompose", round_no: 9, attempt_no: 1,
                                    state: "running", started_at: Time.now)
    holder = conn[:sessions].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    phase_id: phase_id, mode: "autonomous", driver: "orchestrator",
                                    model: "test-model")
    Kquest::Engine::SessionSupervisor.registry << holder
    holder
  end

  # An accepted chapter plus one staged question filed beside it — the row
  # the carve-out writes. Minted DIRECTLY (the readers/writers independence
  # posture): `Q1` is the quest's first alias.
  def stage_row(need: "a staged rival question", state: "proposed")
    @ch1 ||= conn[:chapters].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    position: 1, title: "one", intent: "what one asks",
                                    state: "active", source: "propose")
    phase = conn[:phases].where(quest_id: @tenancy[:quest_id])
                         .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
    phase ||= conn[:phases].where(id: conn[:phases].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], kind: "decompose",
      round_no: 1, attempt_no: 1, state: "running", started_at: Time.now
    )).first
    conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], need: need,
      uncertainty: 3, relevance: 3, state: state,
      spawned_by_phase_id: phase.fetch(:id),
      chapter_id: @ch1, chapter_set_by: "model", chapter_reason: "the filing",
      opened_at: Sequel.lit("now() - interval '10 minutes'")
    )
    Kquest::Queries::QuestionTree.new(conn: conn).position(
      entry_id: conn[:frontier_entries].where(quest_id: @tenancy[:quest_id], need: need).first[:id]
    )[:question_seq]
  end

  def entry(need) = conn[:frontier_entries].where(quest_id: @tenancy[:quest_id], need: need).first

  def operator_write_sessions
    conn[:sessions].where(quest_id: @tenancy[:quest_id], driver: "operator",
                          purpose: "operator_write").to_a
  end

  def audits_of(session_row)
    conn[:tool_calls].where(session_id: session_row.fetch(:id)).to_a
  end

  # ── 1. the disposal lands on an unclaimed inert session ──────────────

  def test_the_disposal_lands_on_an_inert_unclaimed_session_with_one_audit_row
    holder = plant_live_orchestrator
    seq = stage_row
    before_sessions = conn[:sessions].where(quest_id: @tenancy[:quest_id]).to_a.size

    outcome = Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq}", disposition: "accept"}
    )

    assert outcome.fetch(:ok), outcome.fetch(:outcome)
    assert_equal "open", entry("a staged rival question")[:state], "the row is owed now"
    sessions = operator_write_sessions
    assert_equal 1, sessions.size, "one inert operator_write session minted"
    assert_equal before_sessions + 1, conn[:sessions].where(quest_id: @tenancy[:quest_id]).to_a.size
    session = sessions.first
    refute Kquest::Engine::SessionSupervisor.registry.include?(session[:id]),
           "the disposal session is NOT in the liveness registry"
    rows = audits_of(session)
    assert_equal 1, rows.size, "ONE tool_calls row — the funnel's record"
    assert_equal "dispose", rows.first[:tool]
    assert_equal true, rows.first[:ok]
    args = rows.first[:args].is_a?(String) ? JSON.parse(rows.first[:args]) : rows.first[:args]
    assert_equal({"question" => "Q#{seq}", "disposition" => "accept"}, args,
                 "the args verbatim")
    # the one-writer law is intact: the registry holds exactly the
    # orchestrator's id and live_holder still answers it
    assert_equal [holder], Kquest::Engine::SessionSupervisor.registry.to_a
    assert_equal holder, sup.live_holder(@tenancy[:quest_id])[:id]
  end

  def test_a_reject_through_the_same_door_reuses_the_session_and_deletes_its_row
    plant_live_orchestrator
    seq = stage_row

    Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq}", disposition: "accept"}
    )
    row_id = entry("a staged rival question")[:id]
    # a second staged row to reject, under the now-open parent
    child_phase = conn[:phases].where(quest_id: @tenancy[:quest_id]).first
    conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], need: "the row to reject",
      uncertainty: 3, relevance: 3, state: "proposed", spawned_by_phase_id: child_phase[:id],
      parent_id: row_id, expansion_kind: "aspect", expansion_set_by: "model",
      expansion_reason: "a descent"
    )
    seq2 = Kquest::Queries::QuestionTree.new(conn: conn)
                                        .position(entry_id: entry("the row to reject")[:id])[:question_seq]

    outcome = Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq2}", disposition: "reject"}
    )

    assert outcome.fetch(:ok), outcome.fetch(:outcome)
    assert_nil entry("the row to reject"), "the rejected row is DELETED"
    sessions = operator_write_sessions
    assert_equal 1, sessions.size, "the door REUSED the open inert session"
    assert_equal 2, audits_of(sessions.first).size, "two audit rows, one session"
  end

  def test_after_the_sign_off_the_launch_gate_refuses_a_new_session
    plant_live_orchestrator
    seq = stage_row
    Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq}", disposition: "accept"}
    )

    Kquest::Ui::OperatorWrite.end_session!(conn, quest_id: @tenancy[:quest_id])

    error = assert_raises(Kquest::Engine::Error) do
      Kquest::Ui::OperatorWrite.open_session!(
        conn, user: user, quest: quest, purpose: "operator_write"
      )
    end
    assert_equal "WriteGuard", error.error_class
    assert_equal sup.write_guard_refusal(quest_id: @tenancy[:quest_id], session_id:
      Kquest::Engine::SessionSupervisor.registry.to_a.first, driver: "orchestrator"),
      error.message, "the frozen FM-16 text — the one-writer law intact for every other door"
  end

  # ── 2. every other write keeps both gates ────────────────────────────

  def test_the_one_off_doors_answer_the_writeguard_text_as_a_422
    sign_in_as_owner
    holder = plant_live_orchestrator
    frozen = sup.write_guard_refusal(quest_id: @tenancy[:quest_id], session_id: holder,
                                     driver: "orchestrator")

    doors = {
      "/quests/#{@tenancy[:quest_id]}/frontier/add" => {need: "a need", uncertainty: "4", relevance: "5"},
      "/quests/#{@tenancy[:quest_id]}/report/draft" => {section: "the section", body: "the body"},
      "/quests/#{@tenancy[:quest_id]}/report/bind" => {version: "v000"}
    }
    doors.each do |door, params|
      status, _, body = post(door, params: params)
      text = body.respond_to?(:join) ? body.join : body.to_s
      assert_equal 422, status, "#{door}: the WriteGuard text, never a raw 500 (R3)"
      assert_includes text, frozen, "#{door}: the frozen FM-16 words byte-equal"
      refute_includes text.downcase, "internal server error", "#{door}: no error page"
    end
    assert_empty operator_write_sessions, "no session minted behind a refused door"
    assert_empty conn[:tool_calls].where(quest_id: @tenancy[:quest_id]), "unaudited"
  end

  def test_the_two_briefing_doors_answer_their_own_no_session_line
    sign_in_as_owner
    plant_live_orchestrator
    ["/quests/#{@tenancy[:quest_id]}/briefing/edit",
     "/quests/#{@tenancy[:quest_id]}/briefing/dispose"].each do |door|
      status, _, body = post(door, params: {position: "1", disposition: "accept", title: "t"})
      text = body.respond_to?(:join) ? body.join : body.to_s
      assert_equal 422, status, door
      assert_includes text, "no open briefing session", "the landed first law, not re-cut"
    end
  end

  def test_write_keeps_both_gates_for_every_other_verb_with_a_live_holder
    plant_live_orchestrator
    seq = stage_row
    # the operator row is present but UNCLAIMED (inserted directly — never
    # open_session!): the orchestrator's is the one live row, deterministically
    phase = conn[:phases].where(quest_id: @tenancy[:quest_id]).first
    operator_session = conn[:sessions].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], phase_id: phase[:id],
      mode: "interactive", driver: "operator", model: "test-model", purpose: "briefing",
      transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl"
    )
    session = conn[:sessions].where(id: operator_session).first
    holder = Kquest::Engine::SessionSupervisor.registry.to_a.first
    frozen = sup.write_guard_refusal(quest_id: @tenancy[:quest_id], session_id: holder,
                                     driver: "orchestrator")

    %w[edit dispose propose frontier_add report_draft report_bind no-such-tool].each do |name|
      outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session, tool_name: name,
                                                 args: {question: "Q#{seq}", disposition: "accept"})
      refute outcome.fetch(:ok), "#{name}: the gate held"
      assert_equal "WriteGuard", outcome.fetch(:error_class), "#{name}: the guard's class"
      assert_equal frozen, outcome.fetch(:outcome), "#{name}: the frozen text"
    end
    assert_empty audits_of(session), "unaudited — nothing written"
    assert_equal "proposed", entry("a staged rival question")[:state], "the row unchanged"
  end

  def test_retire_through_the_arm_raises_before_any_session_is_minted
    plant_live_orchestrator
    stage_row
    before = operator_write_sessions.size

    error = assert_raises(ArgumentError) do
      Kquest::Ui::OperatorWrite.dispose_staged!(
        conn, user: user, quest: quest, args: {position: 1, disposition: "retire"}
      )
    end

    assert_includes error.message, "the briefing pen's"
    assert_equal before, operator_write_sessions.size, "no session minted"
  end

  # ── 3. the pen's own door mid-turn: the ONE early return ─────────────

  def open_briefing
    Kquest::Ui::OperatorWrite.open_session!(conn, user: user, quest: quest, purpose: "briefing")
  end

  def enqueue_and_consume(session_row, body: "go")
    seq = Kquest::Ui::OperatorWrite.enqueue_turn!(conn, session: session_row, body: body)
    row = conn[:briefing_turns].where(session_id: session_row.fetch(:id), seq: seq).first
    conn[:briefing_turns].where(id: row.fetch(:id), state: "enqueued")
                         .update(state: "consumed", consumed_at: Time.now)
    ledger_for(session_row).append_operator!(body: row.fetch(:body))
    row
  end

  def ledger_for(session_row)
    @ledgers ||= {}
    @ledgers[session_row.fetch(:id)] ||=
      Kquest::Engine::TranscriptLedger.new(conn: conn, session: session_row)
  end

  def page_kinds(session_row, cap: 10)
    Kquest::Ui::BriefingTranscript.for_session(conn, session_row, cap: cap)
                                  .fetch(:lines).map { |l| l[:kind] }
  end

  def test_the_pens_disposal_lands_mid_turn_and_everything_else_is_still_gated
    session = open_briefing
    enqueue_and_consume(session)
    seq = stage_row
    turns_before = conn[:briefing_turns].where(session_id: session.fetch(:id)).to_a.size

    # retire and restore are a chapter's lifecycle — still TURN-GUARD
    %w[retire restore].each do |disposition|
      outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session, tool_name: "dispose",
                                                 args: {position: 1, disposition: disposition})
      refute outcome.fetch(:ok), "#{disposition}: the gate held"
      assert_equal "TURN-GUARD", outcome.fetch(:error_class)
    end
    # every other verb is still gated mid-turn
    %w[propose edit].each do |name|
      outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session, tool_name: name,
                                                 args: {question: "q", title: "t",
                                                         disposition: "accept"})
      refute outcome.fetch(:ok), "#{name}: the gate held"
      assert_equal "TURN-GUARD", outcome.fetch(:error_class)
    end

    outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session, tool_name: "dispose",
                                               args: {question: "Q#{seq}", disposition: "accept"})

    assert outcome.fetch(:ok), outcome.fetch(:outcome)
    assert_equal "open", entry("a staged rival question")[:state]
    assert_equal 1, audits_of(session).size, "audited once"
    assert_equal ["operator"], page_kinds(session),
                 "the funnel writes NO transcript line — the audit row is the record"
    assert_equal turns_before, conn[:briefing_turns].where(session_id: session.fetch(:id)).to_a.size,
                 "briefing_turns unchanged"
  end

  # ── 4. the agent's in-flight turn is untouched; its next read sees the row ──

  def test_the_agents_turn_is_untouched_and_its_next_read_sees_the_accepted_row
    holder = plant_live_orchestrator
    agent = conn[:sessions].where(quest_id: @tenancy[:quest_id], driver: "orchestrator").first
    seq = stage_row
    agent_tool = lambda do |name, **args|
      Kquest::Tools.build(name, conn: conn, session: agent, ledger: nil,
                          config: Kquest::Tools.config(conn)).execute(**args)
    end

    # the agent's own descent: the OPEN-parent law refuses before the accept
    assert_raises(Kquest::Engine::Error) do
      agent_tool.call("frontier_add", need: "the agent's descent", parent: "Q#{seq}",
                      expansion: "aspect", uncertainty: 3, relevance: 3, reason: "the work")
    end
    assert_nil entry("the agent's descent"), "nothing landed under the staged row"

    # the operator disposes THROUGH the carve-out while the orchestrator lives
    outcome = Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq}", disposition: "accept"}
    )
    assert outcome.fetch(:ok), outcome.fetch(:outcome)

    # the agent's own path lands now (the row is open — the work)
    reply = agent_tool.call("frontier_add", need: "the agent's descent", parent: "Q#{seq}",
                            expansion: "aspect", uncertainty: 3, relevance: 3, reason: "the work")
    assert_includes reply, "frontier entry opened:"
    refute_nil entry("the agent's descent")

    # the agent's session is open, no operator turn exists, and NONE of the
    # disposal's audit rows ride the agent's session
    assert_equal holder, sup.live_holder(@tenancy[:quest_id])[:id]
    assert_empty conn[:briefing_turns].where(session_id: agent[:id])
    assert_empty audits_of(agent)
  end

  # ── 5. the tool is the law for the row's state ───────────────────────

  def test_accept_on_an_open_row_is_not_proposed_audited_ok_false
    plant_live_orchestrator
    seq = stage_row
    conn[:frontier_entries].where(quest_id: @tenancy[:quest_id], need: "a staged rival question")
                           .update(state: "open")

    outcome = Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq}", disposition: "accept"}
    )

    refute outcome.fetch(:ok)
    assert_equal "NOT-PROPOSED", outcome.fetch(:error_class)
    assert_equal "open", entry("a staged rival question")[:state], "the row unchanged"
    rows = audits_of(operator_write_sessions.first)
    assert_equal 1, rows.size
    assert_equal false, rows.first[:ok], "audited ok=false"
    assert_equal "NOT-PROPOSED", rows.first[:error_class]
  end

  def test_reject_of_a_parent_with_a_child_refuses_and_deletes_nothing
    plant_live_orchestrator
    seq = stage_row
    parent_id = entry("a staged rival question")[:id]
    phase = conn[:phases].where(quest_id: @tenancy[:quest_id]).first
    conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], need: "the child descent",
      uncertainty: 3, relevance: 3, state: "proposed", spawned_by_phase_id: phase[:id],
      parent_id: parent_id, expansion_kind: "aspect", expansion_set_by: "model",
      expansion_reason: "the work"
    )
    seq2 = Kquest::Queries::QuestionTree.new(conn: conn)
                                        .position(entry_id: entry("the child descent")[:id])[:question_seq]

    outcome = Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq}", disposition: "reject"}
    )

    refute outcome.fetch(:ok)
    assert_equal "PROPOSAL-REFERENCED", outcome.fetch(:error_class)
    refute_nil entry("a staged rival question"), "nothing deleted"
    refute_nil entry("the child descent")
  end

  # ── 6. the race: a reject that loses to a child landing under the row ──

  def test_the_lost_race_refuses_the_frozen_line_and_deletes_nothing
    plant_live_orchestrator
    seq = stage_row
    parent_id = entry("a staged rival question")[:id]
    phase = conn[:phases].where(quest_id: @tenancy[:quest_id]).first
    conn[:frontier_entries].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], need: "the racing child",
      uncertainty: 3, relevance: 3, state: "proposed", spawned_by_phase_id: phase[:id],
      parent_id: parent_id, expansion_kind: "rival", expansion_set_by: "model",
      expansion_reason: "landed between the read and the delete"
    )
    # the READ is stubbed to nil (the child landed between the read and the
    # delete) — the FK is the backstop, the frozen line the answer
    Kquest::Tools::Dispose.class_eval do
      alias_method :i59_original_question_references, :question_references
      define_method(:question_references) { |_question| nil }
    end

    outcome = Kquest::Ui::OperatorWrite.dispose_staged!(
      conn, user: user, quest: quest, args: {question: "Q#{seq}", disposition: "reject"}
    )

    refute outcome.fetch(:ok)
    assert_equal "PROPOSAL-REFERENCED", outcome.fetch(:error_class)
    assert_includes outcome.fetch(:outcome), "landed under it in the same instant"
    assert_includes outcome.fetch(:outcome), "fk_frontier_parent"
    refute_nil entry("a staged rival question"), "nothing deleted"
    refute_nil entry("the racing child")
  ensure
    Kquest::Tools::Dispose.class_eval do
      alias_method :question_references, :i59_original_question_references
      remove_method :i59_original_question_references
    end
  end

  # ── 7. the console's door, over HTTP ─────────────────────────────────

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def test_over_http_accept_redirects_to_the_console_and_the_row_is_open
    sign_in_as_owner
    plant_live_orchestrator
    seq = stage_row

    status, headers, = post("/quests/#{@tenancy[:quest_id]}/console/proposals/dispose",
                            params: {question: "Q#{seq}", disposition: "accept"})

    assert_equal 302, status
    assert_includes headers["location"].to_s, "/quests/#{@tenancy[:quest_id]}/console",
                    headers["location"].inspect
    assert_equal "open", entry("a staged rival question")[:state]
    session = operator_write_sessions.first
    refute_nil session
    assert_equal 1, audits_of(session).size
  end

  def test_over_http_retire_is_422_naming_the_pen
    sign_in_as_owner
    plant_live_orchestrator
    stage_row

    status, _, body = post("/quests/#{@tenancy[:quest_id]}/console/proposals/dispose",
                           params: {position: "1", disposition: "retire"})

    text = body.respond_to?(:join) ? body.join : body.to_s
    assert_equal 422, status
    assert_includes text, "retire and restore are the briefing pen's"
    assert_equal "proposed", entry("a staged rival question")[:state]
  end

  def test_over_http_an_unknown_alias_is_the_tools_own_422
    sign_in_as_owner
    plant_live_orchestrator
    stage_row

    status, _, body = post("/quests/#{@tenancy[:quest_id]}/console/proposals/dispose",
                           params: {question: "Q99", disposition: "accept"})

    text = body.respond_to?(:join) ? body.join : body.to_s
    assert_equal 422, status
    assert_includes text, "UNKNOWN-QUESTION", "the tool's line through the door"
  end

  def test_over_http_a_non_owner_is_404
    sign_in_as_owner
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    @other_user_id = other[:user_id]
    stage_row

    status, = post("/quests/#{other[:quest_id]}/console/proposals/dispose",
                   params: {question: "Q1", disposition: "accept"})
    assert_equal 404, status, "the owner gate precedes everything (404, never a leak)"
    assert_empty operator_write_sessions, "nothing minted behind a 404"
  end

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)
end

Minitest.after_run { puts "DISPOSAL_CARVE_OUT_OK" }
