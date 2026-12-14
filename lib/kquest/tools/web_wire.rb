# frozen_string_literal: true

require "json"
require "kernel/sync"
require "async/http"
require "uri"

module Kquest
  module Tools
    # The Exa-shaped web wire seam (I14 Part 4): resolves the `web_providers`
    # row by the `tools.web_provider` tool_config text_value (absent → a LOUD
    # operational error naming the config key + how to configure — an
    # operational misconfiguration, not a frozen fixture class), then speaks
    # the search/fetch wire to the row's base_url with KeyRef-resolved auth.
    # NO endpoint/provider literal anywhere in code — the provider row is the
    # wire (the ProviderDesk/registry posture); tests mock it with
    # test/support/mock_exa_server.rb + an upserted web_providers row.
    #
    # EVERY outcome the provider refuses or cannot answer comes back IN BAND
    # (I63 `wire-error-arm`, ledger E33): one of the four frozen provider-
    # error classes through the empty_fetch! door — never a raw class, never
    # a wedged reactor. The response body is CLOSED in the `ensure` BEFORE
    # `client.close` (a closed body has released its connection to the pool,
    # so the pool is never busy when the close runs); the transport's own
    # classes and a 2xx the wire cannot read join the same door; NO retry,
    # no backoff, no sleep — a refusal teaches, the machine never acts.
    module WebWire
      module_function

      # The wire's two paths → the fixture each door's frozen lines live in
      # (D2): the search door reads fixtures/web_search.md, the contents door
      # fixtures/web_fetch.md. agenda_stage has NO fixture and NO copy — it
      # inherits the contents door's lines exactly as it inherits empty-fetch.
      HOME = {"search" => "web_search", "contents" => "web_fetch"}.freeze

      # The "did not answer" phrases (D4/D5): kquest's own BOUNDED words for
      # what the provider answered (each ≤ 80 characters) — never the
      # provider's body or message. Matched by SUPERCLASS in
      # provider_unanswered! (Socket::ResolutionError is a SocketError;
      # EOFError is an IOError; Async::Cancel is an Exception and passes).
      UNANSWERED = {
        Errno::ECONNREFUSED => "no HTTP status — the connection was refused",
        SocketError => "no HTTP status — the host did not resolve",
        EOFError => "an incomplete reply — the connection closed before the body ended",
      }.freeze

      # The provider row (config-resolved, never hardcoded).
      def provider_row(conn)
        name = conn[:tool_config].where(key: "tools.web_provider").first &&
               Kquest::Queries.config_value(conn, "tools.web_provider")
        unless name
          raise Kquest::Engine::Error,
                "no web provider configured — set tool_config key 'tools.web_provider' to the " \
                "name of a web_providers row (base_url + optional api_key_ref); web tools wire " \
                "through config rows the way the registry wires embed models"
        end

        row = conn[:web_providers].where(name: name).first
        unless row
          raise Kquest::Engine::Error,
                "tool_config 'tools.web_provider' names '#{name}' but no web_providers row carries " \
                "that name — mint the row (name, base_url, api_key_ref) or point the key at one"
        end
        row
      end

      def api_key_for(row)
        Kquest::Pipeline::KeyRef.resolve(row.fetch(:api_key_ref))
      end

      # The search wire: POST {base_url}/search {query, numResults} — the
      # provider row's `params` jsonb merges as extra body keys (per-provider
      # wire parameters). A reply whose `results` is not an Array is not the
      # wire's shape — the search door refuses provider-failed before any hit
      # is minted (H23's second half, R2 H23b).
      def search(row, query:, max_results:)
        body = {"query" => query, "numResults" => max_results}
        body = body.merge(row.fetch(:params) || {})
        parsed = parse_reply(post(row, "search", body), "search")
        hits = parsed.is_a?(Hash) ? parsed["results"] : nil
        provider_refusal!("search", "provider-failed",
                          status: "HTTP 200 with a body that is not the wire's shape") unless hits.is_a?(Array)

        hits.map do |r|
          {"url" => r["url"], "title" => r["title"], "text" => r["text"]}
        end
      end

      # The fetch wire: POST {base_url}/contents {urls: [url]} — the reply's
      # first entry carries the page text. The reply is CLASSIFIED before the
      # page is built (I15 B, BACKLOG H9): no usable entry, or an EMPTY-or-
      # whitespace text, raises the frozen `empty-fetch` refusal — never a
      # saved 0-byte source, never a raw pipeline error. The wire title
      # passes through AS-IS (a null title stays nil — FetchBody synthesizes;
      # the URL fallback is replaced by the synthesized form, I15 D/G4).
      def fetch(row, url:)
        parsed = parse_reply(post(row, "contents", {"urls" => [url]}), "contents")
        entries = parsed.is_a?(Hash) ? parsed["results"] : nil
        entry = entries.is_a?(Array) ? entries.first : nil
        text = entry.is_a?(Hash) ? entry["text"].to_s : ""
        empty_fetch!(url, "an empty reply") if entry.nil? || text.strip.empty?

        {"url" => entry["url"] || url, "title" => entry["title"], "text" => text}
      end

      # The frozen `empty-fetch` refusal (I15 B1, BACKLOG H9): the wire's
      # empty-content classification raises the ONE frozen line teaching the
      # alternates — both doors (web_fetch, agenda_stage) inherit it.
      def empty_fetch!(url, reason)
        raise Kquest::Engine::Error.new(
          Texts.refusal("web_fetch", "empty-fetch", url: url.inspect, reason: reason),
          error_class: Texts.error_class("web_fetch", "empty-fetch")
        )
      end

      # THE DOOR (D2): the empty_fetch! raise shape — the home fixture's
      # frozen line, the census token as error_class. Every wire door
      # (web_search, web_fetch, agenda_stage) inherits this raise: no tool
      # is edited, the wire raises as empty_fetch! does.
      def provider_refusal!(path, class_id, **slots)
        home = HOME.fetch(path)
        raise Kquest::Engine::Error.new(
          Texts.refusal(home, class_id, **slots),
          error_class: Texts.error_class(home, class_id)
        )
      end

      # THE STATUS FAMILIES (R2): one frozen teaching per family, the model's
      # act first and different per class — 429 wait, then retry the call
      # once; 401/403 an operator matter (the provider's key); the other 4xx
      # the request itself is the defect; everything else non-2xx (1xx final,
      # 3xx — the client follows no redirect — and 5xx) the provider failed.
      # The slot is the integer on the first three families.
      def provider_status!(path, status)
        case status
        when 429
          provider_refusal!(path, "provider-rate-limited", status: status)
        when 401, 403
          provider_refusal!(path, "provider-credential-rejected", status: status)
        when 400..499
          provider_refusal!(path, "provider-request-refused", status: status)
        else
          provider_refusal!(path, "provider-failed", status: "HTTP #{status}")
        end
      end

      # THE TRANSPORT'S CLASSES (D5): a refused connection, a host that does
      # not resolve, a reply cut short — every class the socket layer raises
      # means the provider did not answer, and joins provider-failed with
      # kquest's own bounded phrase (any other transport class reads the
      # honest "the connection failed").
      def provider_unanswered!(path, error)
        phrase = UNANSWERED.find { |klass, _| error.is_a?(klass) }&.last
        provider_refusal!(path, "provider-failed",
                          status: phrase || "no HTTP status — the connection failed")
      end

      # THE WIRE'S SHAPE (D6): a 2xx whose body the wire cannot read — an
      # HTML page, an empty body, a body-less reply — is the provider
      # failed, never a raw JSON::ParserError. Both doors call it (the
      # fetch door's landed EMPTY-FETCH classification is untouched).
      def parse_reply(text, path)
        JSON.parse(text.to_s)
      rescue JSON::ParserError
        provider_refusal!(path, "provider-failed",
                          status: "HTTP 200 with a body that is not the wire's JSON")
      end

      def post(row, path, body)
        run do
          endpoint = Async::HTTP::Endpoint.parse(row.fetch(:base_url))
          client = Async::HTTP::Client.new(endpoint)
          response = nil
          begin
            headers = {"content-type" => "application/json", "accept" => "application/json"}
            if (key = api_key_for(row))
              headers["authorization"] = "Bearer #{key}"
            end
            response = client.post("/#{path}", headers: headers, body: JSON.generate(body))
            provider_status!(path, response.status) unless (200...300).cover?(response.status)
            response.body&.join || ""
          rescue SystemCallError, SocketError, IOError => e
            provider_unanswered!(path, e)
          ensure
            response&.body&.close
            client.close
          end
        end
      end

      # The wire runs in the caller's reactor when there is one (the loop's
      # tool calls always are); a direct execute (tests, the calibration
      # shape) gets its own — the Enqueue.push pattern.
      def run
        if Async::Task.current?
          yield
        else
          Sync { yield }
        end
      end
    end
  end
end
