# frozen_string_literal: true

# I66 continuous-acceptance — THE LOOP THROUGH THE REAL RUNNER at a band boundary
# (gate `loop-through-runner`; rulings R0–R3, R5, R10).
require "json"
require "stringio"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
require_relative "../support/tool_rig"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

class SectionLoopEntryTest < Minitest::Test
  non_transactional! "the loop walks real mints across steps; cleanup by user in teardown"
  include ToolRig
  F = SectionLoopFixtures
  @@cells = 0

  def setup
    @all = []
  end

  def teardown
    @all.each { |t| OrchestratorFixtures.cleanup(conn, user_id: t[:user_id]) }
    Kquest::Engine::SessionSupervisor.registry_clear
  end

  def rig!
    mint
    conn[:phases].where(id: @session[:phase_id]).update(state: "complete", started_at: Time.now - 600, ended_at: Time.now - 500)
    @t = {user_id: @user_id, quest_id: @quest_id}
    @t[:chapter_id] = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                             title: "the chapter title", state: "active", source: "loop")
    @r = F.runner(conn)
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    cfg = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger, config: cfg,
                                               write_guard: supervisor.write_guard_for(@session))
    @all << @t
  end

  def call!(tool, **args) = Sync { @harness.invoke(build_tool(tool), audit_name: tool, **args) }

  def point_session!(phase_id)
    @session[:phase_id] = phase_id
    conn[:sessions].where(id: @session[:id]).update(phase_id: phase_id)
  end

  def complete!(phase_row)
    conn[:phases].where(id: phase_row[:id]).update(state: "complete", started_at: Time.now - 9, ended_at: Time.now - 5)
    conn[:phases].where(id: phase_row[:id]).first
  end

  # ── ARM (a): IMMEDIATE — every θ × stop × band; no outcome differs by θ ──
  def test_arm_a_the_band_boundary_yields_before_the_repeat_at_every_theta_and_stop
    seen = {}
    Kquest::Queries::Theta::THETAS.product(Kquest::Queries::Theta::STOPS).each do |theta, stop|
      rig!
      conn[:quests].where(id: @quest_id).update(theta: theta, stop: stop)
      qs = 6.times.map { |i| F.question(conn, @t, state: i == 5 ? "open" : "closed", at: Time.now - (60 - i)) }
      F::BANDS.each_with_index do |band, i|
        bp = F.phase(conn, @t, band)
        exit_before = F.matched_exit(conn, @r, @t, bp)
        verdict = F.boundary(conn, @r, @t, bp)
        newest = F.newest(conn, @t)
        carrier = F.carrier(conn, newest) || {}
        outcome = [verdict, exit_before, newest[:kind], carrier["section"], carrier["return_to"]]
        puts "CELL arm-a × #{theta}/#{stop}/#{band} -> #{outcome.inspect}"
        @@cells += 1
        assert_equal [:entered, "section-loop", "synthesis", "1.#{i + 1}", band], outcome, "#{theta}/#{stop}/#{band}"
        assert_equal bp[:id], carrier["entered_from_phase_id"], "the interrupted boundary is on the carrier"
        assert_equal 5 - i, carrier["draftable"], "the count is the reader's, after the open rounds are excluded"
        assert_nil F.marker(conn, bp), "a route is not a stop"
        assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
        (seen[[stop, band]] ||= []) << carrier["section"]
      end
    end
    seen.each_value { |v| assert_equal 1, v.uniq.size, "no outcome differs by θ" }
  end

  # ── S2: no terminus pending — the loop precedes the termini ──
  def test_a_drained_band_still_yields_before_its_termini
    rig!
    F.question(conn, @t, state: "closed", at: Time.now - 60)
    F.question(conn, @t, state: "open", at: Time.now - 50)
    bp = F.phase(conn, @t, "settle")
    assert_equal "section-loop", F.matched_exit(conn, @r, @t, bp), "before the repeat"
    conn[:frontier_entries].where(quest_id: @quest_id, state: "open").update(state: "closed", closed_at: Time.now, closure_type: "internal")
    assert_equal "section-loop", F.matched_exit(conn, @r, @t, bp), "before queue-drained-exit"
    @@cells += 2
  end

  # ── the DRAFT round completes on its DRAFT (R5), the review accepts through the
  #    harness, and the accept RETURNS to the band (R10) ──
  def test_the_draft_round_completes_on_its_draft_then_the_accept_returns_to_the_band
    rig!
    F.question(conn, @t, state: "closed", at: Time.now - 60)   # 1.1 — draftable
    F.question(conn, @t, state: "open", at: Time.now - 50)     # 1.2 — the next question (the band's queue)
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)
    assert_equal false, @r.send(:terminal_artifact?, draft), "no deliverable yet: no artifact"
    assert_raises(Kquest::Engine::Error) { @r.send(:mark_phase!, draft, state: "complete") }
    contract = lambda do |phase_row|
      Kquest::Orchestrator::PhaseContract.new(conn: conn, quest: conn[:quests].where(id: @quest_id).first,
                                              phase: phase_row, session: @session,
                                              config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
                                                       process: {}, model_config: {},
                                                       stop_rules: conn[:stop_rules].order(:rule_id).to_a})
    end
    refused = contract.call(draft).send(:terminal_remediation).to_s
    assert refused.start_with?("REFUSAL: SECTION-DRAFT-REQUIRED: this round drafts section 1.1 "), refused
    assert_includes contract.call(draft).assemble_context(0)[:instructions], "SECTION TO DRAFT: 1.1"
    point_session!(draft[:id])
    conn[:phases].where(id: draft[:id]).update(started_at: Time.now - 4)
    wrote = call!("report_draft", section: "1.1", deliverable: "the loop's prose for 1.1.", working: "notes")
    refute_includes wrote.to_s, "REFUSAL", wrote.to_s
    assert_equal true, @r.send(:terminal_artifact?, conn[:phases].where(id: draft[:id]).first), "the draft IS the artifact"
    assert_nil contract.call(conn[:phases].where(id: draft[:id]).first).send(:terminal_remediation)
    @r.send(:mark_phase!, draft, state: "complete")
    assert_equal "complete", conn[:phases].where(id: draft[:id]).get(:state), "R5: the round completes with NO bound version"
    assert_equal false, @r.standing_bound_version?(quest_id: @quest_id)

    # the recheck: the row the round WROTE is resolved by identity; the band return rides
    assert_equal :entered, F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first)
    review = F.newest(conn, @t)
    assert_equal "verification", review[:kind]
    rc = F.carrier(conn, review)
    assert_equal "1.1", rc["section"]
    assert_equal "settle", rc["return_to"], "the carrier rides the recheck"
    assert_equal bp[:id], rc["entered_from_phase_id"]
    assert rc["draft_row_id"], "the draft row resolved by identity"
    point_session!(review[:id])
    complete!(review)
    verdict = call!("section_review", section: "1.1", verdict: "accept")
    refute_includes verdict.to_s, "REFUSAL", verdict.to_s

    # the accept: the landed return row fires and the band boundary RE-FIRES
    result = F.boundary(conn, @r, @t, conn[:phases].where(id: review[:id]).first)
    assert_equal :entered, result
    assert_equal "section-review-return", F.matched_exit(conn, @r, @t, conn[:phases].where(id: review[:id]).first)
    newest = F.newest(conn, @t)
    assert_equal "settle", newest[:kind], "the band continues with its queue"
    returned = F.carrier(conn, newest, "section_loop")["returned_from"]
    assert_equal [review[:id], "verification"], [returned["phase_id"], returned["kind"]], "the route is legible from the minted row"
    assert_equal 1, F.pending(conn, @t).size, "exactly ONE round is pending after the return"
    assert conn[:section_drafts].where(quest_id: @quest_id).first[:accepted_at], "accepted through the REAL tool"
    assert_includes @r.instance_variable_get(:@stderr).string, "SECTION_LOOP: settle boundary yields to section 1.1"
    @@cells += 1
  end

  # ── the return with ANOTHER section draftable: the next draft round (outline order) ──
  def test_the_return_drafts_the_next_draftable_section_before_the_band
    rig!
    F.question(conn, @t, state: "closed", at: Time.now - 60)   # 1.1
    F.question(conn, @t, state: "closed", at: Time.now - 50)   # 1.2
    F.question(conn, @t, state: "open", at: Time.now - 40)     # 1.3
    bp = F.phase(conn, @t, "explore")
    F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)
    point_session!(draft[:id])
    conn[:phases].where(id: draft[:id]).update(started_at: Time.now - 4)
    call!("report_draft", section: "1.1", deliverable: "the prose of 1.1.")
    @r.send(:mark_phase!, draft, state: "complete")
    F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first)
    review = F.newest(conn, @t)
    point_session!(review[:id])
    complete!(review)
    call!("section_review", section: "1.1", verdict: "accept")
    F.boundary(conn, @r, @t, conn[:phases].where(id: review[:id]).first)
    next_draft = F.newest(conn, @t)
    c = F.carrier(conn, next_draft)
    puts "CELL return × another-draftable -> #{[next_draft[:kind], c["section"], c["return_to"]].inspect}"
    @@cells += 1
    assert_equal ["synthesis", "1.2", "explore"], [next_draft[:kind], c["section"], c["return_to"]], "the band's own section-loop row re-fires"
    assert_equal 1, F.pending(conn, @t).size
  end

  # ── AC10's P7 pin (R7): SECTION_ESCALATE names the SECTION's title — the
  # ONE outline_title_of definition serving both addresses (the base probe
  # read the CHAPTER's title there; Grounds §G2 P7) ──
  def test_the_section_escalate_note_names_the_section_s_title
    rig!
    row = F.question(conn, @t, state: "closed", at: Time.now - 60)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.section_review_max_rounds" => 1)))
    F.draft(conn, @t, row, deliverable: "the drafted prose.")
    bp = F.phase(conn, @t, "settle")
    assert_equal :entered, F.boundary(conn, @r, @t, bp)
    draft = F.newest(conn, @t)
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 9, ended_at: Time.now - 8)
    assert_equal :entered, F.boundary(conn, @r, @t, conn[:phases].where(id: draft[:id]).first)
    recheck = F.newest(conn, @t)
    assert_equal "verification", recheck[:kind]
    point_session!(recheck[:id])
    complete!(recheck)
    outcome = call!("section_review", section: "1.1", verdict: "defects",
                    defects: [{kind: "prose", text: "the prose defect"}])
    refute_includes outcome.to_s, "REFUSAL", outcome.to_s
    assert_equal :paused, F.boundary(conn, @r, @t, conn[:phases].where(id: recheck[:id]).first),
                 "streak 1 ≥ cap 1 — the ledgered pause"
    note = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(Sequel.desc(:occurred_at))
                                        .first&.fetch(:note).to_s
    assert_includes note, "SECTION_ESCALATE: section 1.1 \"#{row[:need]}\"",
                    "the note names the SECTION's title (the reader's cell): #{note.slice(0, 120).inspect}"
    refute_includes note, "the chapter title", "P7's regression is gone: never the CHAPTER's title"
    @@cells += 1
  end

  Minitest.after_run { puts "SECTION_LOOP_ENTRY_OK cells=#{@@cells}" }
end
