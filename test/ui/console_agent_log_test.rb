# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/ui/console_agent_log"
require "securerandom"

# The agent pane's session-boundary law (the operator's 2026-11-28 ask): each
# orchestrator session is a fresh context window and usually a new phase
# attempt — the pane carries a boundary line per session so "continuing" vs
# "starting fresh" reads at a glance. The line never consumes the listing cap
# (it is the pane's furniture, not transcript content).
class ConsoleAgentLogTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def mint_phase(kind, round_no, attempt_no)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, id: (pid = SecureRandom.uuid),
                         kind: kind, round_no: round_no, attempt_no: attempt_no, state: "complete")
    pid
  end

  # The sink-seam idiom (the briefing transcript test's own pattern): blobs
  # land in a MemorySink through the stubbed build_sink — never the test
  # env's real (memory) shrine storage.
  def with_sink_blobs(blobs_by_session_id)
    sink = Kquest::Engine::TranscriptLedger::MemorySink.new
    blobs_by_session_id.each do |session_id, body|
      sink.append(Kquest::BlobUploader.location_for(:transcript, session_id: session_id), body)
    end
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:cal_original_build_sink,
                                                                  :build_sink)
    Kquest::Engine::TranscriptLedger.singleton_class.define_method(:build_sink) { sink }
    yield
  ensure
    Kquest::Engine::TranscriptLedger.singleton_class.alias_method(:build_sink,
                                                                  :cal_original_build_sink)
    Kquest::Engine::TranscriptLedger.singleton_class.remove_method(:cal_original_build_sink)
  end

  def mint_session(phase_id)
    conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                           phase_id: phase_id, mode: "autonomous",
                           driver: "orchestrator", model: "m", started_at: Time.now)
  end

  def test_each_session_carries_a_boundary_line_naming_its_phase
    p1 = mint_phase("decompose", 1, 1)
    p2 = mint_phase("frontier-build", 2, 3)
    s1 = mint_session(p1)
    s2 = mint_session(p2)

    result = with_sink_blobs(
      s1 => %({"type":"final","message":{"content":[{"type":"text","text":"turn one"}]}}\n),
      s2 => %({"type":"final","message":{"content":[{"type":"text","text":"turn two"}]}}\n)
    ) do
      Kquest::Ui::ConsoleAgentLog.for_quest(conn, @quest_id)
    end
    boundaries = result.fetch(:lines).select { |l| l[:kind] == "session" }

    assert_equal 2, boundaries.size, "one boundary line per session"
    assert_equal "decompose r1 · attempt 1", boundaries.first.fetch(:label)
    assert_equal "frontier-build r2 · attempt 3", boundaries.last.fetch(:label)
    assert_match(/\d\d:\d\d:\d\d/, boundaries.first.fetch(:started_at).to_s)
    # the boundary lines interleave in reading order: boundary, turn, boundary, turn
    kinds = result.fetch(:lines).map { |l| l[:kind] }
    assert_equal %w[session assistant session assistant], kinds
  end

  def test_a_gone_phase_row_degrades_to_the_bare_session_stamp
    fake = {phase_id: SecureRandom.uuid, started_at: Time.now}
    boundary = Kquest::Ui::ConsoleAgentLog.session_boundary(conn, fake)
    assert_equal "orchestrator session", boundary.fetch(:label),
                 "never a crash over furniture — the bare stamp when the phase row is gone"
    assert_match(/\d\d:\d\d:\d\d/, boundary.fetch(:started_at).to_s)
  end
end
