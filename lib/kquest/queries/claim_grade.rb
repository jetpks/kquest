# frozen_string_literal: true

require "json"
require_relative "chapter_coverage"

module Kquest
  module Queries
    # THE GRADE (quest restructure stage 2, I22 `report-view`; the parent
    # plan's §9 — the report is a VIEW computed from the graph at any
    # instant). ONE reader of every claim's grade in a quest: the Reports
    # page's view (the rollup + the surprise sample) and the Frontier page's
    # per-chapter grade counts both read it here — never re-derived. Nothing
    # is stored: the grade is a pure function of the graph at the instant of
    # the read (K268 — the view grades per claim, never a story's
    # plausibility; K302/K314 — every gate is checked at the item).
    #
    # The row carries the four inputs the parent plan names — the terminal
    # type, the path status (`v_path_status`, the stage-1 view — read,
    # never re-typed), the derivation kind (`claim_derivations.kind`, I20)
    # and the independence-aware channel count — plus the GRADE:
    #
    #   residual             terminal_type = 'residual-uncertainty' —
    #                        recorded, not solved (the truth quest's own
    #                        terminal; K225/K247/K253).
    #   open                 NOT has_terminal AND NOT path_closed (the
    #                        SettleQueue's claims side — the queue's claims
    #                        side, exactly), OR a closure that reaches NO
    #                        source (a terminal with no anchor; a derivation
    #                        whose leaves reach none — K140: a closed
    #                        derivation whose leaves reach no source has zero
    #                        channels). Closed in form, unwarranted in fact.
    #   circular             ≥ 2 sources, ONE channel — the witnesses
    #                        collapse into one through a declared
    #                        `derives-from` / `same-sphere` reference
    #                        ([truth-report §4.8] item 3: circular — collapse to one).
    #   established          a TERMINAL claim with ONE channel — its own
    #                        anchor closes it; the claim is read as a REPORT
    #                        of what the anchor says, correct as it stands
    #                        (the stage-1 vocabulary's `terminal`). Whether a
    #                        terminal is a report or a single-witness fact is
    #                        the use-class question (parent §14 — deferred);
    #                        the row carries `terminal_type` so the reader
    #                        sees it.
    #   single-source        a DERIVED (path-closed) claim with ONE channel —
    #                        closed · one witness: withhold ([truth-report
    #                        §4.8] item 3; K12 — "judgment is withheld").
    #   synthesis            path-closed, kind `synthesis`, ≥ 2 channels —
    #                        coherence-warranted: comparative only (K106 —
    #                        coherence is "not an absolute but a dependent
    #                        quality"). The rival set is named where non-
    #                        `supports` edges exist (the row's `rivals`).
    #   independent-attested ≥ 2 channels — the burden shifts to the denier
    #                        ([truth-report §4.8] item 3; K12 — multiple
    #                        attestation "places the burden of proof upon
    #                        those who would argue against the authenticity").
    #
    # A CHANNEL is the independence-aware count (I20's convention, reused
    # verbatim): a `derives-from` / `same-sphere` member collapses into the
    # channel of what it references, in EITHER direction, a cycle is one
    # channel, and an undeclared (`unknown`) source stands apart —
    # independence is never assumed, and never collapsed (K60: N derivative
    # copies carry the weight of one witness, never N).
    #
    # D18 — WHOSE sources are counted (the I20 judge's question, ruled here
    # for the view): a TERMINAL claim's warrant is its OWN `supports`
    # sources; a DERIVED claim's warrant is its terminal leaves' `supports`
    # sources (the v_path_status walk shape — the CorroborateQueue's count)
    # UNION the root's OWN direct `supports` sources. A root's own anchor is
    # a LINE onto the same probandum (K140 — "the mass-of-evidence model
    # multiplies LINES onto the same probandum"; K272 — validation "SHOULD
    # THEREFORE BE BASED ON ALL THE DATA AVAILABLE"); a root's anchor that
    # re-reaches a leaf's source is the SAME witness and collapses (K60).
    # Measured read-only on the live fixtures (2026-12-03): every derived
    # root on both quests carries direct `supports` edges, and the root's
    # own sources are mostly sources the leaves do NOT reach — the leaf-only
    # count under-reads them. The row reports all three counts (`channels`,
    # `leaf_channels`, `own_channels`) so the difference from the depth
    # queue (which keeps I20's leaf-only walk — out of this entry's bounds)
    # is visible, never hidden.
    class ClaimGrade
      GRADES = %w[established independent-attested single-source circular synthesis residual open].freeze
      EMPTY = GRADES.to_h { |g| [g, 0] }.freeze

      def initialize(conn:)
        @conn = conn
      end

      # Every claim of the quest, quest_seq order — the row shape above.
      def rows(quest_id:)
        @conn.fetch(<<~SQL, quest_id: quest_id).to_a.map { |r| grade_row(r) }
          WITH RECURSIVE walk (root_id, node_id, terminal_type) AS (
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
            SELECT w.root_id, w.node_id, w.terminal_type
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
          own_sources AS (
            SELECT DISTINCT c.id, e.source_id
            FROM claims c
            JOIN evidence_edges ee ON ee.claim_id = c.id AND ee.relation = 'supports'
            JOIN evidence e ON e.id = ee.evidence_id
            WHERE c.quest_id = :quest_id
          ),
          warrant_sources AS (
            SELECT id AS claim_id, source_id FROM own_sources
            UNION
            SELECT root_id, source_id FROM leaf_sources
          ),
          link (a, b) AS (
            SELECT independence_of, id FROM sources WHERE independence_of IS NOT NULL
            UNION
            SELECT id, independence_of FROM sources WHERE independence_of IS NOT NULL
          ),
          reach (source_id, member) AS (
            SELECT DISTINCT source_id, source_id FROM warrant_sources
            UNION
            SELECT r.source_id, l.b FROM reach r JOIN link l ON l.a = r.member
          ),
          channel AS (
            SELECT source_id, min(member::text) AS channel_id FROM reach GROUP BY source_id
          ),
          per_claim AS (
            SELECT ws.claim_id, count(DISTINCT ws.source_id) AS sources,
                   count(DISTINCT c.channel_id) AS channels
            FROM warrant_sources ws JOIN channel c ON c.source_id = ws.source_id
            GROUP BY ws.claim_id
          ),
          leaf_channels AS (
            SELECT ls.root_id AS claim_id, count(DISTINCT c.channel_id) AS leaf_channels
            FROM leaf_sources ls JOIN channel c ON c.source_id = ls.source_id
            GROUP BY ls.root_id
          ),
          own_channels AS (
            SELECT os.id AS claim_id, count(DISTINCT c.channel_id) AS own_channels
            FROM own_sources os JOIN channel c ON c.source_id = os.source_id
            GROUP BY os.id
          ),
          kind AS (
            SELECT claim_id, min(kind) AS kind FROM claim_derivations
            WHERE quest_id = :quest_id GROUP BY claim_id
          ),
          residual_leaves AS (
            SELECT root_id, count(*) AS residual_leaves FROM terminal_leaves
            WHERE terminal_type = 'residual-uncertainty' GROUP BY root_id
          ),
          rivals AS (
            SELECT ee.claim_id, count(*) AS rivals,
                   json_agg(json_build_object(
                     'relation', ee.relation, 'evidence_id', ee.evidence_id,
                     'reading', left(e.reading, 220), 'source_id', e.source_id,
                     'byte_start', e.byte_start, 'byte_end', e.byte_end
                   ) ORDER BY ee.relation, ee.position, ee.id) AS rival_set
            FROM evidence_edges ee JOIN evidence e ON e.id = ee.evidence_id
            WHERE ee.quest_id = :quest_id AND ee.relation <> 'supports'
            GROUP BY ee.claim_id
          )
          SELECT c.id AS claim_id, c.quest_seq, left(btrim(c.text), 220) AS text,
                 c.terminal_type,
                 ps.has_terminal, ps.path_closed, ps.derived_arm, ps.cyclic,
                 ps.leaf_count, ps.terminal_leaf_count, ps.dangling_count, ps.pending_count,
                 k.kind,
                 COALESCE(pc.sources, 0) AS sources, COALESCE(pc.channels, 0) AS channels,
                 COALESCE(lc.leaf_channels, 0) AS leaf_channels,
                 COALESCE(oc.own_channels, 0) AS own_channels,
                 COALESCE(rl.residual_leaves, 0) AS residual_leaves,
                 COALESCE(rv.rivals, 0) AS rivals,
                 COALESCE(rv.rival_set::text, '[]') AS rival_set
          FROM claims c
          JOIN v_path_status ps ON ps.claim_id = c.id
          LEFT JOIN kind k ON k.claim_id = c.id
          LEFT JOIN per_claim pc ON pc.claim_id = c.id
          LEFT JOIN leaf_channels lc ON lc.claim_id = c.id
          LEFT JOIN own_channels oc ON oc.claim_id = c.id
          LEFT JOIN residual_leaves rl ON rl.root_id = c.id
          LEFT JOIN rivals rv ON rv.claim_id = c.id
          WHERE c.quest_id = :quest_id
          ORDER BY c.quest_seq
        SQL
      end

      # The grade of ONE row — a pure function of the row's fields (the
      # frozen decision order; first match wins). Public: the tests drive
      # every branch from the field side.
      def grade_for(row)
        return "residual" if row[:terminal_type] == "residual-uncertainty"
        return "open" if (!row[:has_terminal] && !row[:path_closed]) || row[:channels].zero?
        return "circular" if row[:sources] >= 2 && row[:channels] == 1
        return "established" if row[:has_terminal] && row[:channels] == 1
        return "single-source" if row[:channels] == 1
        return "synthesis" if row[:derived_arm] && row[:kind] == "synthesis"
        "independent-attested"
      end

      # The quest-wide distribution: every claim of the quest, by grade.
      def distribution(quest_id:, rows: nil)
      counts(rows || rows(quest_id: quest_id))
      end

      # The per-chapter grade counts over the EFFECTIVE association
      # (`chapter_claims ∪ built_for` — the ONE reader,
      # ChapterCoverage#effective_links; I01 DR-30) — every chapter state, a
      # claim linked to two chapters counting once in each (the ChapterMap
      # rollup's own convention: the map SHOWS, the queue OWES). A claim minted
      # for a chapter counts under it while it is unlinked (the skeleton has a
      # shape during the build). A chapter with no claims is honest about it
      # (zeros).
      def by_chapter(quest_id:, rows: nil)
        links = Kquest::Queries::ChapterCoverage.new(conn: @conn)
                                              .effective_links(quest_id: quest_id)
                                              .map { |l| {chapter_id: l[:chapter_id], claim_id: l[:claim_id]} }
        grades = (rows || self.rows(quest_id: quest_id)).to_h { |r| [r[:claim_id], r[:grade]] }
        tally = Hash.new { |h, k| h[k] = EMPTY.dup }
        links.each { |l| tally[l[:chapter_id]][grades.fetch(l[:claim_id])] += 1 }
        tally
      end

      private

      # The rival set rides the query as TEXT and is parsed here (the
      # ReportShow precedent — the json→ruby typing varies by extension load
      # order across connections, the text form is the honest constant).
      def grade_row(row)
        row[:rival_set] = JSON.parse(row[:rival_set].to_s, symbolize_names: true)
        row[:grade] = grade_for(row)
        row
      end

      def counts(rows)
        tally = EMPTY.dup
        rows.each { |r| tally[r[:grade]] += 1 }
        tally
      end
    end
  end
end
