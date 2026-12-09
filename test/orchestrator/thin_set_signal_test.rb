# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"

# THE THIN-SET SIGNAL NEVER ACTS (I65 `ladder-assembly` §S2.8/AC13; L15 —
# signals, never silent halts; standing correction (37)): the boundary state
# carries `SIGNAL: %{n} sections draftable, budget at %{x} %` when sections
# stand unaccepted AND the greatest of the four budgets' spent fractions is
# >= 0.80 (a 0 budget is OFF), it is silent below the threshold, and the
# ROUTE IS IDENTICAL WITH AND WITHOUT IT — no transition row's guard reads a
# byte of it (the gate greps the TSV for `thin_set` and finds nothing).
class ThinSetSignalTest < Minitest::Test
  non_transactional! "the route test walks single-step boundaries; cleanup by user in teardown"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: StringIO.new
    )
    @user_ids = []
  end

  def teardown
    @user_ids.each { |uid| OrchestratorFixtures.cleanup(conn, user_id: uid) }
  end

  # A quest whose live outline promises TWO question sections, one drafted
  # (never accepted) — the thin set the signal names. `web_budget` sets the
  # web budget the fraction reads; `web_used` plants ok web_search calls.
  def mint_thin_quest(web_budget:, web_used:)
    t = OrchestratorFixtures.mint_tenancy(conn, web_call_budget: web_budget)
    user_id, quest_id = t.fetch(:user_id), t.fetch(:quest_id)
    @user_ids << user_id
    # the task-text rows are config data the cleanup sweep empties — the
    # finish-refusal rig's law; `instructions` (the prompt's public path)
    # needs the kind's row + the shared preamble
    conn[:tool_config].where(key: "phase_task_text.synthesis").delete
    conn[:tool_config].insert(key: "phase_task_text.synthesis",
                              text_value: "Write the report FROM THE GRAPH.",
                              provenance: "test-minted config data")
    OrchestratorFixtures.seed_preamble(conn)
    chapter = conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 1,
                                     title: "the thin chapter", state: "active", source: "thin")
    questions = 2.times.map do |i|
      conn[:frontier_entries].insert(
        user_id: user_id, quest_id: quest_id, need: "thin question #{i + 1}",
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: mint_synthesis(user_id, quest_id), chapter_id: chapter,
        chapter_set_by: "model", opened_at: Time.now - (50 - i)
      )
    end
    conn[:section_drafts].insert(user_id: user_id, quest_id: quest_id,
                                 section_question_id: questions.first,
                                 deliverable: "the drafted prose of 1.1.", revision: 1)
    if web_used.positive?
      session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                          phase_id: conn[:phases].where(quest_id: quest_id,
                                                                       kind: "synthesis")
                                                                  .order(Sequel.desc(:id)).first[:id],
                                          mode: "autonomous", driver: "orchestrator",
                                          model: "thin-model", started_at: Time.now - 5)
      web_used.times do |i|
        conn[:tool_calls].insert(user_id: user_id, quest_id: quest_id, session_id: session_id,
                                 seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                                 result: Sequel.lit("'{}'::jsonb"), ok: true)
      end
    end
    [user_id, quest_id, conn[:phases].where(quest_id: quest_id, kind: "synthesis")
                                 .order(Sequel.desc(:id)).first]
  end

  def mint_synthesis(user_id, quest_id)
    round = conn[:phases].where(quest_id: quest_id, kind: "synthesis").count + 1
    conn[:phases].insert(user_id: user_id, quest_id: quest_id, kind: "synthesis",
                         round_no: round, attempt_no: 1, state: "complete",
                         started_at: Time.now - 10, ended_at: Time.now - 5,
                         created_at: Time.now - 10)
  end

  def contract_for(user_id, quest_id, phase)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: quest_id).first, phase: phase,
      session: {id: nil, user_id: user_id, quest_id: quest_id, phase_id: phase[:id],
                model: "thin-model", driver: "orchestrator"},
      config: {process: {}}
    )
  end

  # The prompt's public path — the boundary state rides `instructions`.
  def prompt_for(user_id, quest_id, phase)
    contract_for(user_id, quest_id, phase).assemble_context(0).fetch(:instructions)
  end

  # ── AC13 (1): the line rides the boundary state at >= 80 % ──────────

  def test_the_signal_rides_the_boundary_state_at_eighty_percent
    user_id, quest_id, phase = mint_thin_quest(web_budget: 2, web_used: 2)

    prompt = prompt_for(user_id, quest_id, phase)

    # the ONE reader's own numbers: promised 2 (the live outline's two
    # question sections, no baseline), accepted 0, web spent 2 of 2 (100 %)
    assert_includes prompt, "SIGNAL: 2 sections draftable, budget at 100 %",
                    "the frozen line with the reader's n and x"
  end

  # ── AC13 (2): silent below the threshold ────────────────────────────

  def test_the_signal_is_silent_below_the_threshold
    # half the web budget (50 % < 80 %) — the state is present, the signal
    # is not; and with no spend at all the same holds
    user_id, quest_id, phase = mint_thin_quest(web_budget: 2, web_used: 1)
    prompt = prompt_for(user_id, quest_id, phase)
    assert_includes prompt, "MASS:", "the boundary state itself is present"
    refute_includes prompt, "SIGNAL:", "50 % is below the threshold — silent"

    user_id2, quest_id2, phase2 = mint_thin_quest(web_budget: 16, web_used: 0)
    refute_includes prompt_for(user_id2, quest_id2, phase2), "SIGNAL:",
                    "no spend is below the threshold — silent"
  end

  # ── AC13 (3): the signal changes NO route ───────────────────────────

  def test_the_signal_changes_no_route
    # two identical worlds; the second crosses the signal's threshold (100 %
    # of the web budget — never the SR-02 line, whose operator is `>`)
    quiet = mint_thin_quest(web_budget: 16, web_used: 0)
    loud = mint_thin_quest(web_budget: 2, web_used: 2)

    assert_includes prompt_for(loud[0], loud[1], loud[2]), "SIGNAL:",
                    "the loud world carries the signal (the worlds differ ONLY in it)"
    refute_includes prompt_for(quiet[0], quiet[1], quiet[2]), "SIGNAL:",
                    "the quiet world is silent"

    routes = [quiet, loud].map do |user_id, quest_id, phase|
      route = nil
      conn.transaction(savepoint: true) do
        quest = conn[:quests].where(id: quest_id).first
        config = @runner.send(:read_config, quest)
        read = @runner.send(:boundary_read, quest: quest, phase: phase, config: config,
                            event: "phase_complete", session_id: nil)
        verdict = @runner.evaluate_boundary(quest: quest, phase: phase, config: config,
                                            event: "phase_complete")
        newest = conn[:phases].where(quest_id: quest_id)
                              .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
        result_text = conn[:phases].where(id: newest[:id]).get(Sequel.lit("result::text"))
        route = [verdict, read[:matched_row]&.fetch(:phase_kind_exit), newest[:kind],
                 newest[:attempt_no],
                 result_text && JSON.parse(result_text)["section_review"]
                                  &.slice("section", "draft_revision")]
        raise Sequel::Rollback
      end
      route
    end

    assert_equal :entered, routes[0][0], "the quiet world's verdict"
    assert_equal routes[0], routes[1],
                 "the route is IDENTICAL with and without the signal — " \
                 "the next minted phase is the unsignalled one's (AC13)"
    assert_equal "section-review-enter", routes[1][1],
                 "both worlds take the landed entry row — the signal owns no row"
  end
end
