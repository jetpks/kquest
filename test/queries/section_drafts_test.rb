# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/tool_rig"

# THE ONE SECTION READER (I61 `section-drafts`, AC3) — `Queries::SectionDrafts#call`
# answers the section state the writer, the binder and the contract's listing
# all consume, keyed by the SURVIVOR's identity (D1: the address is a
# derivation — a fork re-addresses a draft and never orphans it). The proofs
# drive the writer through the REAL harness for the rows (never a hand-built
# row where a door exists) and plant ONLY the unrepresentable-by-a-door row
# (the orphaned map question) directly.
class SectionDraftsReaderTest < Minitest::Test
  include ToolRig

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    @harness = harness_for(@session)
    mint_outline
    mint_source(snapshot: "the corpus holds the brinson attribution study",
                added_at: Time.now - 60)
  end

  def teardown
    return unless @user_id

    conn[:report_citations].where(user_id: @user_id).delete
    conn[:section_drafts].where(user_id: @user_id).delete
    conn[:report_versions].where(user_id: @user_id).delete
    conn[:frontier_entries].where(user_id: @user_id).delete
    Kquest::Engine::SessionSupervisor.registry_clear
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  def harness_for(session)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    Kquest::Engine::ToolHarness.new(conn: conn, session: session, ledger: ledger, config: config)
  end

  def mint_outline
    @chapter = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                              position: 1, title: "the scope")
    @q1 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the head question",
                                          chapter_id: @chapter)
    @q2 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the survivor need",
                                          parent_id: @q1, expansion_kind: "refinement",
                                          expansion_set_by: "model",
                                          expansion_reason: "the chain's child")
    @q3 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the second question",
                                          chapter_id: @chapter)
    @q4 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the map question")
  end

  def invoke(tool, **args)
    Sync { @harness.invoke(build_tool(tool), audit_name: tool, **args) }
  end

  def read(cap: nil)
    args = {quest_id: @quest_id, user_id: @user_id}
    args[:cap] = cap if cap
    Kquest::Queries::SectionDrafts.new(conn: conn).call(**args)
  end

  def land_the_ac_rows
    invoke("report_draft", section: "1.1",
           deliverable: "the placed prose[^1]", working: "the container notes")
    invoke("report_draft", section: "1.2", deliverable: "unresolvable prose[^9]")
    invoke("report_draft", section: "9.9", deliverable: "unplaced prose")
  end

  # ── AC3: the payload ────────────────────────────────────────────────────

  def test_the_sections_answer_in_outline_order_with_the_totals
    land_the_ac_rows
    payload = read

    assert_equal %w[1 1.1 1.2], payload[:sections].map { |c| c[:address] },
                 "outline order, pre-order"
    chapter, placed, second = payload[:sections]
    assert_equal "chapter", chapter[:kind]
    assert_equal @chapter, chapter[:chapter_id]
    assert_nil chapter[:question_id]
    assert_nil chapter[:state], "undrafted"

    assert_equal @q2, placed[:question_id], "the SURVIVOR's id"
    assert_equal 2, placed[:question_seq], "the survivor's Q<n> rank"
    assert_equal "drafted", placed[:state]
    assert placed[:deliverable] && placed[:working], "both regions present (booleans)"
    assert_equal 1, placed[:revision]
    assert_equal true, placed[:citations_resolve],
                 "[^1] inside the corpus resolves through the SAME pass the binder runs"

    assert_equal "drafted", second[:state]
    assert_equal false, second[:citations_resolve], "[^9] does not resolve — the same pass"

    # I64 section-review re-aim: the totals gain the loop's partition
    # (to_review: 2, to_revise: 0 — every earlier key unchanged)
    assert_equal({sections: 3, drafted: 2, bound: 0, accepted: 0, with_deliverable: 2,
                  working_only: 0, unplaced: 1, orphaned: 0, to_review: 2, to_revise: 0},
                 payload[:totals])
    assert_equal "9.9", payload[:unplaced].first[:key]
    assert_equal "unplaced prose", payload[:unplaced].first[:deliverable]
    assert_equal 1, payload[:unplaced].first[:revision]
    assert_equal 0, payload[:unplaced_more]
    assert_empty payload[:orphaned]
  end

  # ── D1: the address is a derivation — the fork re-addresses, never orphans

  def test_a_fork_re_addresses_the_draft_and_the_next_write_re_points_the_row
    land_the_ac_rows
    # The chain forks: a second child under Q1 (Q1 was 1.1's survivor through
    # the unary contraction; with two children Q1 is its own survivor at 1.1
    # and Q2 heads 1.1.1), then Q2 gains a child of its own (the survivor of
    # 1.1.1 becomes Q4).
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: @session[:phase_id], need: "the second child",
                                    parent_id: @q1, expansion_kind: "aspect",
                                    expansion_set_by: "model", expansion_reason: "a fork")
    @q5 = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                          phase_id: @session[:phase_id], need: "the deeper need",
                                          parent_id: @q2, expansion_kind: "refinement",
                                          expansion_set_by: "model", expansion_reason: "deeper")

    payload = read
    assert_equal %w[1 1.1 1.1.1 1.1.2 1.2], payload[:sections].map { |c| c[:address] },
                 "the fork renumbered the document"
    forked = payload[:sections].find { |c| c[:address] == "1.1.1" }
    assert_equal @q5, forked[:question_id], "the survivor is the fork's deepest question"
    assert_equal "drafted", forked[:state],
                 "the row (stored with Q2's id) attached by CHAIN MEMBER — never orphaned"
    assert_equal @q1, payload[:sections].find { |c| c[:address] == "1.1" }[:question_id],
                 "Q1 is now its own survivor — the address moved, the identity rank did not"
    assert_equal 1, conn[:section_drafts].where(quest_id: @quest_id,
                                                section_question_id: @q2).count,
                 "ONE row — the fork duplicated nothing"

    # The NEXT placed write re-points the stored identity to the SURVIVOR's id.
    out = invoke("report_draft", section: "1.1.1", deliverable: "re-aimed prose[^1]")
    assert_instance_of String, out, "the placed write resolves through the fork: #{out.inspect}"
    assert_equal 1, conn[:section_drafts].where(quest_id: @quest_id,
                                                section_question_id: [@q2, @q5]).count,
                 "ONE row for the section"
    refute_nil conn[:section_drafts].where(quest_id: @quest_id,
                                           section_question_id: @q5).first,
               "the stored identity is now the NEW survivor's id (R2b)"
  end

  # ── the orphaned arm: a row whose question is in NO listed section ─────

  def test_a_row_whose_question_is_in_no_listed_section_rides_orphaned
    land_the_ac_rows
    # Unrepresentable by a door (the map question is no section — the writer
    # stages unplaced), so this row is planted: the reader must LIST it, not
    # drop it.
    conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                 section_question_id: @q4,
                                 deliverable: "a map question's draft", revision: 1)
    payload = read
    assert_equal 1, payload[:totals][:orphaned]
    assert_equal @q4, payload[:orphaned].first[:question_id]
    assert_equal "a map question's draft", payload[:orphaned].first[:deliverable]
    refute_includes payload[:sections].map { |c| c[:address] }, "the map question is no section"
  end

  # ── the cap truncates with `more`, and the totals never disagree ───────

  def test_the_cap_truncates_with_more_and_the_totals_cover_the_whole_outline
    land_the_ac_rows
    payload = read(cap: 2)
    assert_equal 2, payload[:sections].size
    assert_equal %w[1 1.1], payload[:sections].map { |c| c[:address] }
    assert_equal 1, payload[:more], "the honest overflow"
    assert_equal 3, payload[:totals][:sections], "totals over the WHOLE outline"
    assert_equal 2, payload[:totals][:drafted], "drafts beyond the cap still count"
  end

  # ── the bound precedence ───────────────────────────────────────────────

  def test_a_bound_section_reads_bound_with_the_version_seq
    land_the_ac_rows
    invoke("report_draft", section: "1.1", deliverable: "the bound prose[^1]")
    invoke("report_draft", section: "1.2", deliverable: "the resolvable second prose[^1]")
    # I65 §S2.5 §G6 re-aim: the bind's set is the ACCEPTED set only — the
    # accepted rows read `accepted` (the landed precedence) with their
    # bound_version_seq beside; the reader's `bound` state stays the
    # bound-but-unaccepted shape (planted directly — the loop never writes
    # it: the R6 re-open clears accepted_at AND bound_version_id together)
    conn[:section_drafts].where(deliverable: "the resolvable second prose[^1]")
                         .update(accepted_at: Time.now)
    invoke("report_bind")
    payload = read
    accepted_cell = payload[:sections].find { |c| c[:address] == "1.2" }
    assert_equal "accepted", accepted_cell[:state],
                 "the accepted row reads accepted (the precedence stands)"
    assert_equal 1, accepted_cell[:bound_version_seq],
                 "the version it bound into rides beside the accepted state"
    assert_equal "drafted", payload[:sections].find { |c| c[:address] == "1.1" }[:state],
                 "the unaccepted section reads drafted (it binds never — §S2.5)"
    version_id = conn[:report_versions].where(quest_id: @quest_id, standing: true).get(:id)
    conn[:section_drafts].where(deliverable: "the bound prose[^1]")
                         .update(accepted_at: nil, bound_version_id: version_id)
    payload = read
    placed = payload[:sections].find { |c| c[:address] == "1.1" }
    assert_equal "bound", placed[:state]
    assert_equal 1, placed[:bound_version_seq]
    assert_equal 1, payload[:totals][:bound],
                 "the bound-but-unaccepted shape is the reader's bound state"
    assert_equal 0, payload[:totals][:drafted]
  end
end

Minitest.after_run { puts "SECTION_READER_OK" }
