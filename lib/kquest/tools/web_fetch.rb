# frozen_string_literal: true

module Kquest
  module Tools
    # Fetch + save (I05 §7.2): the wire fetches; registration rides the
    # landed Kquest::Pipeline::FetchBody (snapshot blob + content-addressed
    # sources row + quest_sources membership in ONE transaction —
    # auto-indexing; the source is anchorable in the SAME session); the
    # answer carries the frozen shape + the budget echo. Never re-fetch a
    # saved URL (fetch-once per user, D3).
    #
    # I60 D11 (operator ruling (d), amended 2026-12-08 — a logged
    # instrument change): the call takes `result:"SR<n>"` OR `url` — the
    # alias addresses a hit the search ledger minted; a url beside a result
    # is IGNORED in favour of the alias, visibly (the reply names the hit).
    # THE SERVED GATE RUNS BEFORE THE NETWORK CALL: a url is served iff its
    # canonical form is a ledger hit of this quest, OR occurs verbatim in a
    # staged source's snapshot text (Kquest::Pipeline::ReadSnapshot), OR is
    # a staged source's own canonical url — that last case is
    # DUPLICATE-FETCH, which precedes it. An invented URL is refused
    # URL-NOT-SERVED with ZERO wire requests (the finding §3.3: 265
    # EMPTY-FETCH failures were Qwen-class URL hallucinations; the landed
    # refusal invited the variant spiral). EMPTY-FETCH stops suggesting URL
    # forms. The ledger + the gate are the ONE lookup (E6's barrier is the
    # ledger's: a hit minted by a concurrent search in the same batch is
    # visible only after that call's commit — §S3, recorded, not fixed).
    class WebFetch < Base
      tool_name "web_fetch"

      parameters do
        {"type" => "object",
         "properties" => {
           "url" => {"type" => "string",
                     "description" => "the page's url copied VERBATIM from a web_search result line or a " \
                                      "fetched page — never re-typed from memory (an invented url refuses " \
                                      "before any network call); exactly ONE of url and result addresses the page"},
           "result" => {"type" => "string",
                        "description" => "a search hit's alias exactly as served — \"SR3\"; fetch the hit " \
                                         "without re-emitting its url; wins when a url rides beside it (the " \
                                         "reply names the hit)"},
           "save" => {"type" => "boolean",
                      "description" => "kept for compatibility — a fetched page always registers as this " \
                                       "quest's source in the same call (the agent never writes corpus state)"}
         },
         "required" => []}
      end

      def mutates? = true

      def execute(**args)
        check_budget!

        # D11: the alias wins, visibly. A bare "SR<n>" or a hit-matching
        # url both resolve; the reply names the hit when one addressed it.
        hit = resolve_hit!(args)
        if hit.nil? && !args.key?(:url)
          refuse("web_fetch", "url-not-served",
                 located: "(no url and no result in the call — pass result:\"SR<n>\" from a web_search line, " \
                          "or url:\"…\" copied verbatim)")
        end
        url = hit ? hit.fetch(:url) : args[:url].to_s
        served_ref = hit ? "result \"SR#{hit.fetch(:result_seq)}\"" : nil

        # duplicate-fetch: the URL (canonical form) is already saved —
        # fetch-once per user (D3); the read-the-saved-snapshot recipe.
        # It PRECEDES the served gate (§D11: a staged source's own canonical
        # url is DUPLICATE-FETCH, never URL-NOT-SERVED).
        canonical = Kquest::Pipeline::CanonicalUrl.call(url)
        urn = urn_for(canonical)
        if urn
          source = conn[:sources].where(user_id: user_id, canonical_url: canonical).first
          c_id = "C" + (Kquest::Queries.source_index(conn, user_id: user_id, quest_id: quest_id)
                         .index { |r| r[:id] == source[:id] }.to_i + 1).to_s
          refuse("web_fetch", "duplicate-fetch",
                 src: c_id,
                 title: source.fetch(:title))
        end

        # THE SERVED GATE — before any network call: a url is served iff its
        # canonical form is a ledger hit of this quest (EITHER door — the
        # ledger is the lookup, not a scan), or it occurs verbatim in a
        # staged source's snapshot text. A staged source's own canonical url
        # was DUPLICATE-FETCH above.
        unless hit || conn[:search_results].where(quest_id: quest_id, canonical_url: canonical).any? ||
                     served_by_snapshot?(url)
          refuse("web_fetch", "url-not-served",
                 located: served_ref || "url \"#{url}\"")
        end

        row = WebWire.provider_row(conn)
        page = WebWire.fetch(row, url: url)

        # The ONE ingestion door (I08 §7): snapshot blob + sources row +
        # quest_sources membership in one transaction; role citable (fetched
        # pages are anchorable — the agent never writes corpus state).
        result = Kquest::Pipeline::FetchBody.call(
          user_id: user_id, url: url, title: page["title"], role: "citable",
          snapshot_text: page["text"], raw_body: page["text"],
          quest_id: quest_id, phase_id: phase_id
        )
        index = Kquest::Queries.source_index(conn, user_id: user_id, quest_id: quest_id)
        c_id = "C" + (index.index { |r| r[:id] == result[:source_id] }.to_i + 1).to_s

        head = hit ? "web_fetch: SR#{hit.fetch(:result_seq)} → saved " : "web_fetch: saved "
        "#{head}#{c_id} [#{result[:urn]}] \"#{result.fetch(:title)}\" " \
          "#{page['text'].bytesize} bytes — anchorable now (evidence_add src:\"#{c_id}\" " \
          "cites byte ranges copied from a served chunk parcel) " \
          "#{budget_echo}"
      end

      private

      # The ledger hit (D11): `result:"SR<n>"` addresses this quest's
      # ledger; a call with NEITHER address refuses naming the defect. A
      # result beside a url takes the alias (the url is ignored — the reply
      # names the hit, the pick is visible). A non-SR result shape is the
      # never-minted arm (the same class, located as the result).
      def resolve_hit!(args)
        result = args[:result].to_s.strip
        return nil unless args.key?(:result)

        ordinal = result.match(/\ASR(\d+)\z/)&.captures&.first&.to_i
        hit = ordinal && conn[:search_results]
                            .where(quest_id: quest_id, result_seq: ordinal).first
        refuse("web_fetch", "url-not-served",
               located: "result \"#{result}\"") unless hit
        hit
      end

      # The snapshot-text arm of the served gate: the url occurs verbatim
      # in a staged source's snapshot (read through the ONE canonical read
      # — the same bytes the tools serve).
      def served_by_snapshot?(url)
        Kquest::Queries.source_index(conn, user_id: user_id, quest_id: quest_id).any? do |source|
          Kquest::Pipeline::ReadSnapshot.call(user_id: user_id,
                                              source_urn: source.fetch(:urn)).include?(url)
        rescue Kquest::Pipeline::Error
          false
        end
      end

      # The saved-urn lookup (same user — D3's per-user fetch-once): derive
      # the urn the way FetchBody does (sha256 of canonical || snapshot) is
      # impossible pre-fetch, so detect a saved URL by its canonical_url.
      def urn_for(canonical)
        source = conn[:sources].where(user_id: user_id, canonical_url: canonical).first
        source && source.fetch(:urn)
      end

      def check_budget!
        quest = conn[:quests].where(id: quest_id).first
        used = web_calls_used
        cap = quest.fetch(:web_call_budget)
        mode = quest_budget_mode(quest)
        return unless mode == "hard" && used >= cap

        refuse("web_fetch", "budget-exceeded", line: "web_calls=#{used}/#{cap}, mode=#{mode}")
      end

      def budget_echo
        quest = conn[:quests].where(id: quest_id).first
        Texts.budget_echo_note(used: web_calls_used + 1, cap: quest.fetch(:web_call_budget))
      end

      def web_calls_used
        conn[:tool_calls].where(quest_id: quest_id, ok: true)
                         .where(Sequel[:tool] => %w[web_search web_fetch agenda_stage]).count
      end
    end
  end
end
