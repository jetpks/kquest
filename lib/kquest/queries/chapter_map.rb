# frozen_string_literal: true

require_relative "chapter_coverage"

module Kquest
  module Queries
    # THE MAP — the frontier read the restructured console shows (stage 1
    # step (3) of the quest restructure; space note
    # `notes/plan-20261202T021930Z-quest-restructure.md` §12).
    #
    # The frontier is the MAP (stored, nothing owed); the queue is DERIVED
    # from the skeleton. This query reads both halves at once:
    #
    #   split    — the open needs by adjacency: on-path (filed beside a
    #              chapter, `frontier_entries.chapter_id` set) vs filed (no
    #              chapter). The headline signal.
    #   chapters — the skeleton in order, each with its claim ROLLUP over
    #              the EFFECTIVE association (`chapter_claims ∪ built_for`,
    #              I01 DR-30 — ruling B′) × `v_path_status` (linked /
    #              intended / terminal / path_closed / open) and its on-path
    #              needs. `open` is the chapter's share of the derived queue:
    #              claims under it that neither terminate nor close by
    #              derivation.
    #
    # A chapter with no claims yet is honest about it (zeros) — but a
    # chapter the build already worked SHOWS during the build: a claim minted
    # for it (`claim_add chapter_position=`) counts under it while it is
    # unlinked; once linked, the link wins (no double count). Until DR-30
    # only the truth quest's hand-made links gave the skeleton a shape.
    class ChapterMap
      def initialize(conn:)
        @conn = conn
      end

      def map(quest_id:)
        # EXCL (§S2 row 8): a staged chapter has no needs and no claims, so
        # rendering it as an empty chapter would claim scope. The rollups,
        # the needs and the links are all bounded by this listing, so one
        # exclusion here fixes the chapter list and every number beside it.
        chapters = @conn[:chapters].where(quest_id: quest_id).exclude(state: "proposed")
                          .order(:position).to_a
        rollups = rollups(quest_id)
        needs = on_path_needs(quest_id)
        open_total = @conn[:frontier_entries].where(quest_id: quest_id, state: "open").count
        on_path_total = needs.values.map(&:size).sum

        links = linked_claims(quest_id)
        {
          split: {open: open_total, on_path: on_path_total, filed: open_total - on_path_total},
          chapters: chapters.map do |ch|
            r = rollups.fetch(ch[:id], EMPTY_ROLLUP)
            {id: ch[:id], position: ch[:position], title: ch[:title], intent: ch[:intent],
             state: ch[:state], source: ch[:source],
             claims: r[:claims], intended: r[:intended], terminal: r[:terminal],
             path_closed: r[:path_closed], open: r[:open],
             on_path_needs: needs.fetch(ch[:id], []),
             links: links.fetch(ch[:id], [])}
          end
        }
      end

      EMPTY_ROLLUP = {claims: 0, intended: 0, terminal: 0, path_closed: 0, open: 0}.freeze

      private

      # Per-chapter claim rollup over the EFFECTIVE association (the ONE
      # reader — ChapterCoverage#effective_links: `chapter_claims ∪ built_for`)
      # × the closure view. A claim linked twice to one chapter is impossible
      # (uq pair; the union is DISTINCT per chapter–claim); linked to two
      # chapters it counts once in each — its role is question-relative.
      # `intended` reads the link's role; a built-for member has none.
      def rollups(quest_id)
        effective = Kquest::Queries::ChapterCoverage.new(conn: @conn).effective_links(quest_id: quest_id)
        return {} if effective.empty?

        status = @conn[:v_path_status].where(claim_id: effective.map { |l| l[:claim_id] }.uniq)
                                      .select(:claim_id, :has_terminal, :path_closed)
                                      .to_h { |r| [r[:claim_id], r] }
        tally = Hash.new { |h, k| h[k] = EMPTY_ROLLUP.dup }
        effective.each do |l|
          ps = status.fetch(l[:claim_id])
          t = tally[l[:chapter_id]]
          t[:claims] += 1
          t[:intended] += 1 if l[:role] == "intended"
          t[:terminal] += 1 if ps[:has_terminal]
          t[:path_closed] += 1 if ps[:path_closed]
          t[:open] += 1 if !ps[:has_terminal] && !ps[:path_closed]
        end
        tally
      end

      # The chapter↔claim links with their provenance and closure, nearest
      # cosine first — the review surface for the model's (or the report's)
      # proposals. A claim linked to two chapters appears under each.
      def linked_claims(quest_id)
        l = Sequel[:chapter_claims]
        rows = @conn[:chapter_claims]
                 .where(l[:quest_id] => quest_id)
                 .join(:claims, id: l[:claim_id])
                 .left_join(:v_path_status, Sequel[:v_path_status][:claim_id] => l[:claim_id])
                 .select(l[:id], l[:chapter_id], l[:claim_id], l[:role], l[:set_by], l[:reason], l[:cosine],
                         Sequel[:claims][:quest_seq], Sequel[:claims][:text],
                         Sequel[:v_path_status][:has_terminal], Sequel[:v_path_status][:path_closed])
                 .order(Sequel.asc(l[:cosine]), Sequel[:claims][:quest_seq])
                 .to_a
        rows.group_by { |r| r[:chapter_id] }
            .transform_values { |rs| rs.map { |r| {link_id: r[:id], claim_id: r[:claim_id], claim_seq: r[:quest_seq],
                                                   text: r[:text].to_s.strip[0, 220], role: r[:role], set_by: r[:set_by],
                                                   reason: r[:reason], cosine: r[:cosine]&.to_f&.round(3),
                                                   has_terminal: r[:has_terminal], path_closed: r[:path_closed]} } }
      end

      # Open questions by the chapter their BRANCH stands beside, in mass order
      # (the v_frontier_open order) — the same row shape the inspector's
      # listing carries, so the page renders one entry type. Read from
      # `v_question` (I48 `question-tree`): a chapter's WHOLE TREE, so a
      # descent appears under its branch's root's chapter with its own alias,
      # parent and stance — derived by the walk, never a stored chapter copy.
      def on_path_needs(quest_id)
        vq = Sequel[:v_question]
        rows = @conn[:v_question]
                 .where(vq[:quest_id] => quest_id, vq[:state] => "open")
                 .exclude(vq[:root_chapter_id] => nil)
                 .select(vq[:id].as(:entry_id), vq[:question_seq], vq[:claim_seq], vq[:parent_seq],
                         vq[:expansion_kind], vq[:depth], vq[:need], vq[:uncertainty],
                         vq[:relevance], vq[:mass], vq[:root_chapter_id],
                         vq[:root_chapter_id].as(:chapter_id),
                         vq[:root_chapter_position], vq[:root_chapter_title],
                         vq[:chapter_set_by], vq[:chapter_reason])
                 .order(Sequel.desc(vq[:mass]), vq[:question_seq])
                 .to_a
        rows.group_by { |r| r[:chapter_id] }
            .transform_values do |rs|
              rs.map { |r| r.slice(:entry_id, :question_seq, :claim_seq, :parent_seq, :expansion_kind,
                                    :depth, :need, :uncertainty, :relevance, :mass,
                                    :root_chapter_id, :root_chapter_position, :root_chapter_title,
                                    :chapter_set_by, :chapter_reason) }
            end
      end
    end
  end
end
