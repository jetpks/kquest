# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
require_relative "../support/pipeline_fixtures"
# the sink is the REAL PhaseRunner (a class in phase_runner.rb with no Zeitwerk
# path of its own — the sibling rows-tests' require idiom)
require_relative "../../lib/kquest/orchestrator/phase_runner"

# AC7 (the actuator's actions) — every Decision comes from
# `Kquest::Routing.decide(Kquest::Routing::State.build(...))` over a PLANTED quest (never
# hand-constructed) and is applied through `Kquest::Routing::Actuator.new(conn:)` with the
# REAL PhaseRunner as the `sink:`. One test per act (all seven of Decision::ACTS) plus the
# two LOUD stages (the integrity refusal's graph-remediate and the sweep's cap-route). The
# shared RoutingActuatorRunResults ledger feeds BOTH markers, so they print ONLY from a fully
# green run of this file (the builder_wiring_test.rb:20-38 idiom; the Minitest.after_run
# block sits at column zero).
RoutingActuatorRunResults = { green: [], acts: [] } unless defined?(RoutingActuatorRunResults)

Minitest.after_run do
  if !RoutingActuatorRunResults[:green].empty? && RoutingActuatorRunResults[:green].all?
    acts = RoutingActuatorRunResults[:acts].uniq - [:transaction]
    puts "ACTUATOR_ACTIONS_OK acts=#{acts.size}"
    puts "ACTUATOR_TX_OK" if RoutingActuatorRunResults[:acts].include?(:transaction)
    $stdout.flush
  end
end

class RoutingActuatorTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @publishes = []
    @publisher = Object.new
    publishes = @publishes
    @publisher.define_singleton_method(:publish_quest) do |qid, type, data|
      publishes << [type, data]
    end
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, publisher: @publisher, stderr: @stderr,
      supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn)
    )
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def after_teardown
    super
    RoutingActuatorRunResults[:green] << failures.empty?
  end

  def mark(act) = RoutingActuatorRunResults[:acts] << act

  # A chapter whose skeleton carries a BUILT signal (the filed-need branch stands beside
  # it) whose question is CLOSED and DRAFTED: unbuilt=0, settle queue=0, draftable=0 —
  # the drained-band plants' chassis (the queue-drained-exit and staged-wait boundaries).
  def plant_built_drained_chapter(t)
    q = SectionLoopFixtures.question(conn, t)
    SectionLoopFixtures.close!(conn, q)
    SectionLoopFixtures.draft(conn, t, q, deliverable: "the drafted prose")
    q
  end

  # The act under test: build the state from the planted rows, decide PURELY, apply through
  # the actuator with the real runner as the sink.
  def apply_at(t, phase, event: "phase_complete")
    quest = conn[:quests].where(id: t[:quest_id]).first
    state = Kquest::Routing::State.build(conn: conn, quest: quest, phase: phase, event: event)
    decision = Kquest::Routing.decide(state)
    config = @runner.send(:read_config, quest)
    verdict = Kquest::Routing::Actuator.new(conn: conn)
                                     .apply(decision, quest: quest, phase: phase,
                                            config: config, sink: @runner)
    [decision, verdict]
  end

  def quest_row(t) = conn[:quests].where(id: t[:quest_id]).first

  def lifecycle_rows(t)
    conn[:quest_lifecycle_events].where(quest_id: t[:quest_id]).order(:id).to_a
  end

  def carrier_of(phase_row, key = "section_review")
    SectionLoopFixtures.carrier(conn, phase_row, key)
  end

  # ── :complete (row 92 verification-terminal) ─────────────────────────

  def test_complete_writes_the_quest_done_ledger_and_no_phase
    mark(:complete)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    boundary = SectionLoopFixtures.phase(conn, t, "verification",
                                         result: {"verification" => {"clean" => true}})
    decision, verdict = apply_at(t, boundary)

    assert_equal :complete, decision.act, "the clean verification routes the quest-done row"
    assert_equal "verification-terminal", decision.exit
    assert_equal :quest_done, verdict, "the runner loops on :quest_done"
    assert_equal "complete", quest_row(t)[:state], "quests.state = complete"
    event = lifecycle_rows(t).last
    assert_equal "active", event[:from_state]
    assert_equal "complete", event[:to_state]
    assert_equal "orchestrator", event[:actor]
    assert_includes event[:note], "completed clean",
                    "the landed completed-clean note rides the lifecycle row"
    assert_equal 1, conn[:phases].where(quest_id: t[:quest_id]).count,
                 "no phase row is minted by the completion"
    assert_empty @publishes, "the completion is silent: no publish"
    assert_empty @stderr.string, "the completion is silent: no stderr line"
  end

  # ── :stop (row 101 stop-loud, through the INTEGRITY stage) ───────────

  def test_stop_is_the_loud_four_part_graph_invalid_stop
    mark(:stop)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    # one bare claim (no terminal typing, no evidence) refuses the zeros; the five-row
    # trailing remediate streak (the boundary + four behind it) puts row 100's cap behind
    PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                seq: 1, text: "a bare claim")
    (1..4).each { |i| SectionLoopFixtures.phase(conn, t, "remediate", at: Time.now - 10 + i) }
    boundary = SectionLoopFixtures.phase(conn, t, "remediate", at: Time.now - 5)
    decision, verdict = apply_at(t, boundary)

    assert_equal :stop, decision.act, "the refused boundary past the remediate cap STOPS"
    assert_equal :integrity, decision.stage
    assert_equal "graph_invalid", decision.stop_rule
    assert_equal "stopped", decision.target
    assert_equal :stopped, verdict
    line = "PROCESS_STOP: graph_invalid at phase #{boundary[:round_no]} (remediate) — " \
           "#{decision.reason} — route: stop-loud"
    assert_equal line + "\n", @stderr.string, "the loud line is the four-part composition"
    marker = SectionLoopFixtures.marker(conn, boundary)
    assert_equal({"rule_id" => "graph_invalid", "phase_no" => boundary[:round_no],
                  "phase_kind" => "remediate", "reason" => decision.reason,
                  "route" => "stop-loud"}, marker, "the stop marker lands on the boundary row")
    assert_equal "stopped", quest_row(t)[:state]
    event = lifecycle_rows(t).last
    assert_equal "stopped", event[:to_state]
    assert_equal line, event[:note], "the ledgered note carries the SAME four-part text"
    assert_equal %w[quest.stop assurance_alert], @publishes.map(&:first),
                 "the stop publishes both halves (the SSE event and the alert)"
  end

  # ── :pause #1 — the LEDGERED pause (row 10 staged-wait@settle) ───────

  def test_staged_wait_is_the_ledgered_pause_with_the_exit_label_as_its_rule_id
    mark(:pause)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    plant_built_drained_chapter(t)
    conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 2,
                           title: "a proposed chapter", state: "proposed", source: "loop")
    boundary = SectionLoopFixtures.phase(conn, t, "settle")
    decision, verdict = apply_at(t, boundary)

    assert_equal :pause, decision.act
    assert_equal "staged-wait", decision.exit
    assert_equal({pause: :staged_wait}, decision.scope, "the pause kind is declared")
    assert_equal :paused, verdict
    # the loud row composes its OWN reason (the staged counts, read from the ONE reader)
    reason = SectionLoopFixtures.marker(conn, boundary).fetch("reason")
    assert_includes reason, "staged-wait: 1 proposed chapter(s)",
                    "the reason names the staged counts"
    line = "PROCESS_STOP: staged-wait at phase #{boundary[:round_no]} (settle) — " \
           "#{reason} — route: staged-wait"
    assert_equal line + "\n", @stderr.string, "the staged-wait speaks (the loud row shape)"
    event = lifecycle_rows(t).last
    assert_equal "paused", event[:to_state]
    assert_equal line, event[:note],
                 "the ledgered pause's note carries the exit label as its rule_id"
    assert_includes event[:note], "staged-wait: 1 proposed chapter(s)",
                    "the reason names the staged counts"
    assert_equal "staged-wait", SectionLoopFixtures.marker(conn, boundary).fetch("rule_id")
    assert_equal "paused", quest_row(t)[:state]
    assert_equal %w[quest.stop assurance_alert], @publishes.map(&:first)
  end

  # ── :pause #2 — the rework pause (row 93, LIVE at the cutover) ───────

  def test_rework_pause_is_the_designed_silent_pause_with_the_decisions_reason
    mark(:pause)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    boundary = SectionLoopFixtures.phase(conn, t, "verification",
                                         result: {"verification" => {"clean" => false}})
    decision, verdict = apply_at(t, boundary, event: "verification_failed")

    assert_equal :pause, decision.act, "row 93's intended route is LIVE (I68-R1)"
    assert_equal "rework-pause", decision.exit
    assert_equal 93, decision.rule.ordinal, "row 93 is LIVE at the cutover (I68-R1)"
    assert_equal :paused, verdict
    event = lifecycle_rows(t).last
    assert_equal "paused", event[:to_state]
    assert_includes event[:note], "PROCESS_STOP: rework-pause at phase",
                    "the ledgered pause's note names the row"
    assert_includes event[:note], decision.reason,
                    "the DECISION's reason rides the note verbatim"
    assert_nil SectionLoopFixtures.marker(conn, boundary),
               "the designed pause is silent-loud: NO stop marker"
    assert_empty @publishes, "no publish"
    assert_empty @stderr.string, "no stderr line"
  end

  # ── :unmatched_pause — the loud P-NOREPORT fallback ──────────────────

  def test_unmatched_pause_is_the_p_noreport_ledgered_pause
    mark(:unmatched_pause)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    boundary = SectionLoopFixtures.phase(conn, t, "decompose")
    decision, verdict = apply_at(t, boundary, event: "verification_failed")

    assert_equal :unmatched_pause, decision.act
    assert_equal :fallback, decision.stage, "the table-scan no-match is the :fallback stage"
    assert_nil decision.rule
    assert_equal :paused, verdict
    event = lifecycle_rows(t).last
    assert_equal "paused", event[:to_state]
    assert_includes event[:note],
                    "PROCESS_BOUNDARY: no transition row matched decompose / verification_failed",
                    "the P-NOREPORT note names the event and the from-phase"
    assert_nil SectionLoopFixtures.marker(conn, boundary), "no marker on the boundary row"
    assert_empty @publishes, "the fallback's loudness is the LEDGER, not a publish"
    assert_empty @stderr.string
  end

  # ── :mint (row 3 entry-handoff.balanced, the phase-less briefing boundary) ──

  def test_mint_mints_the_declared_target_and_touches_nothing_else
    mark(:mint)
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    OrchestratorFixtures.mint_source(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                     snapshot: "agenda bytes".ljust(64, "."), role: "agenda")
    decision, verdict = apply_at(t, nil)

    assert_equal :mint, decision.act
    assert_equal "settle", decision.target
    assert_equal "autonomy-handoff", decision.exit
    assert_equal :entered, verdict
    minted = conn[:phases].where(quest_id: t[:quest_id]).first
    refute_nil minted, "the settle row is minted"
    assert_equal "settle", minted[:kind], "the minted kind is the Decision's target"
    assert_equal 1, minted[:round_no]
    assert_equal "pending", minted[:state]
    assert_equal "active", quest_row(t)[:state], "the quest state is untouched by a mint"
    assert_empty lifecycle_rows(t), "no lifecycle row for a mint"
    assert_empty @publishes
    assert_empty @stderr.string
  end

  # ── :refire (row 80 section-loop-return — the interrupted boundary re-fires) ──

  def test_refire_re_fires_the_interrupted_boundary_and_never_mints_the_generic_target
    mark(:refire)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    # the interrupted settle boundary: drained (the chapter built, its question closed and
    # drafted), so its re-fired table match is the terminus
    plant_built_drained_chapter(t)
    interrupted = SectionLoopFixtures.phase(conn, t, "settle")
    boundary = SectionLoopFixtures.phase(
      conn, t, "synthesis",
      result: {"section_loop" => {"detour" => true,
                                  "resume" => {"phase_id" => interrupted[:id], "kind" => "settle"},
                                  "return_to" => "settle", "rule_id" => "SR-01"}}
    )
    before = conn[:phases].where(quest_id: t[:quest_id]).count
    decision, verdict = apply_at(t, boundary)

    assert_equal :refire, decision.act, "the return row REFires, never a generic mint"
    assert_equal({resume_phase_id: interrupted[:id], return_to: "settle"}, decision.scope,
                 "the declared resume is the interrupted boundary's id")
    assert_equal :entered, verdict
    assert_equal before + 1, conn[:phases].where(quest_id: t[:quest_id]).count,
                 "exactly ONE new row stands (the re-fired boundary's own mint)"
    minted = conn[:phases].where(quest_id: t[:quest_id], state: "pending").first
    assert_equal "synthesis", minted[:kind], "the re-fired queue-drained-exit mints synthesis"
    returned = carrier_of(minted, "section_loop")
    assert_equal({"phase_id" => boundary[:id], "kind" => "synthesis"},
                 returned["returned_from"],
                 "the re-fired mint carries the section_loop.returned_from provenance")
    assert_includes @stderr.string, "SECTION_LOOP: return — phase 1 (settle) re-fired",
                    "the return line names the interrupted phase"
    assert_includes @stderr.string, "route: queue-drained-exit",
                    "the return line names the re-fired route"
  end

  # ── :await (the briefing-init boundary with no agenda) ───────────────

  def test_await_writes_nothing_at_all
    mark(:await)
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    decision, verdict = apply_at(t, nil)

    assert_equal :await, decision.act, "briefing-init with no row awaits"
    assert_equal :awaiting_briefing, verdict
    assert_equal 0, conn[:phases].where(quest_id: t[:quest_id]).count, "no phase row"
    assert_empty lifecycle_rows(t), "no lifecycle row"
    assert_equal "active", quest_row(t)[:state]
    assert_empty @publishes
    assert_empty @stderr.string
  end

  # ── the LOUD integrity stage (row 100 graph-remediate) ───────────────

  def test_graph_remediate_fires_the_loud_shape_then_mints_the_remediate_round
    mark(:mint)
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    PipelineFixtures.mint_claim(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                seq: 1, text: "a bare claim")
    # two trailing remediates behind the boundary: the streak reads 3, UNDER the cap —
    # the refusal routes the remediate row, not the stop
    (1..2).each { |i| SectionLoopFixtures.phase(conn, t, "remediate", at: Time.now - 10 + i) }
    boundary = SectionLoopFixtures.phase(conn, t, "remediate", at: Time.now - 5)
    decision, verdict = apply_at(t, boundary)

    assert_equal :mint, decision.act, "under the cap the refusal routes the remediate row"
    assert_equal :integrity, decision.stage
    assert_equal "remediate", decision.target
    assert_equal "graph-remediate", decision.exit
    assert_equal :entered, verdict
    line = "PROCESS_STOP: graph_invalid at phase #{boundary[:round_no]} (remediate) — " \
           "#{decision.reason} — route: graph-remediate"
    assert_equal line + "\n", @stderr.string, "the loud line comes BEFORE the act's writes"
    marker = SectionLoopFixtures.marker(conn, boundary)
    assert_equal "graph_invalid", marker.fetch("rule_id")
    assert_equal "graph-remediate", marker.fetch("route")
    minted = conn[:phases].where(quest_id: t[:quest_id], kind: "remediate", state: "pending").first
    refute_nil minted, "the remediate round is minted AFTER the loud shape"
    assert_equal "active", quest_row(t)[:state], "the quest stays active"
    assert_equal %w[quest.stop assurance_alert], @publishes.map(&:first)
  end

  # ── the LOUD sweep stage (SR-01's hard crossing routing row 108) ─────

  def test_sr01_crossing_routes_the_cap_and_attaches_no_detour_over_a_terminus
    mark(:mint)
    t = SectionLoopFixtures.quest(conn, stop: "churn", web: 16)
    @user_id = t[:user_id]
    plant_built_drained_chapter(t)
    conn[:quests].where(id: t[:quest_id])
                 .update(process_config: Sequel.lit("?::jsonb",
                                                   JSON.generate({"quest.max_phases" => "1"})))
    # the drained settle boundary: its OWN match is map-empty-exit (churn) — a terminus
    # exit, so the sweep's route carries NO detour carrier
    boundary = SectionLoopFixtures.phase(conn, t, "settle")
    decision, verdict = apply_at(t, boundary)

    assert_equal :mint, decision.act
    assert_equal :stop_rule, decision.stage
    assert_equal "SR-01", decision.stop_rule
    assert_equal "route-to-synthesis", decision.exit
    assert_nil decision.detour, "the original match is a terminus exit: no detour carrier"
    assert_equal "SR-01", decision.firing.fetch(:rule_id)
    assert_equal "quest.max_phases", decision.firing.fetch(:config_key)
    assert_equal :entered, verdict
    line = "PROCESS_STOP: SR-01 at phase #{boundary[:round_no]} (settle) — " \
           "#{decision.firing.fetch(:reason)} — route: route-to-synthesis"
    assert_equal line + "\n", @stderr.string, "the crossing's reason rides the loud line"
    assert_includes line, "SR-01 crossed quest.max_phases:", "the line names the crossing"
    marker = SectionLoopFixtures.marker(conn, boundary)
    assert_equal "SR-01", marker.fetch("rule_id")
    assert_equal "route-to-synthesis", marker.fetch("route")
    minted = conn[:phases].where(quest_id: t[:quest_id], kind: "synthesis", state: "pending").first
    refute_nil minted, "the synthesis round is minted by the cap route"
    assert_equal "active", quest_row(t)[:state]
  end
