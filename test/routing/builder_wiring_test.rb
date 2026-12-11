# frozen_string_literal: true

require_relative "../test_helper"
require "bigdecimal"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
# the landed reader the parity arm names (the REAL GuardValues — a class in
# phase_runner.rb with no Zeitwerk path of its own, so the file is REQUIRED
# the way the sibling rows-tests require it: test/db/section_loop_rows_test.rb:10,
# test/tools/report_bind_accepted_test.rb:7)
require_relative "../../lib/kquest/orchestrator/phase_runner"

# AC2 (the builder half — lane `state`): every inventory field proven from a
# planted fact through `Kquest::Routing::State.build` — each assertion names its
# field. The yield count through State.build under a reactor (count ≥ cells ÷ 128,
# both printed) and outside one (count 0, nothing raised — R2, K18/K35/K19); the
# builder holds ONE connection. Sentinel BUILDER_WIRING_OK fields=<n> prints from a
# fully green run only (Minitest.after_run).
class RoutingBuilderWiringTest < Minitest::Test
  RUN_RESULTS = []

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "BUILDER_WIRING_OK fields=#{Kquest::Routing::Identifiers::INVENTORY.size}"
      $stdout.flush
    end
  end

  # ── the field-by-field plant ─────────────────────────────────────────

  # Quest B: the full plant. Boundary phase = the quest's newest row, a
  # `remediate` round carrying every carrier in its result (resumes_kind,
  # section_review, section_loop, verification) — one row, every carrier the
  # builder reads. 12 completed descents carry the mass-decay and plateau
  # facts; 2 remediate rows behind the boundary give the streak.
  def plant_full_quest
    t = SectionLoopFixtures.quest(conn, theta: "depth", stop: "churn", web: 16)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    now = Time.now

    # the zeros' claims: 1 bare, 2/3/4 terminal (no evidence anywhere →
    # unreferenced counts all four), 3 restatement-derived, 4 synthesis-derived
    c1 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 1, text: "a bare claim")
    c2 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 2, text: "a terminal claim")
    c3 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 3, text: "a restated claim")
    c4 = PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id], seq: 4, text: "a synthesized claim")
    [c2, c3, c4].each do |cid|
      conn[:claims].where(id: cid).update(terminal_type: "primary-empirical", terminal_basis: "wiring")
    end
    conn[:claim_derivations].insert(user_id: t[:user_id], quest_id: t[:quest_id], claim_id: c3,
                                    parent_claim_id: c1, position: 1, kind: "restatement")
    conn[:claim_derivations].insert(user_id: t[:user_id], quest_id: t[:quest_id], claim_id: c4,
                                    parent_claim_id: c2, position: 1, kind: "synthesis")

    # the outline: four questions filed beside the active chapter (addresses
    # 1.1–1.4), three drafted, one accepted, one closed-and-undrafted
    q1 = SectionLoopFixtures.question(conn, t, at: now - 54)
    q2 = SectionLoopFixtures.question(conn, t, at: now - 53)
    q3 = SectionLoopFixtures.question(conn, t, at: now - 52)
    q4 = SectionLoopFixtures.question(conn, t, at: now - 51)
    SectionLoopFixtures.close!(conn, q4)
    d1 = SectionLoopFixtures.draft(conn, t, q1, deliverable: "drafted prose for 1.1")
    d2 = SectionLoopFixtures.draft(conn, t, q2, deliverable: "drafted prose for 1.2")
    @d1_id = d1[:id]
    SectionLoopFixtures.draft(conn, t, q3, deliverable: "accepted prose for 1.3", accepted: true)
    conn[:section_drafts].where(id: d2[:id]).update(revision: 2)
    defects_phase = SectionLoopFixtures.phase(conn, t, "verification",
                                              result: {"section_review" => {"section" => "1.2",
                                                                            "verdicts" => {"1.2" => "defects"},
                                                                            "verdict" => "defects"}},
                                              at: now - 200)
    conn[:section_defects].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                  section_draft_id: d2[:id], draft_revision: 2, kind: "prose",
                                  text: "the prose wanders", raised_by_phase_id: defects_phase[:id],
                                  raised_by: "model")
    # the level ledger: two consecutive report-level defects rounds
    2.times do |i|
      SectionLoopFixtures.phase(conn, t, "verification",
                                result: {"section_review" => {"level" => "report", "verdict" => "defects"}},
                                at: now - 190 + i)
    end

    # the descent ledger: peak 400, one 200, ten trailing 80s (cut 0.25 × peak
    # 400 = 100) — sustained, run 10, ratio 0.2; frontier_open flat at 50
    # (range 0 → flat); window size max(10, 12/2) = 10
    ([400, 200] + Array.new(10, 80)).each_with_index do |mass, i|
      at = now - 5_000 + (i * 10)
      conn[:phases].insert(user_id: t[:user_id], quest_id: t[:quest_id], kind: "descent",
                           round_no: i + 1, attempt_no: 1, state: "complete",
                           started_at: at, ended_at: at + 5, created_at: at,
                           frontier_open: 50, frontier_mass: mass)
    end
    SectionLoopFixtures.phase(conn, t, "frontier-build", at: now - 3_000)
    SectionLoopFixtures.phase(conn, t, "frontier-build", at: now - 2_900)
    SectionLoopFixtures.phase(conn, t, "descent-drain", at: now - 2_800)

    # the trailing remediate rows (behind the boundary) — the streak reads 3
    # (boundary + these two); they sit BETWEEN the boundary and every other
    # kind's newest row, so the trailing take_while sees three remediates
    SectionLoopFixtures.phase(conn, t, "remediate", at: now - 7)
    SectionLoopFixtures.phase(conn, t, "remediate", at: now - 6)

    # the agenda source (agenda_staged) — the questions' own sources are citable
    OrchestratorFixtures.mint_source(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                     snapshot: "agenda bytes".ljust(64, "."), role: "agenda")

    # the staged proposal (a proposed chapter) and an unbuilt ACTIVE chapter
    # (no signal of any kind → ChapterCoverage#unbuilt names it)
    conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 2,
                           title: "a proposed chapter", state: "proposed", source: "loop")
    conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 3,
                           title: "an unbuilt chapter", state: "active", source: "loop")

    # the boundary: the quest's newest phase, a remediate round carrying every carrier
    boundary = SectionLoopFixtures.phase(
      conn, t, "remediate",
      result: {
        "resumes_kind" => "decompose",
        "section_review" => {
          "section" => "1.2", "draft_row_id" => d2[:id], "draft_revision" => 1,
          "verdict" => "defects", "verdict_section" => nil, "level" => "report",
          "chapter" => nil, "return_to" => "settle", "entered_from_phase_id" => nil,
          "resumes_scope" => {"section" => "1.2"}
        },
        "section_loop" => {
          "detour" => true, "resume" => {"phase_id" => defects_phase[:id], "kind" => "settle"},
          "return_to" => "settle", "rule_id" => "SR-01",
          "returned_from" => {"phase_id" => defects_phase[:id]}
        },
        "verification" => {"clean" => true}
      },
      at: now - 5
    )
    conn[:phases].where(id: boundary[:id]).update(attempt_no: 2, started_at: now - 300)
    boundary = conn[:phases].where(id: boundary[:id]).first

    # the session and its measured context
    session_id = OrchestratorFixtures.open_operator_session(conn, user_id: t[:user_id],
                                                            quest_id: t[:quest_id],
                                                            purpose: "operator_write",
                                                            phase_id: boundary[:id])
    conn[:sessions].where(id: session_id).update(context_tokens_peak: 5_000)
    conn[:llm_providers].insert(name: "wiring-provider", base_url: "https://wiring.example.test",
                                api_key_ref: nil, model_id: "test-provider",
                                context_window: 10_000, max_tokens: 2_000, reasoning: false,
                                max_retries: 0)
    session = conn[:sessions].where(id: session_id).first

    # the budget ledgers: 2 ok web calls (+1 refused, +1 non-web), tokens, spend
    conn[:tool_calls].insert(user_id: t[:user_id], quest_id: t[:quest_id], session_id: session_id,
                             seq: 1, tool: "web_search", args: "{}", result: "{}", ok: true,
                             created_at: now - 100)
    conn[:tool_calls].insert(user_id: t[:user_id], quest_id: t[:quest_id], session_id: session_id,
                             seq: 2, tool: "web_fetch", args: "{}", result: "{}", ok: true,
                             created_at: now - 200)
    conn[:tool_calls].insert(user_id: t[:user_id], quest_id: t[:quest_id], session_id: session_id,
                             seq: 3, tool: "web_search", args: "{}", result: "{}", ok: false,
                             error_class: "wiring_refusal", created_at: now - 150)
    conn[:tool_calls].insert(user_id: t[:user_id], quest_id: t[:quest_id], session_id: session_id,
                             seq: 4, tool: "outline", args: "{}", result: "{}", ok: true,
                             created_at: now - 50)
    conn[:usage_events].insert(user_id: t[:user_id], quest_id: t[:quest_id], phase_id: boundary[:id],
                               session_id: session_id, kind: "llm", model: "test-model",
                               input_tokens: 1_500, output_tokens: 500, cost_usd: 0.25)
    conn[:usage_events].insert(user_id: t[:user_id], quest_id: t[:quest_id], phase_id: boundary[:id],
                               session_id: session_id, kind: "llm", model: "test-model",
                               input_tokens: 1_000, output_tokens: 0, cost_usd: 0.5)
    conn[:quest_lifecycle_events].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                         from_state: "active", to_state: "paused",
                                         actor: "operator", occurred_at: now - 500)
    {t: t, quest: conn[:quests].where(id: t[:quest_id]).first, phase: boundary, session: session}
  end

  def build_for(planted, watcher: nil, yielder: nil)
    Kquest::Routing::State.build(conn: conn, quest: planted[:quest], phase: planted[:phase],
                                 session_id: planted[:session] && planted[:session][:id],
                                 watcher: watcher, yielder: yielder)
  end

  # THE FIELD-BY-FIELD PROOF (AC2): every assertion names its field.
  def test_field_by_field_from_planted_facts
    planted = plant_full_quest
    state = build_for(planted)

    # the three zeros (the integrity sweep) — from the planted claims
    assert_equal 1, state.bare_claims, "bare_claims: the one bare claim"
    assert_equal 4, state.unreferenced, "unreferenced: four claims with no evidence"
    assert_equal 2, state.dual_arm_claims, "dual_arm_claims: two terminal claims with derivations"
    assert_equal 1, state.under_parented, "under_parented: the one synthesis derivation under cap"
    # the dials
    assert_equal "depth", state.quest_theta, "quest_theta: the quest column"
    assert_equal "churn", state.quest_stop, "quest_stop: the quest column"
    assert_equal true, state.agenda_staged, "agenda_staged: the planted agenda source"
    assert_equal "decompose", state.resumes_kind, "resumes_kind: the remediate boundary's result"
    assert_equal 3, state.v_remediate_streak, "v_remediate_streak: boundary + two trailing remediates"
    # the band queues — the fields read the ONE readers
    assert_equal Kquest::Queries::SettleQueue.new(conn: conn).count(quest_id: @quest_id),
                 state.v_settle_queue, "v_settle_queue: the settle queue reader's count"
    assert_equal Kquest::Queries::CorroborateQueue.new(conn: conn).count(quest_id: @quest_id),
                 state.v_corroborate_queue, "v_corroborate_queue: the corroborate queue reader's count"
    assert_equal Kquest::Queries::ExploreQueue.new(conn: conn).count(quest_id: @quest_id),
                 state.v_explore_queue, "v_explore_queue: the explore queue reader's count"
    assert_operator state.v_explore_queue, :>=, 3, "v_explore_queue: the three open filed questions"
    assert_equal Kquest::Queries::SurveyQueue.new(conn: conn).count(quest_id: @quest_id),
                 state.v_survey_queue, "v_survey_queue: the survey queue reader's count"
    assert_operator state.v_survey_queue, :>=, 3, "v_survey_queue: the never-worked open entries"
    # staged / remaining / unbuilt
    assert_equal Kquest::Queries::StagedProposals.new(conn: conn).count(quest_id: @quest_id),
                 state.v_staged_proposals, "v_staged_proposals: the staged reader's count"
    assert_operator state.v_staged_proposals, :>=, 1, "v_staged_proposals: the proposed chapter"
    snapshot = Kquest::Queries::StatusSnapshot.new(conn: conn)
                                              .status_fields(user_id: @user_id, quest_id: @quest_id)
    assert_equal snapshot[:decompose_remaining], state.v_decompose_remaining,
                 "v_decompose_remaining: the status snapshot's parity field"
    assert_operator state.v_decompose_remaining, :>=, 1,
                    "v_decompose_remaining: the planted unmined citable sources"
    assert_equal Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: @quest_id),
                 state.v_unbuilt_chapters, "v_unbuilt_chapters: the coverage reader's count"
    assert_operator state.v_unbuilt_chapters, :>=, 1, "v_unbuilt_chapters: the unbuilt chapter"
    # the frontier (v_frontier_open counts open entries; mass = uncertainty × relevance)
    assert_equal 3, state.v_frontier_open, "v_frontier_open: the three open entries"
    assert_equal 27, state.v_frontier_mass, "v_frontier_mass: 3 entries × (3 × 3)"
    # the budgets (the quest COLUMNS, L9) + the launch ledger
    assert_equal BigDecimal(16), state.quest_web_call_budget, "quest.web_call_budget: the column"
    assert_equal BigDecimal(1_000_000), state.quest_token_budget, "quest.token_budget: the column"
    assert_equal BigDecimal("1.0"), state.quest_spend_budget_usd, "quest.spend_budget_usd: the column"
    assert_equal conn[:phases].where(quest_id: @quest_id).count, state.phases_launched,
                 "phases_launched: every phases row counts"
    assert_equal 2, state.phase_attempts, "phase_attempts: the boundary's attempt_no"
    assert_equal 2, state.web_calls_used, "web_calls_used: two ok web calls (refused and non-web excluded)"
    assert_equal 3_000, state.tokens_used, "tokens_used: the usage rollup (1500+500+1000+0)"
    assert_equal BigDecimal("0.75"), state.spend_used_usd, "spend_used_usd: the cost rollup"
    assert_operator state.phase_elapsed_s, :>=, 295, "phase_elapsed_s: now − started_at (300)"
    assert_operator state.session_inactivity_s, :>=, 45,
                    "session_inactivity_s: the session's newest tool_call (planted at now − 50)"
    assert_in_delta 0.625, state.context_window_fraction, 0.0001,
                    "context_window_fraction: peak 5000 ÷ (10000 − 2000)"
    growth_window = nil
    watcher = Object.new
    def watcher.growth_for(_session_id, window)
      @window = window
      42.0
    end
    def watcher.last_window = @window
    watched = build_for(planted, watcher: watcher)
    assert_equal 42.0, watched.transcript_growth, "transcript_growth: the injected watcher"
    assert_equal watched.stall_window_s, watcher.last_window, "transcript_growth: the stall window arg"
    assert_operator state.operator_absent, :>=, 495, "operator_absent: the lifecycle event"
    assert_equal 1_200, state.stall_window_s, "stall_window_s: SR-18's seeded default"
    # the descent family
    assert_equal 2, state.frontier_build_rounds_used, "frontier_build_rounds_used: two build rounds"
    assert_equal 1, state.drain_rounds_used, "drain_rounds_used: one drain round"
    assert_equal true, state.mass_decay_sustained, "mass_decay_sustained: ten trailing 80s under the cut"
    assert_equal 10, state.mass_decay_run, "mass_decay_run: the trailing run at or below the cut"
    assert_in_delta 0.2, state.mass_decay_ratio.to_f, 0.0001,
                    "mass_decay_ratio: 80 ÷ peak 400"
    assert_equal 10, state.plateau_window_size, "plateau_window_size: max(10, 12 ÷ 2)"
    assert_equal 0, state.plateau_range, "plateau_range: flat 50s over the window"
    assert_equal true, state.plateau_flat, "plateau_flat: range 0 ≤ 2"
    assert_equal true, state.fb_eligible, "fb_eligible: mass 80 < floor 200, 2 rounds < max 3"
    # the config keys a guard names
    assert_equal BigDecimal(200), state.quest_max_phases, "quest.max_phases: SR-01's default"
    assert_equal 4, state.quest_remediate_max_rounds, "quest.remediate_max_rounds: the seeded line"
    assert_equal 3, state.descent_drain_rounds_max, "descent.drain_rounds_max: the seeded line"
    assert_equal BigDecimal(3), state.phase_retry_cap, "phase.retry_cap: SR-08's default"
    assert_equal BigDecimal(100), state.engine_slow_stall_bytes, "engine.slow_stall_bytes: SR-17's default"
    assert_equal BigDecimal(3_600), state.engine_unattended_pause_s, "engine.unattended_pause_s: SR-19"
    assert_equal Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT,
                 state.quest_section_review_max_rounds, "quest.section_review_max_rounds: the ruled cap"
    # the section loop (the carriers on the boundary remediate round)
    assert_equal 1, state.v_sections_to_draft, "v_sections_to_draft: the closed undrafted question"
    assert_equal true, state.section_review_scope, "section_review_scope: the boundary's scope"
    assert_equal "defects", state.section_review_verdict, "section_review_verdict: the carrier"
    assert_equal true, state.section_review_stale, "section_review_stale: the row moved to revision 2"
    assert_equal "report", state.section_review_level, "section_review_level: the carrier"
    assert_equal 1, state.v_section_defect_rounds, "v_section_defect_rounds: the planted defects verdict"
    assert_equal Kquest::Queries::SectionDrafts.new(conn: conn).call(quest_id: @quest_id, user_id: @user_id)
                                                 .dig(:totals, :to_review),
                 state.v_sections_to_review, "v_sections_to_review: the ONE reader's totals"
    assert_operator state.v_sections_to_review, :>=, 1, "v_sections_to_review: the undrafted-for-review"
    assert_equal 1, state.v_sections_to_revise, "v_sections_to_revise: the open defect on the current revision"
    assert_equal true, state.section_loop.detour, "section_loop.detour: the detour carrier"
    assert_equal 1, state.section_loop_detour, "section_loop_detour: the guard's 1 for a carried detour"
    assert_equal "settle", state.section_loop.resume_kind, "section_loop.resume_kind: the carrier"
    assert_equal "1.2", state.resumes_scope_section, "resumes_scope_section: the resume scope"
    assert_equal true, state.verification_clean, "verification_clean: the boundary's result"
    # the ladder and the terminus
    assert_equal 1, state.v_chapters_to_assemble, "v_chapters_to_assemble: the accepted question's chapter"
    assert_equal ["1"], state.chapters_to_assemble, "chapters_to_assemble: the owed chapter address"
    assert_equal 1, state.v_report_to_assemble, "v_report_to_assemble: accepted material, no accept round"
    assert_equal 2, state.v_level_defect_rounds, "v_level_defect_rounds: two consecutive report defects"
    assert_equal Kquest::Queries::StaleStanding.new(conn: conn).call(quest_id: @quest_id, standing: nil) ? 1 : 0,
                 state.v_stale_standing, "v_stale_standing: the ONE staleness reader"
    assert_equal 0, state.v_bound_version, "v_bound_version: no bound standing version yet"
    assert_equal false, state.citation_coverage, "citation_coverage: no standing version yet"
    # the ACT's picks (the landed ordered fallbacks)
    assert_equal "1.4", state.draftable_first.address, "draftable_first: the closed undrafted cell"
    assert_nil state.draftable_first.row_id, "draftable_first: no row yet"
    assert_equal "1.1", state.first_owed_review.address, "first_owed_review: the reviewed draft's cell"
    assert_equal @d1_id, state.first_owed_review.row_id, "first_owed_review: the row"
    assert_equal "1.2", state.first_owed_revise.address, "first_owed_revise: the defective draft's cell"
    assert_equal 2, state.first_owed_revise.revision, "first_owed_revise: the current revision"
    assert_equal :revise, state.return_pick, "return_pick: the revise fallback (under cap, not pending)"
    assert_equal "1.2", state.return_pick_section.address, "return_pick_section: the revise cell"
    assert_nil state.return_pick_level, "return_pick_level: nil on the revise arm"
    assert_nil state.return_pick_chapter, "return_pick_chapter: nil on the revise arm"
    # the stop-rule tuple (the sweep's inputs, in rule order)
    assert_equal 19, state.stop_rules.size, "stop_rules: 19 tuples"
    assert_equal %w[SR-01 SR-02 SR-03 SR-04 SR-05], state.stop_rules.first(5).map(&:rule_id),
                 "stop_rules: rule order"
    assert_equal state.phases_launched, state.stop_rules.first.value, "stop_rules: SR-01 reads its metric"
    assert_equal BigDecimal(200), state.stop_rules.first.threshold, "stop_rules: SR-01's threshold"
    assert_equal "hard", state.stop_rules[1].mode, "stop_rules: SR-02 hard (a budget line)"
    # the context
    assert_equal "phase_complete", state.event, "event: the boundary event"
    assert_equal "remediate", state.phase_kind, "phase_kind: the boundary's kind"
    assert_equal planted[:phase][:id], state.phase_id, "phase_id: the boundary's id"
    assert_equal 3, state.phase_round_no, "phase_round_no: the boundary's round (the third remediate)"
    assert_equal @quest_id, state.quest_id, "quest_id: the quest"
    assert_empty state.type_errors, "every field's class is its declared kind"
  end

  # ── the phase-less boundary (briefing-init) ──────────────────────────

  def test_the_briefing_init_build_carries_no_phase_facts
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    state = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first)
    assert_nil state.phase_kind, "phase_kind: nil without a boundary phase"
    assert_nil state.phase_id, "phase_id: nil without a boundary phase"
    assert_nil state.phase_round_no, "phase_round_no: nil without a boundary phase"
    assert_nil state.resumes_kind, "resumes_kind: nil without a boundary phase"
    assert_equal 0, state.phase_attempts, "phase_attempts: 0 without a boundary phase"
    assert_equal 0, state.phase_elapsed_s, "phase_elapsed_s: 0 without a boundary phase"
    assert_equal false, state.verification_clean, "verification_clean: false without a boundary phase"
    assert_equal false, state.section_review_scope, "section_review_scope: false without a scope"
    assert_nil state.section_review_verdict, "section_review_verdict: nil without a carrier"
    assert_equal false, state.section_review_stale, "section_review_stale: false without a scope"
    assert_equal false, state.section_loop.detour, "section_loop.detour: false without a carrier"
    assert_equal 0, state.section_loop_detour, "section_loop_detour: 0 without a detour"
    assert_nil state.resumes_scope_section, "resumes_scope_section: nil without a resume scope"
    assert_equal 0, state.v_remediate_streak, "v_remediate_streak: 0 with no phases"
    assert_equal 0, state.session_inactivity_s, "session_inactivity_s: 0 without a session"
    assert_nil state.transcript_growth, "transcript_growth: nil without a watcher"
    assert_nil state.context_window_fraction, "context_window_fraction: nil without a session"
    assert_equal "briefing-init", state.from_phase, "from_phase: the phase-less boundary"
    assert_equal false, state.agenda_staged, "agenda_staged: false with no agenda source"
  end

  # ── the boundary WITH no result (I67-R18 — the third arm) ────────────

  # The boundary phase PRESENT, its result ABSENT: the walker's shape (the
  # mint inserts no result). The landed reader answers FALSE there
  # (phase_runner.rb:2947's `return false unless text`); the builder must
  # answer the same — the field is a non-nilable boolean (identifiers.rb:79).
  def test_a_boundary_phase_that_carries_no_result_reads_verification_clean_false
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    # the boundary: the quest's newest phase, a remediate round the fixture
    # plants WITHOUT a result (result defaults nil → a NULL column)
    boundary = SectionLoopFixtures.phase(conn, t, "remediate", at: Time.now - 5)
    quest = conn[:quests].where(id: t[:quest_id]).first
    state = Kquest::Routing::State.build(conn: conn, quest: quest, phase: boundary)
    assert_equal false, state.verification_clean, "verification_clean: false with a boundary phase that carries no result"
    # the landed reader agrees on the SAME plant (the REAL GuardValues, the
    # sibling tests' construction — never a second reading that can drift)
    guard = Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest, phase: boundary,
                                                  config: {engine: {}, tools: {}, process: {}, stop_rules: []},
                                                  session_id: nil, watcher: nil)
    assert_equal false, guard.value("verification_clean"), "the landed reader: false on the same plant"
  end

  # ── the config precedence (the landed one) ───────────────────────────

  def test_config_precedence_is_the_landed_one
    t = OrchestratorFixtures.mint_tenancy(conn, process_config: {"quest.web_call_budget" => "3",
                                                                 "quest.remediate_max_rounds" => "6"})
    @user_id = t[:user_id]
    state = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first)
    assert_equal BigDecimal(3), state.quest_web_call_budget,
                 "quest.web_call_budget: the process override beats the column (16)"
    assert_equal 6, state.quest_remediate_max_rounds,
                 "quest.remediate_max_rounds: the process override beats the seeded line"
    assert_equal BigDecimal(1_200), state.stall_window_s, "stall_window_s: SR-18's default"

    # the column's 0 = OFF (SR-02): no threshold, no field value
    off = OrchestratorFixtures.mint_quest(conn, user_id: t[:user_id], web_call_budget: 0)
    state_off = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: off).first)
    assert_nil state_off.quest_web_call_budget, "quest.web_call_budget: 0 = OFF"
    assert_nil state_off.stop_rules.find { |r| r.rule_id == "SR-02" }.threshold,
               "stop_rules: SR-02 has no threshold when the column is 0"

    # the PROCESS override's 0 = OFF too — the landed arm is applied AFTER resolution
    # (phase_runner.rb:2623), to whichever source the value came from: an override of 0
    # on a budget line is NO CAP, never a zero cap that fires on the first token or cent
    override0 = OrchestratorFixtures.mint_quest(conn, user_id: t[:user_id],
                                                process_config: {"quest.web_call_budget" => 0,
                                                                 "quest.token_budget" => 0,
                                                                 "quest.spend_budget_usd" => 0})
    state_override0 = Kquest::Routing::State.build(conn: conn,
                                                   quest: conn[:quests].where(id: override0).first)
    assert_nil state_override0.quest_web_call_budget, "quest.web_call_budget: the process override's 0 = OFF"
    assert_nil state_override0.quest_token_budget, "quest.token_budget: the process override's 0 = OFF"
    assert_nil state_override0.quest_spend_budget_usd, "quest.spend_budget_usd: the process override's 0 = OFF"
    assert_nil state_override0.stop_rules.find { |r| r.rule_id == "SR-02" }.threshold,
               "stop_rules: SR-02 has no threshold when the override is 0"
    assert_nil state_override0.stop_rules.find { |r| r.rule_id == "SR-03" }.threshold,
               "stop_rules: SR-03 has no threshold when the override is 0"
    assert_nil state_override0.stop_rules.find { |r| r.rule_id == "SR-04" }.threshold,
               "stop_rules: SR-04 has no threshold when the override is 0"

    # the code fallbacks (GuardValues parity): the ruled caps survive an
    # unseeded config — the tool_config rows deleted, the caps still read
    conn[:tool_config].where(key: "quest.remediate_max_rounds").delete
    conn[:tool_config].where(key: "descent.drain_rounds_max").delete
    bare = OrchestratorFixtures.mint_quest(conn, user_id: t[:user_id])
    state_bare = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: bare).first)
    assert_equal 4, state_bare.quest_remediate_max_rounds,
                 "quest.remediate_max_rounds: the ruled cap 4 without any config line"
    assert_equal 3, state_bare.descent_drain_rounds_max,
                 "descent.drain_rounds_max: the ruled cap 3 without any config line"
  end

  # the malformed-carrier edge (the landed evaluator tolerates): a non-Hash
  # section_loop reads 0, as the landed reads it (phase_runner.rb:3249's
  # is_a?(Hash)) — State.build never raises on a carrier the mint never writes
  def test_a_malformed_section_loop_carrier_reads_as_the_landed_reads
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    odd = SectionLoopFixtures.phase(conn, t, "synthesis",
                                    result: {"section_loop" => ["not", "a", "hash"]})
    state = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first,
                                         phase: odd)
    assert_kind_of Kquest::Routing::State, state, "the build completes on a malformed carrier"
    assert_equal 0, state.value("section_loop_detour"),
                 "section_loop_detour: 0 on a non-Hash section_loop (the landed is_a?(Hash) guard)"
  end

  # ── the injected yielder (R2 — K18/K35/K19) ──────────────────────────

  def plant_outline_quest(cells:)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    spawner = SectionLoopFixtures.phase(conn, t, "decompose")
    base = Time.now - 10_000
    cells.times do |i|
      at = base + i
      cid = conn[:claims].insert(user_id: t[:user_id], quest_id: t[:quest_id], quest_seq: i + 1,
                                 text: "outline claim #{i + 1}",
                                 urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(
                                   Digest::SHA256.digest("#{t[:quest_id]}-#{i + 1}")
                                 )[0, 10],
                                 terminal_type: "primary-empirical", terminal_basis: "wiring")
      fid = conn[:frontier_entries].insert(
        user_id: t[:user_id], quest_id: t[:quest_id], claim_id: cid,
        need: "outline question ##{i + 1}", uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: spawner[:id], chapter_id: t[:chapter_id], chapter_set_by: "operator",
        opened_at: at
      )
      conn[:section_drafts].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                   section_question_id: fid, deliverable: "the section's deliverable",
                                   revision: 1)
    end
    conn[:quests].where(id: t[:quest_id]).first
  end

  def test_the_yield_count_under_a_reactor_and_outside_one
    cells = 128
    quest_row = plant_outline_quest(cells: cells)
    counter = 0
    counted = -> { counter += 1 }
    Async do |_task|
      Kquest::Routing::State.build(conn: conn, quest: quest_row, yielder: counted)
    end.wait
    puts "YIELD_UNDER_REACTOR cells=#{cells} count=#{counter} (every YIELD_STRIDE (128) outline " \
         "cells WALKED — the readers cap the outline at 200; the picks' final yield_if_due can add " \
         "one; cells ÷ 128 = #{cells / 128})"
    assert counter >= cells / 128,
           "the yield count under a reactor ≥ cells walked ÷ 128 (YIELD_STRIDE=128; walked == " \
           "planted under the OUTLINE_CAP of 200)"

    # the DEFAULT yielder under a reactor: the reactor-brokered instance yield
    # completes (K18 — Async::Task.current? is set, the default yields)
    under = nil
    Async do |_task|
      under = Kquest::Routing::State.build(conn: conn, quest: quest_row)
    end.wait
    assert_kind_of Kquest::Routing::State, under,
                   "the default yielder under a reactor completes (Async::Task.current.yield)"

    # outside a reactor: Async::Task.current? is unset (K35) — MEASURED, never a
    # literal: the default yielder IS invoked at each stride (the readers cap the
    # outline at ContractedOutline::OUTLINE_CAP = 200; the picks' final yield_if_due
    # can add one) and performs 0 reactor yields — the default is the no-op outside
    # a reactor, so the whole walk runs with nothing raised
    refute Async::Task.current?, "outside a reactor Async::Task.current? is unset"
    calls = 0
    reactor = 0
    measured = -> { calls += 1; reactor += 1 if Async::Task.current?; Kquest::Routing::Builder.default_yielder.call }
    outside = nil
    outside = Kquest::Routing::State.build(conn: conn, quest: quest_row, yielder: measured)
    refute Async::Task.current?, "outside a reactor Async::Task.current? is still unset after the build"
    assert_kind_of Kquest::Routing::State, outside, "outside a reactor the build completes"
    assert calls >= 1, "the default yielder IS invoked at each stride (measured, not a literal)"
    assert_equal 0, reactor, "0 reactor yields outside a reactor (the default is a no-op; nothing raised)"
    puts "YIELD_OUTSIDE_REACTOR default_yielder_calls=#{calls} reactor_yields=#{reactor} " \
         "(the default is the no-op outside a reactor; nothing raised)"
  end

  # ── ONE connection ───────────────────────────────────────────────────

  def test_the_builder_holds_one_connection
    source = File.read(File.expand_path("../../lib/kquest/routing/builder.rb", __dir__))
    refute_match(/Sequel\.connect/, source, "no second connection is opened")
    refute_match(/\bDB\[/, source, "no global database handle is read")
    refute_match(/\.database\b/, source, "no dataset's database is re-borrowed")
    assert_includes source, "def initialize(conn:", "the connection is the injected one"

    # and behaviorally: a build through a single delegating handle answers a State
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    reads = 0
    one = Class.new(SimpleDelegator) do
      define_method(:[]) do |*args|
        reads += 1
        super(*args)
      end
    end.new(conn)
    state = Kquest::Routing::State.build(conn: one, quest: conn[:quests].where(id: t[:quest_id]).first)
    assert_kind_of Kquest::Routing::State, state
    assert_operator reads, :>, 0, "every read went through the one injected handle"
  end

  # ── the bound/citation terminus arms ─────────────────────────────────

  def test_the_bound_version_and_citation_terminus_arms
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    synthesis = SectionLoopFixtures.phase(conn, t, "synthesis")
    session_id = OrchestratorFixtures.open_operator_session(conn, user_id: t[:user_id],
                                                            quest_id: t[:quest_id],
                                                            purpose: "operator_write",
                                                            phase_id: synthesis[:id])
    source = OrchestratorFixtures.mint_source(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                              snapshot: "bound bytes".ljust(64, "."))
    version_id = "report-#{Kquest::Pipeline::Base58.encode(Digest::SHA256.digest(t[:quest_id]))[0, 10]}"
    q1 = Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{t[:quest_id]}-q"))[0, 10]
    q2 = Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{t[:quest_id]}-r"))[0, 10]
    conn[:report_versions].insert(
      id: version_id, user_id: t[:user_id], quest_id: t[:quest_id], version_seq: 1,
      synthesis_phase_id: synthesis[:id], created_session_id: session_id, model: "test-provider",
      body_blob_key: "reports/quest-#{q1}/v001-report-#{q2}.md",
      body_sha256: Digest::SHA256.hexdigest("bound"),
      quest_fingerprint: Digest::SHA256.hexdigest("#{t[:quest_id]}-fingerprint"),
      standing: true, bound_at: Time.now, binding_pass: "wiring-pass"
    )
    conn[:report_citations].insert(user_id: t[:user_id], quest_id: t[:quest_id], ordinal: 1,
                                   report_version_id: version_id, source_id: source.fetch(:id),
                                   imported: false)
    state = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first)
    assert_equal 1, state.v_bound_version, "v_bound_version: the bound standing version"
    assert_equal true, state.citation_coverage,
                 "citation_coverage: the citation resolves to a staged source of the quest"

    conn[:report_citations].where(report_version_id: version_id).delete
    imported_source = OrchestratorFixtures.mint_source(conn, user_id: t[:user_id],
                                                       quest_id: t[:quest_id],
                                                       snapshot: "import bytes".ljust(64, "."))
    conn[:report_citations].insert(user_id: t[:user_id], quest_id: t[:quest_id], ordinal: 2,
                                   report_version_id: version_id, source_id: nil,
                                   imported: true, imported_source_id: imported_source.fetch(:id),
                                   import_source_quest_id: t[:quest_id])
    imported = Kquest::Routing::State.build(conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first)
    assert_equal true, imported.citation_coverage, "citation_coverage: an explicit import covers"
  end
end
