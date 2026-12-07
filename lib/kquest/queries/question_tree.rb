# frozen_string_literal: true

module Kquest
  module Queries
    # THE QUESTION TREE (I48 `question-tree`; BRIEF §3, §5, §6 L17/L20;
    # plan-20261207T0112Z-v3 ENTRY 3).
    #
    # ONE reader of a question's POSITION: the tree's roots are the chapters
    # and a question may be the child of a question. This object is the only
    # reader of `parent_id` outside the write sites — every consumer (the
    # queues, the four question tools, the boundary state, the operator's
    # map) asks HERE, so the derived position can never disagree with itself.
    #
    # EVERYTHING IS DERIVED, NOTHING IS COPIED. `v_question` does the walk
    # once (rank `question_seq`, `depth`, the inherited `root_chapter_id`);
    # the two Ruby walks below (`ancestry` up, `descendants` down) carry
    # their own guards so they terminate even on a hand-made cycle.
    #
    # The three facts every caller shares:
    #
    #   on_map — TRUE iff `root_chapter_id` is NULL: the branch's ROOT stands
    #            beside no chapter, so the whole branch is the map. A descent
    #            never carries a `chapter_id` (the DDL's
    #            `ck_frontier_parent_exclusive`), so "filed" is the BRANCH's
    #            property and the queues, the listing and the boundary state
    #            all read it from this one place (BRIEF §3: one tree).
    #   depth  — the number of question→question edges below the branch's
    #            root; the chapter counts as depth 0, so a question beside its
    #            chapter is depth 1 and its child depth 2.
    #   question_seq — the `Q<n>` alias: the question's rank among its
    #            quest's questions by (opened_at, id). A derivation, never a
    #            stored column (questions are append-only — `frontier_close`
    #            never deletes and `opened_at` is written once — so the rank
    #            is stable; a hand-edited `opened_at` is the one thing that
    #            would renumber it).
    #
    # ORDERING AND CAP, stated once here (BRIEF §6 L17): the tree reads are
    # `(depth, opened_at, id)` — ancestry root→self, descendants breadth-first
    # — because a tree is walked by depth, not by mass; the *listings* keep
    # their landed mass order (`mass desc, question_seq`). Every read is
    # capped with the honest overflow (never silent truncation), the summary
    # at the house's 12 (`PhaseContract::UNBUILT_CHAPTERS_CAP`'s value, the
    # prompt-line cap).
    class QuestionTree
      # The expansion edge's stance vocabulary (BRIEF §3; note §2.5): the
      # three ways a question may hang off its parent. `rival` is legal at
      # every θ — nothing in this object reads θ, and no code path maps θ to
      # an allowed stance. `EXPANSIONS` is the one copy the tools' refusal and
      # their parameter enum both read (the `Theta::THETAS` pattern).
      EXPANSIONS = %w[aspect refinement rival].freeze

      # The summary cap: the house's prompt-line cap (UNBUILT CHAPTERS' 12).
      TREE_CAP = 12

      # The ancestry/descendant walk caps. The ancestry walk is bounded by the
      # tree's own depth (a quest's questions are not 12 deep in practice);
      # the descendants walk by the listing cap's shape. Both report their
      # truncation rather than pretending to be complete.
      ANCESTRY_CAP = 12
      DESCENDANTS_CAP = 12

      def initialize(conn:)
        @conn = conn
      end

      # One question's tree position — nil for an id this quest does not own.
      # `on_map` is the effective-filing predicate every queue and listing
      # shares (filed iff the branch's root stands beside a chapter).
      def position(entry_id:)
        row = @conn[:v_question].where(id: entry_id).first
        row && shape(row)
      end

      # The tools' resolver: a `Q<n>` alias of this quest → its position row,
      # nil when the quest has no such question.
      def by_alias(quest_id:, ref:)
        seq = alias_ordinal(ref)
        return nil unless seq

        row = @conn[:v_question].where(quest_id: quest_id, question_seq: seq).first
        row && shape(row)
      end

      # THE ANCESTRY READ: the chain root → self, the order a trail is read
      # in. An upward walk over `frontier_entries.parent_id` with an explicit
      # visited-id guard (a hand-made cycle terminates) and a cap; a tail
      # above the cap renders as truncation, never silently.
      def ancestry(entry_id:, cap: ANCESTRY_CAP)
        row = @conn[:v_question].where(id: entry_id).first
        return {nodes: [], truncated: false} unless row

        chain = [shape(row)]
        seen = {entry_id.to_s => true}
        parent_id = row[:parent_id]
        truncated = false
        while parent_id && !seen.key?(parent_id.to_s)
          seen[parent_id.to_s] = true
          parent = @conn[:v_question].where(id: parent_id).first
          break unless parent

          chain.unshift(shape(parent))
          parent_id = parent[:parent_id]
        end
        if chain.size > cap
          truncated = true
          chain = chain.last(cap)
        end
        {nodes: chain, truncated: truncated}
      end

      # THE LIVE-DESCENDANT READ: the subtree below a question, breadth-first
      # by (depth, opened_at, id) — a principled order, never a shuffle.
      # `live: true` keeps only `state = 'open'` rows (what a round can still
      # work); `live: false` includes the closed history. Capped with the
      # honest `more:` count.
      def descendants(entry_id:, live: true, cap: DESCENDANTS_CAP)
        scope = @conn[:v_question]
        scope = scope.where(state: "open") if live
        # The walk is level by level (the visited-id guard makes a hand-made
        # cycle terminate), then ordered by (depth, opened_at, id) — the
        # tree's own principled order — and capped. The overflow is counted
        # from the FULL walk, so `more:` is honest, never a guess.
        found = []
        seen = {entry_id.to_s => true}
        frontier = [entry_id]
        until frontier.empty?
          children = scope.where(parent_id: frontier).to_a.reject { |r| seen.key?(r[:id].to_s) }
          children.each { |r| seen[r[:id].to_s] = true }
          found.concat(children)
          frontier = children.map { |r| r[:id] }
        end
        ordered = found.sort_by { |r| [r[:depth], r[:opened_at], r[:id]] }
        {nodes: ordered.first(cap).map { |r| shape(r) },
         more: [ordered.size - cap, 0].max}
      end

      # The ONE summary the boundary state and the page both read: every
      # chapter in position order with its OPEN question count (any depth), the
      # deepest live descent below it, and its count of root-level questions;
      # then the map's own open questions and roots. `counts` is over OPEN
      # questions only — the tree a round can still work.
      def counts(quest_id:)
        rows = @conn[:v_question].where(quest_id: quest_id, state: "open").to_a
        # EXCL (§S2 row 11): a staged chapter is not a position a round can
        # work, so the boundary state's TREE: line never names one. (The
        # question rows are already `state='open'`, so a staged question is
        # absent from the tally by construction — §S1.2.6.)
        chapters = @conn[:chapters].where(quest_id: quest_id).exclude(state: "proposed")
                          .order(:position).to_a
        by_chapter = rows.reject { |r| r[:root_chapter_id].nil? }.group_by { |r| r[:root_chapter_id] }
        {
          chapters: chapters.map do |c|
            mine = by_chapter.fetch(c[:id], [])
            {position: c[:position], title: c[:title], open: mine.size,
             max_depth: mine.map { |r| r[:depth] }.max || 0,
             roots: mine.count { |r| r[:parent_id].nil? }}
          end,
          map: {open: rows.count { |r| r[:root_chapter_id].nil? },
                roots: rows.count { |r| r[:root_chapter_id].nil? && r[:parent_id].nil? }}
        }
      end

      # The rows themselves, for a caller that wants the tree (the page's
      # per-chapter lists read this through ChapterMap; the boundary state
      # reads `counts` only). `more:` is the honest overflow.
      def tree(quest_id:, cap: TREE_CAP)
        rows = @conn[:v_question].where(quest_id: quest_id, state: "open")
                                .order(:depth, :opened_at, :id).to_a
        {rows: rows.first(cap).map { |r| shape(r) },
         more: [rows.size - cap, 0].max}
      end

      private

      # A `Q<n>` reference → its ordinal; nil for anything else (the tools
      # render their own `unknown-question` teaching line — this object never
      # decides a refusal's wording).
      def alias_ordinal(ref)
        m = ref.to_s.match(/\AQ(\d+)\z/)
        m && m[1].to_i >= 1 ? m[1].to_i : nil
      end

      # The one row shape every caller reads (the view's columns, the house's
      # snake_case symbols). `on_map` is DERIVED here and nowhere else.
      def shape(row)
        {id: row[:id],
         question_seq: row[:question_seq],
         need: row[:need],
         state: row[:state],
         claim_id: row[:claim_id],
         claim_seq: row[:claim_seq],
         parent_id: row[:parent_id],
         parent_seq: row[:parent_seq],
         expansion_kind: row[:expansion_kind],
         expansion_set_by: row[:expansion_set_by],
         expansion_reason: row[:expansion_reason],
         depth: row[:depth],
         root_question_id: row[:root_question_id],
         root_seq: row[:root_seq],
         root_chapter_id: row[:root_chapter_id],
         root_position: row[:root_chapter_position],
         root_title: row[:root_chapter_title],
         on_map: row[:root_chapter_id].nil?}
      end
    end
  end
end
