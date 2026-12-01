# frozen_string_literal: true

module Kquest
  module Queries
    # I01 canonical query Q3 (L15 neighborhood read), transcribed from
    # design/I01-core-model/artifacts/canonical-queries.sql: a bounded-radius,
    # cycle-safe walk from one node over the undirected view of the graph —
    # derivations both directions, evidence edges both directions, frontier
    # entries, evidence → source. The neighbors tool's `types`/`direction`
    # parameters filter the lateral edge fan; the 50-alias cap (T-CAP) bounds
    # the listing.
    class Neighborhood
      # The schema's own enum (evidence_edges.relation; the derivation arm
      # is the derives_from member) — the relation filter's legal
      # vocabulary.
      LEGAL_RELATION_TYPES = %w[derives_from supports contradicts].freeze

      def initialize(conn:)
        @conn = conn
      end

      # Returns rows {node_kind, node_id, depth, preview} ordered by
      # (depth, node_kind, node_id), cycle-safe via the UNION dedup + depth
      # cap. direction ∈ both|in|out; types ⊆ derives_from|supports|contradicts.
      def hood(center_id, user_id:, quest_id:, radius: 2, direction: "both", types: nil)
        in_edges = direction != "out"
        out_edges = direction != "in"
        types ||= %w[derives_from supports contradicts]
        # validated against the schema's own enum before any interpolation —
        # and the guard extends to the EMPTY list (an empty filter is a
        # shape error, not "all"): terminal ArgumentError at this query
        # object (the dispatch-boundary class — unreachable through the
        # tool after the neighbors boundary refusal; the non-tool caller is
        # recorded as BACKLOG H16), never a built `IN ()` reaching Postgres
        # raw again.
        bad = types - LEGAL_RELATION_TYPES
        raise ArgumentError, "unknown edge type: #{bad.inspect}" if types.nil? || types.empty? || bad.any?
        evidence_types = types & %w[supports contradicts]
        derivations = types.include?("derives_from")
        params = {center_id: center_id, user_id: user_id, quest_id: quest_id,
                  radius: radius, in_edges: in_edges, out_edges: out_edges,
                  derivations: derivations, evidence_types: nil}
        @conn.fetch(<<~SQL, params).to_a
          WITH RECURSIVE hood (node_kind, node_id, depth) AS (
            SELECT 'claim', c.id, 0 FROM claims c
            WHERE c.id = :center_id AND c.user_id = :user_id AND c.quest_id = :quest_id
            UNION
            -- the WALKED node carries its OWN kind (e.next_kind — the
            -- parent's kind labeled every node before the I17 fix; judge
            -- Finding 7): routing still reads h.node_kind (what the parent
            -- IS), labeling reads next_kind (what the child IS).
            SELECT e.next_kind, e.next_id, h.depth + 1
            FROM hood h
            JOIN LATERAL (
              SELECT 'claim' AS next_kind, d.parent_claim_id AS next_id
              FROM claim_derivations d
              WHERE :derivations AND :out_edges AND h.node_kind = 'claim' AND d.claim_id = h.node_id
              UNION ALL
              SELECT 'claim', d.claim_id
              FROM claim_derivations d
              WHERE :derivations AND :in_edges AND h.node_kind = 'claim' AND d.parent_claim_id = h.node_id
              UNION ALL
              SELECT 'frontier', f.id
              FROM frontier_entries f
              WHERE h.node_kind = 'claim' AND f.claim_id = h.node_id
              UNION ALL
              SELECT 'source', ev.source_id
              FROM evidence ev
              WHERE h.node_kind = 'evidence' AND ev.id = h.node_id
              #{evidence_arms(evidence_types)}
            ) e ON true
            WHERE h.depth < :radius
          )
          SELECT DISTINCT ON (node_kind, node_id) node_kind, node_id, depth
          FROM hood
          ORDER BY node_kind, node_id, depth
        SQL
      end

      # The two evidence-edge arms (claim ← evidence, evidence → claim) are
      # built ONLY when an evidence relation is requested (BACKLOG H4): a
      # derive-only filter emits NO evidence_edges arm at all — before this
      # composer the builder `IN ()`'d on an empty relation list and
      # Postgres blew a raw PG::SyntaxError on the live
      # `types: ["derives_from"]` shape. Empty input renders "" (no arm).
      # The fragment rides at the interpolation site's own indent so the
      # rendered SQL reads exactly as the inlined arms did; the
      # derivation/frontier/source arms, the :in_edges/:out_edges/
      # :derivations params, the DISTINCT ON ordering, and the radius are
      # untouched (the arms sit after the source arm — UNION members are
      # unordered and DISTINCT ON re-sorts by depth).
      def evidence_arms(evidence_types)
        return "" if evidence_types.empty?

        etypes_sql = evidence_types.map { |t| "'#{t}'" }.join(", ")
        ["    UNION ALL",
         "    SELECT 'evidence', ee.evidence_id",
         "    FROM evidence_edges ee",
         "    WHERE :in_edges AND h.node_kind = 'claim' AND ee.claim_id = h.node_id",
         "      AND ee.relation IN (#{etypes_sql})",
         "    UNION ALL",
         "    SELECT 'claim', ee2.claim_id",
         "    FROM evidence_edges ee2",
         "    WHERE :out_edges AND h.node_kind = 'evidence' AND ee2.evidence_id = h.node_id",
         "      AND ee2.relation IN (#{etypes_sql})"].join("\n")
      end
    end
  end
end
