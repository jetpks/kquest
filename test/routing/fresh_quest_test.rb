# frozen_string_literal: true

# I68 `router-cutover` — AC8, THE FRESH QUEST through the REAL routing boundary
# (gate `fresh-quest`; the fresh-quest gate itself drops/recreates/prepares the lane
# database before running this file, so the file must work on a freshly prepared,
# tableless database — both retired routing tables GONE, only the code law remains —
# and must not depend on any prior plant; `non_transactional!` re-heals exactly that
# fresh-prepare state around every test). Two end-to-end runs: each fresh quest is driven through the
# REAL boundary (`evaluate_boundary` / `run_next`) and REAL attempts to its FIRST
# BOUND REPORT (the standing bound `report_versions` row) and the ledgered
# completion — the same shape the landed `test/orchestrator/
# section_loop_fresh_quest_test.rb` proves (its full trace: the briefing door, the
# agenda, the REAL attempt loop with the recorded-completion transport, the
# boundary firings between phases).
require "stringio"
require_relative "../test_helper"
require_relative "../support/tool_rig"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../support/section_loop_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"

class RoutingFreshQuestTest < Minitest::Test
  non_transactional! "a real attempt drives a real session; cleanup by user in teardown"
  include ToolRig
  F = SectionLoopFixtures

  RUN_RESULTS = []

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
    Kquest::Engine::SessionSupervisor.registry_clear
    @completions&.stop
  end

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "FRESH_QUEST_OK runs=2"
      $stdout.flush
    end
  end

  # ONE full fresh-quest run: the trace the landed fresh-quest rig proves, to the
  # FIRST BOUND REPORT and the ledgered completion.
  def fresh_run(n)
    mint
    conn[:phases].where(id: @session[:phase_id]).update(state: "complete", started_at: Time.now - 600,
                                                        ended_at: Time.now - 500)
    t = {user_id: @user_id, quest_id: @quest_id}
    t[:chapter_id] = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                            title: "the chapter title", state: "active", source: "loop")
    q1 = F.question(conn, t, state: "closed", at: Time.now - 60)   # 1.1 — draftable
    q2 = F.question(conn, t, state: "open", at: Time.now - 50)     # 1.2 — the next question
    @completions = MockCompletionsServer.new.start
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "loop-provider", base_url: @completions.url, api_key_ref: nil,
                                model_id: "loop-model", context_window: 8192, max_tokens: 512,
                                reasoning: false, max_retries: 0)
    OrchestratorFixtures.seed_preamble(conn)
    stderr = StringIO.new
    r = Kquest::Orchestrator::PhaseRunner.new(conn: conn, publisher: nil, stderr: stderr,
                                              supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn))
    run = -> { Sync { r.run_next(@quest_id) } }

    # the band boundary yields to the loop (row 4's shape): the FIRST mint
    bp = F.phase(conn, t, "settle", at: Time.now - 5)
    assert_equal :entered, F.boundary(conn, r, t, bp)
    # 1.2 closes inside the band's round: once 1.1 is accepted it is the NEXT
    # draftable section (AC4's law — the return drafts it before the band)
    conn[:frontier_entries].where(id: q2[:id])
        .update(state: "closed", closed_at: Time.now, closure_type: "internal")

    # ① the DRAFT round runs on its draft (no pre-planted accept)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "fq1", name: "report_draft",
                                      arguments: {section: "1.1", deliverable: "the fresh quest's prose for 1.1."}}]},
      {type: :text, content: "the section is drafted."}
    ])
    assert_equal :entered, run.call
    review = F.newest(conn, t)
    assert_equal ["verification", "pending"], [review[:kind], review[:state]], "① the review is minted"

    # ② the review ACCEPTS through the harness; the accept RETURNS to the band
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "fq2", name: "section_review",
                                      arguments: {section: "1.1", verdict: "accept"}}]},
      {type: :text, content: "the section is accepted."}
    ])
    assert_equal :entered, run.call
    dispatch = conn[:tool_calls].where(quest_id: @quest_id, tool: "section_review").order(:id).last
    assert dispatch, "the model's section_review call is dispatched"
    assert dispatch[:ok], "the dispatch is ok: true"
    assert_nil dispatch[:error_class], "error_class: nil"
    assert conn[:section_drafts].where(quest_id: @quest_id, section_question_id: q1[:id]).first[:accepted_at],
           "② the accept wrote accepted_at through the REAL tool"
    # ③ the return re-fires the band: 1.2 is the NEXT draftable section
    next_draft = F.newest(conn, t)
    c2 = F.carrier(conn, next_draft)
    assert_equal ["synthesis", "1.2", "settle"], [next_draft[:kind], c2["section"], c2["return_to"]],
                 "③ the return drafts the next draftable section (outline order)"

    # ④ the 1.2 draft round runs; its recheck accepts; the band's terminus
    #    (queue drained, nothing draftable) fires the UNSCOPED bind round
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "fq3", name: "report_draft",
                                      arguments: {section: "1.2", deliverable: "the fresh quest's prose for 1.2."}}]},
      {type: :text, content: "the second section is drafted."}
    ])
    assert_equal :entered, run.call
    review2 = F.newest(conn, t)
    assert_equal ["verification", "pending"], [review2[:kind], review2[:state]], "④ 1.2's review is minted"
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "fq4", name: "section_review",
                                      arguments: {section: "1.2", verdict: "accept"}}]},
      {type: :text, content: "the second section is accepted."}
    ])
    assert_equal :entered, run.call
    assert conn[:section_drafts].where(quest_id: @quest_id, section_question_id: q2[:id]).first[:accepted_at],
           "④ 1.2 accepted through the REAL tool"
    bind = F.newest(conn, t)
    assert_equal ["synthesis", "pending"], [bind[:kind], bind[:state]], "④ the terminus's bind round"
    assert_nil F.carrier(conn, bind)&.[]("section"), "④ the UNSCOPED round — the quest-level bind"

    # ⑤ the bind round binds the ACCEPTED set (both sections) through report_bind
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "fq5", name: "report_bind", arguments: {version: "draft"}}]},
      {type: :text, content: "the accepted set is bound."}
    ])
    assert_equal :entered, run.call
    assert_equal true, r.standing_bound_version?(quest_id: @quest_id), "⑤ a STANDING BOUND version"
    chapter_round = F.newest(conn, t)
    assert_equal ["verification", "pending"], [chapter_round[:kind], chapter_round[:state]],
                 "⑤ the ladder's entry: the chapter level assembles"
    assert_equal "chapter", F.carrier(conn, chapter_round)["level"], "⑤ the chapter level round"

    # ⑥ the chapter level accepts; chapter-next assembles the report level
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "fq6", name: "section_review",
                                      arguments: {level: "chapter", verdict: "accept"}}]},
      {type: :text, content: "the chapter level is accepted."}
    ])
    assert_equal :entered, run.call
    report_round = F.newest(conn, t)
    assert_equal ["verification", "report"], [report_round[:kind], F.carrier(conn, report_round)["level"]],
                 "⑥ the report level assembles (no second chapter owed)"

    # ⑦ the report level accepts; the clean closing audit finishes the quest
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "fq7", name: "section_review",
                                      arguments: {level: "report", verdict: "accept"}}]},
      {type: :text, content: "the report level is accepted."}
    ])
    verdict = run.call
    quest = conn[:quests].where(id: @quest_id).first
    assert_equal :quest_done, verdict, "⑦ the clean verification-terminal"
    assert_equal "complete", quest[:state], "⑦ the quest FINISHES — never reportless, never unaccepted"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id, standing: true).count,
                 "the version stands"
    assert_includes stderr.string, "SECTION_LOOP: settle boundary yields to section 1.1"

    phases = conn[:phases].where(quest_id: @quest_id).count
    puts "FRESH_QUEST runs=#{n} quest=#{quest.fetch(:handle)} phases=#{phases} report=bound"
  end

  def test_fresh_run_one_reaches_its_first_bound_report
    fresh_run(1)
  end

  def test_fresh_run_two_reaches_its_first_bound_report
    fresh_run(2)
  end
end
