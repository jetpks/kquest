# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/queries/explore_queue"
require_relative "../../lib/kquest/queries/survey_queue"

# The budget-terminated kinds' machine (quest restructure stage 2, I21
# `explore-survey` — AC5/AC6): the REAL PhaseRunner drives the live seeded
# `phase_transitions` — breadth enters `explore` and library enters `survey`
# on both entry paths (the no-phase path and the post-agenda hand-off — the
# table is complete for all four modes), each kind repeats while its queue
# owes, and the kind-specific BUDGET row wins its event BEFORE the wildcard
# (the reorder law): the quest completes `done (budget)` with the map's
# remaining counts on the lifecycle row — never `paused`, never the
# verification note, never a synthesis phase — while report mode's budget
# stop still routes to synthesis through the wildcard (zero-delta). The
# shared boundary contract (the zeros never halt a work kind), the prompt's
# order (preamble → THE QUESTION → the kind's queue), and the BUILD-ORDER law
# (I01 DR-34): a drained queue with the budget standing is the WORK
# INSTRUCTION — the boundary mints another round of the SAME kind (exit
# `explore-build` / `survey-build`), its `> 0` repeat row still wins when one
# entry is owed, its own `phase_cap → paused` row keeps the cap a horizon
# (the operator raises it on resume; the any-work-phase synthesis wildcard is
# never reached from these kinds), and the budget stays the only terminus
# (`done (budget)`). The corroborate_phase_test chassis:
# planted history is the sanctioned direct-insert pattern, phases carry
# explicit earlier created_at. All keyless.
class ExplorePhaseTest < Minitest::Test
  SNAPSHOT = "a staged snapshot for the explore/survey fixtures"

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @seq = 0
    fresh_runner
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end

  def read_config = @runner.send(:read_config, quest_row)

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase, config: read_config, event: event)
  end

  def preview(event: "phase_complete") = @runner.preview_boundary(quest_id: @quest_id, event: event)

  def guard_values(phase_id: nil)
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row,
                                          phase: phase_id && conn[:phases].where(id: phase_id).first,
                                          config: read_config, session_id: nil, watcher: nil)
  end

  def exit_label(dry)
    ordinal = dry.fetch(:transition).fetch(:ordinal)
    conn[:phase_transitions].where(ordinal: ordinal).first[:phase_kind_exit]
  end

  # ── the planted corpus ───────────────────────────────────────────────

  def plant(kind, round_no: nil, at: Time.now - 600, attempt_no: 1)
    @rounds ||= Hash.new(0)
    @rounds[kind] += 1 unless round_no
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                         round_no: round_no || @rounds[kind], attempt_no: attempt_no,
                         state: "complete", started_at: at, ended_at: at + 60, created_at: at)
  end

  def chapter(position: 1, title: "the chapter")
    existing = conn[:chapters].where(quest_id: @quest_id, position: position).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def claim(text: "a posed question's claim")
    seq = (@seq += 1)
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first[:id]
  end

  # An OPEN need posed by `spawner`, filed beside a chapter when `beside`.
  def plant_need(spawner:, beside: true, need: "a posed-but-untouched question", opened_at: nil)
    claim_id = claim
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
           need: "#{need} ##{claim_id[0, 8]}", uncertainty: 3, relevance: 3,
           state: "open", spawned_by_phase_id: spawner,
           chapter_id: beside ? chapter : nil,
           chapter_set_by: beside ? "operator" : nil}
    # Under the transactional default `now()` is transaction-START time, so
    # rows minted within one test tie — an explicit opened_at pins the
    # production order the prompt-ordering assertions read (I29 ruling).
    row[:opened_at] = opened_at if opened_at
    id = conn[:frontier_entries].insert(row)
    conn[:frontier_entries].where(id: id).first
  end

  def web_calls(n, phase_id)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    n.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                               seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
  end

  def stage_agenda
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "agenda bytes", role: "agenda", title: "the staged agenda")
  end

  def seed_prompt_rows
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
    OrchestratorFixtures.seed_preamble(conn)
  end

  def instructions_for(phase_id)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: read_config
    ).assemble_context(0).fetch(:instructions)
  end

  def lifecycle_notes = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(:occurred_at).select_map(:note)

  # ── (i) the entry edge, by mode — the no-phase path ──────────────────

  { "breadth" => "explore", "library" => "survey" }.each do |mode, kind|
    define_method("test_a_#{mode}_quest_enters_#{kind}_from_the_staged_agenda") do
      stage_agenda
      conn[:quests].where(id: @quest_id).update(mode: mode)
      fresh_runner

      dry = preview
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase)
      assert_equal "autonomy-handoff", exit_label(dry)

      verdict = @runner.run_next(@quest_id)

      assert_equal :entered, verdict
      minted = conn[:phases].where(quest_id: @quest_id).to_a
      assert_equal [kind], minted.map { |r| r.fetch(:kind) }, "the entry row briefing-init → #{kind} fires"
      assert_equal "pending", minted.first.fetch(:state)
      assert_equal 1, minted.first.fetch(:round_no)
      assert_equal mode, quest_row[:mode], "the mode is read exactly once, at the entry"
    end
  end

  def test_report_and_depth_still_enter_their_kinds_zero_delta
    stage_agenda
    { "report" => "settle", "depth" => "corroborate" }.each do |mode, kind|
      conn[:phases].where(quest_id: @quest_id).delete
      conn[:quests].where(id: @quest_id).update(mode: mode)
      fresh_runner
      assert_equal :entered, @runner.run_next(@quest_id), mode
      assert_equal [kind], conn[:phases].where(quest_id: @quest_id).select_map(:kind), mode
    end
  end

  # ── (ii) the post-agenda hand-off — the table is complete for every mode ──

  def test_a_completed_agenda_round_hands_every_mode_off_to_its_kind
    { "report" => "settle", "depth" => "corroborate", "breadth" => "explore", "library" => "survey" }.each do |mode, kind|
      conn[:phases].where(quest_id: @quest_id).delete
      conn[:quests].where(id: @quest_id).update(mode: mode)
      plant("decompose", at: Time.now - 600)
      fresh_runner

      dry = preview
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase), mode
      assert_equal "autonomy-handoff", exit_label(dry), "#{mode}: the hand-off row, never the legacy self-loop"

      verdict = @runner.run_next(@quest_id)

      assert_equal :entered, verdict, mode
      assert_equal kind, conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first[:kind],
                   "#{mode}: the ONE agenda round, then the kind"
      assert_equal 1, conn[:phases].where(quest_id: @quest_id, kind: "decompose").count,
                   "the legacy counter-exit never re-entered decompose"
    end
  end

  def test_the_hand_off_beats_the_counter_exit_even_while_sources_remain_unmined
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "unmined fixture text")
    conn[:quests].where(id: @quest_id).update(mode: "breadth")
    plant("decompose")
    fresh_runner
    assert_operator guard_values.value("v_decompose_remaining"), :>, 0, "the counter-exit's guard would hold"

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict
    assert_equal "explore", conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first[:kind],
                 "the hand-off row sits ABOVE the legacy rows — the agenda round is not repeated"
  end

  # ── (iii) the queues' guards and the repeat rows ──────────────────────

  def test_the_guard_variables_read_the_one_queue_reader
    spawner = plant("decompose")
    plant_need(spawner: spawner, beside: true)
    plant_need(spawner: spawner, beside: false)
    values = guard_values
    assert_equal 1, values.value("v_explore_queue")
    assert_equal 2, values.value("v_survey_queue")
    assert_equal Kquest::Queries::ExploreQueue.new(conn: conn).count(quest_id: @quest_id), values.value("v_explore_queue")
    assert_equal Kquest::Queries::SurveyQueue.new(conn: conn).count(quest_id: @quest_id), values.value("v_survey_queue")
  end

  { "explore" => "EXPLORE", "survey" => "SURVEY" }.each do |kind, label|
    define_method("test_#{kind}_repeats_while_its_queue_owes") do
      conn[:quests].where(id: @quest_id).update(mode: kind == "explore" ? "breadth" : "library")
      spawner = plant("decompose")
      plant_need(spawner: spawner, beside: true)
      phase_id = plant(kind, at: Time.now - 100)
      fresh_runner

      dry = preview
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase)
      assert_equal "#{label.downcase}-repeat", exit_label(dry)

      assert_equal :entered, boundary(phase_id)
      assert_equal 2, conn[:phases].where(quest_id: @quest_id, kind: kind).count
    end
  end

  # ── (iv) the budget exit: the specific row wins — done (budget) ───────

  { "explore" => "breadth", "survey" => "library" }.each do |kind, mode|
    define_method("test_#{kind}_budget_exhausted_completes_done_budget_never_paused") do
      conn[:quests].where(id: @quest_id).update(mode: mode, web_call_budget: 1)
      spawner = plant("decompose")
      plant_need(spawner: spawner, beside: true)
      plant_need(spawner: spawner, beside: false)
      plant(kind, round_no: 1, at: Time.now - 200)
      phase_id = plant(kind, round_no: 2, at: Time.now - 100)
      web_calls(2, phase_id)
      conn[:quests].where(id: @quest_id)
                   .update(process_config: Sequel.lit("?::jsonb", JSON.generate("modes" => { "quest.web_call_budget" => "hard" })))
      fresh_runner

      # the dry-run sees the kind-specific row first — never the wildcard
      dry = preview(event: "budget_exhausted")
      assert_equal "quest-done", dry.fetch(:transition).fetch(:to_phase)
      assert_equal "budget-done", exit_label(dry)

      verdict = boundary(phase_id, event: "budget_exhausted")

      assert_equal :quest_done, verdict
      assert_equal "complete", quest_row[:state]
      refute_nil conn[:phases].where(id: phase_id).first[:ended_at]
      refute_empty lifecycle_notes
      note = lifecycle_notes.last
      assert_match(/\Adone \(budget\) — SR-02 at phase 2 \(#{kind}\): the budget is the declared terminus/, note)
      assert_match(/open frontier entries=2, posed-but-untouched=1, never-worked=2 \(I01 DR-26\)\z/, note,
                   "the map's remaining counts — through the same GuardValues the guards read")
      assert lifecycle_notes.none? { |n| n.include?("paused") }, "NEVER paused"
      assert lifecycle_notes.none? { |n| n.include?("verification phase completed") },
                 "never the verification note — no verification ran"
      assert_empty conn[:phases].where(quest_id: @quest_id, kind: "synthesis"),
                   "the wildcard any-work-phase budget row did NOT fire — no synthesis phase"
      line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
      refute_nil line, "the SR-02 stop event is loud"
      assert_match(/route: budget-done/, line)
      result = conn[:phases].where(id: phase_id).first[:result]
      marker = (result.is_a?(String) ? JSON.parse(result) : result)["stop"]
      assert_equal "budget-done", marker["route"], "the stop marker on the boundary phase row"
      assert_equal "explore", marker["phase_kind"] if kind == "explore"
      assert_equal :not_active, @runner.run_next(@quest_id), "a complete quest has no next step"

      assert_includes event_types, "quest.stop", "the alert-class stop event published"
    end
  end

  def test_the_budget_exit_through_the_wildcard_is_untouched_for_report_mode
    # zero-delta: a settle phase's budget stop still routes to synthesis (the
    # wildcard, now evaluated from the bottom of the table) and completes nothing
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    plant("settle", round_no: 1, at: Time.now - 200)
    phase_id = plant("settle", round_no: 2, at: Time.now - 100)
    web_calls(2, phase_id)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("modes" => { "quest.web_call_budget" => "hard" })))
    fresh_runner

    assert_equal :entered, boundary(phase_id, event: "budget_exhausted")
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first
    assert_equal "active", quest_row[:state]
    assert_empty lifecycle_notes
  end

  # ── (v) the shared boundary contract ─────────────────────────────────

  { "explore" => "breadth", "survey" => "library" }.each do |kind, mode|
    define_method("test_a_#{kind}_phase_does_not_halt_on_the_three_zeros") do
      conn[:quests].where(id: @quest_id).update(mode: mode)
      claim(text: "a bare claim") # bare: no terminal, no derivation, no open entry
      plant("decompose", at: Time.now - 300)
      phase_id = plant(kind, at: Time.now - 100)
      fresh_runner

      dry = preview
      assert_equal 1, dry.fetch(:zeros).fetch(:bare_claims), "the zeros are COMPUTED and REPORTED"
      assert dry.fetch(:zeros_ok), "…and do not halt a work kind"
      # A drained queue is not a failure: the build row matches, so the
      # preview is GREEN (no failing check) and the boundary ROUTES — the
      # zeros were computed and reported, and never halted the round
      assert_nil dry.fetch(:failing), "the empty queue matches its build row — no failing check"
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase)
      assert_equal 0, guard_values.value("v_#{kind}_queue")
      assert_equal :entered, boundary(phase_id), "an empty queue with budget remaining is a build order (I01 DR-34)"
      assert_equal 2, conn[:phases].where(quest_id: @quest_id, kind: kind).count
    end
  end

  # ── (vi) the build order: queue drained, budget remaining ────────────

  { "explore" => "breadth", "survey" => "library" }.each do |kind, mode|
    define_method("test_an_empty_queue_with_budget_remaining_builds_the_queue_for_#{kind}") do
      conn[:quests].where(id: @quest_id).update(mode: mode)
      spawner = plant("decompose", at: Time.now - 300)
      entry = plant_need(spawner: spawner, beside: true)
      conn[:frontier_entries].where(id: entry[:id])
                            .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
      phase_id = plant(kind, at: Time.now - 100)
      fresh_runner
      assert_equal 0, guard_values.value("v_#{kind}_queue"), "every entry is closed — the queue is drained"

      dry = preview
      assert_nil dry.fetch(:failing), "a build is a ROUTE, not a stop — the preview is green"
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase)
      assert_equal "#{kind}-build", exit_label(dry)

      verdict = boundary(phase_id)

      assert_equal :entered, verdict
      assert_equal "active", quest_row[:state], "the quest keeps digging — it never pauses on a drained queue"
      rounds = conn[:phases].where(quest_id: @quest_id, kind: kind).order(:round_no).to_a
      assert_equal 2, rounds.size, "a NEW round of the SAME kind is minted (never a decompose round)"
      assert_equal [1, 2], rounds.map { |r| r.fetch(:round_no) }
      assert_equal %w[complete pending], rounds.map { |r| r.fetch(:state) }
      assert_empty conn[:phases].where(quest_id: @quest_id, kind: "synthesis"),
                   "the any-work-phase wildcard is not reached — a build is not a report"
      refute_match(/no transition row matched/, lifecycle_notes.join("\n"))
      result = conn[:phases].where(id: phase_id).first[:result]
      refute_includes result.to_s, "stop", "a build carries no stop marker on the boundary phase row"
      refute_includes event_types, "quest.stop", "a route publishes no stop event"
      refute_includes event_types, "assurance_alert", "a route publishes no alert"
    end
  end

  # The seeds' structure, both ways: each build row sits DIRECTLY BELOW its
  # `> 0` repeat row (the repeat still wins — first applicable row fires) and
  # ABOVE every any-* row (no wildcard can pre-empt it).
  def test_each_build_row_sits_directly_below_its_repeat_row_and_above_every_wildcard
    rows = conn[:phase_transitions].order(:ordinal).to_a
    first_wildcard = rows.index { |r| r[:from_phase].start_with?("any-") }
    refute_nil first_wildcard, "the table carries its any-* block"
    { "explore" => "v_explore_queue", "survey" => "v_survey_queue" }.each do |kind, queue|
      repeat = rows.index { |r| r[:from_phase] == kind && r[:event] == "phase_complete" && r[:guard] == "#{queue} > 0" }
      build = rows.index { |r| r[:from_phase] == kind && r[:event] == "phase_complete" && r[:guard] == "#{queue} = 0" }
      refute_nil repeat, "#{kind}: the > 0 repeat row"
      refute_nil build, "#{kind}: the = 0 build row"
      assert_equal repeat + 1, build, "#{kind}: the build row sits directly BELOW its repeat row"
      assert_equal kind, rows[build][:to_phase]
      assert_equal "#{kind}-build", rows[build][:phase_kind_exit]
      assert_equal "#{kind}-repeat", rows[repeat][:phase_kind_exit]
      assert_operator build, :<, first_wildcard, "#{kind}: the build row sits ABOVE every any-* row"
      assert_match(/design-law \(I01\/DR-34\)/, rows[build][:evidence])
    end
  end

  # ── (vii) the cap is a horizon for the two map-building kinds ────────

  { "explore" => "breadth", "survey" => "library" }.each do |kind, mode|
    define_method("test_the_phase_cap_pauses_for_a_#{kind}_phase_and_the_retry_row_still_fires") do
      conn[:quests].where(id: @quest_id).update(mode: mode)
      phase_id = plant(kind, at: Time.now - 100)
      conn[:quests].where(id: @quest_id)
                   .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.max_phases" => 1)))
      fresh_runner

      dry = preview(event: "phase_cap")
      assert_equal "paused", dry.fetch(:transition).fetch(:to_phase), "the kind's own cap row, not the wildcard"
      assert_equal "pause-and-present", exit_label(dry)

      assert_equal :paused, boundary(phase_id, event: "phase_cap")
      assert_equal "paused", quest_row[:state]
      assert_empty conn[:phases].where(quest_id: @quest_id, kind: "synthesis"),
                   "SR-01's any-work-phase phase_cap → synthesis wildcard is NOT reached"
      note = lifecycle_notes.last
      assert_match(/SR-01/, note, "the loud line names the rule")
      assert_match(/route: pause-and-present/, note, "the loud line carries the pause route")
      refute_match(/no transition row matched/, note)

      conn[:quests].where(id: @quest_id)
                   .update(process_config: Sequel.lit("?::jsonb", JSON.generate("phase.retry_cap" => 0)))
      fresh_runner
      assert_equal :paused, boundary(phase_id, event: "retry_cap_exhausted"),
                   "SR-08 (any-phase retry_cap_exhausted → paused) still routes"
    end
  end

  # ── (viii) the prompt: preamble → THE QUESTION → the kind's queue ────

  { "explore" => ["breadth", "what else could explain this?", "EXPLORE QUEUE"],
    "survey" => ["library", "what is here?", "SURVEY QUEUE"] }.each do |kind, (mode, question, label)|
    define_method("test_the_#{kind}_prompt_is_preamble_question_then_queue") do
      seed_prompt_rows
      conn[:quests].where(id: @quest_id).update(mode: mode)
      spawner = plant("decompose", at: Time.now - 300)
      # Staggered opened_at: under the transactional default now() is
      # transaction-START time — the two planted entries would tie and the
      # production order the queue line greps for would be arbitrary (I29).
      entry = plant_need(spawner: spawner, beside: true, opened_at: Time.now - 2)
      plant_need(spawner: spawner, beside: false, opened_at: Time.now - 1)
      phase_id = plant(kind, at: Time.now - 100)
      fresh_runner

      text = instructions_for(phase_id)

      preamble_at = text.index("TASK: THE SYSTEM (every work phase carries this preamble")
      question_at = text.index("THE QUESTION — #{question}")
      queue_at = text.index("#{label} (#{kind == 'explore' ? 1 : 2} owed, production order): K#{conn[:claims].where(id: entry[:claim_id]).first[:quest_seq]}")
      refute_nil preamble_at
      refute_nil question_at
      refute_nil queue_at
      assert_operator preamble_at, :<, question_at
      assert_operator question_at, :<, queue_at
      assert_includes text, "(filed beside a chapter)", "the listing names the chapter a filed entry sits beside"
      refute_includes text, "SETTLE QUEUE", "the breadth/library kinds list THEIR queue, never the settle queue"
      assert_includes text, "the boundary's three-zeros sweep does NOT halt this phase kind",
                      "the kind is TAUGHT its contract, never the refusal"
      assert_match(/#{label} \(\d+ owed, production order\): [^\n]*\(filed beside a chapter\)/, text)
    end
  end

  def test_the_queue_listings_cap_with_the_honest_overflow_and_say_none_when_empty
    seed_prompt_rows
    conn[:quests].where(id: @quest_id).update(mode: "library")
    cap = Kquest::Tools.config_value(Kquest::Tools.config(conn), "ui.listing_cap.frontier")
    spawner = plant("decompose", at: Time.now - 300)
    (cap + 2).times { plant_need(spawner: spawner, beside: false) }
    phase_id = plant("survey", at: Time.now - 100)
    fresh_runner
    text = instructions_for(phase_id)
    assert_includes text, "SURVEY QUEUE (#{cap + 2} owed, production order):"
    assert_includes text, "(+2 more)"

    conn[:phases].where(quest_id: @quest_id, kind: "survey").delete
    conn[:frontier_entries].where(quest_id: @quest_id).update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    empty_id = plant("survey", at: Time.now - 50)
    fresh_runner
    assert_includes instructions_for(empty_id), "SURVEY QUEUE (0 owed, production order): none owed"
  end

  # ── (ix) the codebook states the build-the-queue law ─────────────────

  RETRACTED = ["does not build the queue",
               "never re-pose a closed need, never generate questions",
               "the phase ends and the quest pauses for the operator"].freeze

  def test_the_two_task_texts_state_the_build_the_queue_law_and_not_the_retracted_sentence
    seed_prompt_rows
    wanted = {
      "explore" => ["`none owed` is not a stop: the breadth question is never fully discharged (K170)",
                    "then work the queue you built", "The phase cap is not a terminus either"],
      "survey" => ["`none owed` is not a stop: the library question is asked of a map that is never complete",
                   "then work the queue you built", "The phase cap is not a terminus either"]
    }
    wanted.each do |kind, clauses|
      body = PHASE_TASK_TEXTS.fetch("phase_task_text.#{kind}").fetch(1)
      clauses.each { |c| assert_includes body, c, "#{kind}: the build-the-queue clause" }
      RETRACTED.each do |c|
        refute_includes body, c, "#{kind}: the retracted clause survives in the task BODY"
      end
    end

    { "explore" => ["breadth", "EXPLORE"], "survey" => ["library", "SURVEY"] }.each do |kind, (mode, label)|
      conn[:phases].where(quest_id: @quest_id).delete
      conn[:frontier_entries].where(quest_id: @quest_id).delete
      conn[:quests].where(id: @quest_id).update(mode: mode)
      plant("decompose", at: Time.now - 300)
      phase_id = plant(kind, at: Time.now - 100)
      fresh_runner

      text = instructions_for(phase_id)
      assert_includes text, "#{label} QUEUE (0 owed, production order): none owed"
      assert_includes text, wanted.fetch(kind).first, "#{kind}: the assembled prompt carries the law"
      RETRACTED.each { |c| refute_includes text, c, "#{kind}: the assembled prompt carries a retracted clause" }
    end
  end

  # ── (x) the re-open table is complete ────────────────────────────────

  def test_every_mode_reopens_onto_its_kind
    assert_equal "explore", Kquest::Ui::OperatorWrite.reopen_kind_for("breadth")
    assert_equal "survey", Kquest::Ui::OperatorWrite.reopen_kind_for("library")
    assert_equal %w[report depth breadth library].sort, Kquest::Ui::OperatorWrite::REOPEN_KIND_BY_MODE.keys.sort
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for("no-such-mode")
  end

  def event_types
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h["type"] }
    end
  end
end
