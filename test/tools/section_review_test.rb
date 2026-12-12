# frozen_string_literal: true

require "json"
require_relative "../support/tool_rig"

# THE SECTION VERIFIER (I64 `section-review`, AC4/AC5/AC8): every refusal
# class with its EXACT wrong input, byte-matched through the REAL harness
# (the savepoint, the real write guard over ONE live session row, the audit
# row); the natural-shape accept (the frozen answer line), the four model
# kinds, the empty list on a dirty arm, the dropped echo, the coerced
# verdict, the two racing pairs, the stale draft, the unscoped round's own
# arm; report_draft's section-accepted. The proof file's ONE refusal helper
# is assert_harness_refusal(class_id, slots:) — the I62 shape.
#
# I65 ladder-assembly §G6 re-aim (the tool's parameter set gains `level`):
# the tool's parameter table now carries "level" ("chapter" | "report" —
# section_review.rb :47), and the S-a/S-b + level cases this file's chassis
# would carry join `test/tools/section_review_levels_test.rb` BY NAME (the
# landed cases here stay byte-untouched — the landed suits' law).
class SectionReviewTest < Minitest::Test
  non_transactional! "the racing pairs drive the harness beside its transaction"

  include ToolRig

  FIXTURE = File.expand_path("../../lib/kquest/tools/fixtures/section_review.md", __dir__)

  def setup
    mint
    # The session binds a verification phase — a section's draft is reviewed
    # from a verification phase (L12).
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification", round_no: 2)
    # The REAL harness chassis (the write-funnel rig's shape): ONE live
    # session row, the REAL write guard, the audit row on every call.
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
    plant_outline
    @source = mint_source(snapshot: "a" * 64, added_at: Time.now - 60)
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    super
  end

  # ── the world ─────────────────────────────────────────────────────────

  # The outline: chapter 1 with four filed questions (1.1–1.4), chapter 2
  # with THE canonical question (2.1 "Policy determines most of the
  # variance" (Q5)).
  def plant_outline
    ch1 = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                 position: 1, title: "chapter one")
    ch2 = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                 position: 2, title: "the variance chapter")
    4.times do |i|
      conn[:frontier_entries].insert(
        user_id: @user_id, quest_id: @quest_id, need: "question #{i + 1}",
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: ch1,
        chapter_set_by: "model", opened_at: Time.now - (100 - i)
      )
    end
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "Policy determines most of the variance",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: ch2,
      chapter_set_by: "model", opened_at: Time.now - 10
    )
  end

  def invoke(**args)
    Sync { @harness.invoke(build_tool("section_review"), audit_name: "section_review", **args) }
  end

  def draft_via_writer(**args)
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    Sync { @harness.invoke(build_tool("report_draft"), audit_name: "report_draft", **args) }
  ensure
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
  end

  def cell_of(address)
    Kquest::Queries::SectionDrafts.new(conn: conn)
      .call(quest_id: @quest_id, user_id: @user_id)
      .dig(:sections)&.find { |c| c[:address] == address }
  end

  def draft_row_for(address)
    cell = cell_of(address)
    conn[:section_drafts].where(quest_id: @quest_id, section_question_id: cell[:question_id]).first
  end

  # The scoped round's boundary state (D12): the mint's shape.
  def scope!(address, mechanical: [], draft_revision: nil)
    row = draft_row_for(address)
    conn[:phases].where(id: @session[:phase_id]).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
        section: address, draft_row_id: row[:id],
        draft_revision: draft_revision || row[:revision], mechanical: mechanical
      }))
    )
  end

  def clear_scope!
    conn[:phases].where(id: @session[:phase_id]).update(result: nil)
  end

  def phase_state
    text = conn[:phases].where(id: @session[:phase_id]).get(Sequel.lit("result::text"))
    text && JSON.parse(text)["section_review"]
  end

  def audit_rows(tool = "section_review")
    conn[:tool_calls].where(session_id: @session.fetch(:id), tool: tool).order(:seq)
  end

  # The harness converts a refusal into {error: "REFUSAL: …"} — it does NOT
  # raise. Through the harness: byte-match the outcome's line against the
  # runtime-parsed frozen fixture line with the SAME slots, then read the
  # audit row's error_class (the census token, never raw).
  def assert_harness_refusal(class_id, slots:, tool: "section_review")
    outcome = yield
    assert_instance_of Hash, outcome, "a refusal through the harness is the outcome hash, never a raise"
    assert_equal Kquest::Tools::Texts.refusal(tool, class_id, **slots), outcome[:error],
                 "byte-matched against the runtime-parsed frozen fixtures/#{tool}.md line"
    slots.each_value { |value| assert_includes outcome[:error], value.to_s, "every slot renders" }
    row = audit_rows(tool).last
    assert_equal false, row[:ok], "ok: false"
    assert_equal Kquest::Tools::Texts.error_class(tool, class_id), row[:error_class],
                 "the census-able rule-id token is the error_class (DR-01)"
    refute_includes row[:error_class].to_s, "::", "no :: path in the audit"
    outcome
  end

  def model_defect_rows
    conn[:section_defects].where(quest_id: @quest_id, raised_by: "model").order(:created_at, :id)
  end

  def machine_defect_rows
    conn[:section_defects].where(quest_id: @quest_id, raised_by: "machine").order(:created_at, :id)
  end

  # ── AC4: the eleven refusal classes, the EXACT wrong input ────────────

  def test_phase_not_verification_refusal_byte_matched_through_the_harness
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    assert_harness_refusal("phase-not-verification", slots: {phase: "synthesis(2/1)"}) do
      invoke(section: "2.1", verdict: "accept")
    end
    assert_empty model_defect_rows, "nothing written (L9)"
  end

  def test_mechanical_defects_open_refusal_byte_matched_through_the_harness
    draft_via_writer(section: "2.1",
                     deliverable: "alpha claims a thing[^7] and beta claims another[^9].")
    assert_harness_refusal("mechanical-defects-open",
                           slots: {section: "2.1", n: 2, revision: 1,
                                   list: "2 citation, 0 warrant"}) do
      invoke(section: "2.1", verdict: "accept")
    end
    assert_empty machine_defect_rows,
                 "a refusal creates nothing (L9) — the arm's probe rows rolled back with the savepoint"
    assert_nil draft_row_for("2.1")[:accepted_at], "an accept over unresolved citations creates nothing"
  end

  def test_machine_only_defect_refusal_byte_matched_through_the_harness
    draft_via_writer(section: "2.1", deliverable: "the clean prose of the section.")
    scope!("2.1")
    assert_harness_refusal("machine-only-defect", slots: {kind: "citation"}) do
      invoke(section: "2.1", verdict: "defects", defects: [{kind: "citation", text: "[^9]"}])
    end
    assert_harness_refusal("machine-only-defect", slots: {kind: "warrant"}) do
      invoke(section: "2.1", verdict: "defects", defects: [{kind: "warrant", text: "no warrant"}])
    end
  end

  def test_unknown_section_refusal_byte_matched_through_the_harness
    assert_harness_refusal("unknown-section", slots: {section: "9.9"}) do
      invoke(section: "9.9", verdict: "accept")
    end
  end

  def test_section_unplaced_refusal_byte_matched_through_the_harness
    draft_via_writer(section: "kq:0192abcd", deliverable: "the handle-addressed prose")
    assert_harness_refusal("section-unplaced", slots: {section: "kq:0192abcd"}) do
      invoke(section: "kq:0192abcd", verdict: "accept")
    end
  end

  def test_section_undrafted_refusal_byte_matched_through_the_harness
    assert_harness_refusal("section-undrafted",
                           slots: {section: "1.1", title: "question 1"}) do
      invoke(section: "1.1", verdict: "accept")
    end
  end

  def test_section_accepted_refusal_byte_matched_through_the_harness
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    draft_via_writer(section: "2.1", deliverable: "the policy prose, revised.")
    scope!("2.1")
    outcome = invoke(section: "2.1", verdict: "accept")
    assert_instance_of String, outcome
    assert_equal 2, draft_row_for("2.1")[:revision]
    # The refusal's natural input is a verdict on an accepted section in a
    # NEW round (the accept verdict belonged to the round that accepted).
    clear_scope!

    assert_harness_refusal("section-accepted",
                           slots: {section: "2.1", title: "Policy determines most of the variance",
                                   revision: 2}) do
      invoke(section: "2.1", verdict: "defects", defects: [{kind: "prose", text: "tighten"}])
    end
  end

  def test_verdict_malformed_names_each_specific
    draft_via_writer(section: "2.1", deliverable: "the clean prose of the section.")
    scope!("2.1")
    assert_harness_refusal("verdict-malformed", slots: {defect: "verdict \"maybe\""}) do
      invoke(section: "2.1", verdict: "maybe")
    end
    assert_harness_refusal("verdict-malformed", slots: {defect: "no verdict and no defects list"}) do
      invoke(section: "2.1")
    end
    assert_harness_refusal("verdict-malformed",
                           slots: {defect: "defect 1 kind \"tone\" is not one of rival, intent, prose, consistency"}) do
      invoke(section: "2.1", verdict: "defects", defects: [{kind: "tone", text: "off"}])
    end
    assert_harness_refusal("verdict-malformed", slots: {defect: "defect 1 without text"}) do
      invoke(section: "2.1", verdict: "defects", defects: [{kind: "prose"}])
    end
    assert_harness_refusal("verdict-malformed",
                           slots: {defect: "a defects verdict with an empty list on a clean mechanical list"}) do
      invoke(section: "2.1", verdict: "defects", defects: [])
    end
    assert_empty model_defect_rows, "every refused verdict created nothing"
  end

  def test_section_revised_refusal_byte_matched_through_the_harness
    draft_via_writer(section: "2.1", deliverable: "the prose the arm read.")
    scope!("2.1", draft_revision: 1)
    draft_via_writer(section: "2.1", deliverable: "the prose the arm did NOT read.")
    assert_harness_refusal("section-revised", slots: {section: "2.1", now: 2, armed: 1}) do
      invoke(section: "2.1", verdict: "accept")
    end
  end

  def test_verdict_recorded_refusal_byte_matched_through_the_harness
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    scope!("2.1")
    outcome = invoke(section: "2.1", verdict: "defects",
                     defects: [{kind: "prose", text: "the first verdict"}])
    assert_instance_of String, outcome
    assert_harness_refusal("verdict-recorded",
                           slots: {verdict: "defects", section: "2.1"}) do
      invoke(section: "2.1", verdict: "accept")
    end
    assert_equal 1, model_defect_rows.count, "the first verdict's row stands alone"
  end

  # The in-turn refusal (D8): a scoped round that ends text-only is refused
  # while the model can still act.
  def test_the_in_turn_unjudged_refusal_names_the_section
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    scope!("2.1")
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @session[:phase_id]).first,
      session: @session, config: {process: {}}
    )
    refusal = contract.terminal_remediation
    assert_equal Kquest::Tools::Texts.refusal("section_review", "section-unjudged",
                                              section: "2.1"), refusal
  end

  # ── AC5: the behaviours, the EXACT natural inputs ─────────────────────

  def test_the_canonical_accept_answers_the_frozen_line_and_freezes_the_section
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    draft_via_writer(section: "2.1", deliverable: "the policy prose, revised.")
    scope!("2.1")
    outcome = invoke(section: "2.1", verdict: "accept")

    assert_equal frozen_answer("section_review"), outcome,
                 "the fixture's frozen ```text answer, byte for byte"
    refute_nil draft_row_for("2.1")[:accepted_at], "accepted_at is set"
    assert_equal "accept", phase_state["verdicts"]["2.1"], "the phase's verdict is accept"
    assert_equal "accept", phase_state["verdict"]
    assert_equal "2.1", phase_state["verdict_section"]
    row = audit_rows.last
    assert row[:ok], "the audit row is ok"
  end

  def test_the_alias_and_the_uuid_address_the_same_section
    draft_via_writer(section: "1.1", deliverable: "the first section's prose.")
    draft_via_writer(section: "1.2", deliverable: "the second section's prose.")
    scope!("1.1")
    outcome = invoke(section: "Q1", verdict: "accept")
    assert_includes outcome, "section 1.1 \"question 1\" (Q1) accepted at revision 1"
    assert_equal "accept", phase_state["verdicts"]["1.1"]

    clear_scope!
    scope!("1.2")
    uuid = cell_of("1.2").fetch(:question_id)
    outcome = invoke(section: uuid, verdict: "accept")
    assert_includes outcome, "section 1.2 \"question 2\" (Q2) accepted at revision 1"
    assert_equal "accept", phase_state["verdicts"]["1.2"]
  end

  def test_defects_records_each_of_the_four_model_kinds
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    scope!("2.1")
    outcome = invoke(section: "2.1", verdict: "defects",
                     defects: [
                       {kind: "rival", text: "the rival stands unaddressed"},
                       {kind: "intent", text: "the intent drifts"},
                       {kind: "prose", text: "tighten"},
                       {kind: "consistency", text: "the two halves disagree"}
                     ])

    assert_includes outcome, "verdict: defects at revision 1"
    assert_includes outcome, "mechanical (the machine's): 0 citation, 0 warrant"
    assert_includes outcome, "model (yours): 1 rival, 1 intent, 1 prose, 1 consistency"
    assert_includes outcome, "the next round is a synthesis revise of this section"
    kinds = model_defect_rows.map { |r| r[:kind] }
    assert_equal %w[rival intent prose consistency], kinds
    row = model_defect_rows.first
    assert_equal 1, row[:draft_revision], "each row carries the draft's revision"
    assert_equal @session[:phase_id], row[:raised_by_phase_id]
    assert_nil draft_row_for("2.1")[:accepted_at], "a defects verdict never accepts"
  end

  def test_an_empty_defects_list_stands_on_a_dirty_arm
    draft_via_writer(section: "2.1",
                     deliverable: "alpha claims a thing[^7] and beta claims another[^9].")
    outcome = invoke(section: "2.1", verdict: "defects", defects: [])

    assert_instance_of String, outcome, "accepted as a verdict — the machine's rows stand"
    assert_includes outcome, "model (yours): none"
    assert_equal 2, machine_defect_rows.count, "the machine's two rows stand"
    assert_empty model_defect_rows, "no model row"
    assert_equal "defects", phase_state["verdicts"]["2.1"]
    assert_nil draft_row_for("2.1")[:accepted_at], "the list and accepted_at are never both"
  end

  def test_the_echo_against_a_dirty_arm_is_dropped_and_named
    draft_via_writer(section: "2.1",
                     deliverable: "alpha claims a thing[^7] and beta claims another[^9].")
    outcome = invoke(section: "2.1", verdict: "defects",
                     defects: [{kind: "citation", text: "[^9]"}, {kind: "prose", text: "tighten"}])

    assert_includes outcome,
                    "dropped 1 machine-kind entries from your list (citation): the " \
                    "graph-side checks are the machine's and its rows already stand"
    assert_equal %w[prose], model_defect_rows.map { |r| r[:kind] },
                 "the echo is dropped, never recorded (R6/D11)"
    assert_equal 2, machine_defect_rows.count
  end

  def test_a_defects_list_without_a_verdict_is_coerced
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    scope!("2.1")
    outcome = invoke(section: "2.1", defects: [{kind: "prose", text: "tighten"}])

    assert_includes outcome, "(verdict inferred: defects)"
    assert_equal %w[prose], model_defect_rows.map { |r| r[:kind] }
    assert_equal "defects", phase_state["verdicts"]["2.1"]
  end

  # The racing pair in ONE batch (D7): the draft row's FOR UPDATE lock
  # decides INSIDE the harness's transaction — the loser reads the winner's
  # committed verdict and refuses verdict-recorded; the list and
  # accepted_at are never both.
  def test_the_racing_pair_on_one_section_records_one_verdict
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    outcomes = Array.new(2)
    Sync do
      barrier = Async::Barrier.new
      barrier.async do
        outcomes[0] = begin
          @harness.invoke(build_tool("section_review"), audit_name: "section_review",
                                                          section: "2.1", verdict: "accept")
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.async do
        outcomes[1] = begin
          @harness.invoke(build_tool("section_review"), audit_name: "section_review",
                                                          section: "2.1", verdict: "defects",
                                                          defects: [{kind: "prose", text: "tighten"}])
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.wait
    end

    loser = outcomes.find { |o| o.is_a?(Hash) && o[:error] }
    winner = outcomes.find { |o| o.is_a?(String) }
    assert winner, "one racer recorded: #{outcomes.inspect}"
    assert loser, "the other racer refused: #{outcomes.inspect}"
    assert_equal Kquest::Tools::Texts.refusal("section_review", "verdict-recorded",
                                              verdict: winner.include?("accepted") ? "accept" : "defects",
                                              section: "2.1"), loser[:error]
    recorded = phase_state["verdicts"]
    assert_equal 1, recorded.size, "exactly ONE verdict recorded"
    accepted = draft_row_for("2.1")[:accepted_at]
    model_rows = model_defect_rows.count
    assert accepted.nil? || model_rows.zero?,
           "the list and accepted_at are never both (accepted=#{!accepted.nil?}, model=#{model_rows})"
    if recorded["2.1"] == "accept"
      refute_nil accepted, "the accept's freeze stands"
    else
      assert_equal 1, model_rows, "the defects list stands"
    end
  end

  def test_the_racing_pair_on_two_sections_records_both
    draft_via_writer(section: "1.1", deliverable: "the first section's prose.")
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    outcomes = Array.new(2)
    Sync do
      barrier = Async::Barrier.new
      barrier.async do
        outcomes[0] = begin
          @harness.invoke(build_tool("section_review"), audit_name: "section_review",
                                                          section: "1.1", verdict: "accept")
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.async do
        outcomes[1] = begin
          @harness.invoke(build_tool("section_review"), audit_name: "section_review",
                                                          section: "2.1", verdict: "defects",
                                                          defects: [{kind: "prose", text: "tighten"}])
        rescue StandardError => e
          {rig_error: "#{e.class}: #{e.message}"}
        end
      end
      barrier.wait
    end

    assert outcomes.all? { |o| o.is_a?(String) }, "both recorded: #{outcomes.inspect}"
    assert_equal(%w[1.1 2.1], phase_state["verdicts"].keys.sort, "both verdicts stand")
    refute_nil draft_row_for("1.1")[:accepted_at]
    assert_equal %w[prose], model_defect_rows.map { |r| r[:kind] }
  end

  def test_an_unscoped_round_runs_the_arm_at_the_call
    draft_via_writer(section: "2.1",
                     deliverable: "alpha claims a thing[^7] and beta claims another[^9].")
    assert_nil phase_state, "the unscoped round carries NO section_review key"
    outcome = invoke(section: "2.1", verdict: "defects", defects: [{kind: "prose", text: "tighten"}])

    assert_includes outcome, "mechanical (the machine's): 2 citation, 0 warrant"
    assert_equal 2, machine_defect_rows.count, "the machine rows inserted at the call"
    machine_defect_rows.each do |r|
      assert_equal "machine", r[:raised_by]
      assert_equal @session[:phase_id], r[:raised_by_phase_id]
    end
    assert_equal "defects", phase_state["verdicts"]["2.1"], "the verdicts map gains the address"
    assert_equal "defects", phase_state["verdict"], "the round's own verdict — the last recorded"
    assert_equal "2.1", phase_state["verdict_section"]
  end

  # ── AC8: acceptance is binding on the WRITE ───────────────────────────

  # I65 §G6 re-aim: the tool's parameter set gains `level` — the landed
  # cases stay byte-untouched; the S-a/S-b + level cases join
  # section_review_levels_test.rb BY NAME.
  def test_the_parameter_set_gains_level
    level = Kquest::Tools::SectionReview.parameters.dig("properties", "level")
    refute_nil level, "the tool's parameter set gains `level`"
    assert_equal "string", level["type"]
  end

  def test_report_draft_on_an_accepted_section_refuses_and_writes_nothing
    draft_via_writer(section: "2.1", deliverable: "the policy prose.")
    draft_via_writer(section: "2.1", deliverable: "the policy prose, revised.")
    scope!("2.1")
    invoke(section: "2.1", verdict: "accept")
    accepted_revision = draft_row_for("2.1")[:revision]
    clear_scope! # the refusals below run in a NEW round (the accept's own verdict is spent)

    slots = {section: "2.1", title: "Policy determines most of the variance",
             revision: accepted_revision}
    assert_harness_refusal("section-accepted", slots: slots, tool: "report_draft") do
      conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
      Sync { @harness.invoke(build_tool("report_draft"), audit_name: "report_draft",
                             section: "2.1", deliverable: "the re-opening write") }
    ensure
      conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    end
    assert_equal "the policy prose, revised.", draft_row_for("2.1")[:deliverable],
                 "the write never reached update_placed"
    assert_equal accepted_revision, draft_row_for("2.1")[:revision]

    assert_harness_refusal("section-accepted", slots: slots, tool: "report_draft") do
      conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
      Sync { @harness.invoke(build_tool("report_draft"), audit_name: "report_draft",
                             section: "Q5", deliverable: "the re-opening write") }
    ensure
      conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    end

    assert_harness_refusal("section-accepted", slots: slots, tool: "report_draft") do
      conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
      Sync { @harness.invoke(build_tool("report_draft"), audit_name: "report_draft",
                             section: "2.1", working: "working only") }
    ensure
      conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    end
  end
end
