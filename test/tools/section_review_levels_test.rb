# frozen_string_literal: true

require "json"
require_relative "../support/tool_rig"

# THE LEVEL ARM (I65 `ladder-assembly`, AC4/AC11): every refusal class
# through the REAL harness (the raw-class sweep), both levels' natural-shape
# accepts, the S-a refusal, the S-b coercion, and the FIVE racing pairs —
# each in ONE batch of ONE session (E8/D16 stays clear). The proof file's
# ONE refusal helper is assert_harness_refusal(class_id, slots:).
class SectionReviewLevelsTest < Minitest::Test
  non_transactional! "the racing pairs drive the harness beside its transaction"
  include ToolRig

  FIXTURE = File.expand_path("../../lib/kquest/tools/fixtures/section_review.md", __dir__)

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification", round_no: 2)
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

  def plant_outline
    ch1 = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                 position: 1, title: "chapter one")
    4.times do |i|
      conn[:frontier_entries].insert(
        user_id: @user_id, quest_id: @quest_id, need: "question #{i + 1}",
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: ch1,
        chapter_set_by: "model", opened_at: Time.now - (100 - i)
      )
    end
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

  def assert_harness_refusal(class_id, slots:, tool: "section_review")
    outcome = yield
    assert_instance_of Hash, outcome, "a refusal through the harness is the outcome hash"
    assert_equal Kquest::Tools::Texts.refusal(tool, class_id, **slots), outcome[:error],
                 "byte-matched against the runtime-parsed frozen fixtures/#{tool}.md line"
    row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: tool).order(:seq).last
    assert_equal false, row[:ok], "ok: false"
    assert_equal Kquest::Tools::Texts.error_class(tool, class_id), row[:error_class],
                 "the census-able rule-id token is the error_class"
    outcome
  end

  # A LEVEL round's mint shape: the carrier with the two accepted sections.
  def level_round!(level, chapter: nil)
    ["1.1", "1.2"].each do |address|
      draft_via_writer(section: address, deliverable: "the accepted prose of #{address}.")
      cell = Kquest::Queries::SectionDrafts.new(conn: conn)
              .call(quest_id: @quest_id, user_id: @user_id)[:sections]
              .find { |c| c[:address] == address }
      conn[:section_drafts].where(id: cell[:row_id]).update(accepted_at: Sequel.lit("now()"))
    end
    cells = Kquest::Queries::SectionDrafts.new(conn: conn)
            .call(quest_id: @quest_id, user_id: @user_id)[:sections]
    assembled = cells.select { |c| c[:state] == "accepted" }.map do |c|
      {address: c[:address], draft_row_id: c[:row_id], draft_revision: c[:revision],
       title: c[:title]}
    end
    conn[:phases].where(id: @session[:phase_id]).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
        level: level, chapter: chapter, assembled: assembled, mechanical: []
      }))
    )
  end

  # ── the raw-class sweep (standing correction (21)) ──────────────────

  def test_level_round_required_in_a_section_round_byte_matched
    draft_via_writer(section: "1.1", deliverable: "the prose of one dot one.")
    assert_harness_refusal("level-round-required", slots: {level: "chapter"}) do
      invoke(level: "chapter", verdict: "accept")
    end
    assert_harness_refusal("level-round-required", slots: {level: "report"}) do
      invoke(level: "report", verdict: "accept")
    end
  end

  def test_level_section_not_accepted_names_each_why
    level_round!("chapter", chapter: "1")
    # drafted-unaccepted: 1.3
    draft_via_writer(section: "1.3", deliverable: "drafted, never accepted.")
    assert_harness_refusal("level-section-not-accepted",
                           slots: {section: "1.3", title: "question 3", level: "chapter",
                                   why: "it is drafted-unaccepted"}) do
      invoke(level: "chapter", verdict: "defects",
             defects: [{kind: "consistency", text: "x", section: "1.3"}])
    end
    # no draft: 1.4
    assert_harness_refusal("level-section-not-accepted",
                           slots: {section: "1.4", title: "question 4", level: "chapter",
                                   why: "it has no draft"}) do
      invoke(level: "chapter", verdict: "defects",
             defects: [{kind: "consistency", text: "x", section: "1.4"}])
    end
  end

  # I65 judge hold F4 — the %{why} slot's two UNASSERTED arms (§S1 names
  # four values): an ACCEPTED section of ANOTHER chapter (the discarded
  # expression at section_review.rb read it drafted-unaccepted) and an
  # accepted-AND-escalated section (the escalated arm reads FIRST — the
  # judge's cell C: a bare return on the accepted arm alone would mis-read
  # it, so the order is pinned by the accepted-and-escalated cell).
  def test_level_section_not_accepted_names_another_chapter_and_escalated_whys
    level_round!("chapter", chapter: "1")
    # chapter 2's ACCEPTED 2.1 stands OUTSIDE this chapter round's material
    # (the carrier assembles chapter 1's accepted set only)
    ch2 = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                 position: 2, title: "chapter two")
    q21 = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "chapter two's question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: ch2,
      chapter_set_by: "model", opened_at: Time.now - 90
    )
    draft_via_writer(section: "2.1", deliverable: "the other chapter's prose.")
    conn[:section_drafts].where(section_question_id: q21).update(accepted_at: Sequel.lit("now()"))
    # 1.3 accepted AFTER the carrier was written — accepted, escalated, and
    # NOT assembled (the judge's cell C shape: the order-proof cell)
    q13 = conn[:frontier_entries].where(need: "question 3").first
    draft_via_writer(section: "1.3", deliverable: "the accepted-and-escalated prose.")
    row13 = conn[:section_drafts].where(section_question_id: q13[:id]).first
    conn[:section_drafts].where(id: row13[:id]).update(accepted_at: Sequel.lit("now()"))
    plant_escalated!(row13, "1.3")

    assert_harness_refusal("level-section-not-accepted",
                           slots: {section: "2.1", title: "chapter two's question", level: "chapter",
                                   why: "it belongs to another chapter"}) do
      invoke(level: "chapter", verdict: "defects",
             defects: [{kind: "consistency", text: "x", section: "2.1"}])
    end
    assert_harness_refusal("level-section-not-accepted",
                           slots: {section: "1.3", title: "question 3", level: "chapter",
                                   why: "it is escalated"}) do
      invoke(level: "chapter", verdict: "defects",
             defects: [{kind: "consistency", text: "x", section: "1.3"}])
    end
  end

  # The ESCALATED shape (the reader's own law): an open defect on the
  # draft's CURRENT revision AND the section's review rounds at the cap —
  # the judge's probe cell C rig, transplanted verbatim in shape.
  def plant_escalated!(row, address)
    conn[:section_defects].insert(
      user_id: @user_id, quest_id: @quest_id, section_draft_id: row[:id],
      draft_revision: row[:revision], kind: "prose", text: "the escalated defect",
      raised_by_phase_id: @session.fetch(:phase_id), raised_by: "model"
    )
    3.times do
      # the F1 law's own idiom (the planted key is a deterministic
      # continuation of the quest's verification sequence): this file's setup
      # pins the session phase at round_no 2, so `count + 1` would collide on
      # uq_phases_quest_kind_round_attempt — the MAX round + 1 cannot.
      pid = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "verification",
                                 round_no: (conn[:phases].where(quest_id: @quest_id,
                                                                kind: "verification").max(:round_no) || 0) + 1,
                                 attempt_no: 1, state: "complete",
                                 started_at: Time.now - 30, ended_at: Time.now - 20,
                                 created_at: Time.now - 30)
      conn[:phases].where(id: pid).update(
        result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
          "section" => address, "verdict" => "defects", "verdict_section" => address
        }))
      )
    end
  end

  def test_level_kind_refusal_byte_matched
    level_round!("chapter", chapter: "1")
    assert_harness_refusal("level-kind", slots: {kind: "prose", level: "chapter"}) do
      invoke(level: "chapter", verdict: "defects",
             defects: [{kind: "prose", text: "tighten"}])
    end
    assert_harness_refusal("level-kind", slots: {kind: "citation", level: "chapter"}) do
      invoke(level: "chapter", verdict: "defects",
             defects: [{kind: "citation", text: "[^9]"}])
    end
  end

  def test_level_section_unplaced_refusal_byte_matched
    level_round!("report")
    draft_via_writer(section: "kq:0192abcd", deliverable: "the handle prose")
    assert_harness_refusal("section-unplaced", slots: {section: "kq:0192abcd"}) do
      invoke(level: "report", verdict: "defects",
             defects: [{kind: "consistency", text: "x", section: "kq:0192abcd"}])
    end
  end

  def test_phase_not_verification_precedes_the_level_arms
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    assert_harness_refusal("phase-not-verification", slots: {phase: "synthesis(2/1)"}) do
      invoke(level: "chapter", verdict: "accept")
    end
  ensure
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
  end

  def test_section_revised_refusal_byte_matched_at_a_level
    level_round!("chapter", chapter: "1")
    armed = JSON.parse(conn[:phases].where(id: @session[:phase_id])
                          .get(Sequel.lit("result::text")))["section_review"]
    row = conn[:section_drafts].where(id: armed["assembled"].first["draft_row_id"]).first
    conn[:section_drafts].where(id: row[:id]).update(revision: 5, updated_at: Time.now)
    assert_harness_refusal("section-revised",
                           slots: {section: "1.1", now: 5, armed: 1}) do
      invoke(level: "chapter", verdict: "defects",
             defects: [{kind: "consistency", text: "x", section: "1.1"}])
    end
  end

  def test_verdict_recorded_in_a_level_round_byte_matched
    level_round!("chapter", chapter: "1")
    out = invoke(level: "chapter", verdict: "accept")
    assert_instance_of String, out
    assert_harness_refusal("verdict-recorded",
                           slots: {verdict: "accept", section: "1"}) do
      invoke(level: "chapter", verdict: "accept")
    end
  end

  def test_verdict_malformed_names_the_other_level_and_the_shapes
    level_round!("chapter", chapter: "1")
    assert_harness_refusal("verdict-malformed",
                           slots: {defect: "level \"report\" in a chapter round"}) do
      invoke(level: "report", verdict: "accept")
    end
    assert_harness_refusal("verdict-malformed",
                           slots: {defect: "verdict \"maybe\""}) do
      invoke(level: "chapter", verdict: "maybe")
    end
  end

  # I65-R22 (§S2.3 L3 — the landed arm (7) in its LEVEL shape): a level
  # defects verdict with an EMPTY list on a CLEAN mechanical list carries
  # nothing — refused verdict-malformed BEFORE the record (the round is
  # still un-judged: a second call is admitted).
  def test_a_level_defects_verdict_with_an_empty_list_on_a_clean_mechanical_list_is_refused
    level_round!("chapter", chapter: "1")
    assert_harness_refusal("verdict-malformed",
                           slots: {defect: "a defects verdict with an empty list on a clean mechanical list"}) do
      invoke(level: "chapter", verdict: "defects", defects: [])
    end
    armed = JSON.parse(conn[:phases].where(id: @session[:phase_id])
                             .get(Sequel.lit("result::text")))["section_review"]
    assert_nil armed["verdict"], "the refused round records NO verdict"
    out = invoke(level: "chapter", verdict: "accept")
    assert_instance_of String, out, "the round is still un-judged — a second call is admitted"

    level_round!("report")
    assert_harness_refusal("verdict-malformed",
                           slots: {defect: "a defects verdict with an empty list on a clean mechanical list"}) do
      invoke(level: "report", verdict: "defects", defects: [])
    end
  end

  # the ruling's admitted side: an EMPTY model list over a DIRTY mechanical
  # list is ADMITTED on both levels — the mechanical entries carry the round.
  def test_a_level_defects_verdict_with_an_empty_list_over_a_dirty_mechanical_list_is_admitted
    ["chapter", "report"].each do |level|
      level_round!(level, chapter: level == "chapter" ? "1" : nil)
      armed = JSON.parse(conn[:phases].where(id: @session[:phase_id])
                               .get(Sequel.lit("result::text")))["section_review"]
      armed["mechanical"] = [{"kind" => "citation", "text" => "[^9] unresolved",
                              "section" => "1.1"}]
      conn[:phases].where(id: @session[:phase_id]).update(
        result: Sequel.lit("?::jsonb", JSON.generate("section_review" => armed))
      )
      out = invoke(level: level, verdict: "defects", defects: [])
      assert_instance_of String, out, "the mechanical entries carry the round"
      armed = JSON.parse(conn[:phases].where(id: @session[:phase_id])
                               .get(Sequel.lit("result::text")))["section_review"]
      assert_equal "defects", armed["verdict"], "the verdict is recorded"
      assert_equal 1, armed["mechanical"].size, "the mechanical list stands"
    end
  end

  def test_mechanical_defects_open_refusal_at_a_level
    level_round!("chapter", chapter: "1")
    armed = JSON.parse(conn[:phases].where(id: @session[:phase_id])
                          .get(Sequel.lit("result::text")))["section_review"]
    armed["mechanical"] = [{"kind" => "citation", "text" => "[^9] unresolved",
                            "section" => "1.1"}]
    conn[:phases].where(id: @session[:phase_id]).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => armed))
    )
    assert_harness_refusal("mechanical-defects-open",
                           slots: {section: "1.1", n: 1, revision: 1, list: "1 citation"}) do
      invoke(level: "chapter", verdict: "accept")
    end
  end

  # ── both levels' natural-shape accepts (the §S1 reply shapes) ────────

  def test_natural_shape_accepts_for_both_levels
    level_round!("chapter", chapter: "1")
    out = invoke(level: "chapter", verdict: "accept")
    assert_instance_of String, out, out.class.to_s
    assert_includes out, "chapter 1 \"chapter one\" assembled and ACCEPTED"
    assert_includes out, "2 accepted section(s) (1.1, 1.2)"

    level_round!("report")
    out = invoke(level: "report", verdict: "accept")
    assert_instance_of String, out
    assert_includes out, "the report assembled and ACCEPTED"
    accepted = conn[:section_drafts].where(quest_id: @quest_id).exclude(accepted_at: nil).count
    assert_equal 2, accepted, "an accept writes NO section row and NO chapter row"
  end

  def test_the_sb_coercion_names_itself_in_the_reply
    level_round!("chapter", chapter: "1")
    out = invoke(section: "1.1", verdict: "defects",
                 defects: [{kind: "consistency", text: "1.1 contradicts 1.2"}])
    assert_instance_of String, out
    assert_includes out, "RE-OPENED: 1.1", "the section-shaped call is the level's named defect"
    assert_includes out, "(coerced to the chapter round's verdict: a section-shaped call)"
    row = conn[:section_drafts].where(quest_id: @quest_id, revision: 1).first
    # I65 serial re-take fix: the two accepted rows share revision 1 — the
    # unnamed .first read is ORDER-DEPENDENT (a fresh database's page order
    # served 1.2 here once). The named section's OWN row is the pin.
    q1 = conn[:frontier_entries].where(quest_id: @quest_id, need: "question 1").first
    row = conn[:section_drafts].where(quest_id: @quest_id,
                                      section_question_id: q1[:id]).first
    assert_nil row[:accepted_at], "the named section RE-OPENED (R6: staged first, both cleared)"
  end

  # ── the five racing and batch shapes (AC11, gate level-races) ────────

  def batch(*calls)
    Sync do
      calls.map { |args| @harness.invoke(build_tool("section_review"),
                                         audit_name: "section_review", **args) }
    end
  end

  def test_two_level_verdicts_in_one_batch_the_loser_is_verdict_recorded
    level_round!("chapter", chapter: "1")
    first, second = batch({level: "chapter", verdict: "accept"},
                          {level: "chapter", verdict: "accept"})
    assert(first.is_a?(String) || second.is_a?(String), "one wins")
    loser = [first, second].find { |o| o.is_a?(Hash) }
    assert loser, "the loser refuses"
    assert_includes loser[:error], "REFUSAL: VERDICT-RECORDED"
  end

  def test_a_level_verdict_and_a_section_shaped_verdict_in_one_batch
    level_round!("chapter", chapter: "1")
    first, second = batch({level: "chapter", verdict: "accept"},
                          {section: "1.1", verdict: "defects",
                           defects: [{kind: "consistency", text: "x"}]})
    recorded = conn[:phases].where(id: @session[:phase_id])
                           .get(Sequel.lit("result::text"))
    state = JSON.parse(recorded)["section_review"]
    assert state["verdict"], "ONE verdict per round"
    loser = [first, second].find { |o| o.is_a?(Hash) }
    assert loser, "the second-shaped call loses (the coercion or the refusal)"
  end

  def test_a_reopen_and_report_bind_in_one_batch
    level_round!("chapter", chapter: "1")
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    sync_result = Sync do
      r1 = @harness.invoke(build_tool("section_review"), audit_name: "section_review",
                           level: "chapter", verdict: "defects",
                           defects: [{kind: "consistency", text: "x", section: "1.1"}])
      r2 = @harness.invoke(build_tool("report_bind"), audit_name: "report_bind")
      [r1, r2]
    end
    _r1, r2 = sync_result
    assert_instance_of Hash, r2
    assert_includes r2[:error], "REFUSAL: PHASE-NOT-SYNTHESIS",
                    "the bind refuses the verification phase"
  end

  def test_two_level_defects_naming_one_section_in_one_verdict_stage_both_and_clear_once
    level_round!("chapter", chapter: "1")
    out = invoke(level: "chapter", verdict: "defects",
                 defects: [{kind: "consistency", text: "one", section: "1.1"},
                           {kind: "intent", text: "two", section: "1.1"}])
    assert_instance_of String, out
    rows = conn[:section_defects].where(quest_id: @quest_id, raised_by: "model").count
    assert_equal 2, rows, "both entries staged on 1.1"
    accepted = conn[:section_drafts].where(quest_id: @quest_id).exclude(accepted_at: nil).count
    assert_equal 1, accepted, "ONE clear — 1.2 stays accepted"
  end

  def test_a_reopen_and_report_draft_in_one_batch
    level_round!("chapter", chapter: "1")
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification")
    result = Sync do
      r1 = @harness.invoke(build_tool("section_review"), audit_name: "section_review",
                           level: "chapter", verdict: "defects",
                           defects: [{kind: "consistency", text: "x", section: "1.1"}])
      r2 = @harness.invoke(build_tool("report_draft"), audit_name: "report_draft",
                           section: "1.1", deliverable: "the re-opened section's new prose.")
      [r1, r2]
    end
    _r1, r2 = result
    assert_instance_of Hash, r2
    assert_includes r2[:error], "REFUSAL: PHASE-NOT-SYNTHESIS",
                    "the write refuses the verification phase"
  end
end
