# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/orchestrator/event_publisher"

# The ONE dry-run reader (I06-RS A3): preview_boundary runs the boundary's
# checks — the three-zeros sweep, the stop-rule sweep, the transition-table
# match — and returns the frozen REQUIRED-KEY shape, ZERO writes and ZERO
# publishes. The real boundary composes THE SAME reader (the no-drift proof
# is the landed phase_runner battery staying green verbatim).
class PreviewBoundaryTest < Minitest::Test
  # The I70 additive marker prints ONLY from a fully green run of THIS FILE
  # (the Minitest.after_run idiom), column zero.
  RUN_RESULTS = []

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "PREVIEW_STATE_OK members=#{PreviewBoundaryTest::REQUIRED_KEYS.size}"
      $stdout.flush
    end
  end

  # The REQUIRED-KEY shape (Grounds ruling 8) — the frozen cross-lane
  # interface the doors and the guard consume.
  REQUIRED_KEYS = %i[zeros zeros_ok crossed_rules firing_rule transition verdict failing].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def complete_phase(kind)
    round = conn[:phases].where(quest_id: @quest_id, kind: kind).count + 1
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round,
                         state: "complete", started_at: Time.now, ended_at: Time.now)
  end

  def preview(event: "phase_complete")
    @runner.preview_boundary(quest_id: @quest_id, event: event)
  end

  def event_types
    Sync do
      (@redis.call("XRANGE", "#{@prefix}:sse:quest:#{@quest_id}", "-", "+") || [])
        .map { |_id, f| f.each_slice(2).to_h["type"] }
    end
  end

  def mint_claim(seq, text, terminal: nil)
    conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: seq, text: text,
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
      terminal_type: terminal && terminal[:type], terminal_basis: terminal && terminal[:basis]
    )
  end

  def derive(from_id, to_id, position: 1)
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: from_id,
                                    parent_claim_id: to_id, position: position)
  end

  # ── zeros red ─────────────────────────────────────────────────────────

  def test_zeros_red_renders_the_failing_check_with_its_values
    # dual_arm=2 — the incident's exact shape (claims K9/K11 carrying both a
    # terminal and derives_from edges).
    a = mint_claim(1, "the first dual-arm claim",
                   terminal: {type: "primary-empirical", basis: "the shakedown"})
    b = mint_claim(2, "the grounding claim")
    derive(a, b)
    c = mint_claim(3, "the second dual-arm claim",
                   terminal: {type: "primary-empirical", basis: "the shakedown"})
    d = mint_claim(4, "the other grounding claim")
    derive(c, d)
    # I47: every θ hands off, so a completed agenda round HAS a matched row —
    # and the zeros still own the red: the boundary refuses at the sweep (step
    # 1) before the table is consulted, whatever the matched row. I57: with
    # nothing owed and the build done the matched row is the decompose
    # TERMINUS (the scope-complete drained route) — the θ hand-offs now carry
    # `v_<band>_queue > 0`, so an empty band no longer matches.
    conn[:quests].where(id: @quest_id).update(theta: "breadth")
    complete_phase("decompose")

    p = preview

    assert_equal :red, p.fetch(:verdict)
    refute p.fetch(:zeros_ok)
    assert_equal 2, p.fetch(:zeros).fetch(:dual_arm_claims)
    assert_equal 2, p.fetch(:zeros).fetch(:bare_claims),
                 "the two grounding claims carry neither terminal nor derivation nor " \
                 "frontier entry — they are bare (the DEFINITIONS' own reading)"
    assert_equal 4, p.fetch(:zeros).fetch(:unreferenced),
                 "no evidence anchors anywhere — every claim is unreferenced"
    failing = p.fetch(:failing)
    assert_equal "three_zeros", failing.fetch(:check)
    assert_includes failing.fetch(:values), "dual_arm_claims=2"
    assert_includes failing.fetch(:values), "bare_claims=2"
    assert_includes failing.fetch(:values), "unreferenced=4"
    assert_nil p.fetch(:firing_rule), "no rule crossed — the zeros own the red"
    assert_equal "synthesis", p.fetch(:transition).fetch(:to_phase),
                 "a row matched (I57's decompose terminus — nothing owed, nothing to build) — " \
                 "the red is the zeros', never no_transition"
    assert_equal "three_zeros", p.fetch(:failing).fetch(:check)
  end

  # ── a routeable rule ──────────────────────────────────────────────────

  def web_calls(n)
    round = conn[:phases].where(quest_id: @quest_id, kind: "descent").count + 1
    session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                        phase_id: conn[:phases].insert(
                                          user_id: @user_id, quest_id: @quest_id,
                                          kind: "descent", round_no: round
                                        ), mode: "autonomous", driver: "orchestrator",
                                        model: "test-model")
    n.times do |i|
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                               seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
  end

  def test_a_routeable_hard_crossing_is_the_firing_rule
    conn[:quests].where(id: @quest_id).update(web_call_budget: 1)
    web_calls(2)
    complete_phase("descent")
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb",
                                                   JSON.generate({"modes" =>
                                                     {"quest.web_call_budget" => "hard"}})))

    p = preview

    assert_equal :red, p.fetch(:verdict)
    assert p.fetch(:zeros_ok), "the zeros hold — the rule sweep owns the red"
    firing = p.fetch(:firing_rule)
    assert_equal "SR-02", firing.fetch(:rule_id)
    assert_equal "quest.web_call_budget", firing.fetch(:config_key)
    assert_equal "budget_exhausted", firing.fetch(:event)
    assert_equal 2, firing.fetch(:value)
    assert_equal 1, firing.fetch(:threshold)
    assert_equal "stop_rule", p.fetch(:failing).fetch(:check)
    assert_includes p.fetch(:failing).fetch(:values), "quest.web_call_budget=2"
    # The advisory half stays DRY: no alert of any kind left the reader.
    assert_empty event_types, "a dry-run that alerts would lie"
  end

  # ── no transition row ─────────────────────────────────────────────────

  def test_no_matching_transition_row_is_the_no_transition_failure
    complete_phase("decompose")

    p = preview(event: "verification_failed")

    assert_equal :red, p.fetch(:verdict)
    assert p.fetch(:zeros_ok)
    assert_nil p.fetch(:firing_rule)
    assert_nil p.fetch(:transition)
    failing = p.fetch(:failing)
    assert_equal "no_transition", failing.fetch(:check)
    assert_includes failing.fetch(:values), "verification_failed"
    assert_includes failing.fetch(:values), "decompose"
  end

  # ── the GREEN shape ───────────────────────────────────────────────────

  def test_the_green_shape
    # no unmined source and an OWED question: the build's loop is θ-free
    # (BRIEF §6 L3), the build is done, and I57's hand-off carries
    # `v_settle_queue > 0` — the owed plant is what lets θ's hand-off be the
    # matched row (the default θ=balanced enters settle). The claim reads
    # zeros-clean (anchored, typed-terminal) so the zeros stay green.
    seq = conn[:claims].where(quest_id: @quest_id).max(:quest_seq).to_i + 1
    cid = conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                               text: "an owed green-shape need ##{seq}",
                               urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    snapshot = "the green shape's anchored source".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source[:id], reading: "a reading",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: cid, position: 1)
    conn[:claims].where(id: cid).update(terminal_type: "primary-empirical",
                                        terminal_basis: "fixture")
    chapter_id = conn[:chapters].where(quest_id: @quest_id, position: 1).get(:id)
    chapter_id ||= conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                          title: "the green shape's chapter", state: "active",
                                          source: "test")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: cid,
                                   need: "an owed question ##{cid[-8..]}", uncertainty: 3,
                                   relevance: 3, state: "open",
                                   spawned_by_phase_id: complete_phase("decompose"),
                                   chapter_id: chapter_id, chapter_set_by: "operator")
    complete_phase("decompose")

    p = preview

    assert_equal :green, p.fetch(:verdict)
    assert p.fetch(:zeros_ok)
    assert_equal({bare_claims: 0, unreferenced: 0, dual_arm_claims: 0, under_parented: 0},
                 p.fetch(:zeros), "the fourth zero rides the preview (I60 D3)")
    assert_empty p.fetch(:crossed_rules)
    assert_nil p.fetch(:firing_rule)
    transition = p.fetch(:transition)
    refute_nil transition, "a row matched"
    assert_equal "settle", transition.fetch(:to_phase),
                 "the ONE agenda round, then the band's kind — the owed plant makes θ's hand-off fire"
    assert_equal "autonomy-handoff", Kquest::Routing::RULES.find { |r| r.ordinal == transition.fetch(:ordinal) }.exit
    assert_instance_of Integer, transition.fetch(:ordinal)
    assert_nil p.fetch(:failing)
  end

  # ── ZERO WRITES ───────────────────────────────────────────────────────

  def test_a_preview_call_writes_nothing_and_snapshots_nothing
    a = mint_claim(1, "the dual-arm claim",
                   terminal: {type: "primary-empirical", basis: "the shakedown"})
    b = mint_claim(2, "the grounding claim")
    derive(a, b)
    phase_id = complete_phase("decompose")
    before = {
      phase: conn[:phases].where(id: phase_id).first,
      state: conn[:quests].where(id: @quest_id).get(:state),
      lifecycle: conn[:quest_lifecycle_events].where(quest_id: @quest_id).count,
      tool_calls: conn[:tool_calls].where(quest_id: @quest_id).count
    }
    snapshot_calls = 0
    @runner.stub(:snapshot_parity!, ->(*) { snapshot_calls += 1 }) do
      preview
    end

    assert_equal 0, snapshot_calls, "snapshot_parity! is never invoked by the reader — " \
                                    "the ONE call site stays in evaluate_boundary only"
    assert_equal before.fetch(:phase), conn[:phases].where(id: phase_id).first,
                 "the phases row is untouched (frontier_open/frontier_mass included)"
    assert_equal before.fetch(:state), conn[:quests].where(id: @quest_id).get(:state)
    assert_equal before.fetch(:lifecycle),
                 conn[:quest_lifecycle_events].where(quest_id: @quest_id).count
    assert_equal before.fetch(:tool_calls), conn[:tool_calls].where(quest_id: @quest_id).count
    assert_empty event_types, "ZERO publishes"
    assert_equal :red, preview.fetch(:verdict), "the preview still SAW the red zeros"
  end

  def test_a_missing_quest_is_the_loud_refusal
    error = assert_raises(Kquest::Engine::Error) do
      @runner.preview_boundary(quest_id: SecureRandom.uuid)
    end
    assert_includes error.message, "preview_boundary: quest"
  end

  # ── I70 `console-compose` (D5): the additive state: reuse path ───────────

  def test_the_state_path_derives_the_same_required_key_shape_as_the_standalone_read
    complete_phase("decompose")
    quest_row = conn[:quests].where(id: @quest_id).first
    phase = conn[:phases].where(quest_id: @quest_id)
                         .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
    # ONE frozen clock for both derivations: the clock-anchored metrics
    # (phase elapsed, the unattended window) move with Time.now, and the
    # stop-rule sweep must read the SAME values on both sides.
    Time.stub(:now, Time.at(1_800_000_000)) do
      state = Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: phase,
                                           event: "phase_complete", session_id: nil)
      via_state = @runner.preview_boundary(quest_id: @quest_id, state: state)
      via_reader = @runner.preview_boundary(quest_id: @quest_id)
      assert_equal REQUIRED_KEYS, via_state.keys, "the REQUIRED-KEY shape"
      REQUIRED_KEYS.each do |key|
        want = via_reader.fetch(key)
        if want.nil?
          assert_nil via_state.fetch(key), key.to_s
        else
          assert_equal want, via_state.fetch(key), key.to_s
        end
      end
    end
  end
end
