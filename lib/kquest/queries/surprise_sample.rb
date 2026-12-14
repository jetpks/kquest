# frozen_string_literal: true

require "digest"

module Kquest
  module Queries
    # THE SURPRISE SAMPLE (quest restructure stage 2, I22 `report-view`; the
    # parent plan's §9 — the audit pane). K36 (Guba & Lincoln): the
    # confirmability check ascertains "whether the findings are grounded
    # in the data" by sampling deliberately among
    # "findings that appear, on their face, to be most bizarre or unusual"
    # and tracing them back to raw data. This query picks, per chapter, the
    # findings that READ AS
    # WARRANTED (the grades `established`, `independent-attested`,
    # `synthesis` — the ones an operator would otherwise trust) and orders
    # them by how unusual they are on their face:
    #
    #   (1) contested first — a non-`supports` edge (contradicts / undercuts
    #       / explains-away) sits on the claim: someone says otherwise;
    #   (2) then the FEWEST CHANNELS AT THE HIGHEST GRADE — grade rank
    #       (synthesis, independent-attested, established: what the claim
    #       ASSERTS), then fewest channels first (the plan's own candidate:
    #       a structure or a multi-line reading on thin warrant is the
    #       finding most worth grounding);
    #   (3) then the FARTHEST from the chapter's intent — the greatest
    #       cosine distance (`chapter_claims.cosine` is a distance: the
    #       ChapterMap lists nearest first); a claim with no cosine sits
    #       after every measured one;
    #   (4) then the SEED — md5(quest_id ‖ claim_id): a deterministic order
    #       that depends on the quest id, so the same graph yields the same
    #       sample, a different quest breaks ties differently, and no wall
    #       clock, row order, or model judgment enters.
    #
    # PER_CHAPTER rows at most per chapter; a chapter with fewer warranted
    # claims yields fewer and SAYS so (`warranted` is the pool, `sampled`
    # the rows — the "showing N of M" law; never silent truncation). Each
    # sampled row carries its WARRANT SPANS — the claim's own `supports`
    # evidence, then its terminal leaves' (a derived claim's lines), each
    # with its byte coordinates and source urn — capped at SPANS_CAP with
    # `spans_total` carrying the honest count. The pane traces a span to the
    # snapshot's bytes through the EXISTING serve route
    # (GET /quests/:quest_id/graph/evidence/:evidence_id/span —
    # Graph::Actions::EvidenceSpan, byte-pinned); nothing here re-derives a
    # slice.
    #
    # Every grade of Kquest::Queries::ClaimGrade is read here, never
    # re-derived: the sample takes the grade query's rows.
    class SurpriseSample
      PER_CHAPTER = 5
      SPANS_CAP = 6
      POOL = %w[established independent-attested synthesis].freeze
      # what the claim ASSERTS, most first — the sample's grade rank
      GRADE_RANK = {"synthesis" => 0, "independent-attested" => 1, "established" => 2}.freeze

      def initialize(conn:)
        @conn = conn
      end

      # The sample: one row per chapter in position order, each with its
      # pool size, its sampled rows and their spans.
      def sample(quest_id:, rows: nil)
        grades = (rows || Kquest::Queries::ClaimGrade.new(conn: @conn).rows(quest_id: quest_id))
                   .to_h { |r| [r[:claim_id], r] }
        links = @conn[:chapter_claims].where(quest_id: quest_id)
                                      .select(:chapter_id, :claim_id, :cosine).to_a
        by_chapter = links.group_by { |l| l[:chapter_id] }
        # EXCL (§S2 row 10): the report is the view of the ACCEPTED skeleton.
        @conn[:chapters].where(quest_id: quest_id).exclude(state: "proposed")
              .order(:position).to_a.map do |ch|
          pool = (by_chapter[ch[:id]] || []).filter_map do |l|
            r = grades[l[:claim_id]]
            next unless r && POOL.include?(r[:grade])

            r.merge(cosine: l[:cosine]&.to_f, seed: Digest::MD5.hexdigest(quest_id.to_s + l[:claim_id].to_s))
          end
          picked = pool.sort_by { |r| rank(r) }.first(PER_CHAPTER)
          {id: ch[:id], position: ch[:position], title: ch[:title], state: ch[:state],
           warranted: pool.size, sampled: picked.size,
           rows: picked.map { |r| sample_row(quest_id, r) }}
        end
      end

      private

      # The frozen unusualness order (1)–(4).
      def rank(row)
        [row[:rivals].zero? ? 1 : 0, GRADE_RANK.fetch(row[:grade]), row[:channels],
         -(row[:cosine] || -1.0), row[:seed]]
      end

      def sample_row(quest_id, row)
        spans = spans(quest_id, row[:claim_id])
        row.slice(:claim_id, :quest_seq, :text, :grade, :terminal_type, :kind, :channels, :sources,
                  :leaf_channels, :own_channels, :rivals, :rival_set, :path_closed, :derived_arm,
                  :cosine)
            .merge(why: why(row), spans: spans.first(SPANS_CAP), spans_total: spans.size,
                   spans_more: [spans.size - SPANS_CAP, 0].max)
      end

      # The row's REASON, said on the row (the operator sees why it was
      # sampled; never a bare pick): contested — the rival count; else the
      # thin-warrant line — the grade on its channels.
      def why(row)
        return "contested — #{row[:rivals]} rival span#{row[:rivals] == 1 ? '' : 's'}" if row[:rivals].positive?

        "#{row[:grade]} on #{row[:channels]} channel#{row[:channels] == 1 ? '' : 's'}"
      end

      # The claim's warrant spans: its OWN supports evidence first (edge
      # position order), then its terminal leaves' (leaf quest_seq, then
      # edge position) — each with the byte coordinates the serve route
      # slices. `via` names whose anchor it is: "own" or the leaf's K-seq.
      def spans(quest_id, claim_id)
        @conn.fetch(<<~SQL, quest_id: quest_id, claim_id: claim_id).to_a
          WITH RECURSIVE walk (node_id, terminal_type) AS (
            SELECT d.parent_claim_id, p.terminal_type
            FROM claim_derivations d JOIN claims p ON p.id = d.parent_claim_id
            WHERE d.claim_id = :claim_id AND d.quest_id = :quest_id
            UNION
            SELECT d.parent_claim_id, p.terminal_type
            FROM walk w
            JOIN claim_derivations d ON d.claim_id = w.node_id AND d.quest_id = :quest_id
            JOIN claims p ON p.id = d.parent_claim_id
          ),
          leaves AS (
            SELECT w.node_id FROM walk w
            WHERE w.terminal_type IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM claim_derivations d2 WHERE d2.claim_id = w.node_id)
          )
          SELECT ee.evidence_id, ee.relation, left(e.reading, 220) AS reading,
                 e.source_id, s.urn AS source_urn, e.byte_start, e.byte_end,
                 e.snapshot_byte_count,
                 CASE WHEN ee.claim_id = :claim_id THEN 'own' ELSE 'K' || c.quest_seq END AS via,
                 CASE WHEN ee.claim_id = :claim_id THEN 0 ELSE 1 END AS own_first,
                 COALESCE(c.quest_seq, 0) AS leaf_seq, ee.position
          FROM evidence_edges ee
          JOIN evidence e ON e.id = ee.evidence_id
          JOIN sources s ON s.id = e.source_id
          LEFT JOIN claims c ON c.id = ee.claim_id
          WHERE ee.relation = 'supports' AND ee.quest_id = :quest_id
            AND (ee.claim_id = :claim_id OR ee.claim_id IN (SELECT node_id FROM leaves))
          ORDER BY own_first, leaf_seq, ee.position, ee.id
        SQL
      end
    end
  end
end
