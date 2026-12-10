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

# THE BREADTH BAND AND THE TERMINUS AXIS (I47 `theta-replaces-mode`; BRIEF §6
# L5/L6/L14, §4.2) — the REAL PhaseRunner drives the live seeded
# `phase_transitions`: a quest enters the band its θ selects at the briefing
# hand-off and at the post-agenda hand-off (`balanced → settle`, `depth →
# corroborate`, `breadth → explore`), each band repeats while its queue owes,
# and the DRAINED boundary reads the terminus axis — `stop = scope-complete`
# ends the work at the report every quest owes (`queue-drained-exit →
# synthesis`), `stop = churn` promotes from the map while the map is
# non-empty (`map-promote → survey`) and an empty map is churn's honest end.
# The base's build-order rows (`explore-build` / `survey-build`) and its
# `budget-done` rows are GONE: a budget crossing in any work kind routes to
# synthesis through the any-work-phase row, so no crossing can produce a
# reportless quest (BRIEF §6 L14) — `quest-done` is reachable only through a
# clean verification. The build's loop is θ-FREE (BRIEF §6 L3): an unmined
# source or an unbuilt chapter repeats `decompose` for EVERY θ, which is the
# measured failure this iteration fixes. The corroborate_phase_test chassis:
# planted history is the sanctioned direct-insert pattern, phases carry
# explicit earlier created_at. All keyless.
class ExplorePhaseTest < Minitest::Test
  SNAPSHOT = "a staged snapshot for the explore/survey fixtures"

  # The band each θ selects (BRIEF §6 L5; the ONE table:
  # Kquest::Queries::Theta::BAND) and the terminus axis that rides beside it.
  BANDS = {"balanced" => "settle", "depth" => "corroborate", "breadth" => "explore"}.freeze
  # The breadth band entered with churn — the map band (survey) promotes from
  # the map, never from an entry row.
  CHURN = {"depth" => "depth", "balanced" => "balanced", "breadth" => "breadth"}.freeze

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


  # THE ENTRY EDGE AT ITS OWN SEAM (I51 `briefing-pen`, fence extension F-4).
  # These rigs prove the `briefing-init → band` transition ROW, and since I51
  # the RELEASE belongs to Finalize: `run_next` returns `:awaiting_briefing`
  # until a briefing is accepted (AC4.3). A finalized quest always owns a phase
  # (`open_session!` mints the binding decompose r1; `sessions.phase_id` is NOT
  # NULL with `fk_sessions_phase` and no production path deletes a phase), so the
  # `phase.nil?` branch is unreachable THROUGH `run_next` — the row is therefore
  # evaluated through the SAME reader `run_next` calls (`evaluate_transition`,
  # never a copy of the rule), and the release path is proved in
  # `briefing_purpose_test.rb` and `finalize_terminus_test.rb`.
  def enter_from_briefing_init
    @runner.send(:evaluate_transition, quest: quest_row, phase: nil,
                                       event: "phase_complete", from_phase: "briefing-init")
  end

  def preview(event: "phase_complete") = @runner.preview_boundary(quest_id: @quest_id, event: event)

  def guard_values(phase_id: nil)
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row,
                                          phase: phase_id && conn[:phases].where(id: phase_id).first,
                                          config: read_config, session_id: nil, watcher: nil)
  end

  def exit_label(dry) = transition_row(dry)[:phase_kind_exit]

  def guard_of(dry) = transition_row(dry)[:guard]

  def transition_row(dry) = conn[:phase_transitions].where(ordinal: dry.fetch(:transition).fetch(:ordinal)).first

  # The boundary phase row's stop marker, {} when the row is silent (a route).
  def transition_marker(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    text ? JSON.parse(text)["stop"] || {} : {}
  end

  def minted(kind) = conn[:phases].where(quest_id: @quest_id, kind: kind).count

  # The dial is written where the operator writes it (the column), and the
  # runner is rebuilt so its live re-read sees it.
  def dial(theta: "balanced", stop: "scope-complete")
    conn[:quests].where(id: @quest_id).update(theta: theta, stop: stop)
    fresh_runner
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
  # I57: the claim is ANCHORED and TYPED-TERMINAL — `decompose` is not
  # zeros-exempt, so a planted question must read zeros-clean at any
  # decompose boundary (anchoring clears `unreferenced`; the typed terminal
  # keeps `bare` false when the entry later closes). The queue readers read
  # neither, so every queue count is unchanged.
  def plant_need(spawner:, beside: true, need: "a posed-but-untouched question", opened_at: nil)
    claim_id = claim
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
           # The discriminator is the id's TAIL: a uuidv7's LEADING hex is the
           # mint's unix millisecond (I52 `report-identity` migration 39), so a
           # prefix is not unique under same-millisecond minting and two needs
           # minted together would collide on `uq_frontier_need (quest_id, need)`.
           # The tail is the discriminating half.
           need: "#{need} ##{claim_id[-8..]}", uncertainty: 3, relevance: 3,
           state: "open", spawned_by_phase_id: spawner,
           chapter_id: beside ? chapter : nil,
           chapter_set_by: beside ? "operator" : nil}
    # Under the transactional default `now()` is transaction-START time, so
    # rows minted within one test tie — an explicit opened_at pins the
    # production order the prompt-ordering assertions read (I29 ruling).
    row[:opened_at] = opened_at if opened_at
    id = conn[:frontier_entries].insert(row)
    snapshot = "an anchored need's source".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source[:id], reading: "a reading",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: claim_id, position: 1)
    conn[:claims].where(id: claim_id).update(terminal_type: "primary-empirical",
                                             terminal_basis: "fixture")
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

  # ── (i) the entry edge: the band the resolved θ selects ──────────────

  BANDS.each do |theta, kind|
    define_method("test_a_#{theta}_quest_enters_#{kind}_from_the_staged_agenda") do
      stage_agenda
      dial(theta: theta)

      dry = preview
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase)
      assert_equal "autonomy-handoff", exit_label(dry)
      assert_match(/quest_theta = #{theta}/, guard_of(dry),
                   "the entry row reads the resolved θ — never a mode")

      verdict = enter_from_briefing_init

      assert_equal :entered, verdict
      minted = conn[:phases].where(quest_id: @quest_id).to_a
      assert_equal [kind], minted.map { |r| r.fetch(:kind) }, "the entry row briefing-init → #{kind} fires"
      assert_equal "pending", minted.first.fetch(:state)
      assert_equal 1, minted.first.fetch(:round_no)
      assert_equal theta, quest_row[:theta], "the dial is the quest's own value, unchanged by the round"
    end
  end

  # ── (ii) the post-agenda hand-off — the table is complete for every θ ──

  def test_a_completed_agenda_round_hands_every_theta_off_to_its_band
    BANDS.each do |theta, kind|
      conn[:frontier_entries].where(quest_id: @quest_id).delete
      conn[:evidence_edges].where(quest_id: @quest_id).delete
      conn[:evidence].where(quest_id: @quest_id).delete
      conn[:quest_sources].where(quest_id: @quest_id).delete
      conn[:sources].where(user_id: @user_id).delete
      conn[:claims].where(quest_id: @quest_id).delete
      conn[:phases].where(quest_id: @quest_id).delete
      dial(theta: theta)
      spawner = plant("decompose", at: Time.now - 600)
      # I57: the hand-off carries `v_<band>_queue > 0` — the band is entered
      # only when it OWES work, so the plant files one owed question (whose
      # claim reads zeros-clean at the decompose boundary)
      plant_need(spawner: spawner, beside: true)

      dry = preview
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase), theta
      assert_equal "autonomy-handoff", exit_label(dry), "#{theta}: the hand-off row, never the legacy self-loop"

      verdict = @runner.run_next(@quest_id)

      assert_equal :entered, verdict, theta
      assert_equal kind, conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first[:kind],
                   "#{theta}: the ONE agenda round, then the band"
      assert_equal 1, conn[:phases].where(quest_id: @quest_id, kind: "decompose").count,
                   "the legacy counter-exit never re-entered decompose"
    end
  end

  # I57: nothing owed anywhere and nothing to build — the decompose boundary
  # reaches the TERMINI (I56's form), never an empty band round: under
  # scope-complete the drained route enters synthesis (queue-drained-exit,
  # no marker — a route, not a stop); under churn with the map empty it ends
  # at synthesis carrying the blind-spot marker.
  def test_a_completed_agenda_round_with_nothing_owed_reaches_the_decompose_terminus
    %w[scope-complete churn].each do |stop|
      conn[:phases].where(quest_id: @quest_id).delete
      conn[:quests].where(id: @quest_id).update(theta: "balanced", stop: stop)
      fresh_runner
      spawner = plant("decompose", at: Time.now - 600)

      dry = preview
      assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase),
                   "#{stop}: nothing owed, nothing to build → the report"
      assert_equal stop == "scope-complete" ? "queue-drained-exit" : "map-empty-exit",
                   exit_label(dry), "#{stop}: the terminus row"
      assert_equal :entered, @runner.evaluate_boundary(
        quest: quest_row, phase: conn[:phases].where(id: spawner).first,
        config: read_config, event: "phase_complete"
      )
      assert_equal 1, minted("synthesis"), "#{stop}: the report round is minted, never a band round"
      if stop == "churn"
        assert_equal "map-empty-exit", transition_marker(spawner).fetch("rule_id"),
                     "#{stop}: churn's honest terminus carries the blind-spot marker"
      else
        assert_empty transition_marker(spawner), "#{stop}: the drained route is a route, NOT a stop"
      end
      assert_equal "active", quest_row[:state]
    end
  end

  # BRIEF §6 L3 + AC4: the build's loop is θ-FREE. The base's mode conjuncts
  # here (report/depth only) are why the two live library quests left 11 of 16
  # chapters dark — so an unmined source repeats the build for EVERY θ.
  def test_the_build_loops_on_an_unmined_source_for_every_theta
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "unmined fixture text")
    BANDS.each_key do |theta|
      conn[:phases].where(quest_id: @quest_id).delete
      @rounds = Hash.new(0)
      dial(theta: theta)
      plant("decompose")
      assert_operator guard_values.value("v_decompose_remaining"), :>, 0, "the counter-exit's guard holds"

      dry = preview
      assert_equal "decompose", dry.fetch(:transition).fetch(:to_phase), "#{theta}: the build loops"
      assert_equal "counter-exit", exit_label(dry)

      assert_equal :entered, @runner.run_next(@quest_id), theta
      assert_equal "decompose", conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first[:kind],
                   "#{theta}: no θ exempts a quest from the skeleton's build"
    end
  end

  def test_the_build_loops_on_an_unbuilt_chapter_for_every_theta
    chapter(position: 1)
    BANDS.each_key do |theta|
      conn[:phases].where(quest_id: @quest_id).delete
      @rounds = Hash.new(0)
      dial(theta: theta)
      plant("decompose")

      dry = preview
      assert_equal "decompose", dry.fetch(:transition).fetch(:to_phase), "#{theta}: the coverage loop"
      assert_equal "counter-exit", exit_label(dry)
    end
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
      dial(theta: "breadth", stop: kind == "explore" ? "scope-complete" : "churn")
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

  # ── (iv) the terminus axis: a budget crossing never completes reportless ──

  { "explore" => ["breadth", "scope-complete"], "survey" => ["breadth", "churn"] }.each do |kind, (theta, stop)|
    define_method("test_a_#{kind}_budget_crossing_routes_to_synthesis_never_done") do
      dial(theta: theta, stop: stop)
      conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
      spawner = plant("decompose")
      plant_need(spawner: spawner, beside: true)
      plant_need(spawner: spawner, beside: false)
      plant(kind, round_no: 1, at: Time.now - 200)
      phase_id = plant(kind, round_no: 2, at: Time.now - 100)
      web_calls(2, phase_id)
      conn[:quests].where(id: @quest_id)
                   .update(process_config: Sequel.lit("?::jsonb", JSON.generate("modes" => { "quest.web_call_budget" => "hard" })))
      fresh_runner

      # no kind-specific budget row survives — the any-work-phase row routes
      dry = preview(event: "budget_exhausted")
      assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase)
      assert_equal "route-to-synthesis", exit_label(dry)

      verdict = boundary(phase_id, event: "budget_exhausted")

      assert_equal :entered, verdict
      refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
                 "the crossing routes to the report every quest owes"
      assert_equal "active", quest_row[:state], "never complete — `done (budget)` is retired"
      line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
      refute_nil line, "the SR-02 stop event is loud"
      assert_match(/route: route-to-synthesis/, line)
      marker = stop_marker(phase_id)
      assert_equal "route-to-synthesis", marker["route"], "the stop marker on the boundary phase row"
    end
  end

  def test_no_transition_row_routes_a_budget_crossing_to_quest_done
    rows = conn[:phase_transitions].where(event: "budget_exhausted").to_a
    assert rows.none? { |r| r[:to_phase] == "quest-done" },
           "the budget is never a terminus (BRIEF §6 L14; AC7)"
    assert_equal 1, conn[:phase_transitions].where(to_phase: "quest-done").count
    done = conn[:phase_transitions].where(to_phase: "quest-done").first
    assert_equal ["verification", "verification-terminal"],
                 [done[:from_phase], done[:phase_kind_exit]],
                 "quest-done is reachable only through a clean verification"
  end

  # ── (v) the drained boundary: stop decides, never the frontier's shape ──

  # I66 continuous-acceptance (R0): a CLOSED question with no deliverable is a
  # DRAFTABLE section — the loop yields BEFORE the termini. The terminus law
  # this file proves reads the section AFTER its loop: the draft row exists, so
  # nothing is draftable and the drained band's own rows fire.
  def draft_the_sections!
    q = conn[:frontier_entries].where(quest_id: @quest_id, state: "closed")
                               .where(chapter_id: chapter).order(:id).to_a
    q.each do |row|
      conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                   section_question_id: row[:id],
                                   deliverable: "the drafted prose of the section.",
                                   revision: 1)
    end
  end

  def test_a_drained_breadth_band_under_scope_complete_ends_the_work
    dial(theta: "breadth", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    entry = plant_need(spawner: spawner, beside: true)
    conn[:frontier_entries].where(id: entry[:id])
                          .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    draft_the_sections!
    phase_id = plant("explore", at: Time.now - 100)
    fresh_runner
    assert_equal 0, guard_values.value("v_explore_queue"), "the band's queue is drained"

    dry = preview
    assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "queue-drained-exit", exit_label(dry)

    assert_equal :entered, boundary(phase_id)
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first
    assert_equal "active", quest_row[:state]
  end

  def test_a_drained_band_under_churn_promotes_from_the_map
    dial(theta: "breadth", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    entry = plant_need(spawner: spawner, beside: true)
    plant_need(spawner: spawner, beside: false, opened_at: Time.now - 5)
    conn[:frontier_entries].where(id: entry[:id])
                          .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    draft_the_sections!
    phase_id = plant("explore", at: Time.now - 100)
    fresh_runner
    assert_equal 0, guard_values.value("v_explore_queue"), "the band's queue is drained"
    assert_operator guard_values.value("v_survey_queue"), :>, 0, "the map is not"

    dry = preview
    assert_equal "survey", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "map-promote", exit_label(dry)

    assert_equal :entered, boundary(phase_id)
    assert_equal "survey", conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first[:kind],
                 "the map band is entered by promotion, never by an entry row"
    assert_equal "active", quest_row[:state], "churn keeps digging"
    refute_includes event_types, "quest.stop", "a promote is a route, not a stop"
  end

  def test_an_empty_map_is_churns_honest_terminus
    dial(theta: "breadth", stop: "churn")
    plant("decompose", at: Time.now - 300)
    phase_id = plant("explore", at: Time.now - 100)
    fresh_runner
    assert_equal 0, guard_values.value("v_explore_queue")
    assert_equal 0, guard_values.value("v_survey_queue"), "the map is empty"

    dry = preview
    assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "map-empty-exit", exit_label(dry)

    assert_equal :entered, boundary(phase_id), "the work ends at the report, not at a wander"
    # the blind-spot note rides the four-part stop shape (I56 §S2.2): the
    # marker lands on the BOUNDARY phase's result, keyed on the row's exit.
    stop_marker = JSON.parse(conn[:phases].where(id: phase_id).get(Sequel.lit("result::text")))["stop"]
    assert_equal "map-empty-exit", stop_marker["rule_id"]
    assert stop_marker["reason"].start_with?("map empty, budget unspent"),
           "the reason is the frozen blind-spot note"
    assert_includes stop_marker["reason"], "0 open question(s)",
                    "the residue (v_frontier_open) is named, never silent"
  end

  # The table's band shape, read from the live seeds: the repeat row first in
  # every band, then that band's θ re-route rows, then the churn promote row
  # (absent for survey — the map band itself), then the three-shape drain —
  # staged-wait, the scope-complete drained row, the churn map-empty row
  # (I56 §S1.2's D1 order: a staged row blocks a terminus, never work) — and
  # every specific row above every any-* row. The drained rows NAME the
  # terminus axis: the queue alone no longer ends a quest.
  def test_each_band_block_is_ordered_repeat_reroutes_churn_then_drained
    rows = conn[:phase_transitions].order(:ordinal).to_a
    first_wildcard = rows.index { |r| r[:from_phase].start_with?("any-") }
    refute_nil first_wildcard, "the table carries its any-* block"
    { "settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
      "explore" => "v_explore_queue", "survey" => "v_survey_queue" }.each do |kind, queue|
      block = rows.select { |r| r[:from_phase] == kind && r[:event] == "phase_complete" }
      # I66 continuous-acceptance §G6 re-aim (R0): the band's §S3 entry row
      # leads the block — the loop yields BEFORE the repeat — so the repeat
      # row is block[1], not block[0].
      assert_equal "section-loop", block.first[:phase_kind_exit], "#{kind}: the §S3 entry row leads the band"
      assert_equal "v_sections_to_draft > 0 AND bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND under_parented = 0",
                   block.first[:guard], "#{kind}: the entry reads the draftable count over a clean graph"
      assert_equal "#{queue} > 0", block[1][:guard], "#{kind}: the repeat row follows the entry"
      assert_equal "#{kind}-repeat", block[1][:phase_kind_exit]
      reroutes = block.select { |r| r[:phase_kind_exit] == "theta-band-handoff" }
      promotes = block.select { |r| r[:phase_kind_exit] == "map-promote" }
      staged = block.select { |r| r[:phase_kind_exit] == "staged-wait" }
      drained = block.select { |r| r[:guard] == "#{queue} = 0 AND quest_stop = scope-complete" }
      map_empty = block.select { |r| r[:phase_kind_exit] == "map-empty-exit" }
      refute_empty reroutes, "#{kind}: the band's θ re-route rows"
      assert_equal 1, drained.size, "#{kind}: exactly one drained row, and it reads the axis"
      assert_equal "synthesis", drained.first[:to_phase]
      assert_equal "queue-drained-exit", drained.first[:phase_kind_exit]
      assert_equal 1, staged.size, "#{kind}: the staged-wait row"
      assert_equal "paused", staged.first[:to_phase]
      assert_equal 1, map_empty.size, "#{kind}: the churn map-empty terminus"
      assert_equal "synthesis", map_empty.first[:to_phase]
      refute_match(/quest_theta/, drained.first[:guard], "#{kind}: no terminus row names θ")
      reroutes.each { |r| assert_operator rows.index(r), :<, rows.index(staged.first) }
      promotes.each { |r| assert_operator rows.index(r), :<, rows.index(staged.first) }
      assert_operator rows.index(staged.first), :<, rows.index(drained.first)
      assert_operator rows.index(drained.first), :<, rows.index(map_empty.first)
      block.each { |r| assert_operator rows.index(r), :<, first_wildcard, "#{kind}: above every any-* row" }
    end
  end

  # ── (vi) the shared boundary contract ───────────────────────────────

  { "explore" => "scope-complete", "survey" => "churn" }.each do |kind, stop|
    define_method("test_a_#{kind}_phase_does_not_halt_on_the_three_zeros") do
      dial(theta: "breadth", stop: stop)
      claim(text: "a bare claim") # bare: no terminal, no derivation, no open entry
      plant("decompose", at: Time.now - 300)
      phase_id = plant(kind, at: Time.now - 100)
      fresh_runner

      dry = preview
      assert_equal 1, dry.fetch(:zeros).fetch(:bare_claims), "the zeros are COMPUTED and REPORTED"
      assert dry.fetch(:zeros_ok), "…and do not halt a work kind"
      assert_equal 0, guard_values.value("v_#{kind}_queue")
    end
  end

  # ── (vii) the cap is a horizon for the work kinds — and, since I56, part
  # of churn's budget: the operator RULED (2026-12-07, finding-20261207T0605Z)
  # "the phase cap is part of the budget", so the kind's own cap row re-guarded
  # on `quest_stop = scope-complete` (§S1.3) pauses ONLY the scope-complete
  # checkpoint; a CHURN crossing falls through to the any-work-phase wildcard
  # and routes to synthesis.

  define_method("test_the_phase_cap_pauses_for_a_explore_phase_and_the_retry_row_still_fires") do
    dial(theta: "breadth", stop: "scope-complete")
    phase_id = plant("explore", at: Time.now - 100)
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

  define_method("test_the_phase_cap_is_budget_for_a_churn_survey_phase_and_the_retry_row_still_fires") do
    dial(theta: "breadth", stop: "churn")
    phase_id = plant("survey", at: Time.now - 100)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.max_phases" => 1)))
    fresh_runner

    dry = preview(event: "phase_cap")
    assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase),
                 "the re-guarded cap row does not match churn — the wildcard does"
    assert_equal "route-to-synthesis", exit_label(dry)

    assert_equal :entered, boundary(phase_id, event: "phase_cap"),
                 "the phase cap counts as budget for churn (BACKLOG V3-lead's contrast)"
    assert_equal "active", quest_row[:state], "churn keeps digging"
    refute_empty conn[:phases].where(quest_id: @quest_id, kind: "synthesis"),
                 "a synthesis round is minted"
    stop_marker = JSON.parse(conn[:phases].where(id: phase_id).get(Sequel.lit("result::text")))["stop"]
    assert_equal "SR-01", stop_marker["rule_id"], "the sweep's rule rides the marker"
    assert_equal "route-to-synthesis", stop_marker["route"]

    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("phase.retry_cap" => 0)))
    conn[:quests].where(id: @quest_id).update(state: "active")
    fresh_runner
    assert_equal :paused, boundary(phase_id, event: "retry_cap_exhausted"),
                 "SR-08 (any-phase retry_cap_exhausted → paused) still routes"
  end

  # ── (viii) the prompt: the band's shape and the kind's queue ─────────

  { "explore" => ["what else could explain this?", "EXPLORE QUEUE", "light effort", "breadth", "scope-complete"],
    "survey" => ["what is here?", "SURVEY QUEUE", "full effort", "depth", "churn"] }.each do |kind, (question, label, effort, theta, stop)|
    define_method("test_the_#{kind}_prompt_is_preamble_question_then_queue") do
      seed_prompt_rows
      dial(theta: theta, stop: stop)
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
      question_seq = conn[:v_question].where(id: entry[:id]).first[:question_seq]
      queue_at = text.index("#{label} (#{kind == 'explore' ? 1 : 2} owed, production order): " \
                            "Q#{question_seq} (K#{conn[:claims].where(id: entry[:claim_id]).first[:quest_seq]})")
      refute_nil preamble_at
      refute_nil question_at
      refute_nil queue_at
      assert_operator preamble_at, :<, question_at
      assert_operator question_at, :<, queue_at
      assert_includes text, 'beside ch.1 "the chapter"',
                      "the listing names the chapter the entry's BRANCH sits beside"
      refute_includes text, "SETTLE QUEUE", "the breadth/map bands list THEIR queue, never the settle queue"
      assert_includes text, "the boundary's three-zeros sweep does NOT halt this phase kind",
                      "the kind is TAUGHT its contract, never the refusal"
      assert_includes text, effort, "the band's effort word reaches the round's instruction"
      assert_match(/#{label} \(\d+ owed, production order\): [^\n]*\(beside ch\.1 "the chapter", root\)/, text)
    end
  end

  def test_the_queue_listings_cap_with_the_honest_overflow_and_say_none_when_empty
    seed_prompt_rows
    dial(theta: "breadth", stop: "churn")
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

  # ── (ix) the codebook states the build-the-queue law, not a terminus ──

  RETRACTED = ["does not build the queue",
               "never re-pose a closed need, never generate questions",
               "the phase ends and the quest pauses for the operator",
               "done (budget)",
               "DECLARED TERMINUS"].freeze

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

    { "explore" => ["scope-complete", "EXPLORE"], "survey" => ["churn", "SURVEY"] }.each do |kind, (stop, label)|
      conn[:phases].where(quest_id: @quest_id).delete
      conn[:frontier_entries].where(quest_id: @quest_id).delete
      dial(theta: "breadth", stop: stop)
      plant("decompose", at: Time.now - 300)
      phase_id = plant(kind, at: Time.now - 100)
      fresh_runner

      text = instructions_for(phase_id)
      assert_includes text, "#{label} QUEUE (0 owed, production order): none owed"
      assert_includes text, wanted.fetch(kind).first, "#{kind}: the assembled prompt carries the law"
      RETRACTED.each { |c| refute_includes text, c, "#{kind}: the assembled prompt carries a retracted clause" }
    end
  end

  # ── (x) the re-open table follows θ through the one band table ───────

  def test_every_theta_reopens_onto_its_bands_kind
    assert_equal "settle", Kquest::Ui::OperatorWrite.reopen_kind_for("balanced")
    assert_equal "corroborate", Kquest::Ui::OperatorWrite.reopen_kind_for("depth")
    assert_equal "explore", Kquest::Ui::OperatorWrite.reopen_kind_for("breadth")
    assert_equal %w[depth balanced breadth].sort, Kquest::Queries::Theta::THETAS.sort
    assert_nil Kquest::Ui::OperatorWrite.reopen_kind_for("no-such-theta"),
               "a θ outside the dial picks no kind — the console says so"
  end

  def stop_marker(phase_id)
    result = conn[:phases].where(id: phase_id).first[:result]
    (result.is_a?(String) ? JSON.parse(result) : result)["stop"]
  end

  def event_types
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h["type"] }
    end
  end
end
