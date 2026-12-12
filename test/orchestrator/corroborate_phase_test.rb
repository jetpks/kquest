# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/queries/corroborate_queue"

# The depth band's machine (quest restructure stage 2, I20 `corroborate`,
# ENTRY 3 — AC (3)/(4)), re-read at I47 `theta-replaces-mode`: the REAL
# PhaseRunner drives the CODE routing law — the entry by θ
# (depth enters corroborate; balanced enters settle; an unknown θ has no row
# and falls through LOUDLY), the post-agenda hand-off rows (BACKLOG D14: a
# completed decompose round hands off to the band's kind, never the retired
# self-loop), the depth queue's two guards (corroborate-repeat /
# queue-drained-exit) read through the ONE reader, the per-kind boundary
# contract (corroborate does NOT halt on the three zeros; descent-drain
# still does), the shared preamble + the depth question + SETTLE QUEUE +
# CORROBORATE LINES in the assembled prompt, the wildcard rows firing from a
# corroborate phase. The settle_phase_test chassis: planted history is the
# sanctioned direct-insert pattern, corroborate phases carry explicit earlier
# created_at (latest_phase orders created_at DESC). All keyless.
class CorroboratePhaseTest < Minitest::Test
  SNAPSHOT = ("source bytes " * 64).freeze

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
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
  # These rigs prove the `briefing-init → band` transition ROW, and since I51
  # the RELEASE belongs to Finalize: `run_next` returns `:awaiting_briefing`
  # until a briefing is accepted (AC4.3). A finalized quest always owns a phase
  # (`open_session!` mints the binding decompose r1; `sessions.phase_id` is NOT
  # NULL with `fk_sessions_phase` and no production path deletes a phase), so the
  # `phase.nil?` branch is unreachable THROUGH `run_next` — the row is therefore
  # evaluated through the SAME reader `run_next` calls (the zero-argument
  # `resume_decide_and_apply` — the TABLE-ONLY resume boundary, never a copy of
  # the rule), and the release path is proved in
  # `briefing_purpose_test.rb` and `finalize_terminus_test.rb`.
  def enter_from_briefing_init
    @runner.resume_decide_and_apply() { {quest: quest_row, phase: nil, event: "phase_complete"} }
  end

  def preview(event: "phase_complete")
    @runner.preview_boundary(quest_id: @quest_id, event: event)
  end

  def guard_values
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row, phase: nil,
                                          config: read_config, session_id: nil, watcher: nil)
  end

  # The matched row's exit label — read from the CODE routing law by the
  # preview's ordinal (the runner never encodes a label).
  def exit_label(dry)
    ordinal = dry.fetch(:transition).fetch(:ordinal)
    Kquest::Routing::RULES.find { |r| r.ordinal == ordinal }.exit
  end

  # ── the planted corpus (the sanctioned direct-insert pattern) ────────

  def plant_corroborate(round_no: nil, at: Time.now - 600, attempt_no: 1)
    @corroborate_round = (@corroborate_round ||= 0) + 1 unless round_no
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "corroborate",
                         round_no: round_no || @corroborate_round, attempt_no: attempt_no,
                         state: "complete", started_at: at, ended_at: at + 60,
                         created_at: at)
  end

  def plant_decompose(at: Time.now - 600)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                         round_no: 1, attempt_no: 1, state: "complete",
                         started_at: at, ended_at: at + 60, created_at: at)
  end

  # Find-or-create: uq_chapters_quest_position (the settle queue and the
  # lines listing share the chapter a claim is linked under).
  def chapter(position: 1, title: "the chapter", state: "active")
    existing = conn[:chapters].where(quest_id: @quest_id, position: position).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # The text carries the seq: uq_claims_quest_canonical.
  def claim(seq: nil, text: "a bare fixture claim")
    seq ||= (@seq += 1)
    @seq = seq if seq > @seq
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(
                           SecureRandom.bytes(12))[0, 10])
  end

  # An open need FILED BESIDE a chapter — the settle side of both queues.
  def plant_need(seq:, position: 1, need: "an owed question")
    claim_id = claim(seq: seq, text: "a need's claim")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                   claim_id: claim_id, need: need,
                                   uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: plant_corroborate,
                                   chapter_id: chapter(position: position),
                                   chapter_set_by: "operator")
    claim_id
  end

  # I57: an owed question whose claim reads zeros-clean at a DECOMPOSE
  # boundary — anchored (an evidence edge) and typed-terminal (closing it
  # later never makes it bare). The queue readers read neither, so the queues
  # move exactly as the raw need would.
  def file_owed_need(position: 1, need: "an owed question")
    seq = conn[:claims].where(quest_id: @quest_id).max(:quest_seq).to_i + 1
    claim_id = claim(seq: seq, text: "an owed need's claim")
    snapshot = "an owed need's anchored source".ljust(64, ".")
    minted = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: minted[:id], reading: "a reading",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: claim_id, position: 1)
    conn[:claims].where(id: claim_id).update(terminal_type: "primary-empirical",
                                             terminal_basis: "fixture")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id,
                                   claim_id: claim_id, need: "#{need} ##{claim_id[-8..]}",
                                   uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: conn[:phases].where(quest_id: @quest_id)
                                                                     .order(Sequel.desc(:created_at), Sequel.desc(:id)).first[:id],
                                   chapter_id: chapter(position: position),
                                   chapter_set_by: "operator")
    claim_id
  end

  # A claim linked under a chapter with neither terminal nor derivation —
  # the settle queue's claims side (also the bare-claim boundary fixture).
  def plant_open_claim(seq: 1, position: 1)
    claim_id = claim(seq: seq)
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id,
                                 chapter_id: chapter(position: position),
                                 claim_id: claim_id, role: "supporting")
    claim_id
  end

  # A staged source with its typed independence field (the fixture's
  # declarer is the model).
  def source(independence_kind: "unknown", independence_of: nil)
    minted = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: SNAPSHOT, title: "a fixture source")
    conn[:sources].where(id: minted[:id])
                   .update(independence_kind: independence_kind,
                           independence_of: independence_of,
                           independence_set_by: independence_of ? "model" : "unknown")
    minted
  end

  # An OWED LINE under a chapter: an accumulation whose two terminal
  # parents reach two sources, one deriving from the other — ONE channel
  # (the depth queue's fixture; corroborate_queue_test pins the semantics).
  def plant_line(position: 1, title: "the chapter")
    root = claim(text: "P: the accumulated claim")
    first = source(independence_kind: "independent")
    copy = source(independence_kind: "derives-from", independence_of: first[:id])
    [first, copy].each_with_index do |src, i|
      parent = claim(text: "a terminal parent")
      conn[:claims].where(id: parent).update(terminal_type: "primary-empirical",
                                             terminal_basis: "fixture")
      evidence_id = conn[:evidence].insert(
        user_id: @user_id, quest_id: @quest_id, source_id: src[:id], reading: "a reading",
        byte_start: i * 16, byte_end: i * 16 + 8, snapshot_byte_count: SNAPSHOT.bytesize
      )
      conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id,
                                   evidence_id: evidence_id, relation: "supports",
                                   claim_id: parent, position: 1)
      conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id,
                                      claim_id: root, parent_claim_id: parent,
                                      position: i + 1, kind: "accumulation", kind_set_by: "model")
    end
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id,
                                 chapter_id: chapter(position: position, title: title),
                                 claim_id: root, role: "supporting")
    root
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

  def stage_agenda(role: "agenda")
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "agenda bytes", role: role, title: "the staged agenda")
  end

  # The config tables are swept by the teardown cleanup (the shared-db
  # law): the prompt tests re-heal the seeded rows through the seeds file
  # itself (the drain rig's reload_seeds pattern — the corroborate task-text
  # row is seeded from config/db/seeds.rb like every other row), then call
  # the standing preamble helper (I19: every contract-assembly setup does).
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

  # ── (i) the entry edge, by θ ────────────────────────────────────────

  def test_a_depth_quest_enters_corroborate_from_the_staged_agenda
    stage_agenda
    conn[:quests].where(id: @quest_id).update(theta: "depth")
    fresh_runner

    dry = preview
    assert_equal "corroborate", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "autonomy-handoff", exit_label(dry), "the depth entry row's exit label"

    verdict = enter_from_briefing_init

    assert_equal :entered, verdict
    minted = conn[:phases].where(quest_id: @quest_id).to_a
    assert_equal %w[corroborate], minted.map { |r| r.fetch(:kind) },
                 "the entry row briefing-init → corroborate fires (autonomy-handoff)"
    assert_equal "pending", minted.first.fetch(:state)
    assert_equal 1, minted.first.fetch(:round_no)
    assert_equal "depth", conn[:quests].where(id: @quest_id).get(:theta),
                 "the θ the operator set is the quest's own — the row reads it, never rewrites it"
  end

  def test_a_balanced_quest_still_enters_settle
    stage_agenda

    verdict = enter_from_briefing_init

    assert_equal :entered, verdict
    assert_equal %w[settle], conn[:phases].where(quest_id: @quest_id).select_map(:kind),
                 "the balanced band's entry row serves it (the column default)"
  end

  # The third θ: breadth enters the breadth band's kind on the same no-phase
  # path, and the entry is a ROW's decision (the guard names quest_theta),
  # never a Ruby table in the runner.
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
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
  end

  # ── (ii) the post-agenda hand-off (BACKLOG D14) ──────────────────────

  # I01 DR-29 (2026-12-04 — the second fresh quest's premature synthesis,
  # note-20261204T0855Z §9(d)), re-read at I47: the hand-off is reached only
  # at v_decompose_remaining = 0 for EVERY θ (BRIEF §6 L3) — while any staged
  # source is unmined the decompose round REPEATS.
  def test_a_completed_decompose_round_with_sources_unmined_repeats_for_every_theta
    plant_decompose
    stage_agenda(role: "citable") # unmined citable: the counter is > 0

    dry = preview
    assert_equal "decompose", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "counter-exit", exit_label(dry)

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict
    assert_equal %w[decompose decompose], conn[:phases].where(quest_id: @quest_id)
                                                 .order(:created_at).select_map(:kind),
                 "the build loops — DR-29's repeat row, above the θ hand-off"
  end

  def test_a_completed_decompose_round_hands_a_mined_balanced_quest_off_to_settle
    source = stage_agenda(role: "citable")
    conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id, source_id: source[:id],
                           reading: "a reading", byte_start: 0, byte_end: 5,
                           snapshot_byte_count: "agenda bytes".bytesize)
    plant_decompose
    # I57: the hand-off carries `v_settle_queue > 0` — the band is entered
    # only when it OWES work, so the plant files one owed question (anchored
    # and typed-terminal: decompose is not zeros-exempt)
    file_owed_need

    dry = preview
    assert_equal "settle", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "autonomy-handoff", exit_label(dry)

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict
    assert_equal %w[decompose settle], conn[:phases].where(quest_id: @quest_id)
                                                 .order(:created_at).select_map(:kind),
                 "the owed question entered, the mined agenda behind it — the band's kind"
  end

  def test_a_completed_decompose_round_hands_a_depth_quest_off_to_corroborate
    source = stage_agenda(role: "citable")
    # mined: the loop is θ-free, so the build must hold before any band hands off
    conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id, source_id: source[:id],
                           reading: "a reading", byte_start: 0, byte_end: 5,
                           snapshot_byte_count: "agenda bytes".bytesize)
    plant_decompose
    conn[:quests].where(id: @quest_id).update(theta: "depth")
    file_owed_need
    fresh_runner

    dry = preview
    assert_equal "corroborate", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "autonomy-handoff", exit_label(dry)

    verdict = @runner.run_next(@quest_id)

    assert_equal :entered, verdict
    assert_equal %w[decompose corroborate], conn[:phases].where(quest_id: @quest_id)
                                                      .order(:created_at).select_map(:kind),
                 "the owed question entered, the mined agenda behind it — the depth band's hand-off wins"
  end

  # ── (iii) the depth queue's two guards ───────────────────────────────

  def test_corroborate_repeats_while_the_depth_queue_owes_work
    plant_line # one owed line: v_corroborate_queue = 1 > 0
    phase_id = plant_corroborate
    next_round = conn[:phases].where(quest_id: @quest_id, kind: "corroborate").count + 1

    dry = preview
    assert_equal "corroborate", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "corroborate-repeat", exit_label(dry)

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    minted = conn[:phases].where(quest_id: @quest_id, kind: "corroborate", state: "pending").first
    refute_nil minted, "corroborate-repeat minted the next round"
    assert_equal next_round, minted.fetch(:round_no)
  end

  def test_corroborate_drains_to_synthesis_when_the_depth_queue_is_empty
    phase_id = plant_corroborate(round_no: 1) # no needs, no open claims, no owed lines

    dry = preview
    assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "queue-drained-exit", exit_label(dry)

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis", state: "pending").first,
               "queue-drained-exit: the report is owed"
    assert_empty conn[:phases].where(quest_id: @quest_id, kind: "corroborate", state: "pending").to_a
  end

  def test_the_settle_side_alone_keeps_the_depth_queue_owed
    plant_need(seq: 2, position: 1, need: "the owed question") # one need, no lines
    phase_id = plant_corroborate

    dry = preview
    assert_equal "corroborate-repeat", exit_label(dry),
                 "the depth queue is the settle side PLUS the lines"

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "corroborate", state: "pending").first,
                 "a filed need repeats the depth kind"
  end

  # ── (iv) the per-kind boundary contract ──────────────────────────────

  def test_corroborate_does_not_halt_on_the_three_zeros_and_repeats
    claim # the bare claim: no terminal, no derivation, no open entry
    plant_line # v_corroborate_queue = 1 > 0
    phase_id = plant_corroborate

    dry = preview
    assert_equal 1, dry.fetch(:zeros).fetch(:bare_claims), "the zeros stay COMPUTED"
    assert_equal true, dry.fetch(:zeros_ok), "the KIND is exempt — the zeros never halt it"
    assert_equal :green, dry.fetch(:verdict)
    assert_nil dry.fetch(:failing), "nothing is failing — the queue is what is owed"

    verdict = boundary(phase_id)

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "corroborate", state: "pending").first,
                 "corroborate-repeat still mints the next round under a red sweep"
  end

  def test_the_same_bare_claim_still_refuses_a_descent_drain_boundary_into_remediate
    plant_open_claim # the SAME bare claim under a descent-drain phase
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

    verdict = boundary(drain_id)

    # I30 (I01 DR-32): the refusal is still LOUD and still refuses — but the
    # table now routes it into a fresh remediate round instead of stopping.
    assert_equal :entered, verdict, "graph_invalid routes to remediate"
    assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "remediate").first
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line
    assert_includes line, "the three-zeros sweep refused the boundary"
    assert_includes line, "route: graph-remediate"
  end

  # ── (v) the prompt: preamble, the question, the settle queue, the lines ─

  def test_task_text_is_preamble_then_question_then_settle_queue_then_corroborate_lines
    seed_prompt_rows
    plant_need(seq: 2, position: 1, need: "the owed question")
    root = plant_line
    phase_id = plant_corroborate
    instructions = instructions_for(phase_id)

    preamble_at = instructions.index("TASK: THE SYSTEM (every work phase carries this preamble")
    refute_nil preamble_at, "the shared preamble rides EVERY kind's task text, FIRST"
    question_at = instructions.index("what independent LINES support P?")
    refute_nil question_at, "the depth question follows the preamble"
    refute_includes instructions, "does this warrant P?",
                    "the settle question does not ride the depth kind's prompt"
    settle_at = instructions.index("SETTLE QUEUE (1 owed): NEEDS: ")
    refute_nil settle_at, "the settle side is listed with its honest count"
    lines_at = instructions.index("CORROBORATE LINES (1 owed): K")
    refute_nil lines_at, "the lines side follows, with its own honest count"
    line_at = instructions.index(
      "K#{conn[:claims].where(id: root).get(:quest_seq)} P: the accumulated claim #" \
      "#{conn[:claims].where(id: root).get(:quest_seq)} (accumulation, 1 channel, " \
      "under ch.1 \"the chapter\")"
    )
    refute_nil line_at,
                "K<seq> <text> (<kind>, <channels> channel(s), under ch.<position> \"<title>\")"
    refute_includes instructions, "CORROBORATE LINES (2 owed)",
                    "the header counts the owed LINES, never the settle side again " \
                    "(one line is listed, one is owed — no silent truncation)"
    assert_operator preamble_at, :<, question_at, "preamble first, asserted by index"
    assert_operator question_at, :<, settle_at, "then the depth question"
    assert_operator settle_at, :<, lines_at, "then the SETTLE QUEUE listing"
    assert_operator lines_at, :<, line_at, "then the CORROBORATE LINES listing"
  end

  def test_the_corroborate_lines_listing_is_honest_when_empty_and_when_capped
    seed_prompt_rows
    assert_includes instructions_for(plant_corroborate), "CORROBORATE LINES (0 owed): none owed",
                    "the empty list says so"

    conn[:tool_config].where(key: "ui.listing_cap.frontier").update(num_value: 1)
    plant_line(position: 2, title: "the second chapter")
    plant_line(position: 1)
    instructions = instructions_for(plant_corroborate)
    assert_match(/CORROBORATE LINES \(2 owed\): K\d+ P: the accumulated claim #\d+ /, instructions)
    assert_match(/ \(accumulation, 1 channel, under ch\.2 "the second chapter"\); \(\+1 more\)\z/,
                 instructions, "quest_seq order, capped at the frontier cap with the honest (+N more)")
  end

  def test_the_corroborate_prompt_teaches_the_contract_it_runs_under
    seed_prompt_rows
    instructions = instructions_for(plant_corroborate)

    assert_includes instructions,
                    "GRAPH ZERO LAWS: the boundary's three-zeros sweep does NOT halt this phase kind"
    refute_includes instructions, "demands bare_claims=0",
                    "the depth kind is TAUGHT its contract, never the refusal"
  end

  # ── (vi) the wildcards fire from a corroborate phase ─────────────────

  def test_the_wildcard_budget_row_fires_from_a_corroborate_phase
    plant_corroborate(round_no: 1)
    phase_id = plant_corroborate(round_no: 2)
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2, phase_id)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("modes" => { "quest.web_call_budget" => "hard" })))
    fresh_runner

    verdict = boundary(phase_id, event: "budget_exhausted")

    assert_equal :entered, verdict
    refute_nil conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first,
               "the any-work-phase budget_exhausted row fires (route-to-synthesis — the declared interim)"
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line, "the SR-02 stop event is loud"
    assert_match(/route: route-to-synthesis/, line)
  end

  def test_the_phase_cap_row_still_routes_from_a_corroborate_phase
    phase_id = plant_corroborate(round_no: 1)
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

  def test_the_retry_cap_row_reaches_paused_from_a_corroborate_phase
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                    JSON.generate("phase.retry_cap" => 1)))
    phase_id = plant_corroborate(round_no: 1, attempt_no: 2) # 2 > 1

    verdict = boundary(phase_id, event: "retry_cap_exhausted")

    assert_equal :paused, verdict, "the any-phase retry row (any-phase now includes corroborate)"
    assert_equal "paused", conn[:quests].where(id: @quest_id).get(:state)
  end

  # ── (vii) the guard reads the one reader ─────────────────────────────

  def test_v_corroborate_queue_resolves_through_the_one_reader
    values = guard_values
    assert_equal 0, values.value("v_settle_queue")
    assert_equal 0, values.value("v_corroborate_queue"), "a fresh quest owes nothing"
    # The RULES' own law (the dying seam's re-aim): the repeat and drain rows'
    # guard TEXT is the parse's truthiness law, and their PREDICATES read the
    # same ONE reader over a built State.
    repeat = Kquest::Routing::RULES.find { |r| r.name == "repeat@corroborate" }
    drained = Kquest::Routing::RULES.find { |r| r.name == "queue-drained-exit@corroborate" }
    assert_equal "v_corroborate_queue > 0", repeat.guard
    assert_equal "v_corroborate_queue = 0 AND quest_stop = scope-complete", drained.guard
    state = Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: nil,
                                         event: "phase_complete")
    assert_equal false, repeat.predicate.call(state)
    assert_equal true, drained.predicate.call(state)

    plant_line # one owed line, settle side empty
    values = guard_values
    assert_equal 0, values.value("v_settle_queue")
    assert_equal 1, values.value("v_corroborate_queue"), "settle (0) + the one line"
    assert_equal Kquest::Queries::CorroborateQueue.new(conn: conn).count(quest_id: @quest_id),
                 values.value("v_corroborate_queue"), "the guard and the prompt read ONE reader"
    state = Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: nil,
                                         event: "phase_complete")
    assert_equal true, repeat.predicate.call(state)
    assert_equal false, drained.predicate.call(state),
                 "the drained row stops firing once the queue owes"

    plant_need(seq: 99, position: 1) # the settle side joins
    values = guard_values
    assert_equal 1, values.value("v_settle_queue")
    assert_equal 2, values.value("v_corroborate_queue"), "settle (1) + the line (1)"
  end
end
