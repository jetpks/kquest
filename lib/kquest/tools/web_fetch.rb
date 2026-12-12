# frozen_string_literal: true

module Kquest
  module Tools
    # Fetch + save (I05 §7.2): the wire fetches; registration rides the
    # landed Kquest::Pipeline::FetchBody (snapshot blob + content-addressed
    # sources row + quest_sources membership in ONE transaction —
    # auto-indexing; the source is anchorable in the SAME session); the
    # answer carries the frozen shape + the budget echo.
    #
    # I62 attach-saved-sources (operator rulings E26 (1)/(2), E28): a URL
    # the user has already saved — in ANOTHER quest — is ATTACHED from the
    # saved snapshot with ZERO network requests, never refused; a URL
    # already staged in THIS quest refuses the honest DUPLICATE-FETCH
    # naming its TRUE C-id through the ONE nil-safe reader
    # (Kquest::Queries.source_c_id — a nil never reaches to_i). I60 D11's
    # alias half stands: the call takes `result:"SR<n>"` OR `url` — a
    # non-blank result addresses a hit the search ledger minted and WINS
    # over any url riding beside, visibly (the reply names the hit). Blank
    # is absent (R3): a null or blank value does not address the page. The
    # gate of I60 is DEAD (E28 — the wire's provider is the protection):
    # any absolute http(s) address reaches the wire.
    #
    # THE ORDER OF execute (R1: the budget guards the WIRE only):
    # (1) resolve the address — nothing precedes it, and the addressing
    #     arms refuse URL-NOT-SERVED with a BOUNDED located value
    #     (LOCATE_MAX) before any lookup; (2) the user's saved snapshots at
    #     the canonical url, newest first (D2) — ANY of them staged in this
    #     quest is the honest DUPLICATE-FETCH; else the newest row ATTACHES
    #     from the saved snapshot with zero wire requests; (3) check_budget!
    #     immediately before the wire; (4) the wire → FetchBody.call. An
    #     exhausted HARD budget never refuses a page the user already has.
    class WebFetch < Base
      tool_name "web_fetch"

      # The located slot's bound (L13/L17 — D8): at most the first 80
      # characters of a string's form, then `…`; a non-string names its
      # JSON type — never an inspect dump.
      LOCATE_MAX = 80

      parameters do
        {"type" => "object",
         "properties" => {
           "url" => {"type" => "string",
                     "description" => "the page's address — any absolute http(s) url the fetch wire can reach: " \
                                      "a web_search hit's url copied VERBATIM, a link followed from a fetched page, " \
                                      "or one you were given; null or blank when result addresses the page (a url the " \
                                      "user already saved in another quest is attached, never re-fetched)"},
           "result" => {"type" => "string",
                        "description" => "a search hit's alias exactly as served — \"SR3\"; fetch the hit " \
                                         "without re-emitting its url; wins when a url rides beside it (the " \
                                         "reply names the hit); null or blank when url addresses the page"},
           "save" => {"type" => "boolean",
                      "description" => "kept for compatibility — a fetched page always registers as this " \
                                       "quest's source in the same call (the agent never writes corpus state)"}
         },
         "required" => []}
      end

      def mutates? = true

      def execute(**args)
        # (1) THE ADDRESS RESOLUTION — nothing precedes it (R1(b)): no
        # lookup, no budget check, no wire. Blank is absent (R3): a null or
        # blank result is NO result, so a non-blank url addresses the page;
        # both blank is the empty-call arm. A non-blank result addresses the
        # ledger hit (D11: it wins over any url beside it, visibly — the
        # reply names the hit).
        hit = resolve_hit!(args)
        url = hit ? hit.fetch(:url) : args[:url]
        if !hit && blank?(url)
          refuse("web_fetch", "url-not-served",
                 located: "(no url and no result in the call)",
                 defect: "the call names no page")
        end

        # (2) THE SAVED SNAPSHOTS (E26 ruling (1) — attach, never refuse):
        # the user's rows at this canonical url, newest first (D2). A ledger
        # hit whose own url does not canonicalize skips the lookup (D13: the
        # hit WAS served — the wire is the arbiter E28 names). The url
        # door's non-address arm refuses BEFORE the lookup (R2(c)).
        canonical = canonical_of(url.to_s)
        if canonical
          saved = conn[:sources].where(user_id: user_id, canonical_url: canonical)
                                .order(Sequel.desc(:fetched_at), Sequel.desc(:id)).to_a
          unless saved.empty?
            staged = saved.find do |row|
              Kquest::Queries.source_c_id(conn, user_id: user_id, quest_id: quest_id,
                                                source_id: row[:id])
            end
            if staged
              # The honest duplicate (L9): the staged row's TRUE C-id and
              # its stored title — through the ONE nil-safe reader.
              refuse("web_fetch", "duplicate-fetch",
                     src: Kquest::Queries.source_c_id(conn, user_id: user_id, quest_id: quest_id,
                                                      source_id: staged[:id]),
                     title: staged.fetch(:title))
            end
            return attach(saved.first, hit)
          end
        elsif !hit
          refuse("web_fetch", "url-not-served",
                 located: locate("url", url),
                 defect: "not an absolute http(s) address")
        end

        # (3) THE BUDGET GUARDS THE WIRE ONLY (R1(b)) — immediately before
        # the wire call; nothing that can refuse sits between it and
        # WebWire.fetch. The attach, the duplicate and the addressing arms
        # all precede it.
        check_budget!

        # (4) THE WIRE (BRIEF §8: egress only through the wire's provider).
        row = WebWire.provider_row(conn)
        page = WebWire.fetch(row, url: url.to_s)

        # The ONE ingestion door (I08 §7): snapshot blob + sources row +
        # quest_sources membership in one transaction; role citable (fetched
        # pages are anchorable — the agent never writes corpus state).
        result = Kquest::Pipeline::FetchBody.call(
          user_id: user_id, url: url.to_s, title: page["title"], role: "citable",
          snapshot_text: page["text"], raw_body: page["text"],
          quest_id: quest_id, phase_id: phase_id
        )
        c_id = Kquest::Queries.source_c_id(conn, user_id: user_id, quest_id: quest_id,
                                                 source_id: result[:source_id])

        head = hit ? "web_fetch: SR#{hit.fetch(:result_seq)} → saved " : "web_fetch: saved "
        "#{head}#{c_id} [#{result[:urn]}] \"#{result.fetch(:title)}\" " \
          "#{page['text'].bytesize} bytes — anchorable now (evidence_add src:\"#{c_id}\" " \
          "cites byte ranges copied from a served chunk parcel) " \
          "#{budget_echo}"
      end

      private

      # THE ATTACH (E26 ruling (1); D1–D5): the saved row becomes THIS
      # quest's source through FetchBody's existing-branch door — ZERO wire
      # requests, the saved snapshot's own bytes. The reply says what is
      # true and nothing more (R1(d)): "attached … from your saved snapshot
      # — no network request", the SAVED row's title and byte count (D5),
      # the C-id the ONE reader answers AFTER the attach, the landed budget
      # echo (D14) — no other budget claim (never "free", never "no call
      # was made").
      def attach(saved, hit)
        result = Kquest::Pipeline::FetchBody.attach(
          user_id: user_id, source: saved, quest_id: quest_id, phase_id: phase_id, conn: conn
        )
        c_id = Kquest::Queries.source_c_id(conn, user_id: user_id, quest_id: quest_id,
                                                 source_id: result[:source_id])
        head = hit ? "web_fetch: SR#{hit.fetch(:result_seq)} → attached " : "web_fetch: attached "
        "#{head}#{c_id} [#{saved[:urn]}] \"#{saved.fetch(:title)}\" #{saved[:snapshot_byte_count]} " \
          "bytes from your saved snapshot — no network request — anchorable now " \
          "(evidence_add src:\"#{c_id}\" cites byte ranges copied from a served chunk parcel) " \
          "#{budget_echo}"
      end

      # The ledger hit (D11): a non-blank `result` addresses this quest's
      # ledger and wins over any url beside it (the reply names the hit).
      # Blank/nil is ABSENT (R3) — a null result is no result, the url
      # addresses the page. A non-blank result that is no SR<n> of this
      # quest's ledger is the never-minted arm — the same class, located as
      # the result (a non-string names its JSON type — never an inspect
      # dump).
      def resolve_hit!(args)
        result = args[:result]
        return nil if blank?(result)

        ordinal = result.to_s.match(/\ASR(\d+)\z/)&.captures&.first&.to_i
        hit = ordinal && conn[:search_results]
                            .where(quest_id: quest_id, result_seq: ordinal).first
        unless hit
          refuse("web_fetch", "url-not-served",
                 located: locate("result", result),
                 defect: "no web_search of this quest minted that id")
        end
        hit
      end

      # The canonical form, or nil when it cannot be derived. The hit door
      # falls through to the wire on nil (D13 — the wire's EMPTY-FETCH is
      # the in-band outcome there); the url door's nil is refused above at
      # the non-address arm (R2(c)).
      def canonical_of(url)
        Kquest::Pipeline::CanonicalUrl.call(url)
      rescue Kquest::Pipeline::Error
        nil
      end

      # Blank is absent (R3): nil, or a blank/whitespace string — the
      # parameter does not address the page. A non-string is never blank
      # (it names its JSON type at the arm that reads it).
      def blank?(value)
        value.nil? || (value.is_a?(String) && value.strip.empty?)
      end

      # The located slot, BOUNDED (L13/L17 — D8): a string's first 80
      # characters in double quotes, then `…`; a non-string names its JSON
      # type — never an inspect dump (the base interpolated an Array's
      # inspect — P9's `result "["SR1"]"`).
      def locate(label, value)
        return "#{label} (#{json_type(value)})" unless value.is_a?(String)

        text = value.length > LOCATE_MAX ? "#{value[0, LOCATE_MAX]}…" : value
        "#{label} \"#{text}\""
      end

      def json_type(value)
        case value
        when TrueClass, FalseClass then "a boolean"
        when Integer, Float then "a number"
        when Array then "an array"
        when Hash then "an object"
        when NilClass then "null"
        else value.class.name.to_s.downcase
        end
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
