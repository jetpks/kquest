# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# The first work kind's machine (quest restructure stage 2, I19 `settle`,
# AC6): the REAL PhaseRunner drives the routing law as code —
# the per-kind boundary contract (settle does NOT halt on the three zeros;
# descent-drain still does — the asymmetry, both ways), the derived queue's
# two guards (settle-repeat / queue-drained-exit), the shared preamble +
# settle question + SETTLE QUEUE listing in the assembled prompt, the
# kind-aware zero-laws sentence, the wildcard rows firing from a settle
# phase, and the entry edge (report enters settle; a mode whose kind has
# not landed falls through LOUDLY — never into the retired decompose row).
# The drain_phase_test chassis: planted history is the sanctioned
# direct-insert pattern, settle phases carry explicit earlier created_at
# (latest_phase orders created_at DESC). All keyless.
class SettlePhaseTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    fresh_runner
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row
    conn[:quests].where(id: @quest_id).first
  end

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end

  def read_config
    @runner.send(:read_config, quest_row)
  end

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase,
                              config: read_config, event: event)
  end


  # THE ENTRY EDGE AT ITS OWN SEAM (I51 `briefing-pen`, fence extension F-4).
  # These rigs prove the `briefing-init → band` routing LAW, and since I51
  # the RELEASE belongs to Finalize: `run_next` returns `:awaiting_briefing`
  # until a briefing is accepted (AC4.3). A finalized quest always owns a phase
  # (`open_session!` mints the binding decompose r1; `sessions.phase_id` is NOT
  # NULL with `fk_sessions_phase` and no production path deletes a phase), so the
  # `phase.nil?` branch is unreachable THROUGH `run_next` — the row is therefore
  # evaluated through the SAME reader `run_next` calls (the frozen no-argument
  # `resume_decide_and_apply`, never a copy of the rule), and the release path
  # is proved in `briefing_purpose_test.rb` and `finalize_terminus_test.rb`.
  def enter_from_briefing_init
    @runner.resume_decide_and_apply() do
      {quest: quest_row, phase: nil, event: "phase_complete"}
    end
  end

  def preview(event: "phase_complete")
    @runner.preview_boundary(quest_id: @quest_id, event: event)
  end

  # ── the planted corpus (the sanctioned direct-insert pattern) ────────

  # A completed settle phase; created_at is EXPLICIT and strictly earlier
  # than any later mint (latest_phase orders created_at DESC, round_no DESC).
  def plant_settle(round_no: nil, at: Time.now - 600, attempt_no: 1)
    @settle_round = (@settle_round ||= 0) + 1 unless round_no
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                         round_no: round_no || @settle_round, attempt_no: attempt_no,
                         state: "complete", started_at: at, ended_at: at + 60,
                         created_at: at)
  end

  def chapter(position: 1, title: "the chapter", state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def bare_claim(seq:)
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "a bare fixture claim #{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(
                           SecureRandom.bytes(12))[0, 10])
  end

  # An open need FILED BESIDE a chapter — the queue's needs side.
  def plant_need(seq:, position: 1, need: "an owed question")
    claim_id = bare_claim(seq: seq)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                   claim_id: claim_id, need: need,
                                   uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: plant_settle,
                                   chapter_id: chapter(position: position),
                                   chapter_set_by: "operator")
    claim_id
  end

  # A claim linked under a chapter with neither terminal nor derivation —
  # the queue's claims side (also the bare-claim boundary fixture).
  def plant_open_claim(seq:, position: 1, state: "active")
    claim_id = bare_claim(seq: seq)
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id,
                                 chapter_id: chapter(position: position, state: state),
                                 claim_id: claim_id, role: "supporting")
    claim_id
  end

  def web_calls(n, phase_id)
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    n.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id,
                               session_id: session_id, seq: i + 1, tool: "web_search",
                               args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
  end

  def stage_agenda
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "agenda bytes", role: "agenda",
                                     title: "the staged agenda")
  end

  # The config tables are swept by the teardown cleanup (the shared-db
  # law): the prompt tests re-heal the seeded rows through the seeds file
  # itself (the drain rig's reload_seeds pattern).
  def reload_seeds
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def settle_contract(phase_row)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: phase_row,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_row.fetch(:id), model: "test-model"},
      config: read_config
    )
  end

  # ── (i) the per-kind boundary contract ────────────────────────────────

  def test_settle_does_not_halt_on_the_three_zeros_and_repeats
    bare_claim(seq: 1) # the bare claim: no terminal, no derivation, no open entry
    plant_need(seq: 2, position: 1, need: "the owed question") # v_settle_queue = 1 > 0
    phase_id = plant_settle
    next_round = conn[:phases].where(quest_id: @quest_id, kind: "settle").count + 1

    dry = preview
    assert_equal 1, dry.fetch(:zeros).fetch(:bare_claims), "the zeros stay COMPUTED"
    assert_equal true, dry.fetch(:zeros_ok), "the KIND is exempt — the zeros never halt it"
    assert_equal :green, dry.fetch(:verdict)
    assert_nil dry.fetch(:failing), "nothing is failing — the queue is what is owed"

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    minted = conn[:phases].where(quest_id: @quest_id, kind: "settle", state: "pending").first
    refute_nil minted, "settle-repeat minted the next round"
    assert_equal next_round, minted.fetch(:round_no)
  end

  def test_settle_drains_to_synthesis_when_the_queue_is_empty
    phase_id = plant_settle(round_no: 1) # no needs filed, no claims linked

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    minted = conn[:phases].where(quest_id: @quest_id, kind: "synthesis", state: "pending").first
    refute_nil minted, "queue-drained-exit: the report is owed"
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "settle", state: "pending").to_a
  end

  # ── (iii) the asymmetry, both ways ────────────────────────────────────

  def test_other_kinds_still_refuse_on_the_same_bare_claim_into_remediate
    plant_open_claim(seq: 1) # the SAME bare claim under a descent-drain phase
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "descent",
                         round_no: 1, state: "complete", created_at: Time.now - 1200)
    drain_id = conn[:phases].insert(
      user_id: @user_id, quest_id: @quest_id, kind: "descent-drain", round_no: 1,
      state: "complete", started_at: Time.now - 600, ended_at: Time.now - 540,
      created_at: Time.now - 600
    )

    dry = preview
    assert_equal false, dry.fetch(:zeros_ok), "descent-drain keeps the landed halt"
    assert_equal :red, dry.fetch(:verdict)
    assert_equal "three_zeros", dry.fetch(:failing).fetch(:check)
    assert_equal 1, dry.fetch(:zeros).fetch(:bare_claims)

    verdict = boundary(drain_id)

    # I30 (I01 DR-32): the refusal is still LOUD and still refuses — but the
    # table now routes it into a fresh remediate round instead of stopping.
    assert_equal :entered, verdict, "graph_invalid routes to remediate"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "remediate").first
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line, "the loud note names the three-zeros sweep"
    assert_includes line, "the three-zeros sweep refused the boundary"
    assert_includes line, "route: graph-remediate"
  end

  # ── (iv) the prompt: preamble, then the question, then the queue ─────

  def test_task_text_is_preamble_then_question_then_queue
    reload_seeds
    plant_need(seq: 2, position: 1, need: "the owed question")
    phase_id = plant_settle
    instructions = settle_contract(conn[:phases].where(id: phase_id).first)
                       .assemble_context(0).fetch(:instructions)

    preamble_at = instructions.index("TASK: THE SYSTEM (every work phase carries this preamble")
    refute_nil preamble_at, "the shared preamble rides EVERY kind's task text, FIRST"
    question_at = instructions.index("does this warrant P?")
    refute_nil question_at, "the settle question follows the preamble"
    queue_at = instructions.index("SETTLE QUEUE (1 owed): NEEDS: ")
    refute_nil queue_at, "the derived queue is listed with its honest count"
    need_at = instructions =~ /Q\d+ \(K2\) the owed question \(beside ch\.1 "the chapter", root\)/
    refute_nil need_at, "the planted need: Q<n> (K<m>), the need, and the tree position"
    claims_at = instructions.index("SETTLE QUEUE CLAIMS: none open")
    refute_nil claims_at, "the claims side says so when nothing is owed"
    assert_operator preamble_at, :<, question_at, "preamble first, asserted by index"
    assert_operator question_at, :<, queue_at, "then the settle question"
    assert_operator queue_at, :<, need_at, "then the SETTLE QUEUE listing"
    assert_operator need_at, :<, claims_at, "then the claims side"
  end

  def test_a_descent_drain_prompt_carries_the_same_preamble_and_the_landed_zero_laws
    reload_seeds
    plant_open_claim(seq: 1)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "descent",
                         round_no: 1, state: "complete", created_at: Time.now - 1200)
    drain = conn[:phases].insert(
      user_id: @user_id, quest_id: @quest_id, kind: "descent-drain", round_no: 1,
      state: "complete", started_at: Time.now - 600, ended_at: Time.now - 540,
      created_at: Time.now - 600
    )
    instructions = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: drain).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: drain, model: "test-model"},
      config: read_config
    ).assemble_context(0).fetch(:instructions)

    assert_includes instructions,
                    "TASK: THE SYSTEM (every work phase carries this preamble",
                    "the SAME preamble rides the drain kind's task text"
    assert_includes instructions,
                    "GRAPH ZERO LAWS: the boundary's three-zeros sweep demands " \
                    "bare_claims=0, unreferenced=0, dual_arm_claims=0 before a phase " \
                    "may end. DEFINITIONS: ",
                    "every other kind's zero-laws text is byte-identical to the landed line"
  end

  def test_the_settle_prompt_teaches_the_contract_it_runs_under
    reload_seeds
    plant_need(seq: 2)
    phase_id = plant_settle
    instructions = settle_contract(conn[:phases].where(id: phase_id).first)
                       .assemble_context(0).fetch(:instructions)

    assert_includes instructions,
                    "GRAPH ZERO LAWS: the boundary's three-zeros sweep does NOT halt this phase kind"
    refute_includes instructions,
                    "demands bare_claims=0",
                    "the settle kind is TAUGHT its contract, never the refusal"
  end

  def test_the_preamble_row_is_required_at_assembly
    reload_seeds
    saved = conn[:tool_config].where(key: "phase_task_text.system-preamble").to_a
    phase_id = plant_settle(round_no: 1)
    conn[:tool_config].where(key: "phase_task_text.system-preamble").delete
    begin
      error = assert_raises(Kquest::Engine::Error) do
        settle_contract(conn[:phases].where(id: phase_id).first).assemble_context(0)
      end
      assert_includes error.message, "phase_task_text.system-preamble",
                      "the never-raw error names the missing row"
      assert_includes error.message, "seed the row (config/db/seeds.rb)"
    ensure
      conn[:tool_config].where(key: "phase_task_text.system-preamble").delete
      saved.each { |row| conn[:tool_config].insert(row) }
    end
  end

  # ── (v) the wildcards fire from a settle phase ────────────────────────

  def test_the_wildcard_rows_fire_from_a_settle_phase
    plant_settle(round_no: 1)
    phase_id = plant_settle(round_no: 2)
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2, phase_id)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("modes" => { "quest.web_call_budget" => "hard" })))
    fresh_runner

    verdict = boundary(phase_id, event: "budget_exhausted")

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
               "the any-work-phase budget_exhausted row fires (route-to-synthesis)"
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line, "the SR-02 stop event is loud"
    assert_match(/route: route-to-synthesis/, line)
  end

  def test_the_phase_cap_row_still_routes_from_a_settle_phase
    phase_id = plant_settle(round_no: 1)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("quest.max_phases" => 1)))
    fresh_runner
    # 1 launched phase >= the planted cap (SR-01's own config line)

    verdict = boundary(phase_id, event: "phase_cap")

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
               "SR-01's row (any-work-phase, phases_launched >= quest.max_phases) still routes"
  end

  def test_the_retry_cap_row_reaches_paused_from_a_settle_phase
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("phase.retry_cap" => 1)))
    phase_id = plant_settle(round_no: 1, attempt_no: 2) # 2 > 1

    verdict = boundary(phase_id, event: "retry_cap_exhausted")

    assert_equal :paused, verdict, "the any-phase retry row (any-phase now includes settle)"
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state)
  end

  # ── (vi) the entry edge ───────────────────────────────────────────────

  def test_a_balanced_quest_enters_settle_from_the_staged_agenda
    stage_agenda

    verdict = enter_from_briefing_init

    assert_equal :entered, verdict
    minted = conn[:phases].where(quest_id: @quest_id).to_a
    assert_equal %w[settle], minted.map { |r| r.fetch(:kind) },
                 "the entry row briefing-init → settle fires (autonomy-handoff)"
    assert_equal "pending", minted.first.fetch(:state)
    assert_equal "balanced", conn[:quests].where(id: @quest_id).get(:theta),
                 "the balanced band is the column default — the row reads it, it never rewrites it"
  end

  # I47 theta-replaces-mode: the entry edge is the band the resolved θ names,
  # re-read at the boundary — breadth enters explore on the same no-phase path,
  # and the same change is read again at the NEXT boundary (BRIEF §6 L5).
  def test_a_breadth_quest_enters_explore_at_the_entry
    stage_agenda
    conn[:quests].where(id: @quest_id).update(theta: "breadth")
    fresh_runner

    dry = preview
    assert_equal "explore", dry.fetch(:transition).fetch(:to_phase)
    assert_equal :green, dry.fetch(:verdict)

    verdict = enter_from_briefing_init

    assert_equal :entered, verdict, "the breadth entry row fires (autonomy-handoff)"
    assert_equal %w[explore], conn[:phases].where(quest_id: @quest_id).select_map(:kind)
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state),
                 "the quest state is unchanged"
  end

  def test_the_retired_decompose_entry_row_is_gone
    stage_agenda # a balanced quest: only the settle entry row can serve it

    verdict = enter_from_briefing_init

    assert_equal :entered, verdict
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "decompose").to_a,
                 "a report quest never enters decompose from the entry (the row is retired)"
  end

  # ── (vii) the θ guard and the landed guards' zero-delta ──────────────

  def test_the_theta_guard_reads_the_string_comparison
    # the RULES' OWN predicates over literal States (the guard mini-language is
    # gone; the θ band rows carry the string comparison compiled under the
    # landed evaluator's semantics)
    base = Kquest::Routing::Literals.base_state(v_settle_queue: 1, v_corroborate_queue: 1,
                                                v_explore_queue: 1)
    r45 = Kquest::Routing::RULES.find { |r| r.ordinal == 45 }
    r46 = Kquest::Routing::RULES.find { |r| r.ordinal == 46 }
    r47 = Kquest::Routing::RULES.find { |r| r.ordinal == 47 }
    r49 = Kquest::Routing::RULES.find { |r| r.ordinal == 49 }
    assert_equal "quest_theta = balanced AND v_settle_queue > 0", r45.guard
    assert_equal true, r45.predicate.call(base), "θ balanced → settle"
    assert_equal false, r45.predicate.call(base.with(quest_theta: "depth")), "not balanced"
    assert_equal true, r46.predicate.call(base.with(quest_theta: "depth")), "θ depth → corroborate"
    assert_equal true, r47.predicate.call(base.with(quest_theta: "breadth")), "θ breadth → explore"
    # the θ-free owed row fires at every θ (the string comparison never gates it)
    assert_equal "v_corroborate_queue > 0", r49.guard
    assert_equal true, r49.predicate.call(base), "the owed row is θ-free"
    # the terminus axis resolves through the same literal arm, hyphen and all
    # (`scope-complete` is ONE token, never two words around the hyphen)
    r54 = Kquest::Routing::RULES.find { |r| r.ordinal == 54 }
    r55 = Kquest::Routing::RULES.find { |r| r.ordinal == 55 }
    drained = base.with(v_decompose_remaining: 0, v_unbuilt_chapters: 0)
    assert_equal true, r54.predicate.call(drained), "stop scope-complete → the report is owed"
    assert_equal false, r54.predicate.call(drained.with(quest_stop: "churn")), "not scope-complete"
    assert_equal true, r55.predicate.call(drained.with(quest_stop: "churn", v_survey_queue: 0)),
                 "stop churn → the blind-spot terminus"
    assert_equal false, r55.predicate.call(drained), "not churn"
  end

  def test_every_landed_guard_still_evaluates
    # every landed guard's OWN predicate answers a boolean over a literal State
    # (zero-delta: no landed rule's predicate raises)
    Kquest::Routing::RULES.each do |rule|
      verdict = rule.predicate.call(Kquest::Routing::Literals.base_state)
      assert_includes [true, false], verdict,
                      "rule #{rule.ordinal} (`#{rule.guard}`) resolves under the literal " \
                      "state (zero-delta: no landed guard raises under the string-comparison " \
                      "compare)"
    end
  end
end
