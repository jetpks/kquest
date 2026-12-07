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
    # The suite's own idiom: tests seed the cap row they need (the global
    # seed run is destructive and teardowns wipe tool_config; the lib's
    # DEFAULT_CAPS carry the law between).
    seed_cap("console_agent", 8)
  end

  def seed_cap(surface, cap)
    conn[:tool_config].where(key: "ui.listing_cap.#{surface}").delete
    conn[:tool_config].insert(key: "ui.listing_cap.#{surface}", num_value: cap,
                              text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
    nil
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

  # FM-27 (2026-11-29): the teaching line — what the model was TAUGHT after
  # a kept-tool-call leak — renders in the pane in stream order, between the
  # leak's turn and what came after. The operator's teachable moment, never a
  # silent swallow.
  def test_a_teaching_line_renders_in_stream_order
    p1 = mint_phase("decompose", 1, 1)
    s1 = mint_session(p1)

    result = with_sink_blobs(
      s1 => [%({"type":"final","message":{"content":[{"type":"text","text":"Edges added."}]}}),
             %({"type":"teaching","body":"TEACHING: your tool-call markup for edges_placeholder was emitted as message TEXT"}),
             %({"type":"final","message":{"content":[{"type":"text","text":"re-issued"}]}})].join("\n") + "\n"
    ) do
      Kquest::Ui::ConsoleAgentLog.for_quest(conn, @quest_id)
    end

    kinds = result.fetch(:lines).map { |l| l[:kind] }
    assert_includes kinds, "teaching"
    teaching = result.fetch(:lines).find { |l| l[:kind] == "teaching" }
    assert_match(/edges_placeholder/, teaching.fetch(:body))
    # stream order: the teaching lands BETWEEN the leak's turn and the turn
    # that followed it — where it actually happened
    assert_operator kinds.index("teaching"), :>, kinds.index("assistant"),
                    "the teaching comes after the leak's own turn"
  end
  # The windowed load (the operator's 2026-11-28 ask): the default window is
  # the cap's worth of NEWEST lines; a before-cursor returns the window
  # ending there (the scroll-up page); every line carries its stable seq.
  def test_the_log_reads_as_windows_with_seq_cursors
    phase = mint_phase("decompose", 1, 1)
    body = (1..200).map { |i| %({"type":"final","message":{"content":[{"type":"text","text":"turn #{i}"}]}}) }.join("\n")
    session = mint_session(phase)
    result = with_sink_blobs(session => "#{body}\n") do
      Kquest::Ui::ConsoleAgentLog.for_quest(conn, @quest_id)
    end

    assert_equal 8, result.fetch(:lines).size,
                 "the default window is the cap's worth of NEWEST lines"
    assert_equal 201, result.fetch(:total)
    assert result.fetch(:has_more), "older history exists beyond the window"
    seqs = result.fetch(:lines).map { |l| l[:seq] }
    assert_equal seqs, seqs.sort, "seqs are stable and ordered"
    assert_equal 200, result.fetch(:lines).last[:seq], "the newest line is the window's end"

    # the scroll-up page: the window ending at the loaded window's oldest seq
    oldest = result.fetch(:oldest_seq)
    page = with_sink_blobs(session => "#{body}\n") do
      Kquest::Ui::ConsoleAgentLog.for_quest(conn, @quest_id, before: oldest)
    end
    assert_equal 8, page.fetch(:lines).size, "a full page upward"
    assert page.fetch(:lines).last[:seq] < oldest, "the page ends before the cursor"
    assert page.fetch(:lines).first[:seq] > 0 || page.fetch(:lines).first[:kind] == "session",
                 "the page reaches back toward the session boundary"
  end

  # The live tail is the in-flight turn's BLOCKS (2026-12-01, the operator's
  # "thinking as it streams" ruling): rebuilt from the ledger's delta lines
  # AFTER the last final, in the same shape the stream's agent.live carries
  # — thinking, text and tool_call blocks, never one jumbled body. The pane
  # renders a thinking block as an open reasoning row and a call as a call.
  def test_the_live_tail_is_the_in_flight_turn_s_blocks
    lines = [
      {"type" => "final", "message" => {"content" => []}},
      {"type" => "thinking_delta", "thinking" => "scoping "},
      {"type" => "thinking_delta", "thinking" => "the sweep"},
      {"type" => "text_delta", "text" => "reading first"},
      {"type" => "tool_call_start", "tool_call" => nil},
      {"type" => "tool_call_end", "tool_call" => {"id" => "c1", "name" => "source_read",
                                                  "arguments" => {"src" => "C1"}}}
    ]
    live = Kquest::Ui::ConsoleAgentLog.live_tail(lines)
    assert_equal "live", live.fetch("kind")
    assert_equal [{"type" => "thinking", "text" => "scoping the sweep"},
                  {"type" => "text", "text" => "reading first"},
                  {"type" => "tool_call", "tool" => "source_read", "arguments" => '{"src":"C1"}'}],
                 live.fetch("blocks"),
                 "deltas of one kind merge into one block in order; the call carries name + arguments"
    assert_nil Kquest::Ui::ConsoleAgentLog.live_tail(lines.first(1)),
               "nothing after the last final → nothing in flight"
  end
end

