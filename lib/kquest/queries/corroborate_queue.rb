# frozen_string_literal: true

module Kquest
  module Queries
    # THE DEPTH QUEUE (quest restructure stage 2, I20 `corroborate`; the
    # stage-2 plan notes/plan-20261202T082938Z-quest-restructure-stage2.md
    # ENTRY 3; I01 DR-25) — the depth question "what independent LINES
    # support P?".
    #
    # ONE reader of the queue's size: the guard variable
    # `v_corroborate_queue` (PhaseRunner::GuardValues) and the
    # `corroborate` prompt's SETTLE QUEUE + CORROBORATE LINES listings both
    # read it here — never re-derived. The size is the SETTLE side (read
    # through Kquest::Queries::SettleQueue, the ONE reader of that side —
    # never re-derived here) plus the DISTINCT count of owed LINES.
    #
    # An owed LINE is a claim that is ALL of:
    #   (1) linked under an ACTIVE chapter (`chapter_claims` ×
    #       `chapters.state = 'active'` — the SettleQueue convention: owed
    #       once, listed under each chapter);
    #   (2) closed by derivation: `v_path_status.path_closed` (the stage-1
    #       view — read, never re-typed);
    #   (3) of kind `accumulation` or `synthesis` (`claim_derivations.kind`
    #       — every row of a claim carries the claim's kind). A
    #       `restatement` is NEVER owed: it inherits its one parent's lines,
    #       whatever they are (K130 — a dependent link can only attenuate);
    #   (4) the SOURCES reached by its TERMINAL leaves through `supports`
    #       edges span FEWER THAN 2 CHANNELS.
    #
    # A CHANNEL is the independence-aware count (K60: N derivative copies
    # carry the weight of one witness, never N; K164: the typed per-source
    # independence field is counted STRUCTURALLY, never trusted to emerge).
    # A terminal leaf is a node of the derivation walk (root → parents,
    # transitively — the v_path_status walk shape) carrying a terminal type
    # and no further derivations; its sources are the distinct
    # `evidence.source_id` over `supports` edges on that leaf. Two sources
    # are ONE channel when connected through `sources.independence_of` in
    # EITHER direction — a `derives-from` or `same-sphere` member collapses
    # into the channel of what it references, and a cycle is one channel
    # (the reach walk is UNION, never UNION ALL). Undeclared (`unknown`)
    # sources stand apart: independence is never assumed, and never
    # collapsed. K140: lines, not links — a closed derivation whose leaves
    # reach NO source has zero channels → owed.
    class CorroborateQueue
      def initialize(conn:)
        @conn = conn
      end

      # The guard's number: the settle queue's count (needs + distinct open
      # claims) + the DISTINCT owed-lines count.
      def count(quest_id:)
        settle_queue.count(quest_id: quest_id) + distinct_lines(quest_id)
      end

      # The prompt's listing: each side capped at `cap:` rows with the honest
      # overflow counts — never silent truncation. The settle side is the
      # SettleQueue's own listing passed through; `lines_count` is the
      # DISTINCT owed lines behind the per-chapter `lines` rows.
      def list(quest_id:, cap:)
        settle = settle_queue.list(quest_id: quest_id, cap: cap)
        lines = lines(quest_id: quest_id)
        lines_count = distinct_lines(quest_id, rows: lines)
        {count: settle.fetch(:count) + lines_count,
         needs: settle.fetch(:needs), needs_more: settle.fetch(:needs_more),
         claims: settle.fetch(:claims), claims_more: settle.fetch(:claims_more),
         lines: lines.first(cap), lines_count: lines_count,
         lines_more: [lines.size - cap, 0].max}
      end

      # The owed lines: {claim_id, quest_seq, text, kind, channels, position,
      # title} in quest_seq, then chapter position, order — one row per
      # (claim, active chapter) link.
      def lines(quest_id:)
        @conn.fetch(<<~SQL, quest_id: quest_id).to_a
          WITH RECURSIVE walk (root_id, node_id, terminal_type) AS (
            -- the v_path_status walk shape (UNION — cycle-safe)
            SELECT c.id, d.parent_claim_id, p.terminal_type
            FROM claims c
            JOIN claim_derivations d ON d.claim_id = c.id
            JOIN claims p ON p.id = d.parent_claim_id
            WHERE c.quest_id = :quest_id
            UNION
            SELECT w.root_id, d.parent_claim_id, p.terminal_type
            FROM walk w
            JOIN claim_derivations d ON d.claim_id = w.node_id
            JOIN claims p ON p.id = d.parent_claim_id
          ),
          terminal_leaves AS (
            SELECT w.root_id, w.node_id
            FROM walk w
            WHERE w.terminal_type IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM claim_derivations d2 WHERE d2.claim_id = w.node_id)
          ),
          leaf_sources AS (
            SELECT DISTINCT tl.root_id, e.source_id
            FROM terminal_leaves tl
            JOIN evidence_edges ee ON ee.claim_id = tl.node_id AND ee.relation = 'supports'
            JOIN evidence e ON e.id = ee.evidence_id
          ),
          link (a, b) AS (
            -- undirected: both directions of every declared reference
            SELECT independence_of, id FROM sources WHERE independence_of IS NOT NULL
            UNION
            SELECT id, independence_of FROM sources WHERE independence_of IS NOT NULL
          ),
          reach (source_id, member) AS (
            SELECT DISTINCT source_id, source_id FROM leaf_sources
            UNION
            SELECT r.source_id, l.b FROM reach r JOIN link l ON l.a = r.member
          ),
          channel AS (
            -- one id per connected component (no min(uuid) in PG)
            SELECT source_id, min(member::text) AS channel_id
            FROM reach GROUP BY source_id
          ),
          per_root AS (
            SELECT ls.root_id, count(DISTINCT c.channel_id) AS channels
            FROM leaf_sources ls JOIN channel c ON c.source_id = ls.source_id
            GROUP BY ls.root_id
          )
          SELECT l.claim_id, c.quest_seq,
                 left(btrim(c.text), 220) AS text,
                 k.kind,
                 COALESCE(pr.channels, 0) AS channels,
                 ch.position, ch.title
          FROM chapter_claims l
          JOIN chapters ch ON ch.id = l.chapter_id AND ch.state = 'active'
          JOIN claims c ON c.id = l.claim_id
          JOIN v_path_status ps ON ps.claim_id = c.id AND ps.path_closed
          JOIN (SELECT claim_id, min(kind) AS kind FROM claim_derivations
                WHERE quest_id = :quest_id GROUP BY claim_id) k
            ON k.claim_id = c.id AND k.kind IN ('accumulation', 'synthesis')
          LEFT JOIN per_root pr ON pr.root_id = c.id
          WHERE l.quest_id = :quest_id
            AND COALESCE(pr.channels, 0) < 2
          ORDER BY c.quest_seq, ch.position
        SQL
      end

      private

      def settle_queue
        @settle_queue ||= Kquest::Queries::SettleQueue.new(conn: @conn)
      end

      # The DISTINCT owed lines (a claim under two active chapters is owed
      # once — the SettleQueue convention).
      def distinct_lines(quest_id, rows: nil)
        (rows || lines(quest_id: quest_id)).map { |r| r.fetch(:claim_id) }.uniq.size
      end
    end
  end
end
