# frozen_string_literal: true

module Kquest
  module Tools
    # Query the web (I05 §7.1); EVERY result carries the frozen budget echo
    # `web_calls=<used>/<cap>` (advisory lines teach); when the web-call
    # budget line is HARD and exhausted the call is REFUSED before the wire
    # (the frozen text names the corpus tools + the never-reportless route).
    # Budget counting is DERIVED: the quest's tool_calls rows with tool IN
    # ('web_search','web_fetch','agenda_stage') AND ok — never stored (the
    # staging tool joined the predicate in I18: a wire fetch is a web call,
    # SR-02/D10).
    #
    # I60 D10 (operator ruling (d), amended 2026-12-08 — a logged
    # instrument change): EVERY hit is MINTED as `SR<n>` — quest-global and
    # monotonic (like C<n>, K<n>, E<n>) — with its url + title stored in the
    # search_results ledger (migration 45). The render is THIS call's hits
    # in wire order — `SR<n> <url> "<title>" — [saved as C<n> — ]<text>` —
    # capped by max_results; the LEDGER keeps every minted hit (L17: the ids
    # are stable, old hits age out of the render, never out of the ledger).
    # The saved marker (§3.9's DUPLICATE-FETCH fix) reads this quest's
    # staged sources by canonical url. The two max+1 allocations ride the
    # per-quest ALLOCATION funnel (the I08 law); the UNIQUE pairs are the
    # backstop. mutates? is TRUE — the write-guard recheck runs before it.
    class WebSearch < Base
      tool_name "web_search"

      parameters do
        {"type" => "object",
         "properties" => {
           "query" => {"type" => "string",
                       "description" => "the search — specific enough to find the target (names, year, " \
                                        "venue); a narrower query beats a broader one"},
           "max_results" => {"type" => "integer", "minimum" => 1, "maximum" => 20,
                             "description" => "hits to return, 1–20 (default 5); every hit mints an SR<n> " \
                                              "alias you can fetch with web_fetch result"}
         },
         "required" => ["query"]}
      end

      def mutates? = true

      def execute(**args)
        check_budget!

        row = WebWire.provider_row(conn)
        results = WebWire.search(row, query: args[:query], max_results: args[:max_results] || 5)
        minted = with_quest_allocation_lock do
          search_seq = (conn[:search_results].where(quest_id: quest_id).max(:search_seq) || 0) + 1
          base = conn[:search_results].where(quest_id: quest_id).max(:result_seq) || 0
          results.each_with_index.map do |r, i|
            seq = base + i + 1
            conn[:search_results].insert(
              user_id: user_id, quest_id: quest_id, result_seq: seq,
              search_seq: search_seq, ord: i + 1,
              url: r["url"], canonical_url: canonical(r["url"]),
              title: r["title"], created_session_id: session.fetch(:id)
            )
            {seq: seq, hit: r}
          end
        end
        saved = staged_canonicals
        lines = minted.map do |m|
          hit = m[:hit]
          cell = saved[canonical(hit["url"])]
          marker = cell ? "saved as #{cell} — " : ""
          "SR#{m[:seq]} #{hit['url']} \"#{hit['title']}\" — #{marker}#{(hit['text'] || '')[0, 200]}"
        end
        (lines + [budget_echo]).join("\n")
      end

      private

      def canonical(url)
        Kquest::Pipeline::CanonicalUrl.call(url)
      rescue Kquest::Pipeline::Error
        url
      end

      # This quest's staged sources by canonical url (the saved marker's
      # read — the same (added_at, source_id) index that derives C-ids).
      def staged_canonicals
        Kquest::Queries.source_index(conn, user_id: user_id, quest_id: quest_id)
                       .each_with_index.map { |row, i| [row[:canonical_url], "C#{i + 1}"] }.to_h
      end

      # The web-call budget line: value = quests.web_call_budget (L9 — the
      # parity law); mode = the quest's process_config modes under the
      # registry key quest.web_call_budget (the quest_budget_mode source —
      # advisory by default, DR-09; a hard+exhausted line refuses BEFORE the
      # wire).
      def check_budget!
        quest = conn[:quests].where(id: quest_id).first
        used = web_calls_used
        cap = quest.fetch(:web_call_budget)
        mode = quest_budget_mode(quest)
        return unless mode == "hard" && used >= cap

        refuse("web_search", "budget-exceeded",
               line: "web_calls=#{used}/#{cap}, mode=#{mode}")
      end

      def budget_echo
        quest = conn[:quests].where(id: quest_id).first
        Texts.budget_echo_note(used: web_calls_used, cap: quest.fetch(:web_call_budget))
      end

      def web_calls_used
        conn[:tool_calls].where(quest_id: quest_id, ok: true)
                         .where(Sequel[:tool] => %w[web_search web_fetch agenda_stage]).count
      end
    end
  end
end
