# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../support/identity_fixtures"

# The finisher turn-cap rig (I13, contract item H): a :turn_cap verdict on a
# FINISHER phase marks the attempt FAILED (the rescue arm's four-step ledger;
# SR-08 owns the escalation) — never complete — and mark_phase! REFUSES
# `complete` for a finisher phase lacking its terminal artifact. The rig
# drives the REAL machinery: a real PhaseRunner over a real
# SessionSupervisor; the synthesis/verification/descent phases are MINTED by
# the real enter_phase! over a REAL routing rule of the CODE law (never
# inserted by the test); the states change ONLY through run_next/mark_phase!. The
# verdict's source is a drive_session seam-double returning the RAW loop
# verdict (e.g. [nil, :turn_cap]) — classification moved into
# run_phase_attempt (the phase kind is known there), so the raw verdict
# flows through the REAL classifier; classify_verdict, mark_phase!,
# run_phase_attempt and evaluate_boundary are always the real methods.
# pause_quest! is real; between attempts the quest is flipped back to
# active by hand (the resume door is I06's, not under test). No skip
# marking: every case runs.
class FinisherTurnCapTest < Minitest::Test
  # finisher_turn_cap — the capped round's id read back unchanged (a second connection's snapshot)
  non_transactional! "the capped round's id read back unchanged (a second connection's snapshot)"

  CAP_NOTE = "the session hit its turn cap (turn_cap) — the attempt is exhausted, " \
             "not complete; a fresh attempt re-runs on resume (SR-08 owns the retry escalation)"

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      stderr: @stderr
    )
    # resolve_provider needs an llm_providers row (the cleanup sweep empties
    # the table — minted here, the terminal_guard_test.rb law).
    conn[:llm_providers].insert(name: "finisher-rig-provider", base_url: "http://localhost:9",
                                api_key_ref: nil, model_id: "finisher-rig-model",
                                context_window: 8192, max_tokens: 512, reasoning: false)
    # The contract's assembly text (config data the sweep empties — minted,
    # the terminal_guard_test.rb law).
    conn[:tool_config].where(key: "phase_task_text.synthesis").delete
    conn[:tool_config].insert(key: "phase_task_text.synthesis",
                              text_value: "Write the report FROM THE GRAPH.",
                              provenance: "test-minted config data")
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # ── the rig's mints ───────────────────────────────────────────────────

  # The phase under test is minted by the REAL enter_phase! over a REAL
  # routing rule of the CODE law — never inserted by the test.
  def mint_phase_via_enter_phase!(to_phase:, from_phase: "descent")
    quest = conn[:quests].where(id: @quest_id).first
    config = @runner.send(:read_config, quest)
    rule = Kquest::Routing::RULES.select { |r| r.from == from_phase && r.to == to_phase }
                                 .min_by(&:ordinal)
    raise "routing rule to #{to_phase} missing — the rig needs the CODE law" unless rule
    # The Actuator's own row hash — exactly the keys `enter_phase!` reads;
    # `min_by(&:ordinal)` preserves the landed `.order(:ordinal).first` pick
    # (e.g. 65 for descent→synthesis, 81 for synthesis→verification).
    row = {ordinal: rule.ordinal, from_phase: rule.from, event: rule.event,
           guard: rule.guard, to_phase: rule.to, phase_kind_exit: rule.exit}

    phase_id = @runner.send(:enter_phase!, quest, row, config)
    # The attempt-start mark (the real run_phase_attempt's own first write —
    # ck_phases_times requires started_at before any ended_at).
    conn[:phases].where(id: phase_id, started_at: nil).update(started_at: Time.now)
    phase_id
  end

  # The verdict source: a singleton-method double on the runner instance for
  # drive_session, returning the RAW loop verdict — classification runs in
  # run_phase_attempt against the REAL classifier.
  def script_raw_verdict(raw_verdict)
    @runner.define_singleton_method(:drive_session) do |**_kwargs|
      [nil, raw_verdict]
    end
  end

  # The resume door is I06's, not under test: between attempts the quest is
  # flipped back to active by hand.
  def resume_quest!
    conn[:quests].where(id: @quest_id).update(state: "active")
  end

  def phase_row = conn[:phases].where(id: @phase_id).first

  def quest_state = conn[:quests].where(id: @quest_id).get(:state)

  def phase_result_form
    raw = phase_row&.fetch(:result)
    raw.is_a?(Hash) ? JSON.generate(raw) : raw.to_s
  end

  def session_ids
    conn[:sessions].where(quest_id: @quest_id).order(:started_at, :id).select_map(:id)
  end

  def plant_standing_bound_report
    vid = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: vid, user_id: @user_id, quest_id: @quest_id, version_seq: 1,
      synthesis_phase_id: @phase_id, created_session_id: session_ids.first || mint_session_row,
      model: "test-model", body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id, report_handle: vid, version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest("bound"), quest_fingerprint: "a" * 64,
      standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
    )
    vid
  end

  def mint_session_row
    conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                           mode: "autonomous", driver: "orchestrator", model: "test-model")
  end

  # ── (1) cap → failed (synthesis) ──────────────────────────────────────

  def test_a_capped_synthesis_attempt_fails_and_ledgers_the_pause
    @phase_id = mint_phase_via_enter_phase!(to_phase: "synthesis")
    script_raw_verdict(:turn_cap)

    verdict = @runner.run_next(@quest_id)

    assert_equal :paused, verdict, "the return is the ledgered pause"
    row = phase_row
    assert_equal "failed", row.fetch(:state), "the attempt is FAILED, never complete"
    assert_equal 2, row.fetch(:attempt_no), "the one-writer ledger counted the capped attempt"
    refute_nil row.fetch(:ended_at)
    assert_includes phase_result_form, "the attempt is exhausted, not complete",
                    "the frozen cap note rides result.note"
    assert_includes phase_result_form, "SR-08 owns the retry escalation"
    assert_equal "paused", quest_state
    lifecycle = conn[:quest_lifecycle_events].where(quest_id: @quest_id)
                                             .order(Sequel.desc(:occurred_at)).first
    assert_equal %w[active paused], [lifecycle[:from_state], lifecycle[:to_state]]
    assert_includes lifecycle[:note], "retry_cap_exhausted",
                    "the boundary evaluated the retry_cap_exhausted event " \
                    "(the P-NOREPORT fallback names it)"
    refute_includes @stderr.string, "PROCESS_STOP:",
                    "under the retry cap the pause is the P-NOREPORT fallback, not a stop"
  end

  # ── (2) resume → a FRESH attempt, new session, same row ───────────────

  def test_resume_relaunches_a_fresh_session_on_the_same_row
    @phase_id = mint_phase_via_enter_phase!(to_phase: "synthesis")
    script_raw_verdict(:turn_cap)
    @runner.run_next(@quest_id)
    first_sessions = session_ids

    resume_quest!
    verdict = @runner.run_next(@quest_id)

    assert_equal :paused, verdict
    row = phase_row
    assert_equal "failed", row.fetch(:state)
    assert_equal 3, row.fetch(:attempt_no), "the SAME row's ledger moved to 3"
    assert_equal @phase_id, row.fetch(:id), "the resume re-runs the same phase row"
    assert_equal 2, session_ids.size, "a fresh session was launched"
    refute_equal first_sessions.first, session_ids.last
    refute_equal "complete", row.fetch(:state),
                 "the wedge (complete-but-unbound) is unreachable"
  end

  # ── (3) SR-08 owns the escalation ─────────────────────────────────────

  def test_three_capped_attempts_fire_the_sr08_stop
    @phase_id = mint_phase_via_enter_phase!(to_phase: "synthesis")
    script_raw_verdict(:turn_cap)

    2.times do
      @runner.run_next(@quest_id)
      resume_quest!
    end
    verdict = @runner.run_next(@quest_id)

    _ = verdict
    row = phase_row
    assert_equal 4, row.fetch(:attempt_no), "three capped attempts: 4 > the seeded cap 3"
    assert_equal "paused", quest_state
    line = @stderr.string.lines.find { |l| l.start_with?("PROCESS_STOP:") }
    refute_nil line, "the four-part stop line is on stderr"
    assert_match(/PROCESS_STOP: SR-08 at phase \d+ \(synthesis\)/, line)
    assert_match(/route: pause-and-present/, line)
    assert_includes phase_result_form, '"stop"', "the stop marker landed on the phase row"
    assert_includes phase_result_form, "SR-08"
  end

  # ── (4) work phases are byte-preserved (zero delta outside finishers) ──

  def test_a_capped_work_phase_still_completes_with_its_boundary
    @phase_id = mint_phase_via_enter_phase!(to_phase: "descent")
    script_raw_verdict(:turn_cap)

    verdict = @runner.run_next(@quest_id)

    row = phase_row
    assert_equal "complete", row.fetch(:state),
                 "a work phase's :turn_cap still maps :completed — today's behavior"
    assert_equal 1, row.fetch(:attempt_no), "attempt_no untouched"
    assert_equal :entered, verdict, "the phase_complete boundary fired as today"
    next_phase = conn[:phases].where(quest_id: @quest_id)
                              .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
    refute_equal @phase_id, next_phase.fetch(:id)
    assert_equal "active", quest_state
    refute_includes @stderr.string, "PROCESS_STOP:"
  end

  # ── (5) the mark_phase! guard — synthesis ─────────────────────────────

  def test_the_guard_refuses_a_reportless_synthesis_and_accepts_a_standing_bound_one
    @phase_id = mint_phase_via_enter_phase!(to_phase: "synthesis")

    error = assert_raises Kquest::Engine::Error do
      @runner.send(:mark_phase!, phase_row, state: "complete")
    end
    assert_includes error.message, "may not be marked complete without its terminal artifact"
    assert_includes error.message, "a standing, bound report version"
    assert_equal "pending", phase_row.fetch(:state),
                 "the row's state is untouched by the refused call"

    # A standing row WITHOUT its bound_at is still not the artifact.
    vid = plant_standing_bound_report
    conn[:report_versions].where(id: vid).update(bound_at: nil, binding_pass: nil)
    assert_raises Kquest::Engine::Error do
      @runner.send(:mark_phase!, phase_row, state: "complete")
    end

    conn[:report_versions].where(id: vid)
                          .update(bound_at: Time.now, binding_pass: "i02-9/i14")
    @runner.send(:mark_phase!, phase_row, state: "complete")
    assert_equal "complete", phase_row.fetch(:state),
                 "with the artifact the same call passes"
  end

  # ── (6) the guard closes the reportless-terminal wedge end-to-end ──────

  def test_a_reportless_terminal_on_synthesis_ends_failed_and_resumable
    @phase_id = mint_phase_via_enter_phase!(to_phase: "synthesis")
    script_raw_verdict(:terminal)

    verdict = @runner.run_next(@quest_id)

    assert_equal :paused, verdict
    row = phase_row
    assert_equal "failed", row.fetch(:state),
                 "the guard refused the complete — the attempt is FAILED, never complete"
    assert_equal 2, row.fetch(:attempt_no), "the rescue arm's ledger counted it"
    assert_includes phase_result_form, "may not be marked complete without its terminal artifact",
                    "the guard's message rides the note"
    assert_equal "paused", quest_state, "resumable"
  end

  # ── (7) the guard — verification ──────────────────────────────────────

  def test_the_guard_refuses_a_resultless_verification
    @phase_id = mint_phase_via_enter_phase!(to_phase: "verification",
                                            from_phase: "synthesis")

    error = assert_raises Kquest::Engine::Error do
      @runner.send(:mark_phase!, phase_row, state: "complete")
    end
    assert_includes error.message, "may not be marked complete without its terminal artifact"
    assert_includes error.message, "the verification machinery's landed result"
    assert_equal "pending", phase_row.fetch(:state)

    # After the machinery's result lands (planted in the machinery's own
    # jsonb shape), the same call passes.
    conn[:phases].where(id: @phase_id)
                 .update(result: Sequel.lit("?::jsonb",
                                           JSON.generate({"verification" => {"clean" => true}})))
    @runner.send(:mark_phase!, phase_row, state: "complete")
    assert_equal "complete", phase_row.fetch(:state)
  end

  def test_a_capped_verification_never_runs_the_machinery
    @phase_id = mint_phase_via_enter_phase!(to_phase: "verification",
                                            from_phase: "synthesis")
    script_raw_verdict(:turn_cap)

    verdict = @runner.run_next(@quest_id)

    assert_equal :paused, verdict
    row = phase_row
    assert_equal "failed", row.fetch(:state)
    assert_equal 2, row.fetch(:attempt_no)
    refute phase_result_form.include?('"verification"'),
           "the machinery NEVER ran — no verification key landed"
    assert_equal "paused", quest_state
  end

  # ── (8) the classifier table, through the real method ─────────────────

  def test_the_classifier_maps_the_verdict_table_by_phase_kind
    checked = {
      [:turn_cap, "synthesis"] => :failed,
      [:turn_cap, "verification"] => :failed,
      [:turn_cap, "descent"] => :completed,
      [:turn_cap, "descent-drain"] => :completed,
      [:turn_cap, "remediate"] => :completed,
      [:terminal, "synthesis"] => :completed,
      [:budget_paused, "synthesis"] => :budget_paused,
      # I31 (I04 DR-14, end-and-route): the context wall classifies like the
      # cap — :completed on a work phase, the pause verdict on a finisher.
      [:ceiling_ended, "descent"] => :completed,
      [:ceiling_ended, "descent-drain"] => :completed,
      [:ceiling_ended, "remediate"] => :completed,
      [:ceiling_ended, "synthesis"] => :ceiling_ended,
      [:ceiling_ended, "verification"] => :ceiling_ended
    }
    checked.each do |(verdict, kind), expected|
      actual = @runner.send(:classify_verdict, verdict, kind: kind)
      assert_equal expected, actual, "classify_verdict(#{verdict.inspect}, kind: #{kind.inspect})"
    end
  end
end
