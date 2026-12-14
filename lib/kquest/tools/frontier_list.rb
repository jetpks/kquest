# frozen_string_literal: true

module Kquest
  module Tools
    # The frontier LISTING (I05 DR-16 — the map made readable): every OPEN
    # frontier question of the quest in mass order (`mass desc, question_seq`
    # — the drain listing's and the settle queue's order), each line naming
    # what became of the question and WHERE IT SITS IN THE TREE.
    #
    # THE QUESTION TREE (I48 `question-tree`; BRIEF §3, §6 L17/L20). Every
    # line begins with the question's own alias — `Q<n>` — because a question
    # that hangs off a question (or off nothing) has no claim to be named by;
    # its subject claim's `K<m>` follows WHEN it has one. Then the need, the
    # scores and the position cell:
    #
    #   Q7 (K12) … [beside ch.3 "…" · root]
    #   Q9 … [beside ch.3 "…" · descent from Q7 (refinement, depth 2)]
    #   Q11 … [unfiled · map root]
    #   Q13 … [unfiled · descent from Q11 (aspect, depth 1)]
    #
    # The parameters are named for what they accept (I05 DR-14's law):
    # `after` is the line's FIRST TOKEN — a `Q<n>` cursor (`K<n>` stays
    # accepted and resolves the open question whose subject claim is that K,
    # the pre-I48 meaning, so no caller breaks); `filed` is the boolean
    # filter on the EFFECTIVE filing (`root_chapter_id`: a descent counts as
    # filed because its branch does); `question=Q<n>` is the TRAIL MODE —
    # the question's ancestry root→self plus its live descendants, the
    # consumer that makes "the ancestry read is what the trail uses" true. The
    # mode is EXCLUSIVE of `after=`/`filed=` (a teaching refusal, never a
    # silent ignore).
    #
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
                          "filed" => {"type" => "boolean"},
                          "question" => {"type" => "string"}}}
      end

      def execute(**args)
        if args.key?(:filed) && ![true, false].include?(args[:filed])
          refuse("frontier_list", "filed-invalid", got: "filed:#{args[:filed].inspect}")
        end

        if args.key?(:question)
          if args.key?(:after) || args.key?(:filed)
            refuse("frontier_list", "question-mode",
                   got: [args.key?(:after) ? "after:" : nil,
                         args.key?(:filed) ? "filed:" : nil].compact.join("+"))
          end
          return trail(args[:question])
        end

        rows = open_entries
        if args.key?(:filed)
          rows = args[:filed] ? rows.select { |r| r[:root_chapter_id] } : rows.reject { |r| r[:root_chapter_id] }
        end

        if args[:after]
          at = cursor_index(rows, args[:after])
          refuse_cursor(args[:after], prefix: "Q") unless at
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
          lines << "#{cap_note(n: cap, last_id: "Q#{rows[cap - 1].fetch(:question_seq)}")} " \
                   "(+#{more} more)"
        end
        lines.join("\n")
      end

      private

      # The open frontier from the ONE tree view: the question's alias, its
      # subject claim when it has one, and the branch's chapter (LEFT — the
      # unfiled carry no chapter), in the one order.
      def open_entries
        vq = Sequel[:v_question]
        conn[:v_question]
          .where(vq[:quest_id] => quest_id, vq[:state] => "open")
          .select(vq[:id], vq[:question_seq], vq[:claim_seq], vq[:parent_seq], vq[:expansion_kind],
                  vq[:depth], vq[:root_chapter_id],
                  vq[:root_chapter_position].as(:root_position),
                  vq[:root_chapter_title].as(:root_title),
                  vq[:need], vq[:uncertainty], vq[:relevance], vq[:mass])
          .order(Sequel.desc(vq[:mass]), vq[:question_seq])
          .to_a
      end

      # The cursor's row: a `Q<n>` addresses the line whose first token it is;
      # a `K<n>` addresses the open question whose SUBJECT CLAIM is that K
      # (the pre-I48 meaning, kept so no caller breaks). nil = not issued.
      def cursor_index(rows, after)
        m = after.to_s.match(/\A([QK])(\d+)\z/)
        refuse_cursor(after, prefix: "Q") unless m && m[2].to_i >= 1

        if m[1] == "Q"
          rows.index { |r| r.fetch(:question_seq) == m[2].to_i }
        else
          rows.index { |r| r[:claim_seq] == m[2].to_i }
        end
      end

      def line(row)
        "#{question_cell(row)} #{row.fetch(:need)} (u#{row.fetch(:uncertainty)} " \
          "r#{row.fetch(:relevance)} mass#{row.fetch(:mass)}) [#{position_cell(row)}]"
      end

      # THE TRAIL MODE (§S4.4): the ancestry read root→self, rendered as the
      # chain `TRAIL: Q1 "…" › Q4 (refinement) › Q7`, then the live
      # descendants breadth-first. Both are the tree reader's own reads and
      # both report their truncation honestly.
      def trail(ref)
        position = find_question!(ref, tool: "frontier_list", param: :question)
        ancestry = question_tree.ancestry(entry_id: position.fetch(:id))
        nodes = ancestry.fetch(:nodes)
        chain = nodes.each_with_index.map do |n, i|
          if i.zero?
            "Q#{n[:question_seq]} \"#{clip(n[:need])}\""
          else
            "Q#{n[:question_seq]} (#{n[:expansion_kind]})"
          end
        end
        lines = []
        lines << "TRAIL: #{chain.join(' › ')}"
        lines << "TRAIL: truncated at #{nodes.size} nodes — the chain above this cap is longer " \
                 "(the walk is capped, never silently)" if ancestry.fetch(:truncated)

        descendants = question_tree.descendants(entry_id: position.fetch(:id), live: true)
        cells = descendants.fetch(:nodes).map do |d|
          "Q#{d[:question_seq]} (#{d[:expansion_kind]}, depth #{d[:depth]})"
        end
        cells << "(+#{descendants.fetch(:more)} more)" if descendants.fetch(:more).positive?
        cells = ["none live"] if cells.empty?
        lines << "DESCENDANTS (#{descendants.fetch(:nodes).size} live): #{cells.join('; ')}"
        lines.join("\n")
      end

      # The need's own first words — a trail names the chain, not the prose.
      def clip(text, chars = 60)
        s = text.to_s.strip
        s.length > chars ? "#{s[0, chars]}…" : s
      end

      # What is empty, and the next step (never-raw, I15).
      def empty_answer(args)
        case args[:filed]
        when true
          "frontier_list: none filed — every open question hangs under no chapter " \
          "(frontier_list filed=false lists it; frontier_add chapter_position= or " \
          "frontier_file files one beside a chapter)"
        when false
          "frontier_list: none unfiled — every open question stands under a chapter, " \
          "owed by its chapter's next settle round (frontier_list filed=true lists it)"
        else
          "frontier_list: none open — the frontier is empty: nothing is posed and " \
          "nothing is owed (frontier_add poses a question)"
        end
      end
    end
  end
end
