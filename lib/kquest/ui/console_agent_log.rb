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
      THINKING_CLAMP = 4_000
      RESULT_CLAMP = 600

      module_function

      # {session_id:, started_at:, lines:, omitted:} — nil session → the
      # honest empty pane (no orchestrator has run yet).
      def for_quest(conn, quest_id)
        session = conn[:sessions].where(quest_id: quest_id, driver: "orchestrator")
                                 .order(Sequel.desc(:started_at)).first
        return {session_id: nil, started_at: nil, lines: [], omitted: 0} unless session

        cap = CappedListing.cap_for(conn, "console_agent")
        location = Kquest::BlobUploader.location_for(:transcript, session_id: session.fetch(:id))
        bytes = read_blob(location)
        mapped = bytes.nil? || bytes.strip.empty? ? [] : parse(bytes).flat_map { |line| page_lines(line) }
        kept = mapped.last(cap)
        {session_id: session.fetch(:id), started_at: session.fetch(:started_at).iso8601,
         lines: kept, omitted: mapped.size - kept.size}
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
             excerpt: JSON.generate(block["arguments"])[0, RESULT_CLAMP]}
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
