# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/tools/dispose"

# THE REAL ROUTES, END TO END (I56 `stop-dial-conformance`; Spec §S4, AC3).
# Beyond the walker's cells, the two new routes' FULL effects are asserted:
# the measured quest's shape (`be41a10c` — θ=balanced, churn, a drained settle
# round, the map non-empty) mints a survey round with NO stop marker and NO
# lifecycle row, and once the map drains the same quest mints synthesis under
# `map-empty-exit`, the boundary row's result carries the blind-spot marker,
# and the MINTED SYNTHESIS ROUND'S ASSEMBLED PROMPT carries the
# `STOP MARKERS:` line — the report says what kind of arc produced it. The
# staged-wait pauses with the frozen note naming the counts and frees on a
# real dispose-reject; under churn with a non-empty map the same staged rows
# do NOT pause — the quest promotes and waits only after the map drains. The
# budget re-guards run through the REAL stop-rule sweep. The
# explore_phase_test chassis: the real PhaseRunner over a real
# SessionSupervisor, planted history with explicit timestamps. All keyless.
class StopDialBoundaryTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    fresh_runner
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
  end

  def quest_row = conn[:quests].where(id: @quest_id).first

  def read_config = @runner.send(:read_config, quest_row)

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase, config: read_config, event: event)
  end

  def preview(event: "phase_complete") = @runner.preview_boundary(quest_id: @quest_id, event: event)

  def dial(theta:, stop:)
    conn[:quests].where(id: @quest_id).update(theta: theta, stop: stop)
    fresh_runner
  end

  def plant(kind, at: Time.now - 600)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                         round_no: conn[:phases].where(quest_id: @quest_id, kind: kind).count + 1,
                         attempt_no: 1, state: "complete",
                         started_at: at, ended_at: at + 60, created_at: at)
  end

  def chapter(position: 1, state: "active", title: "the chapter")
    existing = conn[:chapters].where(quest_id: @quest_id, position: position).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
  end

  def claim(text: "a posed question's claim")
    seq = conn[:claims].where(quest_id: @quest_id).max(:quest_seq).to_i + 1
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first[:id]
  end

  def plant_need(spawner:, beside: true, opened_at: Time.now - 5, state: "open")
    cid = claim
    id = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: cid,
      need: "a posed-but-untouched question ##{cid[-8..]}", uncertainty: 3, relevance: 3,
      state: state, spawned_by_phase_id: spawner,
      chapter_id: beside ? chapter : nil, chapter_set_by: beside ? "operator" : nil,
      opened_at: opened_at
    )
    conn[:frontier_entries].where(id: id).first
  end

  # The map: one UNFILED open question (UU — the worked-but-unclosed residue
  # reads through v_frontier_open).
  def worked_but_unclosed(spawner, later_phase_id)
    entry = plant_need(spawner: spawner, beside: false)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: later_phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "m")
    conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                             seq: 1, tool: "claim_set",
                             args: Sequel.lit("?::jsonb", JSON.generate("node" =>
                               "K#{conn[:claims].where(id: entry[:claim_id]).get(:quest_seq)}")),
                             result: Sequel.lit("'{}'::jsonb"), ok: true,
                             created_at: Time.now)
    entry
  end

  def stop_marker_of(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    text ? JSON.parse(text)["stop"] || {} : {}
  end

  def exit_label(dry)
    conn[:phase_transitions].where(ordinal: dry.fetch(:transition).fetch(:ordinal)).get(:phase_kind_exit)
  end

  def minted(kind) = conn[:phases].where(quest_id: @quest_id, kind: kind).count

  # ── §S4.1 the measured quest's shape: promote, then the blind-spot terminus ──

  def test_the_be41a10c_shape_promotes_then_ends_at_the_map_with_the_marker
    dial(theta: "balanced", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    plant_need(spawner: spawner, beside: false) # one unfiled open question on the map
    settle_id = plant("settle", at: Time.now - 100)
    fresh_runner
    assert_equal 0, guard_value("v_settle_queue"), "the settle queue is drained"
    assert_operator guard_value("v_survey_queue"), :>, 0, "the map is not"

    assert_equal :entered, boundary(settle_id)
    assert_equal 1, minted("survey"), "the survey round is minted by promotion"
    assert_equal "map-promote", exit_was(settle_id)
    assert_empty stop_marker_of(settle_id), "a promote is a route, not a stop — no marker"
    assert_empty lifecycle_notes, "no lifecycle row on a promote"
    assert_equal "active", quest_row[:state]

    # the survey round drains: churn's honest terminus, with the marker (the
    # round RAN — its queue, the map, is closed by the round's own work)
    survey_id = conn[:phases].where(quest_id: @quest_id, kind: "survey").first[:id]
    conn[:phases].where(id: survey_id).update(state: "complete", started_at: Time.now - 50,
                                              ended_at: Time.now - 10)
    conn[:frontier_entries].where(quest_id: @quest_id, state: "open", chapter_id: nil)
                           .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    dry = preview
    assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "map-empty-exit", exit_label(dry)
    assert_equal :entered, boundary(survey_id)
    marker = stop_marker_of(survey_id)
    assert_equal "map-empty-exit", marker["rule_id"]
    assert marker["reason"].start_with?("map empty, budget unspent"), "the blind-spot note"
    assert_includes marker["reason"], "0 open question(s)"
    assert_equal "active", quest_row[:state]

    # the MINTED SYNTHESIS ROUND'S assembled prompt carries the STOP MARKERS line
    prompt = assembled_prompt_for(conn[:phases].where(quest_id: @quest_id, kind: "synthesis")
                                             .order(Sequel.desc(:id)).first[:id])
    assert_includes prompt,
                    "STOP MARKERS: PROCESS_STOP: map-empty-exit at phase #{conn[:phases].where(id: survey_id).get(:round_no)} (survey) — map empty, budget unspent",
                    "the report says what kind of arc produced it"
  end

  # ── §S4.2 the residue is named, never silent ─────────────────────────

  def test_a_worked_but_unclosed_residue_is_named_in_the_note
    dial(theta: "balanced", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    survey_id = plant("survey", at: Time.now - 100)
    worked_but_unclosed(spawner, survey_id)
    fresh_runner
    assert_equal 0, guard_value("v_survey_queue"),
                 "the worked-but-unclosed question is in NO queue (the map's residue)"

    assert_equal :entered, boundary(survey_id)
    marker = stop_marker_of(survey_id)
    assert_equal "map-empty-exit", marker["rule_id"]
    assert_includes marker["reason"], "1 open question(s)",
                    "the residue is named (v_frontier_open), never silent"
  end

  # ── §S4.3 the staged-wait: pause with the frozen note, freed by dispose ──

  def test_the_staged_wait_pauses_names_the_counts_and_frees_on_a_reject
    dial(theta: "balanced", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    cid = chapter(position: 1)
    # I57: a staged row blocks a TERMINUS, never WORK — with chapter 1 unbuilt
    # the build-return would fire before the staged-wait, so the build is
    # DECLARED done here (the twin below proves the unbuilt variant)
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: cid,
                                 phase_id: spawner, note: "worked it")
    plant_need(spawner: spawner, beside: false, state: "proposed") # a staged question
    chapter(position: 2, state: "proposed", title: "a staged chapter")
    explore_id = plant("explore", at: Time.now - 100)
    fresh_runner
    assert_equal 0, guard_value("v_explore_queue")

    dry = preview
    assert_equal "paused", dry.fetch(:transition).fetch(:to_phase),
                 "preview_boundary reports the staged-wait's target"
    assert_equal "staged-wait", exit_label(dry)

    assert_equal :paused, boundary(explore_id)
    counts = Kquest::Queries::StagedProposals.new(conn: conn).counts(quest_id: @quest_id)
    assert_equal({chapters: 1, questions: 1}, counts)
    note = lifecycle_notes.last
    rendered = format(Kquest::Orchestrator::PhaseRunner::STAGED_WAIT_REASON, **counts)
    assert_equal "PROCESS_STOP: staged-wait at phase #{conn[:phases].where(id: explore_id).get(:round_no)} (explore) — #{rendered} — route: staged-wait",
                 note, "the ledgered pause's note is the frozen reason with the counts"
    marker = stop_marker_of(explore_id)
    assert_equal "staged-wait", marker["rule_id"]
    assert_includes @stderr.string, "PROCESS_STOP: staged-wait", "the stderr line is loud"
    assert_equal "paused", quest_row[:state]

    # the operator REJECTS both staged rows through the real dispose...
    staged = conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").all
    assert_equal 1, staged.size
    dispose_chapter_position = conn[:chapters].where(quest_id: @quest_id, state: "proposed").get(:position)
    tool = dispose_tool
    out = Sync { tool.execute(question: "Q#{Kquest::Queries::QuestionTree.new(conn: conn).position(entry_id: staged.first[:id])[:question_seq]}",
                              disposition: "reject") }
    assert_includes out.to_s, "DELETED"
    Sync { tool.execute(position: dispose_chapter_position, disposition: "reject") }

    # ...and re-evaluating the SAME completed round routes to synthesis
    conn[:quests].where(id: @quest_id).update(state: "active")
    fresh_runner
    dry = preview
    assert_equal "queue-drained-exit", exit_label(dry), "the rejected rows freed the terminus"
    assert_equal :entered, boundary(explore_id)
    assert_equal 1, minted("synthesis")
    assert_equal "staged-wait", stop_marker_of(explore_id)["rule_id"],
                 "the drained route adds no NEW marker — the staged-wait marker is durable provenance"
  end

  # I57's TWIN (AC5): with chapter 1 UNBUILT the same drained explore
  # boundary RETURNS TO THE BUILD first (:entered, a decompose round, silent)
  # — the build proceeds while the operator has nothing to dispose yet — and
  # the staged-wait fires at the NEXT decompose boundary once the build is
  # done, its note reading `at phase <n> (decompose)`.
  def test_with_an_unbuilt_chapter_the_build_returns_first_and_the_staged_wait_fires_at_the_next_decompose_boundary
    dial(theta: "balanced", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    chapter(position: 1) # active, NO signal — the build still owes work
    staged_q = planted_staged_question(spawner: spawner)
    chapter(position: 2, state: "proposed", title: "a staged chapter")
    explore_id = plant("explore", at: Time.now - 100)
    fresh_runner
    assert_equal 0, guard_value("v_explore_queue"), "the band is drained"
    assert_equal 1, guard_value("v_unbuilt_chapters"), "the build owes a chapter"
    assert_equal 2, Kquest::Queries::StagedProposals.new(conn: conn).counts(quest_id: @quest_id).values.sum

    # the drained explore boundary RETURNS TO THE BUILD — a route, not a stop
    dry = preview
    assert_equal "decompose", dry.fetch(:transition).fetch(:to_phase),
                 "the build-return precedes the staged-wait"
    assert_equal "counter-exit", exit_label(dry)
    assert_equal :entered, boundary(explore_id)
    assert_equal 2, minted("decompose"), "the planted round + the minted build round"
    assert_equal "pending", conn[:phases].where(quest_id: @quest_id, kind: "decompose")
                                 .order(Sequel.desc(:id)).first[:state]
    assert_empty stop_marker_of(explore_id), "no marker on the build-return"
    assert_empty lifecycle_notes, "no lifecycle row"
    assert_equal "active", quest_row[:state], "the build proceeds; nothing waits yet"

    # the build round RUNS (the walker's build abstraction) and completes
    build_phase = conn[:phases].where(quest_id: @quest_id, kind: "decompose")
                               .order(Sequel.desc(:id)).first
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id,
                                 chapter_id: conn[:chapters].where(quest_id: @quest_id, position: 1).get(:id),
                                 phase_id: build_phase[:id], note: "the build round worked it")
    conn[:phases].where(id: build_phase[:id]).update(state: "complete", started_at: Time.now - 30,
                                                     ended_at: Time.now - 20)
    fresh_runner

    # the staged-wait now fires at the DECOMPOSE boundary — the operator's
    # undisposed scope is the only thing left
    dry = preview
    assert_equal "paused", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "staged-wait", exit_label(dry)
    assert_equal :paused, boundary(build_phase[:id])
    counts = Kquest::Queries::StagedProposals.new(conn: conn).counts(quest_id: @quest_id)
    assert_equal({chapters: 1, questions: 1}, counts)
    note = lifecycle_notes.last
    rendered = format(Kquest::Orchestrator::PhaseRunner::STAGED_WAIT_REASON, **counts)
    assert_equal "PROCESS_STOP: staged-wait at phase #{build_phase[:round_no]} (decompose) — #{rendered} — route: staged-wait",
                 note, "the ledgered pause's note names the DECOMPOSE boundary"
    assert_equal "staged-wait", stop_marker_of(build_phase[:id])["rule_id"]
    assert_equal "paused", quest_row[:state]
  end

  # A STAGED question whose claim reads zeros-clean at a DECOMPOSE boundary:
  # anchored and typed-terminal — closing or rejecting it never leaves a bare
  # or unreferenced claim behind (I57 §S3.1's constraint at the boundary the
  # twin evaluates).
  def planted_staged_question(spawner:)
    cid = claim
    id = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: cid,
      need: "a staged question ##{cid[-8..]}", uncertainty: 3, relevance: 3,
      state: "proposed", spawned_by_phase_id: spawner,
      chapter_id: nil
    )
    snapshot = "a staged question's anchored source".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source[:id], reading: "a reading",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: cid, position: 1)
    conn[:claims].where(id: cid).update(terminal_type: "primary-empirical",
                                        terminal_basis: "fixture")
    conn[:frontier_entries].where(id: id).first
  end

  def test_under_churn_with_a_non_empty_map_staged_rows_do_not_pause
    dial(theta: "balanced", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    plant_need(spawner: spawner, beside: false, state: "proposed") # staged question
    chapter(position: 2, state: "proposed", title: "a staged chapter") # staged chapter
    plant_need(spawner: spawner, beside: false) # an OPEN unfiled question on the map
    settle_id = plant("settle", at: Time.now - 100)
    fresh_runner
    assert_equal 0, guard_value("v_settle_queue")
    assert_operator guard_value("v_survey_queue"), :>, 0, "the map is non-empty"

    assert_equal :entered, boundary(settle_id), "the staged rows do NOT pause a promote"
    assert_equal "map-promote", exit_was(settle_id)
    assert_equal 1, minted("survey"), "the quest promotes despite the staged rows"
    assert_empty lifecycle_notes

    # the map drains (the survey round ran): only THEN does the quest wait
    # (the staged-wait row sits above both terminus rows)
    survey_id = conn[:phases].where(quest_id: @quest_id, kind: "survey").first[:id]
    conn[:phases].where(id: survey_id).update(state: "complete", started_at: Time.now - 50,
                                              ended_at: Time.now - 10)
    conn[:frontier_entries].where(quest_id: @quest_id, state: "open", chapter_id: nil)
                           .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    fresh_runner
    assert_equal :paused, boundary(survey_id), "the staged-wait waits after the map drains"
    assert_equal "staged-wait", exit_was(survey_id)
    assert_equal "paused", quest_row[:state]
  end

  # ── §S4.4 the budget re-guards, through the REAL sweep ────────────────

  def test_a_churn_decompose_crossing_any_of_the_three_lines_routes_to_synthesis
    %w[web tokens spend].each do |line|
      fresh_quest!
      dial(theta: "balanced", stop: "churn")
      decompose_id = plant("decompose", at: Time.now - 100)
      cross_budget(line, decompose_id)
      fresh_runner

      assert_equal :entered, boundary(decompose_id), "churn × #{line}: the crossing routes"
      assert_equal "route-to-synthesis", exit_was(decompose_id), "churn × #{line}: the wildcard row"
      marker = stop_marker_of(decompose_id)
      assert_equal expected_sr(line), marker["rule_id"], "churn × #{line}: the SR id rides the marker"
      assert_equal 1, minted("synthesis"), "churn × #{line}: a synthesis round is minted"
      assert_equal "active", quest_row[:state], "churn × #{line}: the quest never pauses"

      # the same plant under scope-complete PAUSES (the re-guarded checkpoint)
      dial(theta: "balanced", stop: "scope-complete")
      decompose_id = plant("decompose", at: Time.now - 100)
      cross_budget(line, decompose_id)
      fresh_runner
      assert_equal :paused, boundary(decompose_id),
                   "scope-complete × #{line}: the checkpoint pause is unchanged (BACKLOG V3-lead)"
      assert_equal "pause-and-present", exit_was(decompose_id)
      assert_equal "paused", quest_row[:state]
    end
  end

  def test_a_churn_cap_crossing_at_explore_and_survey_routes_to_synthesis
    %w[explore survey].each do |kind|
      fresh_quest!
      dial(theta: "breadth", stop: "churn")
      phase_id = plant(kind, at: Time.now - 100)
      conn[:quests].where(id: @quest_id)
                   .update(process_config: Sequel.lit("?::jsonb",
                                                      JSON.generate("quest.max_phases" => 1)))
      fresh_runner

      assert_equal :entered, boundary(phase_id, event: "phase_cap"),
                   "churn × #{kind} cap: the crossing routes to synthesis"
      assert_equal "route-to-synthesis", exit_was(phase_id)
      marker = stop_marker_of(phase_id)
      assert_equal "SR-01", marker["rule_id"]
      assert_equal "active", quest_row[:state]

      # the same plant under scope-complete pauses (the landed checkpoint)
      dial(theta: "breadth", stop: "scope-complete")
      phase_id = plant(kind, at: Time.now - 100)
      conn[:quests].where(id: @quest_id)
                   .update(process_config: Sequel.lit("?::jsonb",
                                                      JSON.generate("quest.max_phases" => 1)))
      fresh_runner
      assert_equal :paused, boundary(phase_id, event: "phase_cap"),
                   "scope-complete × #{kind} cap: the checkpoint pause is unchanged"
      assert_equal "paused", quest_row[:state]
    end
  end

  # ── the rig's smaller helpers ─────────────────────────────────────────

  # a fresh quest for the next leg (the budget crossings and the paused
  # states of a previous leg must not leak into it)
  def fresh_quest!
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
  end

  def guard_value(name)
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row, phase: nil,
                                          config: read_config, session_id: nil,
                                          watcher: nil).value(name)
  end

  # The fired row's exit, reconstructed from the DURABLE record: the marker's
  # route for the loud rows, the pause note's route tail for pauses, and — for
  # the silent scope-complete drained route (a route is not a stop: no marker,
  # no note) — the unique (from, to) row the quest's stop selects.
  def exit_was(phase_id)
    marker = stop_marker_of(phase_id)
    return marker["route"] if marker["route"]

    note = lifecycle_notes.last.to_s
    return note.split("— route: ").last.strip if note.include?("— route: ")

    kind = conn[:phases].where(id: phase_id).get(:kind)
    to = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:id)).first[:kind]
    rows = conn[:phase_transitions]
           .where(from_phase: kind, event: "phase_complete", to_phase: to).all
    row = rows.size == 1 ? rows.first : rows.find { |r| r[:guard].include?("quest_stop = #{quest_row[:stop]}") }
    row && row[:phase_kind_exit]
  end

  def lifecycle_notes
    conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(:occurred_at).select_map(:note)
  end

  def assembled_prompt_for(phase_id)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: read_config
    ).assemble_context(0).fetch(:instructions)
  end

  def dispose_tool
    session = {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
               phase_id: conn[:phases].where(quest_id: @quest_id)
                                    .order(Sequel.desc(:created_at)).first[:id],
               model: "test-model", driver: "operator"}
    Kquest::Tools.build("dispose", conn: conn, session: session, ledger: nil,
                                 config: Kquest::Tools::DEFAULT_CONFIG.dup)
  end

  def cross_budget(line, phase_id)
    case line
    when "web"
      session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                          phase_id: phase_id, mode: "autonomous",
                                          driver: "orchestrator", model: "test-model")
      17.times do |i|
        conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                                 seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                                 result: Sequel.lit("'{}'::jsonb"), ok: true)
      end
    when "tokens"
      usage_row(phase_id, tokens: 1_000_001)
    when "spend"
      usage_row(phase_id, cost: BigDecimal("1.01"))
    end
  end

  def usage_row(phase_id, tokens: 0, cost: nil)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    conn[:usage_events].insert(user_id: @user_id, quest_id: @quest_id, phase_id: phase_id,
                               session_id: session_id, kind: "llm", model: "test-model",
                               input_tokens: tokens, output_tokens: 0, cache_read_tokens: 0,
                               cache_write_tokens: 0, cost_usd: cost)
  end

  def expected_sr(line)
    {"web" => "SR-02", "tokens" => "SR-03", "spend" => "SR-04"}.fetch(line)
  end
end

Minitest.after_run { puts "STOP_DIAL_BOUNDARY_OK" }
