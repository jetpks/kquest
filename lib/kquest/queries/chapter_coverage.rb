# frozen_string_literal: true

module Kquest
  module Queries
    # THE COVERAGE SIGNALS (ruling B′, I01 DR-30; the operator's coverage
    # ruling (2), 2026-12-04) — ONE reader of what the builder has left on
    # the skeleton. A chapter is BUILT iff ANY of four signals stands:
    #
    #   declaration  — a `chapter_builds` row (γ: `chapter_build`, the
    #                  builder's "this round worked question N")
    #   built_for    — a claim minted with `built_for_chapter_id` = it (β:
    #                  `claim_add chapter_position=`)
    #   filed need   — a question whose BRANCH stands beside it (α: open OR
    #                  closed — `v_question.root_chapter_id`, the walk's own
    #                  inheritance: a chapter worked only by descent is built,
    #                  I48 `question-tree`)
    #   link         — a `chapter_claims` link (synthesis's association)
    #
    # The combinator is OR ("the honesty lives in γ's note and is visible on
    # the Frontier page"). This entry lands the predicate and the UNION read
    # the per-chapter rollups use; the GATE that reads it (the guard variable
    # `v_unbuilt_chapters`, its transition rows, its prompt line) is the NEXT
    # entry's — nothing here reads a guard or a transition.
    #
    # THE EFFECTIVE ASSOCIATION — `chapter_claims ∪ built_for`: a claim minted
    # for chapter N counts under N while it is UNLINKED; once it is linked
    # (to any chapter of the quest) the link wins and `built_for` adds
    # nothing new — no double count (`UNION` is DISTINCT per (chapter,
    # claim); a claim linked to two chapters counts once in each, the
    # ChapterMap rollup's own convention). The Frontier page's per-chapter
    # line reads this through `ChapterMap#map` / `ClaimGrade#by_chapter`, so
    # the skeleton has a shape DURING the build — until now only the truth
    # quest's hand-made links gave it one.
    class ChapterCoverage
      def initialize(conn:)
        @conn = conn
      end

      # The effective chapter→claim pairs of the quest: [{chapter_id:, claim_id:, via:}]
      # — via "link" (chapter_claims, with its role) or "built_for" (an
      # UNLINKED built-for claim). The ONE definition; the rollups read it.
      def effective_links(quest_id:)
        links = @conn[:chapter_claims].where(quest_id: quest_id)
                                      .select(:chapter_id, :claim_id,
                                              Sequel.lit("'link' AS via"), :role)
        linked = @conn[:chapter_claims].where(quest_id: quest_id).select(:claim_id)
        built = @conn[:claims].where(quest_id: quest_id)
                              .where { built_for_chapter_id !~ nil }
                              .where { ~linked.where { chapter_claims[:claim_id] =~ claims[:id] }.exists }
                              .select(Sequel[:built_for_chapter_id].as(:chapter_id),
                                      Sequel[:id].as(:claim_id),
                                      Sequel.lit("'built_for' AS via"),
                                      Sequel.lit("NULL::text AS role"))
        rows = @conn.from(links.union(built)).to_a
        # Position order (chapter ids are random uuids — the reader's order is
        # the skeleton's, never the mint order).
        position = @conn[:chapters].where(quest_id: quest_id).to_h { |c| [c[:id], c[:position]] }
        rows.sort_by { |l| [position[l[:chapter_id]], l[:claim_id]] }
      end

      # The four signals per chapter of the quest: {chapter_id => {declared:,
      # built_for:, filed:, linked:}} — every chapter state, every chapter
      # (zeros when nothing stands). `built_for` counts the claims minted for
      # the chapter (linked or not — the production fact); `filed` counts
      # open AND closed needs filed beside it.
      def signals(quest_id:)
        rows = @conn.fetch(<<~SQL, quest_id: quest_id).to_a
          SELECT c.id AS chapter_id,
                 COALESCE(b.declared, 0) AS declared,
                 COALESCE(f.built_for, 0) AS built_for,
                 COALESCE(n.filed, 0) AS filed,
                 COALESCE(l.linked, 0) AS linked
          FROM chapters c
          LEFT JOIN (SELECT chapter_id, count(*) AS declared FROM chapter_builds
                     WHERE quest_id = :quest_id GROUP BY chapter_id) b ON b.chapter_id = c.id
          LEFT JOIN (SELECT built_for_chapter_id AS chapter_id, count(*) AS built_for FROM claims
                     WHERE quest_id = :quest_id AND built_for_chapter_id IS NOT NULL
                     GROUP BY built_for_chapter_id) f ON f.chapter_id = c.id
          LEFT JOIN (SELECT root_chapter_id AS chapter_id, count(*) AS filed FROM v_question
                     WHERE quest_id = :quest_id AND root_chapter_id IS NOT NULL
                     GROUP BY root_chapter_id) n ON n.chapter_id = c.id
          LEFT JOIN (SELECT chapter_id, count(*) AS linked FROM chapter_claims
                     WHERE quest_id = :quest_id GROUP BY chapter_id) l ON l.chapter_id = c.id
          WHERE c.quest_id = :quest_id
          ORDER BY c.position
        SQL
        rows.to_h { |r| [r[:chapter_id], {declared: r[:declared], built_for: r[:built_for],
                                           filed: r[:filed], linked: r[:linked]}] }
      end

      # The predicate: an ACTIVE chapter is built iff ANY signal is non-zero.
      # The active chapters with NONE, position order, each carrying its
      # title — the gate's listing (the NEXT entry's `UNBUILT CHAPTERS:` line).
      def unbuilt(quest_id:)
        built = signals(quest_id:)
        @conn[:chapters].where(quest_id: quest_id, state: "active").order(:position).to_a
                         .reject { |c| (s = built[c[:id]]) && s.values.any?(&:positive?) }
                         .map { |c| {id: c[:id], position: c[:position], title: c[:title]} }
      end

      # The count of active chapters with no signal — the guard variable's
      # number (the NEXT entry's `when "v_unbuilt_chapters"` reads THIS).
      def count(quest_id:)
        unbuilt(quest_id:).size
      end

      # The status LINE a tool renders (chapter_build's last answer line):
      # what became of the chapter, in the gate's own vocabulary.
      def status_line(quest_id:, chapter:)
        s = signals(quest_id:).fetch(chapter[:id], {declared: 0, built_for: 0, filed: 0, linked: 0})
        "built: yes — declared ×#{s[:declared]} · built-for claims ×#{s[:built_for]} · " \
          "filed needs ×#{s[:filed]} · chapter_claims links ×#{s[:linked]}"
      end
    end
  end
end
