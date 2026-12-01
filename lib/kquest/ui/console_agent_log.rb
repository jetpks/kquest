# frozen_string_literal: true

require "json"

module Kquest
  module Ui
    # The console's AGENT pane (the 2026-11-27 shakedown ask: "the main
    # thing I need out of the transcript is the thinking text & tool
    # calls"): the quest's LATEST orchestrator session's ledger blob,
    # mapped to the operator's reading priorities. The blob's `final`
    # lines carry the full turn — the thinking block, the text, the tool
    # calls — in order; `tool_result` lines interleave. The delta lines
    # (thinking_delta/text_delta/tool_call_start/end) are the streaming
    # preamble the finals supersede, and render nothing. The ops cadence
    # (spend.tick/watcher.bytes) lives in the SSE feed, not here.
    #
    # L15: the tail caps through the seeded `ui.listing_cap.console_agent`
    # row (config is the only cap source); the thinking clamp is a
    # rendering nicety like BriefingTranscript's excerpt clamp — the blob
    # keeps the verbatim bytes, and the clamp says so.
    module ConsoleAgentLog
      # The pane's clamps (2026-12-01, the operator: "it should not expire
      # off the top"; "we're rendering the full tool input"): a thinking
      # block keeps its head up to THINKING_CLAMP — a payload bound no real
      # block reaches, never a display choice; a call's arguments and a
      # result's content keep 4,000 each (the old 600 truncated the input
      # the pane shows in full). The blob keeps the verbatim bytes either
      # way; the clamp says so. LoopDriver's agent.turn publish reads the
      # same constants, so the stream and the windowed read agree.
      THINKING_CLAMP = 64_000
      ARGS_CLAMP = 4_000
      RESULT_CLAMP = 4_000

      module_function

      # {lines:, total:, has_more:, oldest_seq:, live:} — the quest's AGENT
      # LOG, WINDOWED (the operator's 2026-11-28 ask: "load maybe 64 lines
      # tops, enough to fill the visible area; load more when the user
      # scrolls up; while pinned to the bottom let the top expire off and
      # reload on demand"). The default window is the seeded
      # ui.listing_cap.console_agent row (the L15 law); a `before:` seq
      # cursor returns the window ENDING there (the scroll-up page). Every
      # line carries a stable global seq (assigned across sessions, oldest→
      # newest) — the pane's identity, its cursor, and its GC boundary.
      # Per-session caps are GONE (the window is global; the old
      # per-session trim dated from the rollover fix and bloated the
      # payload once sessions accumulated).
      def for_quest(conn, quest_id, before: nil)
        cap = CappedListing.cap_for(conn, "console_agent")
        lines = []
        seq = 0
        last_session = nil
        latest_parsed = nil
        conn[:sessions].where(quest_id: quest_id, driver: "orchestrator")
                       .order(:started_at).each do |session|
          last_session = session
          blob = read_blob(Kquest::BlobUploader.location_for(:transcript, session_id: session.fetch(:id)))
          next if blob.nil? || blob.strip.empty?

          parsed = parse(blob)
          latest_parsed = parsed
          # The session boundary marker (the operator's 2026-11-28 ask): each
          # session is a fresh context window and (often) a new phase attempt —
          # the pane draws the line so "continuing" vs "starting fresh" is
          # readable at a glance. Never cap-consumed: the divider is the
          # pane's own furniture, not transcript content.
          lines << session_boundary(conn, session).merge(seq: seq)
          seq += 1
          parsed.flat_map { |line| page_lines(line) }.each do |line|
            lines << line.merge(seq: seq)
            seq += 1
          end
        end
        window = before ? lines.select { |l| l[:seq] < before }.last(cap) : lines.last(cap)
        window ||= []
        oldest = window.first || lines.first
        has_more = window.size < lines.size && !window.empty? && lines.first[:seq] < oldest[:seq]
        {session_id: last_session && last_session.fetch(:id),
         started_at: last_session && last_session.fetch(:started_at).iso8601,
         lines: window, total: lines.size,
         has_more: has_more, oldest_seq: oldest && oldest[:seq],
         live: latest_parsed && live_tail(latest_parsed)}
      end

      # The boundary line's label: the phase the session drove (kind, round,
      # attempt) + when the window opened. A gone phase row degrades to the
      # bare session stamp — never a crash over furniture.
      def session_boundary(conn, session)
        phase = conn[:phases].where(id: session.fetch(:phase_id)).first
        stamp = session.fetch(:started_at).strftime("%H:%M:%S")
        label = phase ? "#{phase.fetch(:kind)} r#{phase.fetch(:round_no)} · attempt #{phase.fetch(:attempt_no)}"
                      : "orchestrator session"
        {kind: "session", label: label, started_at: stamp}
      end

      # The live tail: the LATEST session's blob lines AFTER its last
      # final — the in-flight turn's blocks, rebuilt from its delta lines
      # (thinking_delta / text_delta / tool_call_start|end) in the SAME shape
      # the stream's agent.live carries (LoopDriver#live_blocks): thinking,
      # text and tool_call blocks, so the pane streams thinking AS THINKING
      # and a call AS A CALL on first read too, not only once the stream
      # lands. Text blocks tail-clamp (the newest text streams; the same
      # clamp the driver applies), arguments head-clamp like the persisted
      # tool_call line. Nil when nothing is in flight.
      LIVE_TEXT_CAP = 4_000
      LIVE_ARGS_CAP = 600

      def live_tail(parsed_lines)
        last_final = parsed_lines.rindex { |l| l["type"] == "final" }
        tail = parsed_lines[(last_final ? last_final + 1 : 0)..] || []
        blocks = []
        tail.each do |l|
          case l["type"]
          when "thinking_delta", "text_delta"
            kind = l["type"] == "thinking_delta" ? "thinking" : "text"
            text = (l["thinking"] || l["text"]).to_s
            last = blocks.last
            if last && last["type"] == kind
              last["text"] = last["text"] + text
            else
              blocks << {"type" => kind, "text" => text}
            end
          when "tool_call_start"
            # The start event carries no tool_call payload (the ledger
            # buffers nil): a placeholder the end event fills.
            blocks << {"type" => "tool_call", "tool" => "", "arguments" => ""}
          when "tool_call_end"
            call = l["tool_call"] || {}
            args = call["arguments"].is_a?(Hash) ? JSON.generate(call["arguments"]) : call["arguments"].to_s
            last = blocks.last
            if last && last["type"] == "tool_call" && last["tool"].empty?
              last["tool"] = call["name"].to_s
              last["arguments"] = args[0, LIVE_ARGS_CAP]
            else
              blocks << {"type" => "tool_call", "tool" => call["name"].to_s, "arguments" => args[0, LIVE_ARGS_CAP]}
            end
          end
        end
        blocks = blocks.filter_map do |b|
          if b["type"] == "tool_call"
            b unless b["tool"].empty?
          else
            text = b["text"].strip
            b["text"] = text.length > LIVE_TEXT_CAP ? text[-LIVE_TEXT_CAP, LIVE_TEXT_CAP] : text
            b unless text.empty?
          end
        end
        return nil if blocks.empty?

        {"kind" => "live", "blocks" => blocks}
      end

      def read_blob(location)
        Kquest::Engine::TranscriptLedger.build_sink.read(location)
      rescue Errno::ENOENT
        nil
      end

      def parse(bytes)
        Kquest::Ui::BriefingTranscript.parse(bytes)
      end

      # One blob line → zero or more page lines, in reading order.
      def page_lines(blob_line)
        case blob_line["type"]
        when "final"
          final_lines(blob_line["message"])
        when "tool_result"
          [{kind: "tool_result", tool: blob_line["tool"].to_s,
            excerpt: clamp(blob_line["content"], RESULT_CLAMP),
            is_error: blob_line["is_error"] == true}]
        when "teaching"
          # FM-27: the engine's kept-tool-call corrective — what the model
          # was taught, in stream order (the operator's teachable moment,
          # not a silent swallow).
          [{kind: "teaching", body: clamp(blob_line["body"], RESULT_CLAMP)}]
        else
          []
        end
      end

      # The final's content blocks, in order: the thinking block (the
      # operator's first ask), then text/tool_call blocks as the model
      # laid them out.
      def final_lines(message)
        content = message.is_a?(Hash) ? message["content"] : nil
        Array(content).filter_map do |block|
          case block["type"]
          when "thinking"
            {kind: "thinking", body: clamp(block["thinking"].to_s, THINKING_CLAMP)}
          when "text"
            text = block["text"].to_s.strip
            {kind: "assistant", body: text} unless text.empty?
          when "tool_call"
            {kind: "tool_call", tool: block["name"].to_s,
             excerpt: JSON.generate(block["arguments"])[0, ARGS_CLAMP]}
          end
        end
      end

      def clamp(text, chars)
        return text if text.length <= chars

        "#{text[0, chars]}… [clamped at #{chars} chars — the transcript blob keeps the verbatim bytes]"
      end
    end
  end
end
