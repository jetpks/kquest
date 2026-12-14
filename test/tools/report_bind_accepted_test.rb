# frozen_string_literal: true

require "json"
require_relative "../support/tool_rig"
# GuardValues rides inside the runner (a nested class, not a Zeitwerk path —
# the tool's own level_reply loads it the same way)
require_relative "../../lib/kquest/orchestrator/phase_runner"

# THE BIND OVER THE ACCEPTED SET (I65 `ladder-assembly`, AC7/AC10): the
# accepted set + the labelled frontier + the machine-written frame; a
# drafted-unaccepted deliverable is NEVER in the artifact; NOTHING-ACCEPTED
# with drafted sections standing; VERSION-STANDING byte-identical for a
# CURRENT standing version. The proof file's ONE refusal helper is
# assert_harness_refusal(class_id, slots:).
class ReportBindAcceptedTest < Minitest::Test
  non_transactional! "the bind walks the real harness beside its transaction"
  include ToolRig

  FIXTURE = File.expand_path("../../lib/kquest/tools/fixtures/report_bind.md", __dir__)

  # The proof file's ONE refusal helper (the I62 shape): through the REAL
  # harness the refusal is the outcome hash — byte-matched against the
  # runtime-parsed frozen fixture line, the audit row's error_class read.
  def assert_harness_refusal(class_id, slots:, tool: "report_bind")
    outcome = yield
    assert_instance_of Hash, outcome, "a refusal through the harness is the outcome hash"
    assert_equal Kquest::Tools::Texts.refusal(tool, class_id, **slots), outcome[:error],
                 "byte-matched against the runtime-parsed frozen fixtures/#{tool}.md line"
    row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: tool).order(:seq).last
    assert_equal false, row[:ok], "ok: false"
    assert_equal Kquest::Tools::Texts.error_class(tool, class_id), row[:error_class]
    outcome
  end

  def setup
    mint
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
    ch1 = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                 position: 1, title: "chapter one", state: "active")
    2.times do |i|
      conn[:frontier_entries].insert(
        user_id: @user_id, quest_id: @quest_id, need: "question #{i + 1}",
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: ch1,
        chapter_set_by: "model", opened_at: Time.now - (50 - i)
      )
    end
  end

  def teardown
    Kquest::Engine::SessionSupervisor.registry_clear
    super
  end

  def invoke_synthesis(tool, **args)
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    Sync { @harness.invoke(build_tool(tool), audit_name: tool, **args) }
  ensure
    # fk_report_versions_phase (id, quest_id, kind) pins a phase's kind once
    # a version is minted from it — the ensure-flip is skipped on the pinned
    # phase (the trap the spec seat measured).
    pinned = conn[:report_versions].where(synthesis_phase_id: @session[:phase_id]).count.positive?
    conn[:phases].where(id: @session[:phase_id]).update(kind: "verification") unless pinned
  end

  def draft_and_accept(address, prose)
    invoke_synthesis("report_draft", section: address, deliverable: prose)
    cell = Kquest::Queries::SectionDrafts.new(conn: conn)
            .call(quest_id: @quest_id, user_id: @user_id)[:sections]
            .find { |c| c[:address] == address }
    conn[:section_drafts].where(id: cell[:row_id]).update(accepted_at: Sequel.lit("now()"))
  end

  def body_of
    version = conn[:report_versions].where(quest_id: @quest_id).order(Sequel.desc(:version_seq)).first
    Kquest::BlobUploader.uploaded_file(
      JSON.generate({"id" => version[:body_blob_key], "storage" => "store"})
    ).read
  end

  def test_the_bind_composes_frame_outline_accepted_set_frontier_footnotes_in_order
    draft_and_accept("1.1", "the accepted prose of one dot one.")
    invoke_synthesis("report_draft", section: "1.2", deliverable: "the DRAFTED prose never binds.")
    out = invoke_synthesis("report_bind")
    assert_instance_of String, out
    body = body_of
    frame_at = body.index("<!-- kq:frame:v1:begin -->")
    outline_at = body.index("# 1 chapter one")
    accepted_at = body.index("the accepted prose of one dot one.")
    frontier_at = body.index("## Open frontier — not accepted")
    assert frame_at, "the frame is the artifact's head (AC10)"
    assert outline_at && outline_at > frame_at, "the outline region follows the frame"
    assert accepted_at && accepted_at > outline_at, "the accepted set follows the outline"
    assert frontier_at && frontier_at > accepted_at, "the frontier follows the accepted set"
    assert_includes body, '- 1.2 "question 2" — drafted', "the frontier names the drafted section"
    refute_includes body, "the DRAFTED prose never binds", "a drafted deliverable NEVER binds"
    refute_includes body.scan(/^[^#]*\[\^\d+\]/).join, "kq:frame", "no [^ token of the frame's own"
  end

  def test_nothing_accepted_with_drafted_sections_standing
    invoke_synthesis("report_draft", section: "1.1", deliverable: "drafted, never accepted.")
    assert_harness_refusal("nothing-accepted", slots: {}, tool: "report_bind") do
      invoke_synthesis("report_bind")
    end
  end

  def test_nothing_to_bind_still_first_when_nothing_is_drafted_at_all
    assert_harness_refusal("nothing-to-bind", slots: {}, tool: "report_bind") do
      invoke_synthesis("report_bind")
    end
  end

  def test_a_current_standing_version_still_refuses_version_standing_byte_identical
    draft_and_accept("1.1", "the accepted prose of one dot one.")
    first = invoke_synthesis("report_bind")
    assert_instance_of String, first
    # a re-bind with NOTHING newly accepted is a CURRENT standing (R6b):
    # every accepted placed section is bound in version 1 (arm b vacuous —
    # no accepted placed section is DISTINCT FROM it) and no marked row lost
    # its acceptance (arm a vacuous); a NEW accept after the bind is the
    # STALE arm now (arm b), asserted in the cross-reading below
    assert_harness_refusal("version-standing",
                           slots: {version: "version 1"}, tool: "report_bind") do
      invoke_synthesis("report_bind")
    end
  end

  def test_a_stale_standing_version_is_superseded_inside_the_mint
    draft_and_accept("1.1", "the accepted prose of one dot one.")
    first = invoke_synthesis("report_bind")
    assert_instance_of String, first
    # staleness A: a row the standing version marked loses its acceptance
    cell = Kquest::Queries::SectionDrafts.new(conn: conn)
            .call(quest_id: @quest_id, user_id: @user_id)[:sections]
            .find { |c| c[:address] == "1.1" }
    conn[:section_drafts].where(id: cell[:row_id]).update(accepted_at: nil)
    draft_and_accept("1.2", "the accepted prose of one dot two.")
    out = invoke_synthesis("report_bind")
    assert_instance_of String, out
    assert_includes out, "superseded version 1 —", "the reply names the supersession (R6/L13)"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id, standing: true).count
  end

  # R6b: ONE measure, two readers — the runner's `v_stale_standing` guard
  # and the binder's STALE arm read the SAME answer through
  # `Queries::StaleStanding`, on a planted CURRENT state and a planted
  # STALE state (never two copies that can drift).
  def test_the_runner_and_the_tool_read_the_same_staleness_answer
    runner_values = lambda {
      Kquest::Orchestrator::GuardValues.new(
        conn: conn, quest: conn[:quests].where(id: @quest_id).first,
        phase: conn[:phases].where(id: @session.fetch(:phase_id)).first,
        config: {engine: {}, tools: {}, process: {}, stop_rules: []},
        session_id: nil, watcher: nil
      ).value("v_stale_standing")
    }
    tool_measure = lambda {
      standing = conn[:report_versions].where(quest_id: @quest_id, standing: true).first
      Kquest::Queries::StaleStanding.new(conn: conn)
                                    .call(quest_id: @quest_id, standing: standing)
    }
    draft_and_accept("1.1", "the accepted prose of one dot one.")
    invoke_synthesis("report_bind") # binds v1 — CURRENT (nothing unbound-but-accepted)
    assert_equal 0, runner_values.call, "the runner's guard reads CURRENT"
    assert_equal false, tool_measure.call, "the tool's measure reads the SAME answer"
    # the STALE state (arm b): 1.2 accepted AFTER the bind — accepted,
    # placed, unbound; no temporal clause saves the standing version (R6b)
    draft_and_accept("1.2", "the accepted prose of one dot two.")
    assert_equal 1, runner_values.call, "the runner's guard reads STALE"
    assert_equal true, tool_measure.call, "the tool's measure reads the SAME answer"
  end
end
