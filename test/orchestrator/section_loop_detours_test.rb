# frozen_string_literal: true

# I66 continuous-acceptance — THE DETOURS AND THE CELLS (gate `loop-detours`;
# rulings R1, R3, R4, R6, R9–R13). Every cell through the REAL evaluator.
require "json"
require "stringio"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../support/mock_completions_server"
require_relative "../../lib/kquest/orchestrator/phase_runner"

class SectionLoopDetoursTest < Minitest::Test
  non_transactional! "the loop walks real mints across steps; cleanup by user in teardown"
  F = SectionLoopFixtures
  @@cells = 0

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @ts = []
  end

  def teardown
    @completions&.stop
    Kquest::Engine::SessionSupervisor.registry_clear
    @ts.each { |t| F.cleanup(conn, t) }
  end

  def rig!(**kw)
    @ts << F.quest(conn, **kw)
    @t = @ts.last
    @r = F.runner(conn)
  end

  def cell(name, actual, expected)
    @@cells += 1
    puts "CELL #{name} -> #{actual.inspect}"
    assert_equal expected, actual, name
  end

  # The boundary event's OWN match (the retired matched row's law, as code).
  def own_match(read) = Kquest::Routing::Decider.table_only(read.fetch(:state)).rule

  def cross!(t)
    session_id = conn[:sessions].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                        phase_id: F.phase(conn, t, "decompose")[:id],
                                        mode: "autonomous", driver: "orchestrator", model: "m")
    17.times do |i|
      conn[:tool_calls].insert(user_id: t[:user_id], quest_id: t[:quest_id], session_id: session_id, seq: i + 1,
                               tool: "web_search", args: Sequel.lit("'{}'::jsonb"), result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
  end

  def resume!(t)
    conn[:quests].where(id: t[:quest_id]).update(state: "active")
    conn[:quest_lifecycle_events].insert(user_id: t[:user_id], quest_id: t[:quest_id], from_state: "paused",
                                         to_state: "active", actor: "operator", occurred_at: Time.now,
                                         note: "console resume — paused → active (the ledgered door)")
  end

  # ── the REAL-door helpers (the builder's additions) ────────────────────

  # ONE budget metric over its cap, the other two under: the R15 cells' plant.
  def plant_metric!(metric, phase_id)
    case metric
    when "web"
      session_id = conn[:sessions].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], phase_id: phase_id,
                                          mode: "autonomous", driver: "orchestrator", model: "m")
      17.times do |i|
        conn[:tool_calls].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], session_id: session_id, seq: i + 1,
                                 tool: "web_search", args: Sequel.lit("'{}'::jsonb"), result: Sequel.lit("'{}'::jsonb"), ok: true)
      end
    when "tokens"
      usage_row!(phase_id, tokens: 1_000_001)
    when "spend"
      usage_row!(phase_id, cost: BigDecimal("1.01"))
    end
  end

  def usage_row!(phase_id, tokens: 0, cost: nil)
    session_id = conn[:sessions].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], phase_id: phase_id,
                                        mode: "autonomous", driver: "orchestrator", model: "m")
    conn[:usage_events].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], phase_id: phase_id,
                               session_id: session_id, kind: "llm", model: "m",
                               input_tokens: tokens, output_tokens: 0, cache_read_tokens: 0,
                               cache_write_tokens: 0, cost_usd: cost)
  end

  # A standing BOUND version (the mid-band test's own shape, byte-kept).
  def plant_standing_version!
    sp = F.phase(conn, @t, "synthesis")
    sid = conn[:sessions].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], phase_id: sp[:id],
                                 mode: "autonomous", driver: "orchestrator", model: "m")
    handle = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: handle || SecureRandom.uuid, user_id: @t[:user_id], quest_id: @t[:quest_id], version_seq: 1,
      standing: true, synthesis_phase_id: sp[:id], synthesis_phase_kind: "synthesis",
      created_session_id: sid, model: "m",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @t[:quest_id], report_handle: handle, version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest("v"), quest_fingerprint: Digest::SHA256.hexdigest("f"),
      bound_at: Time.now, binding_pass: "detour"
    )
  end

  # The provider rig: the REAL resume door's run_next drives the REAL
  # run_phase_attempt against the mock completions server (the fresh-quest
  # smoke's shape — the classification and the boundary stay real).
  def rig_provider!
    rig!
    @completions = MockCompletionsServer.new.start
    conn[:llm_providers].delete
    conn[:llm_providers].insert(name: "detour-provider", base_url: @completions.url, api_key_ref: nil,
                                model_id: "detour-model", context_window: 8192, max_tokens: 512,
                                reasoning: false, max_retries: 0)
    OrchestratorFixtures.seed_preamble(conn)
  end

  def run_next! = Sync { @r.run_next(@t[:quest_id]) }

  # A payload at the TOP level of the phase's result (the remediate mint's
  # resumes_kind/resumes_scope live beside section_review, never inside it).
  def top_payload(phase_row, key)
    text = conn[:phases].where(id: phase_row[:id]).get(Sequel.lit("result::text"))
    text ? JSON.parse(text)[key] : nil
  end

  # The verdict plant on a REAL review round (the landed loop proof's shape —
  # record_defects!/record_accept!): the verdict MERGES into the round's own
  # carrier (never overwrites the return_to the mint carried).
  def plant_verdict!(phase_row, address, verdict, defect_kinds: nil)
    row_id = JSON.parse(conn[:phases].where(id: phase_row[:id]).get(Sequel.lit("result::text")))["section_review"].fetch("draft_row_id")
    row = conn[:section_drafts].where(id: row_id).first
    Array(defect_kinds).each do |kind|
      conn[:section_defects].insert(user_id: @t[:user_id], quest_id: @t[:quest_id],
                                    section_draft_id: row[:id], draft_revision: row[:revision],
                                    kind: kind, text: "the #{kind} defect", raised_by_phase_id: phase_row[:id],
                                    raised_by: "model")
    end
    conn[:section_drafts].where(id: row[:id]).update(accepted_at: Time.now) if verdict == "accept"
    state = JSON.parse(conn[:phases].where(id: phase_row[:id]).get(Sequel.lit("result::text")))
                .fetch("section_review", {})
    state = state.merge("verdicts" => (state["verdicts"] || {}).merge(address => verdict),
                        "verdict" => verdict, "verdict_section" => address)
    conn[:phases].where(id: phase_row[:id])
                 .update(result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state)))
  end

  def plant_defects_verdict!(phase_row, address) = plant_verdict!(phase_row, address, "defects", defect_kinds: %w[prose])
  def plant_accept_verdict!(phase_row, address) = plant_verdict!(phase_row, address, "accept")

  # ── THE (35) MATRIX: every band-boundary shape × the section's state ──
  def test_the_shape_by_state_matrix_through_the_real_evaluator
    states = {
      "undrafted, subtree closed, active chapter" => [->(t) { F.question(conn, t, state: "closed", at: Time.now - 60) }, true],
      "a parent over an OPEN descendant" => [lambda { |t|
        q = F.question(conn, t, state: "closed", at: Time.now - 60)
        F.question(conn, t, state: "open", parent: q, at: Time.now - 50)
      }, false],
      "an open question in its chain" => [->(t) { F.question(conn, t, state: "open", at: Time.now - 60) }, false],
      "drafted with a deliverable" => [lambda { |t|
        F.draft(conn, t, F.question(conn, t, state: "closed", at: Time.now - 60), deliverable: "the prose.")
      }, false],
      "accepted" => [lambda { |t|
        F.draft(conn, t, F.question(conn, t, state: "closed", at: Time.now - 60), deliverable: "the prose.", accepted: true)
      }, false],
      "escalated (an open list)" => [lambda { |t|
        row = F.draft(conn, t, F.question(conn, t, state: "closed", at: Time.now - 60), deliverable: "the prose.")
        conn[:section_defects].insert(user_id: t[:user_id], quest_id: t[:quest_id], section_draft_id: row[:id],
                                      draft_revision: 1, kind: "prose", text: "a defect", raised_by: "model",
                                      raised_by_phase_id: F.phase(conn, t, "verification")[:id])
      }, false],
      "under a further_work chapter" => [lambda { |t|
        F.question(conn, t, state: "closed", at: Time.now - 60)
        conn[:chapters].where(id: t[:chapter_id]).update(state: "further_work")
      }, false],
      "under a retired chapter" => [lambda { |t|
        F.question(conn, t, state: "closed", at: Time.now - 60)
        conn[:chapters].where(id: t[:chapter_id]).update(state: "retired")
      }, false],
      "a quest with NO active chapter and no question" => [->(_t) {}, false],
      "an UNPLACED draft stands beside it" => [lambda { |t|
        F.question(conn, t, state: "closed", at: Time.now - 60)
        F.draft(conn, t, nil, deliverable: "x", stage_key: "free-form")
      }, true],
      "its loop is ALREADY open (a pending scoped round)" => [lambda { |t|
        q = F.question(conn, t, state: "closed", at: Time.now - 60)
        row = F.draft(conn, t, q, deliverable: "the prose.")
        F.phase(conn, t, "verification", state: "pending", result: {"section_review" => {"section" => "1.1", "draft_row_id" => row[:id]}}, at: Time.now - 5)
      }, false]
    }
    ["own queue > 0 (termini pending)", "own queue = 0 (no terminus pending)"].each do |shape|
      states.each do |name, (plant, draftable)|
        rig!
        plant.call(@t)
        F.question(conn, @t, state: "open", at: Time.now - 5, chapter_id: (name.include?("chapter") || name.include?("NO active") ? nil : false) || @t[:chapter_id]) if shape.include?("> 0")
        if shape.include?("= 0")
          conn[:frontier_entries].where(quest_id: @t[:quest_id], state: "open").where(parent_id: nil)
               .update(state: "closed", closed_at: Time.now, closure_type: "internal")
        end
        expected = draftable || (shape.include?("= 0") && name == "an open question in its chain")
        bp = F.phase(conn, @t, "settle")
        exit_label = F.matched_exit(conn, @r, @t, bp)
        verdict = F.boundary(conn, @r, @t, bp)
        entered = verdict == :entered && exit_label == "section-loop"
        puts "CELL shape=#{shape} × #{name} -> #{exit_label}"
        @@cells += 1
        assert_equal expected, entered, "#{shape} × #{name}"
        assert_includes %w[section-loop settle-repeat queue-drained-exit map-empty-exit autonomy-handoff theta-band-handoff map-promote staged-wait counter-exit], exit_label
      end
    end
  end

  def test_the_special_shapes
    # S3 a budget crossing at the boundary: the sweep wins BEFORE the table
    rig!(web: 16)
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    cross!(@t)
    bp = F.phase(conn, @t, "settle")
    cell("crossing at the boundary (SR-02)", [F.boundary(conn, @r, @t, bp), F.marker(conn, bp)&.fetch("route")], [:entered, "route-to-synthesis"])
    cell("crossing at the boundary → the detour carrier (a true detour: the own match was section-loop)", F.carrier(conn, F.newest(conn, @t), "section_loop")&.slice("detour", "return_to", "rule_id"), {"detour" => true, "return_to" => "settle", "rule_id" => "SR-02"})
    cell("the resume point is the interrupted band boundary", F.carrier(conn, F.newest(conn, @t), "section_loop").dig("resume", "phase_id"), bp[:id])
    # S10 staged proposals: the loop runs FIRST, then the band's staged-wait
    rig!
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    conn[:chapters].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], position: 2, title: "a staged chapter", state: "proposed", source: "test")
    bp = F.phase(conn, @t, "settle")
    cell("a staged proposal waits behind the loop", F.matched_exit(conn, @r, @t, bp), "section-loop")
    # R6 (i) a dirty graph at the boundary: not entered; clean: entered
    rig!
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    seq = conn[:claims].where(quest_id: @t[:quest_id]).max(:quest_seq) + 1
    bare = conn[:claims].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], quest_seq: seq, text: "a bare claim",
                                urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{@t[:quest_id]}-bare"))[0, 10])
    bp = F.phase(conn, @t, "settle")
    cell("the three zeros red at the boundary", F.matched_exit(conn, @r, @t, bp), "queue-drained-exit")
    conn[:claims].where(id: bare).delete
    cell("the zeros met", F.matched_exit(conn, @r, @t, bp), "section-loop")
  end

  # ── R4 / R11 (ii) / R12 / R13: a MID-BAND crossing detour returns to the interrupted point ──
  def test_a_mid_band_crossing_binds_then_returns_on_resume
    rig!(web: 16)
    F.question(conn, @t, state: "closed", at: Time.now - 60)   # 1.1 draftable
    F.question(conn, @t, state: "open", at: Time.now - 50)     # the band's queue
    cross!(@t)
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    bind = F.newest(conn, @t)
    assert_equal "synthesis", bind[:kind]
    read = @r.send(:boundary_read, quest: conn[:quests].where(id: @t[:quest_id]).first, phase: conn[:phases].where(id: bp[:id]).first,
                                         config: F.config(conn, @r, @t), event: "budget_exhausted")
    cell("the sweep's row is the NEW crossing row (no standing version)", own_match(read).exit, "route-to-synthesis")
    assert_equal "any-work-phase", own_match(read).from, "from a WORK band the landed wildcard row carries the detour"
    # the bind round completes with a version: the landed pause row fires (byte-identical), ZERO pending
    conn[:phases].where(id: bind[:id]).update(started_at: Time.now - 5, ended_at: Time.now - 1, state: "complete")
    sp = F.phase(conn, @t, "synthesis", at: Time.now - 30)
    sid = conn[:sessions].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], phase_id: sp[:id], mode: "autonomous",
                                 driver: "orchestrator", model: "m", transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl", started_at: Time.now - 20)
    handle = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: handle || SecureRandom.uuid, user_id: @t[:user_id], quest_id: @t[:quest_id], version_seq: 1, standing: true,
      synthesis_phase_id: sp[:id], synthesis_phase_kind: "synthesis", created_session_id: sid, model: "m",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @t[:quest_id], report_handle: handle, version_seq: 1), body_sha256: Digest::SHA256.hexdigest("b"), quest_fingerprint: Digest::SHA256.hexdigest("f"),
      bound_at: Time.now, binding_pass: "detour"
    )
    read2 = @r.send(:boundary_read, quest: conn[:quests].where(id: @t[:quest_id]).first, phase: conn[:phases].where(id: bind[:id]).first,
                                          config: F.config(conn, @r, @t), event: "budget_exhausted")
    cell("a finisher crossing WITH a standing version keeps the landed pause row", own_match(read2).exit, "pause-and-present")
    paused = F.boundary(conn, @r, @t, conn[:phases].where(id: bind[:id]).first)
    cell("after the bind the landed pause row fires (R12: no pre-mint)", [paused, F.marker(conn, conn[:phases].where(id: bind[:id]).first)&.fetch("route"), F.pending(conn, @t).size], [:paused, "pause-and-present", 0])
    # the operator restores the budget and resumes through the ledgered door: run_next re-evaluates through the TABLE
    conn[:tool_calls].where(quest_id: @t[:quest_id]).delete
    resume!(@t)
    verdict = @r.run_next(@t[:quest_id])
    newest = F.newest(conn, @t)
    carrier = F.carrier(conn, newest)
    cell("the resume's re-evaluation returns to the interrupted point (the band's own section-loop row)",
         [verdict, newest[:kind], carrier["section"], carrier["return_to"], F.carrier(conn, newest, "section_loop").dig("returned_from", "phase_id"), F.pending(conn, @t).size],
         [:entered, "synthesis", "1.1", "settle", bind[:id], 1])
    refute conn[:phases].where(quest_id: @t[:quest_id], kind: "verification").any?, "the levels never ran mid-band"
  end

  # ── R4: the crossing split from a SCOPED round's boundary (no version) ──
  def test_a_crossing_at_a_scoped_round_s_boundary_binds_through_the_new_row
    rig!(web: 16)
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    bp = F.phase(conn, @t, "settle")
    F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)                       # the scoped DRAFT round, pending
    F.draft(conn, @t, conn[:frontier_entries].where(quest_id: @t[:quest_id]).first, deliverable: "the prose.")
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    cross!(@t)
    read = @r.send(:boundary_read, quest: conn[:quests].where(id: @t[:quest_id]).first, phase: draft,
                                         config: F.config(conn, @r, @t), event: "budget_exhausted")
    cell("a scoped round's boundary: the NEW crossing row matches", [own_match(read).exit, own_match(read).guard.include?("v_bound_version = 0")], ["route-to-synthesis", true])
    verdict = F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first)
    bind = F.newest(conn, @t)
    cell("the bind round carries the scoped round's resume point", [verdict, F.carrier(conn, bind, "section_loop").dig("resume", "phase_id"), F.carrier(conn, bind, "section_loop")["return_to"]], [:entered, draft[:id], "settle"])
  end

  # ── R11 (i): a TERMINUS crossing is not a detour — one bind round, no re-fire ──
  def test_a_terminus_crossing_carries_no_detour
    rig!(web: 16)
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    conn[:chapters].where(id: @t[:chapter_id]).update(state: "further_work")
    cross!(@t)
    bp = F.phase(conn, @t, "settle")
    F.boundary(conn, @r, @t, bp)
    bind = F.newest(conn, @t)
    assert_nil F.carrier(conn, bind, "section_loop"), "a terminus crossing writes no carrier"
    @@cells += 1
    conn[:phases].where(id: bind[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    read = @r.send(:boundary_read, quest: conn[:quests].where(id: @t[:quest_id]).first, phase: bind,
                                         config: F.config(conn, @r, @t), event: "phase_complete")
    assert_nil own_match(read), "no landed post-synthesis row matches a zero-accepted bind round — and never the return row"
    @@cells += 1
  end

  # ── I66-R15 (the supervisor's strengthening): the crossing split fires at a
  # finisher boundary with NO standing version on EACH single-metric crossing
  # — ONLY web, ONLY tokens, ONLY spend over budget (the other two under) —
  # each :entered with the detour carrier (R11); and with a standing version
  # it does NOT fire on any of the three (the LANDED pause row fires, byte-
  # identical below). The tip's smokes hid the spend arm (`cross!` exhausts
  # web, the OR short-circuited) — these cells close that class.
  def test_the_crossing_fires_on_each_single_metric_and_the_pause_row_once_a_version_stands
    %w[web tokens spend].each do |metric|
      rig!(web: 16)
      F.question(conn, @t, state: "closed", at: Time.now - 60)   # 1.1 draftable
      bp = F.phase(conn, @t, "settle")
      assert_equal :entered, F.boundary(conn, @r, @t, bp)
      draft = F.newest(conn, @t)
      F.draft(conn, @t, conn[:frontier_entries].where(quest_id: @t[:quest_id]).first, deliverable: "the prose.")
      conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
      plant_metric!(metric, draft[:id])
      read = @r.send(:boundary_read, quest: conn[:quests].where(id: @t[:quest_id]).first,
                                   phase: conn[:phases].where(id: draft[:id]).first,
                                   config: F.config(conn, @r, @t), event: "budget_exhausted")
      cell("ONLY #{metric} over budget: the crossing split matches at the scoped round's boundary",
           [own_match(read).ordinal, own_match(read).exit,
            own_match(read).guard.include?("v_bound_version = 0")],
           [106, "route-to-synthesis", true])
      verdict = F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first, event: "budget_exhausted")
      bind = F.newest(conn, @t)
      carrier = F.carrier(conn, bind, "section_loop") || {}
      cell("ONLY #{metric} over budget: the bind round carries the detour (R11)",
           [verdict, carrier["detour"], carrier.dig("resume", "phase_id")],
           [:entered, true, draft[:id]])

      # the same boundary WITH a standing version: the landed pause row (107), never the split
      rig!(web: 16)
      F.question(conn, @t, state: "closed", at: Time.now - 60)
      draft2 = F.phase(conn, @t, "synthesis", result: {"section_review" => {"section" => "1.1"}})
      plant_metric!(metric, draft2[:id])
      plant_standing_version!
      read2 = @r.send(:boundary_read, quest: conn[:quests].where(id: @t[:quest_id]).first,
                                    phase: conn[:phases].where(id: draft2[:id]).first,
                                    config: F.config(conn, @r, @t), event: "budget_exhausted")
      cell("ONLY #{metric} over budget WITH a standing version: the landed pause row",
           [own_match(read2).ordinal, own_match(read2).exit],
           [107, "pause-and-present"])
    end
  end

  # ── AC5 (the builder's frozen names): the REAL resume door returns EXACTLY
  # ONE round — the interrupted point ──
  def test_the_resume_door_returns_exactly_one_round
    rig!(web: 16)
    F.question(conn, @t, state: "closed", at: Time.now - 60)   # 1.1 draftable
    F.question(conn, @t, state: "open", at: Time.now - 50)     # the band's queue
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)
    F.draft(conn, @t, conn[:frontier_entries].where(quest_id: @t[:quest_id], state: "closed").first,
            deliverable: "the prose.")
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    cross!(@t)                                                 # ONLY web over budget
    verdict = F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first, event: "budget_exhausted")
    bind = F.newest(conn, @t)
    assert_equal :entered, verdict
    conn[:phases].where(id: bind[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    # the bind's completion pauses on the LANDED row (R12: no pre-mint, ZERO
    # pending) — and only once a version stands: R4's letter is that mid-build
    # the accepted set binds FIRST (the crossing row re-routes otherwise, L14),
    # so the version is planted here, before the pause. The sweep routes (the
    # mid-band smoke's shape: the default event, the sweep owns the firing).
    plant_standing_version!
    paused = F.boundary(conn, @r, @t, conn[:phases].where(id: bind[:id]).first)
    cell("the bind's completion pauses on the LANDED row with ZERO pending (R12: no pre-mint)",
         [paused, F.marker(conn, conn[:phases].where(id: bind[:id]).first)&.fetch("route"), F.pending(conn, @t).size],
         [:paused, "pause-and-present", 0])

    # the REAL resume door (the ledgered console_resume transition → run_next)
    resume!(@t)
    run_verdict = @r.run_next(@t[:quest_id])
    returned = F.newest(conn, @t)
    carrier = F.carrier(conn, returned) || {}
    loop_carrier = F.carrier(conn, returned, "section_loop") || {}
    cell("the resume door returns EXACTLY ONE round — the interrupted point's own continuation",
         [run_verdict, F.pending(conn, @t).size, returned[:kind], loop_carrier.dig("returned_from", "phase_id")],
         [:entered, 1, "verification", bind[:id]])
    assert carrier["section"] == "1.1" && carrier["return_to"] == "settle",
           "the recheck rides the band return (the carrier, D6)"
  end

  # ── AC5 / R13: a resume WITHOUT restoring runs ONE round, then the sweep
  # pauses again ──
  def test_a_resume_without_restoring_runs_one_round_then_pauses
    rig!(web: 16)
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)
    F.draft(conn, @t, conn[:frontier_entries].where(quest_id: @t[:quest_id]).first, deliverable: "the prose.")
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    cross!(@t)
    assert_equal :entered, F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first, event: "budget_exhausted")
    bind = F.newest(conn, @t)
    conn[:phases].where(id: bind[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    # the bind's completion pauses only ONCE A VERSION STANDS (R4's letter:
    # mid-build the accepted set binds first — the crossing row re-routes
    # otherwise, L14); the budget is NOT restored
    plant_standing_version!
    assert_equal :paused, F.boundary(conn, @r, @t, conn[:phases].where(id: bind[:id]).first)
    pauses_before = conn[:quest_lifecycle_events].where(quest_id: @t[:quest_id], to_state: "paused").count

    resume!(@t)                                                # the budget is NOT restored
    assert_equal :entered, @r.run_next(@t[:quest_id])          # ONE return round minted
    one = F.newest(conn, @t)
    # the interrupted point is the SCOPED draft round's boundary: its re-fire
    # mints that round's own continuation — the recheck (verification)
    assert_equal "verification", one[:kind]
    assert_equal 1, F.pending(conn, @t).size, "exactly ONE round per resume"
    # the round runs (by hand — the landed tests' completion shape), the budget
    # STILL exhausted: the sweep pauses again
    conn[:phases].where(id: one[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    verdict = F.boundary(conn, @r, @t, conn[:phases].where(id: one[:id]).first)
    cell("a resume without restoring: one round, then the sweep pauses again",
         [verdict, conn[:quests].where(id: @t[:quest_id]).get(:state), F.pending(conn, @t).size,
          conn[:quest_lifecycle_events].where(quest_id: @t[:quest_id], to_state: "paused").count - pauses_before],
         [:paused, "paused", 0, 1])
  end

  # ── AC6 (R6): a scoped round refused by the three zeros resumes through
  # remediate — the mint carries resumes_scope, the return re-attaches it ──
  def test_a_scoped_round_refused_by_the_zeros_resumes_through_remediate
    rig!(web: 16)
    q = F.question(conn, @t, state: "closed", at: Time.now - 60)
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)
    F.draft(conn, @t, q, deliverable: "the prose.")            # the round's artifact, by identity
    # the graph goes DIRTY mid-loop: a bare claim (no terminal, no derives, no open frontier)
    seq = conn[:claims].where(quest_id: @t[:quest_id]).max(:quest_seq).to_i + 1
    bare = conn[:claims].insert(user_id: @t[:user_id], quest_id: @t[:quest_id], quest_seq: seq,
                                text: "a bare claim", urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{@t[:quest_id]}-bare"))[0, 10])
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    verdict = F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first)
    remediate = F.newest(conn, @t)
    cell("the zeros refuse the scoped round: the sweep routes remediate",
         [verdict, remediate[:kind]], [:entered, "remediate"])
    kind_cell = top_payload(remediate, "resumes_kind")
    scope_cell = top_payload(remediate, "resumes_scope")
    cell("the remediate mint carries resumes_scope (the refused round's carrier, return_to intact)",
         [kind_cell, scope_cell.dig("section"), scope_cell.dig("return_to")],
         ["synthesis", "1.1", "settle"])
    # the remediate round repairs the graph and completes: the return re-attaches the scope
    conn[:claims].where(id: bare).delete
    conn[:phases].where(id: remediate[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 1)
    assert_equal :entered, F.boundary(conn, @r, @t, conn[:phases].where(id: remediate[:id]).first)
    resumed = F.newest(conn, @t)
    scope = F.carrier(conn, resumed)
    cell("the return re-attaches the scope: the loop resumes with return_to intact",
         [resumed[:kind], scope["section"], scope["return_to"]],
         ["synthesis", "1.1", "settle"])
  end

  # ── AC7 (R3 — R21's sibling): the escalate pause keeps the band return and
  # the REAL resume door runs the pre-minted revise first ──
  def test_the_section_escalate_pause_keeps_the_band_return_and_the_resume_runs_it
    rig_provider!
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    F.question(conn, @t, state: "open", at: Time.now - 50)     # the band's queue: the accept returns to the band
    conn[:quests].where(id: @t[:quest_id])
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.section_review_max_rounds" => 1)))
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    band_boundary_id = bp[:id]
    draft = F.newest(conn, @t)
    F.draft(conn, @t, conn[:frontier_entries].where(quest_id: @t[:quest_id], state: "closed").first,
            deliverable: "the drafted prose.")
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 9, ended_at: Time.now - 8)
    assert_equal :entered, F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first)
    recheck = F.newest(conn, @t)
    assert_equal "verification", recheck[:kind]
    # a defects verdict on the recheck (the planted verdict shape the landed loop proof uses)
    plant_defects_verdict!(recheck, "1.1")
    conn[:phases].where(id: recheck[:id]).update(state: "complete", started_at: Time.now - 7, ended_at: Time.now - 6)
    verdict = F.boundary(conn, @r, @t, conn[:phases].where(id: recheck[:id]).first)
    cell("the cap round pauses with the ledgered note", [verdict, conn[:quests].where(id: @t[:quest_id]).get(:state)],
         [:paused, "paused"])
    revise = F.newest(conn, @t)
    carrier = F.carrier(conn, revise)
    cell("the cap pause's PRE-MINTED revise keeps the band return",
         [F.pending(conn, @t).map { |p| p[:id] }, carrier["section"], carrier["return_to"],
          carrier["entered_from_phase_id"]],
         [[revise[:id]], "1.1", "settle", band_boundary_id])

    # the REAL resume door runs the revise FIRST — no second pause before it ran
    resume!(@t)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "esc1", name: "report_draft",
                                      arguments: {section: "1.1", deliverable: "the revised prose of 1.1."}}]},
      {type: :text, content: "the revise is written."}
    ])
    run_verdict = run_next!
    # run_next CHAINS the boundary: the revise completes and the recheck re-arms
    # (the landed resume shape — one round per resume, the recheck pending)
    revise = conn[:phases].where(quest_id: @t[:quest_id], kind: "synthesis").order(Sequel.desc(:id)).first
    re_armed = F.newest(conn, @t)
    cell("the REAL resume door runs the revise first (one cycle per resume; no second pause)",
         [run_verdict, revise[:state], re_armed[:kind], re_armed[:state],
          conn[:quest_lifecycle_events].where(quest_id: @t[:quest_id], to_state: "paused").count],
         [:entered, "complete", "verification", "pending", 1])
  end

  def test_one_cycle_per_resume_then_the_band
    rig_provider!
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    F.question(conn, @t, state: "open", at: Time.now - 50)
    conn[:quests].where(id: @t[:quest_id])
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.section_review_max_rounds" => 1)))
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)
    F.draft(conn, @t, conn[:frontier_entries].where(quest_id: @t[:quest_id], state: "closed").first,
            deliverable: "the drafted prose.")
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 9, ended_at: Time.now - 8)
    F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first)
    recheck = F.newest(conn, @t)
    plant_defects_verdict!(recheck, "1.1")
    conn[:phases].where(id: recheck[:id]).update(state: "complete", started_at: Time.now - 7, ended_at: Time.now - 6)
    assert_equal :paused, F.boundary(conn, @r, @t, conn[:phases].where(id: recheck[:id]).first)

    # resume ONE: the revise runs (the mock writes revision 2), the recheck re-arms
    resume!(@t)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "cyc1", name: "report_draft",
                                      arguments: {section: "1.1", deliverable: "the revised prose of 1.1."}}]},
      {type: :text, content: "the revise is written."}
    ])
    assert_equal :entered, run_next!
    # run_next CHAINS the boundary: the revise completed and the recheck re-armed
    revise = conn[:phases].where(quest_id: @t[:quest_id], kind: "synthesis").order(Sequel.desc(:id)).first
    assert_equal "complete", revise[:state], "the resume's revise ran"
    recheck2 = F.newest(conn, @t)
    assert_equal ["verification", "pending"], [recheck2[:kind], recheck2[:state]], "the revise re-arms the recheck"
    # a FURTHER defect pauses again — the second cycle's pause pre-mints its own round
    plant_defects_verdict!(recheck2, "1.1")
    conn[:phases].where(id: recheck2[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 4)
    assert_equal :paused, F.boundary(conn, @r, @t, conn[:phases].where(id: recheck2[:id]).first)
    revise2 = F.newest(conn, @t)
    assert_equal [1, revise2[:id]], [F.pending(conn, @t).size, F.pending(conn, @t).first[:id]],
                 "one cycle per resume: exactly the pre-minted round is pending"
    # resume TWO: the revise runs, the recheck ACCEPTS, and the accept returns to the band
    resume!(@t)
    @completions.script([
      {type: :tool_use, tool_calls: [{id: "cyc2", name: "report_draft",
                                      arguments: {section: "1.1", deliverable: "the second revised prose."}}]},
      {type: :text, content: "the revise is written."}
    ])
    assert_equal :entered, run_next!
    revise2 = conn[:phases].where(id: revise2[:id]).first
    assert_equal "complete", revise2[:state], "the second resume's revise ran"
    recheck3 = F.newest(conn, @t)
    assert_equal ["verification", "pending"], [recheck3[:kind], recheck3[:state]]
    plant_accept_verdict!(recheck3, "1.1")
    conn[:phases].where(id: recheck3[:id]).update(state: "complete", started_at: Time.now - 2, ended_at: Time.now - 1)
    assert_equal :entered, F.boundary(conn, @r, @t, conn[:phases].where(id: recheck3[:id]).first)
    band_round = F.newest(conn, @t)
    cell("the accept that follows returns to the band (the settle round continues the queue)",
         [band_round[:kind], F.carrier(conn, band_round, "section_loop").dig("returned_from", "phase_id")],
         ["settle", recheck3[:id]])
  end

  Minitest.after_run { puts "SECTION_LOOP_DETOURS_OK cells=#{@@cells}" }
end
