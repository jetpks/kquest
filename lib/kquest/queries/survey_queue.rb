# frozen_string_literal: true

module Kquest
  module Queries
    # THE LIBRARY QUEUE (quest restructure stage 2, I21 `explore-survey`;
    # parent plan §3 — library mode is honest; stage-2 note §7 ruling (f),
    # the "unexplored" predicate).
    #
    # ONE reader of the map's NEVER-WORKED entries: the guard variable
    # `v_survey_queue` (PhaseRunner::GuardValues) and the `survey` prompt's
    # SURVEY QUEUE listing both read it here — never re-derived — and the
    # breadth queue (ExploreQueue) is this same predicate bounded to the
    # entries filed beside a chapter (the one definition of "untouched").
    #
    #   UNTOUCHED — an OPEN need no session ever WORKED since it was posed
    #   (ruling (f), frozen here):
    #     • no tool call of a WRITE tool names the need's claim (by its
    #       K-alias `K<quest_seq>` or its urn, in ANY argument slot) —
    #     • in a session of a LATER phase than the one that posed it
    #       (`sessions.phase_id <> frontier_entries.spawned_by_phase_id` —
    #       the posing round's own calls are its by-product, not work on
    #       the question), AND
    #     • landed at or after the pose (`tool_calls.created_at >=
    #       frontier_entries.opened_at` — a close of the claim's EARLIER
    #       entry, before this one was re-posed, is not work on this one).
    #   A refused call counts (an attempt to close or anchor IS work on the
    #   question's subject); a READ (node_get / neighbors / paths) does not
    #   (looking something up is not working it); a file-beside-chapter
    #   (frontier_file — the reader's hinge judgment) does not (filing is a
    #   map edit, never work — else every filed question would leave this
    #   queue the moment it was filed). Every write on a claim or its
    #   question is tool-mediated (the harness audit row, I05 DR-10), so
    #   the audit trail is the one source of truth.
    #
    # ORDER: production order — the spawning phase's created_at, then the
    # entry's opened_at (K113: the archive's warrant is the production
    # order and co-occurrence with siblings; `spawned_by_phase_id` preserves
    # it). Every chapter state counts: the library question is asked of the
    # whole map, never of the chapter's question (SettleQueue's bound).
    class SurveyQueue
      # The tools whose call NAMES a claim and writes on it or on its
      # question (I05 `mutates?` on the claim-addressing tools; frontier_file
      # is deliberately absent — a map edit is not work).
      UNTOUCHED_TOOLS = %w[claim_set edge_add frontier_close evidence_add frontier_add].freeze

      UNTOUCHED_SQL = <<~SQL.freeze
        NOT EXISTS (
          SELECT 1 FROM tool_calls tc
          JOIN sessions s ON s.id = tc.session_id
          WHERE tc.quest_id = frontier_entries.quest_id
            AND tc.tool IN ?
            AND s.phase_id <> frontier_entries.spawned_by_phase_id
            AND tc.created_at >= frontier_entries.opened_at
            AND EXISTS (SELECT 1 FROM jsonb_each_text(tc.args) kv
                        WHERE kv.value IN ('K' || claims.quest_seq, claims.urn)))
      SQL

      def initialize(conn:)
        @conn = conn
      end

      # The shared scope: the quest's OPEN ∧ UNTOUCHED entries in
      # production order (the one definition — ExploreQueue bounds it).
      def entries(quest_id:)
        f = Sequel[:frontier_entries]
        @conn[:frontier_entries]
          .where(f[:quest_id] => quest_id, f[:state] => "open")
          .join(:claims, id: f[:claim_id])
          .join(:phases, id: f[:spawned_by_phase_id])
          .where(Sequel.lit(UNTOUCHED_SQL, UNTOUCHED_TOOLS))
          .select(f[:id], f[:claim_id], f[:need], Sequel[:claims][:quest_seq].as(:claim_seq),
                  f[:opened_at], f[:chapter_id])
          .order(Sequel[:phases][:created_at], f[:opened_at], f[:id])
      end

      # The guard's number.
      def count(quest_id:)
        entries(quest_id:).count
      end

      # The prompt's listing: capped at `cap:` rows with the honest overflow
      # count — never silent truncation.
      def list(quest_id:, cap:)
        rows = entries(quest_id:).to_a
        {count: rows.size, entries: rows.first(cap), more: [rows.size - cap, 0].max}
      end
    end
  end
end
