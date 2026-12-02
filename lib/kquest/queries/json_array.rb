# frozen_string_literal: true

require "json"

module Kquest
  module Queries
    # Pull the first JSON array out of a model reply, tolerating fences,
    # leading prose, and — the failure that made a whole run of chunks
    # "unparseable" — a wrapping object or trailing prose after the array.
    # Slicing from the first `[` to end-of-string dies on a trailing `}`;
    # this walks brackets to the array's own close.
    module JsonArray
      # The reply contained no array at all — a model that decided "none"
      # and said so in prose. A valid answer, not a parse failure.
      class NoArray < ArgumentError; end

      module_function

      def parse(text)
        s = text.to_s
        s = s[/```(?:json)?\s*(.*?)```/m, 1] || s
        start = s.index("[")
        raise NoArray, "no JSON array in reply" unless start

        JSON.parse(s[start...close_index(s, start)])
      rescue JSON::ParserError => e
        raise ArgumentError, "reply's first array is not JSON (truncated or garbled): #{e.message}"
      end

      def close_index(s, start)
        depth = 0
        in_str = false
        esc = false
        (start...s.length).each do |i|
          ch = s[i]
          if in_str
            if esc then esc = false
            elsif ch == "\\" then esc = true
            elsif ch == '"' then in_str = false
            end
            next
          end
          case ch
          when '"' then in_str = true
          when "[", "{" then depth += 1
          when "]", "}"
            depth -= 1
            return i + 1 if depth.zero?
          end
        end
        s.length
      end
    end
  end
end
