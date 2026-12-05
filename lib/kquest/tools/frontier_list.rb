# frozen_string_literal: true

module Kquest
  module Tools
    # The frontier LISTING (I05 DR-16 — the map made readable): every OPEN
    # frontier question of the quest in the v_frontier_open order (mass desc,
    # entry_id — the drain listing's and the settle queue's order), each line
    # naming what became of the question: `beside ch.<n> "<title>"` when it
    # is FILED (the promotion from map to queue — a filed question is owed
    # by its chapter's next settle round) or `unfiled` (the map). Before
    # this tool nothing enumerated the frontier: two fresh quests' four
    # sessions reached for a `frontier_list` by name and were refused, then
    # shown an empty string by `retrieve kinds=["frontier_need"]`.
    #
    # The parameters are named for what they accept (I05 DR-14's law):
    # `after` is a K-cursor — the claim alias on a line this listing issued
    # (one OPEN entry per claim, so the alias addresses one entry) — and
    # `filed` is the boolean filter (true: the questions filed beside a
    # chapter, the queue's needs; false: the unfiled map; omitted: both).
    # The cursor refuses through the ONE cursor law (the frozen line in
    # fixtures/list.md, borrowed — never a second copy); a `filed` that is
    # not a JSON boolean is refused, never read as a silent filter.
    # An EMPTY listing says so, naming what is empty and its next step
    # (the list tool's 2026-11-28 teaching fix) — never a silent "".
    class FrontierList < Base
      tool_name "frontier_list"

      parameters do
        {"type" => "object",
         "properties" => {"after" => {"type" => "string"},
                          "filed" => {"type" => "boolean"}}}
      end

      def execute(**args)
        if args.key?(:filed) && ![true, false].include?(args[:filed])
          refuse("frontier_list", "filed-invalid", got: "filed:#{args[:filed].inspect}")
        end

        rows = open_entries
        if args.key?(:filed)
          rows = args[:filed] ? rows.select { |r| r[:chapter_id] } : rows.reject { |r| r[:chapter_id] }
        end

        if args[:after]
          ordinal = cursor_ordinal(args[:after], prefix: "K")
          at = rows.index { |r| r.fetch(:claim_seq) == ordinal }
          refuse_cursor(args[:after], prefix: "K") unless at
          rows = rows[(at + 1)..] || []
        end

        if rows.empty?
          return "frontier_list: end of listing — after:\"#{args[:after]}\" is the last row " \
                 "this listing issued" if args[:after]
          return empty_answer(args)
        end

        cap = cfg("ui.listing_cap.frontier")
        lines = rows.first(cap).map { |r| line(r) }
        if rows.size > cap
          more = rows.size - cap
          lines << "#{cap_note(n: cap, last_id: "K#{rows[cap - 1].fetch(:claim_seq)}")} " \
                   "(+#{more} more)"
        end
        lines.join("\n")
      end

      private

      # The open frontier joined to the chapter it is filed beside (LEFT —
      # the unfiled carry no chapter row), in the one order.
      def open_entries
        v = Sequel[:v_frontier_open]
        f = Sequel[:frontier_entries]
        ch = Sequel[:chapters]
        conn[:v_frontier_open]
          .where(v[:quest_id] => quest_id)
          .join(:frontier_entries, id: :entry_id)
          .left_join(:chapters, id: f[:chapter_id])
          .select(v[:claim_seq], v[:need], v[:uncertainty], v[:relevance], v[:mass],
                  f[:chapter_id], ch[:position], ch[:title])
          .order(Sequel.desc(:mass), v[:entry_id])
          .to_a
      end

      def line(row)
        where = if row[:chapter_id]
                  "beside ch.#{row.fetch(:position)} \"#{row.fetch(:title)}\""
                else
                  "unfiled"
                end
        "K#{row.fetch(:claim_seq)} #{row.fetch(:need)} (u#{row.fetch(:uncertainty)} " \
          "r#{row.fetch(:relevance)} mass#{row.fetch(:mass)}) [#{where}]"
      end

      # What is empty, and the next step (never-raw, I15).
      def empty_answer(args)
        case args[:filed]
        when true
          "frontier_list: none filed — every open question is unfiled map " \
          "(frontier_list filed=false lists it; frontier_add chapter_position= or " \
          "frontier_file files one beside a chapter)"
        when false
          "frontier_list: none unfiled — every open question is filed, owed by its " \
          "chapter's next settle round (frontier_list filed=true lists it)"
        else
          "frontier_list: none open — the frontier is empty: nothing is posed and " \
          "nothing is owed (frontier_add poses a question)"
        end
      end
    end
  end
end