end

# ── AC7's transaction half ───────────────────────────────────────────────
#
# THE ACT IS ONE SHORT TRANSACTION WITH NO SUSPENSION POINT INSIDE IT (plan HOW rule 2;
# Ruby quests K1168/K1563 — every database wait goes through pg's async_exec, the
# scheduler-aware path; K18/K50 — the reactor returns only at suspension points, so a
# transaction with no suspension point holds its connection to COMMIT). The actuator's
# BEGIN/COMMIT are only TOP-LEVEL outside the suite's wrapping transaction, which is why
# this class opts out (the mechanism is named); the cleanup is the test's own (teardown).
# The probe seam: the ACT path has NO sleeper seam at all — the only yielder is the
# builder's `State.build` `yielder:`, which runs BEFORE the transaction opens.
class RoutingActuatorTransactionTest < Minitest::Test
  # the act's BEGIN/COMMIT are only top-level outside the suite's wrapping transaction
  non_transactional! "the actuator's transaction is the subject: its BEGIN/COMMIT must be top-level"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # ONE shared event log: the connection's Sequel logger, the recording publisher and the
  # recording stderr all append to ONE timeline, so order across the three channels is
  # assertable (the K-numbers above are cited in the class comment).
  class Timeline
    attr_reader :events

    # Sequel's log line carries the duration and rom's instrumentation frame before the
    # SQL — the StatementCounter strip, verbatim, so the strings ARE the statements.
    STATEMENT = /(?=(SELECT|INSERT|UPDATE|DELETE|BEGIN|COMMIT|SAVEPOINT|ROLLBACK|RELEASE)\b)/
    FRAME = /\A(?:\(\d+\.\d+s\) )?(?:\(source: .*?\) )?#{STATEMENT}/

    def initialize = @events = []
    def info(msg) = @events << [:sql, msg.to_s.gsub(FRAME, "")]
    def warn(_) = nil
    def error(_) = nil
    def debug(*) = nil
    def close = nil
    def flush = nil
    def publish(type, data) = @events << [:publish, type]
    def stderr(line) = @events << [:stderr, line]
    def probe = @events << [:probe]
    def sqls = @events.select { |k, _| k == :sql }.map(&:last)
  end

  def setup
    @timeline = Timeline.new
    @publisher = Object.new
    timeline = @timeline
    @publisher.define_singleton_method(:publish_quest) { |qid, type, data| timeline.publish(type, data) }
    @stderr = Object.new
    @stderr.define_singleton_method(:puts) { |line| timeline.stderr(line) }
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, publisher: @publisher, stderr: @stderr,
      supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn)
    )
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def after_teardown
    super
    RoutingActuatorRunResults[:green] << failures.empty?
    RoutingActuatorRunResults[:acts] << :transaction
  end

  # The ledgered pause's plant, over a 128-section outline: the sections_owed walk is the
  # builder's ONE yielder stride (YIELD_STRIDE = 128) — exactly one yielder call, so the
  # probe's total is measurable (never a vacuous zero).
  def plant_staged_wait_outline(t)
    base = Time.now - 10_000
    128.times do |i|
      q = SectionLoopFixtures.question(conn, t, at: base + i,
                                       need: "outline question ##{i + 1}")
      SectionLoopFixtures.close!(conn, q)
      SectionLoopFixtures.draft(conn, t, q, deliverable: "the drafted prose ##{i + 1}")
    end
    conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 2,
                           title: "a proposed chapter", state: "proposed", source: "loop")
  end

  def test_the_staged_wait_act_is_one_transaction_and_its_outbox_follows_commit
    t = SectionLoopFixtures.quest(conn)
    @user_id = t[:user_id]
    plant_staged_wait_outline(t)
    boundary = SectionLoopFixtures.phase(conn, t, "settle")
    quest = conn[:quests].where(id: t[:quest_id]).first

    conn.loggers << @timeline
    probe_count = 0
    timeline = @timeline
    probe = -> { probe_count += 1; timeline.probe }
    state = Kquest::Routing::State.build(conn: conn, quest: quest, phase: boundary,
                                         yielder: probe)
    decision = Kquest::Routing.decide(state)
    # the builder's OWN call count over the same plant: the probe counts exactly the
    # builder's yielder seam calls — a second independent counter answers the same total
    reference = 0
    counter = -> { reference += 1 }
    Kquest::Routing::State.build(conn: conn, quest: quest, phase: boundary, yielder: counter)
    config = @runner.send(:read_config, quest)
    verdict = Kquest::Routing::Actuator.new(conn: conn)
                                     .apply(decision, quest: quest, phase: boundary,
                                            config: config, sink: @runner)
  ensure
    conn.loggers.delete(@timeline)

    assert_equal :pause, decision.act, "the drained band with a staged proposal pauses"
    assert_equal :paused, verdict
    events = @timeline.events
    sqls = events.select { |kind, _| kind == :sql }.map(&:last)
    begins = sqls.each_index.select { |i| sqls[i] =~ /\ABEGIN\b/i }
    commits = sqls.each_index.select { |i| sqls[i] =~ /\ACOMMIT\b/i }
    assert_equal 1, begins.size, "EXACTLY ONE BEGIN for the act"
    assert_equal 1, commits.size, "EXACTLY ONE COMMIT for the act"
    assert_operator commits.first, :>, begins.first, "COMMIT after BEGIN"
    # the window over the ONE timeline's own indexes (probe / publish / stderr ride the
    # SAME array, interleaved among the statements)
    begin_at = events.index { |kind, v| kind == :sql && v =~ /\ABEGIN\b/i }
    commit_at = events.rindex { |kind, v| kind == :sql && v =~ /\ACOMMIT\b/i }
    inside = events[begin_at..commit_at]
    assert_empty inside.select { |kind, _| [:publish, :stderr, :probe].include?(kind) },
                 "zero publish / stderr / probe events inside the BEGIN→COMMIT window"
    refute_equal 0, inside.count { |kind, _| kind == :sql },
                 "the act's writes DO run inside the window"
    # the supervisor's nested pause_quest! transaction: whatever savepoints appear are
    # NAMED and PAIRED (asserted equal by name) — and the nested transaction never opens
    # a second BEGIN (it re-enters the act's ONE transaction) and never rolls back
    saves = sqls.grep(/\ASAVEPOINT (\S+)/) { Regexp.last_match(1) }
    releases = sqls.grep(/\ARELEASE SAVEPOINT (\S+)/) { Regexp.last_match(1) }
    assert_equal saves, releases, "every savepoint is released by name (paired)"
    assert_empty sqls.grep(/\AROLLBACK/i), "no ROLLBACK anywhere in the act"
    assert_equal 1, sqls.count { |s| s =~ /\ABEGIN/i },
                 "the nested pause re-entered the act's ONE transaction (no second BEGIN)"
    assert inside.any? { |kind, v| kind == :sql && v =~ /INSERT INTO "quest_lifecycle_events"/ },
           "the ledgered pause's lifecycle row is written inside the window"
    assert_equal reference, probe_count,
                 "the probe's total equals the builder's own yielder calls"
    assert_operator probe_count, :>=, 1, "the probe is live (the builder yields)"
    assert_equal "paused", conn[:quests].where(id: t[:quest_id]).get(:state),
                 "the act really worked: the quest is paused"
    event = conn[:quest_lifecycle_events].where(quest_id: t[:quest_id]).order(:id).last
    assert_equal "paused", event[:to_state]
    assert_includes event[:note], "PROCESS_STOP: staged-wait", "the ledgered pause note stands"
  end
end
