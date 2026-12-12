# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require "kernel/sync"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../support/mock_exa_server"
require_relative "../../lib/kquest/orchestrator/quest_worker"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/worker_registry"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/ui/operator_write"

# The keyless full-stack briefing exchange (I18 Spec Part 1.11 / AC8): the
# operator session is opened through the LANDED door (OperatorWrite), a turn
# is ENQUEUEed (a direct `briefing_turns` row — the door law is the UI
# lane's), and the QUEST WORKER consumes it and drives the agent half through
# the engine loop bound to the OPERATOR session: a scripted web_search →
# agenda_stage (the exa mock serves the fetch) → propose → text
# final. Asserts the row flip, the transcript lines (operator + tool +
# final), the audited tool_calls, the role-agenda source, the merged
# `phases.result`, the usage_events spend rows, and then BOTH sign-off tails:
# with agenda staged the next worker tick runs decompose autonomously (the
# hand-off); without agenda the worker returns :awaiting_briefing (honest).
# The I13 injected-sink pattern reads the transcript back (the MemorySink is
# per-instance in test — Grounds §4.3).
class BriefingExchangeTest < Minitest::Test
  # briefing_exchange — the runner's load_quest beside the worker's own queries (nfields/cmd_tuples for nil)
  non_transactional! "the runner's load_quest beside the worker's own queries (nfields/cmd_tuples for nil)"

  PAGE = {"url" => "https://example.test/briefing-primer",
          "title" => "The briefing primer",
          "text" => "The momentum decay horizon is measurable out of sample."}.freeze

  class VerdictSpy < SimpleDelegator
    attr_reader :verdicts

    def initialize(runner)
      super
      @verdicts = []
    end

    def run_next(quest_id)
      verdict = __getobj__.run_next(quest_id)
      @verdicts << verdict
      verdict
    end
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @completions = MockCompletionsServer.new.start
    @exa = MockExaServer.new.start
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client

    # The injected sink (the I13 pattern): every ledger this test's worker
    # builds appends into ONE shared sink — the read-back seam. (Captured in
    # a local: define_method's closure binds the local, not the singleton's
    # ivar space.)
    @shared_sink = Kquest::Engine::TranscriptLedger::MemorySink.new
    shared_sink = @shared_sink
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:i18_original_build_sink,
                                                                  :build_sink)
    Kquest::Engine::TranscriptLedger.singleton_class.define_method(:build_sink) { shared_sink }

    mint_config_rows
  end

  def teardown
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:build_sink,
                                                                  :i18_original_build_sink)
    Kquest::Engine::TranscriptLedger.singleton_class.remove_method(:i18_original_build_sink)
    @completions&.stop
    @exa&.stop
    Sync { @registry&.unregister! }
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # Config data (the standing law: tests upsert their own; the seeds re-heal
  # at the next prepare).
  def mint_config_rows
    {
      "phase_task_text.briefing" =>
        "Converse with the operator to decompose the top-level question.",
      "phase_task_text.decompose" =>
        "Take one or more corpus sources with no evidence nodes yet: cite " \
        "byte-range evidence and claim nodes and seed the frontier.",
      "phase_task_text.synthesis" =>
        "Write the report FROM THE GRAPH.",
      # I21 explore-survey: the breadth hand-off is set aside for this rig's
      # duration (see the test), so no work-kind text is minted here.
      # The SHARED PREAMBLE (quest restructure stage 2, I19): every kind's
      # task text carries it at the ONE load site, so this mint carries it
      # like the kind rows. The arc is unchanged — open_session! mints the
      # decompose round, so the hand-off never consults briefing-init.
      "phase_task_text.system-preamble" =>
        "THE SYSTEM (every work phase carries this preamble — read it first).",
      "tools.web_provider" => nil
    }.each do |key, text|
      conn[:tool_config].where(key: key).delete
      if text
        conn[:tool_config].insert(key: key, text_value: text,
                                  provenance: "test-minted config data")
      end
    end
  end

  def mint_quest_with_machinery(state: "active", topic: "the briefing quest")
    conn[:llm_providers].where(name: "briefing-provider").delete
    conn[:llm_providers].insert(name: "briefing-provider", base_url: @completions.url,
                                api_key_ref: nil, model_id: "briefing-model",
                                context_window: 8192, max_tokens: 512, reasoning: false,
                                max_retries: 0)
    conn[:web_providers].where(name: "briefing-exa").delete
    conn[:web_providers].insert(name: "briefing-exa", base_url: @exa.url, api_key_ref: nil,
                                params: Sequel.lit("'{}'::jsonb"))
    conn[:tool_config].where(key: "tools.web_provider").delete
    conn[:tool_config].insert(key: "tools.web_provider", text_value: "briefing-exa",
                              provenance: "test-minted config data")
    model_config = %w[decompose frontier-build descent synthesis verification]
                   .map { |kind| [kind, "briefing-provider"] }.to_h
    tenancy = OrchestratorFixtures.mint_tenancy(conn, state: state, topic: topic,
                                                web_call_budget: 16,
                                                token_budget: 5_000_000,
                                                spend_budget_usd: 5.0,
                                                process_config: {"quest.frontier_build_max" => 0,
                                                                 "quest.frontier_floor_mass" => 200},
                                                model_config: model_config)
    @user_id = tenancy.fetch(:user_id)
    tenancy.fetch(:quest_id)
  end

  def worker_for(quest_id)
    @registry ||= Kquest::Orchestrator::WorkerRegistry.new(redis: @redis, kind: "quest",
                                                           quest_id: quest_id, prefix: @prefix)
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn, liveness: @registry)
    publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    watcher = Kquest::Orchestrator::TranscriptWatcher.new(
      quest_id: quest_id, publisher: publisher, config: Kquest::Engine.config(conn)
    )
    projector = Kquest::Orchestrator::LedgerProjector.new(conn: conn, publisher: publisher)
    runner = VerdictSpy.new(Kquest::Orchestrator::PhaseRunner.new(
                              conn: conn, supervisor: supervisor, publisher: publisher,
                              registry: @registry, watcher: watcher
                            ))
    @spy = runner
    Kquest::Orchestrator::QuestWorker.new(conn: conn, quest_id: quest_id, registry: @registry,
                                          supervisor: supervisor, runner: runner,
                                          watcher: watcher, projector: projector,
                                          sleeper: ->(_s) {})
  end

  def await!(what, limit: 400)
    deadline = limit
    until yield
      deadline -= 1
      raise Minitest::Assertion, "timed out waiting for #{what}" if deadline.zero?

      Async::Task.current.sleep(0.05) # the poll interval of a bounded wait on a REAL child process (the signoff tails) — the event is the condition, never the clock
    end
  end

  # The LAST text-carrying `final` line's text. `TranscriptLedger#append_turn`
  # writes a `final` line for EVERY turn, so "a final exists" is already true
  # after turn 1's tool-use completion — whose `message.content[0]` has no
  # "text" part — and the closing text is only the last final that CARRIES
  # one. Gating on anything weaker is the 2026-11-29 race this file records
  # twice.
  def closing_text(lines)
    line = lines.reverse.find do |l|
      l["type"] == "final" && l.dig("message", "content", 0, "text").is_a?(String)
    end
    line && line.dig("message", "content", 0, "text")
  end

  # ── the full-stack exchange + the autonomy hand-off ────────────────────

  def test_the_keyless_exchange_and_both_signoff_tails
    quest_id = mint_quest_with_machinery
    # I20 corroborate (I01 DR-25) ran this rig under a mode whose kind had
    # not landed. I21 explore-survey: EVERY mode hands off from decompose, and
    # this rig's scripted completions spy cannot drive a work-kind round (I20
    # measured a settle round at 317 s; the I21 explore round never reaches
    # its first completions call) — so the rig's tail rides the CODE router's
    # own decompose → synthesis terminus (rule 54): the tail accepts the
    # second staged proposal and declares both chapters built so the drained
    # route is the first live match.
    # It proves the PRE-HAND-OFF machinery: the exchange, the sign-off, the
    # release, the loud pause. The hand-off itself is proven on the real
    # runner for every θ (explore_phase_test, theta_boundary_test) and for
    # the loop's own machinery (phase_runner_test).
    # I47 `theta-replaces-mode` made the decompose phase_complete family the
    # two θ-free loop rows plus the three θ hand-offs. I57
    # `build-yields-to-owed` grows it to TWELVE: the three re-guarded θ
    # hand-offs (`quest_theta = <θ> AND v_<band>_queue > 0`), the three θ-free
    # owed-band rows, churn's map-promote, the two loop rows (now BELOW the
    # hand-offs — the loop is the last resort), and the three termini
    # (staged-wait → queue-drained-exit → map-empty-exit) — all keyed on the
    # live dial/counters and none on `bare_claims` (that is the legacy block
    # below them). The COUNT is the five-minute-hang tripwire: a new decompose
    # row the selector caught silently would loop the scripted round forever —
    # here it fails the count, loudly, before the worker starts. (The retired
    # table's excise-and-restore trick died WITH the table; the family is code.)
    assert_equal 12,
                 Kquest::Routing::RULES.count { |r| r.from == "decompose" && r.event == "phase_complete" },
                 "3 re-guarded θ hand-offs + 3 θ-free owed-band rows + churn's map-promote " \
                 "+ the 2 loop rows + the 3 termini (I57 §S1.3's decompose block)"
    # I56 re-entry: the §S5.1 in-turn finish refusal refuses this rig's
    # text-only synthesis ending by design (no standing bound version) and the
    # exhausted script then answers empty completions — each retry slept the
    # production drain window `engine.transport_drain_s` (45 s, seven of them
    # ≈ the 317 s this file cost the I56 verdict). A hermetic mock has no
    # pooled stream to drain: the window is 0 for the rig's duration
    # (restored in ensure beside the hand-off rows).
    drain_was = conn[:engine_config].where(key: "engine.transport_drain_s").get(:value)
    conn[:engine_config].where(key: "engine.transport_drain_s").update(value: 0)
    conn[:quests].where(id: quest_id).update(theta: "breadth")
    user = conn[:users].where(id: @user_id).first

    Sync do
      # The LANDED open door (the seizure; mode interactive, driver operator,
      # the decompose round-1 mint).
      session = Kquest::Ui::OperatorWrite.open_session!(conn, user: {id: user.fetch(:id),
                                                                     username: user.fetch(:username)},
                                                        quest: conn[:quests].where(id: quest_id).first,
                                                        purpose: "briefing")
      @session_id = session.fetch(:id)

      # ENQUEUE (a direct row — the write door is the UI lane's).
      conn[:briefing_turns].insert(user_id: @user_id, quest_id: quest_id,
                                   session_id: @session_id, seq: 1,
                                   body: "search for a momentum-decay primer, stage it, " \
                                         "and write our two questions")

      @completions.script([
        {type: :tool_use, tool_calls: [{id: "ix1", name: "web_search",
                                        arguments: {query: "momentum decay primer"}}]},
        {type: :tool_use, tool_calls: [{id: "ix2", name: "agenda_stage",
                                        arguments: {url: PAGE.fetch("url"),
                                                    title: PAGE.fetch("title")}}]},
        {type: :tool_use, tool_calls: [{id: "ix3", name: "propose",
                                        arguments: {question: "What is the decay horizon?",
                                                    title: "What is the decay horizon?",
                                                    expansion: "refinement",
                                                    reason: "the topic's first cut",
                                                    topic: "Momentum decay"}}]},
        {type: :tool_use, tool_calls: [{id: "ix4", name: "propose",
                                        arguments: {question: "How fast does it decay?",
                                                    title: "How fast does it decay?",
                                                    expansion: "aspect",
                                                    reason: "the same topic, measured",
                                                    operator_asked: true}}]},
        {type: :text, content: "Staged the primer and recorded two questions — refine anything?"},
        {type: :text, content: "the scripted decompose attempt is complete"},
        {type: :text, content: "the scripted synthesis attempt is complete"}
      ])
      @exa.script([
        {type: :results, results: [PAGE]}, # the search
        {type: :results, results: [PAGE]}  # the staging fetch (contents)
      ])

      # The WORKER (the §8 loop law: the agent half of the chat). The
      # controller signs off once the exchange is durable; the worker's next
      # tick takes the autonomy hand-off; the arc ends at the loud pause (the
      # tail's synthesis boundary has no standing report — the in-turn finish
      # refusal retries until SR-08's retry cap pauses: SR-08 owns the
      # escalation, never P-NOREPORT), which exits the worker.
      worker = worker_for(quest_id)
      worker_task = Async { worker.run }

      await!("the exchange to consume the turn") do
        conn[:briefing_turns].where(session_id: @session_id).get(:state) == "consumed"
      end
      await!("the exchange to land the staged rows") do
        conn[:chapters].where(quest_id: quest_id, state: "proposed").count == 2
      end
      # And the CLOSING text. The base awaited the questions carrier (the
      # `phases.result` write at turn end); §S5.2 deletes that write, so the
      # wait moves to the same turn-end fact in the transcript — the last
      # TEXT-CARRYING final, not merely "a final" (every turn appends one).
      # The rows land on the fourth call, the closing text one completion
      # later: a synchronous read here sees four tool_results and the
      # tool-use turn's final, whose content[0] has no text at all.
      await!("the exchange to land the closing text") do
        blob = @shared_sink.read("sessions/#{@session_id}/transcript.jsonl")
        lines = blob.to_s.split("\n").filter_map { |l| JSON.parse(l) rescue nil }
        closing_text(lines).to_s.include?("Staged the primer")
      end

      # ── the exchange's durable receipts ─────────────────────────────────
      row = conn[:briefing_turns].where(session_id: @session_id).first
      assert_equal "consumed", row.fetch(:state)
      refute_nil row.fetch(:consumed_at)

      tools = conn[:tool_calls].where(session_id: @session_id).order(:seq).select_map(:tool)
      assert_equal %w[web_search agenda_stage propose propose], tools
      assert conn[:tool_calls].where(session_id: @session_id).to_a.all? { |r| r[:ok] },
             "the audited tool_calls (session-attributed, ok=true)"

      # I50 `proposal-unit`: the proposals are ROWS and `phases.result` carries
      # NO `topic_questions` key — the carrier stops being written (§S5.2).
      staged = conn[:chapters].where(quest_id: quest_id, state: "proposed").order(:position).to_a
      assert_equal ["What is the decay horizon?", "How fast does it decay?"],
                   staged.map { |c| c[:intent] }
      carrier = conn[:phases].where(quest_id: quest_id, kind: "decompose", round_no: 1)
                             .get(Sequel.lit("result::text"))
      refute(carrier && JSON.parse(carrier).key?("topic_questions"),
             "the carrier stops being written: an agent's questions are proposals now")

      source = conn[:sources].where(role: "agenda").first
      refute_nil source, "the role-agenda source exists (content-addressed)"
      assert source.fetch(:urn).start_with?("kb:src:")
      assert_equal conn[:quests].where(id: quest_id).get(:topic), "Momentum decay"

      # I01 DR-29 (2026-12-04): the staged agenda source now COUNTS toward
      # v_decompose_remaining (role is provenance, never a citation
      # permission — R-003). The scripted decompose round mines nothing, so
      # under the legacy arc the counter-exit row would loop decompose
      # forever; the rig mines the staged primer on the round's behalf so the
      # arc advances exactly as this test documents (frontier rounds
      # exhausted → synthesis → the loud pause).
      conn[:evidence].insert(user_id: @user_id, quest_id: quest_id, source_id: source[:id],
                             reading: "the primer's opening claim", byte_start: 0,
                             byte_end: [8, source[:snapshot_byte_count]].min,
                             snapshot_byte_count: source[:snapshot_byte_count])
      assert_equal 0, (conn[:v_decompose_remaining].where(quest_id: quest_id).get(:unmined_citable) || 0),
                     "the staged primer is mined — the legacy arc's counter reads 0"

      # The spend rows are AWAITED, never raced (the 2026-11-29 flake,
      # surfaced by the parallel suite's load): the closing-text await above
      # gates on the transcript, and the last turn's usage row commits in
      # its own transaction — a synchronous read here can see the turn's
      # effects with the fourth row still in flight.
      await!("the spend ledger rows to land (D10)") do
        conn[:usage_events].where(quest_id: quest_id).count >= 4
      end
      assert_operator conn[:usage_events].where(quest_id: quest_id).count, :>=, 4,
                      "the spend ledger rows landed (D10)"

      blob = @shared_sink.read("sessions/#{@session_id}/transcript.jsonl")
      refute_nil blob, "the transcript blob carries the exchange"
      lines = blob.split("\n").filter_map { |l| JSON.parse(l) rescue nil }
      assert_equal "operator", lines.first["type"]
      assert_includes lines.first["body"], "search for a momentum-decay primer"
      assert_equal 4, lines.count { |l| l["type"] == "tool_result" },
                   "four scripted calls (search, stage, propose, propose)"
      final = closing_text(lines)
      assert_includes final, "Staged the primer"

      # ── the wrong door does not release the pen (AC4.3) ──────────────────
      # The base's tail: the SIGN-OFF was the hand-off — the next tick took the
      # autonomy path because `agenda_staged` was true. I51 `briefing-pen` moves
      # the release to Finalize (note §2.6, D4), so the sign-off now ends the
      # session and the quest STAYS in briefing: the worker's next verdict is
      # `:awaiting_briefing` and NOTHING runs beneath it.
      await!("the worker to hold while the operator session is open") do
        @spy.verdicts.include?(:briefing_hold)
      end
      Kquest::Ui::OperatorWrite.end_session!(conn, quest_id: quest_id)
      refute_nil conn[:sessions].where(id: @session_id).get(:ended_at), "the sign-off ends"

      verdict = worker_task.wait
      assert_equal :awaiting_briefing, verdict,
                   "the sign-off is NOT the terminus — the quest stays in briefing"
      assert_includes @spy.verdicts, :briefing_ran, "the worker served the queue"
      assert_includes @spy.verdicts, :briefing_hold,
                      "the worker held while the operator session was open"
      decompose = conn[:phases].where(quest_id: quest_id, kind: "decompose", round_no: 1).first
      assert_nil decompose.fetch(:started_at),
                 "no phase ran beneath the sign-off: Finalize is the release"
      assert_equal "active", conn[:quests].where(id: quest_id).get(:state)
      assert Kquest::Queries::BriefingState.new(conn: conn).awaiting?(quest_id: quest_id)
      assert_nil conn[:sessions].where(quest_id: quest_id).get(:finalized_at),
                 "nothing was accepted — closing a briefing is not finalizing one"

      # ── Finalize: the one door that accepts the skeleton ────────────────
      # Reopen the briefing, ACCEPT one staged chapter with the operator's own
      # verb (`dispose` through the audited funnel), then Finalize: the two
      # stamps and the dead letter, and NOTHING else.
      reopened = Kquest::Ui::OperatorWrite.open_session!(
        conn, user: {id: user.fetch(:id), username: user.fetch(:username)},
        quest: conn[:quests].where(id: quest_id).first, purpose: "briefing"
      )
      outcome = Kquest::Ui::OperatorWrite.write!(conn, session: reopened, tool_name: "dispose",
                                                 args: {position: 1, disposition: "accept"})
      assert outcome.fetch(:ok), outcome.fetch(:outcome)
      finalized = Kquest::Ui::OperatorWrite.finalize_briefing!(
        conn, quest_id: quest_id, user: {id: user.fetch(:id), username: user.fetch(:username)}
      )
      refute_nil finalized.fetch(:ended_at), "a finalize both ENDS…"
      refute_nil finalized.fetch(:finalized_at), "…and ACCEPTS"
      assert_equal 1, conn[:chapters].where(quest_id: quest_id, state: "active").count
      assert_equal 1, conn[:chapters].where(quest_id: quest_id, state: "proposed").count,
                   "the second proposal is still STAGED — accepting one is not accepting both"

      # The CODE router's own decompose → synthesis route (rule 54,
      # queue-drained-exit): nothing owed, the build done, nothing staged. So
      # the second staged proposal is accepted through the SAME operator door,
      # and both active chapters carry the γ `chapter_builds` declaration —
      # the coverage query's own first signal; the rig drives no build round.
      reopened2 = Kquest::Ui::OperatorWrite.open_session!(
        conn, user: {id: user.fetch(:id), username: user.fetch(:username)},
        quest: conn[:quests].where(id: quest_id).first, purpose: "briefing"
      )
      outcome2 = Kquest::Ui::OperatorWrite.write!(conn, session: reopened2, tool_name: "dispose",
                                                   args: {position: 2, disposition: "accept"})
      assert outcome2.fetch(:ok), outcome2.fetch(:outcome)
      Kquest::Ui::OperatorWrite.end_session!(conn, quest_id: quest_id)
      decompose_r1 = conn[:phases].where(quest_id: quest_id, kind: "decompose", round_no: 1).first
      conn[:chapters].where(quest_id: quest_id, state: "active").order(:position).each do |c|
        conn[:chapter_builds].insert(user_id: @user_id, quest_id: quest_id, chapter_id: c[:id],
                                     phase_id: decompose_r1[:id], note: "the rig's declaration")
      end
      assert_equal 2, conn[:chapters].where(quest_id: quest_id, state: "active").count
      assert_equal 0, Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: quest_id),
                   "both active chapters are declared built"

      # ── the terminus releases the build: the decompose terminus ─────────
      verdict = worker_for(quest_id).run
      # The arc's honest end: decompose's boundary advances per the CODE
      # router (nothing owed, the build declared, nothing staged → rule 54's
      # queue-drained-exit to synthesis); the synthesis boundary with no
      # standing report ends at the loud pause — the in-turn finish refusal
      # retries until SR-08's retry cap pauses the quest (the tail's pause is
      # SR-08's, never the P-NOREPORT fallback) — the worker exits on its law.
      assert_equal :paused, verdict
      assert_equal "paused", conn[:quests].where(id: quest_id).get(:state)
      assert @spy.verdicts.any? { |v| v == :entered },
             "the decompose terminus entered the next phase (the routing law)"
      decompose = conn[:phases].where(quest_id: quest_id, kind: "decompose", round_no: 1).first
      refute_nil decompose.fetch(:started_at), "the autonomous attempt STARTED the phase"
      refute_nil conn[:phases].where(quest_id: quest_id, kind: "synthesis").first,
                 "the boundary advanced per the routing law"
    ensure
      # the drain window returns too (the row's landed value is the frozen 45;
      # a nil means the set never ran and there is nothing to undo)
      conn[:engine_config].where(key: "engine.transport_drain_s")
                          .update(value: drain_was || 45) if drain_was
    end
    assert_equal 12,
                 Kquest::Routing::RULES.count { |r| r.from == "decompose" && r.event == "phase_complete" },
                 "the CODE family count stands (I57's twelve-row decompose block)"
  end

  # ── the twin: a signed-off, never-finalized briefing still awaits ──────

  def test_signoff_without_staged_agenda_leaves_the_worker_awaiting_briefing
    quest_id = mint_quest_with_machinery
    user = conn[:users].where(id: @user_id).first

    Sync do
      Kquest::Ui::OperatorWrite.open_session!(conn,
                                              user: {id: user.fetch(:id),
                                                     username: user.fetch(:username)},
                                              quest: conn[:quests].where(id: quest_id).first,
                                              purpose: "briefing")
      Kquest::Ui::OperatorWrite.end_session!(conn, quest_id: quest_id)

      # No open operator session and no finalized briefing, decompose r1
      # pending and never started → the worker waits honestly and exits on the
      # verdict (I51: the release is Finalize, not `agenda_staged` and not the
      # sign-off).
      verdict = worker_for(quest_id).run

      assert_equal :awaiting_briefing, verdict
      assert_empty conn[:sessions].where(quest_id: quest_id, ended_at: nil).to_a,
                   "no session launched — the gate is honest, not guessed"
    end
  end
end
