# frozen_string_literal: true

module Kquest
  module Queries
    # THE DERIVED QUEUE (quest restructure stage 2, I19 `settle`; parent plan
    # §1 — the frontier is the MAP, the queue is DERIVED from the skeleton).
    #
    # ONE reader of the queue's two counts: the guard variable
    # `v_settle_queue` (PhaseRunner::GuardValues) and the `settle` prompt's
    # SETTLE QUEUE listing both read it here — never re-derived:
    #
    #   needs  — open frontier questions FILED BESIDE a chapter
    #            (`frontier_entries.chapter_id IS NOT NULL`), mass order
    #            (the v_frontier_open order — the drain listing's order).
    #   claims — claims linked under ACTIVE chapters that neither TERMINATE
    #            (`has_terminal`) nor CLOSE by derivation (`path_closed`) —
    #            `chapter_claims` × `v_path_status` (the ChapterMap rollup's
    #            own predicate), quest_seq order.
    #
    # A claim linked under two active chapters is OWED once (the count is the
    # distinct claims) and LISTED under each (its role is question-relative —
    # the map's convention). A chapter that is further_work or retired owes
    # nothing: its question is not being asked. (ChapterMap's per-chapter
    # `open` rollup counts every chapter state — the map SHOWS what is open,
    # the queue OWES; the difference is visible on the map by design.)
    class SettleQueue
      def initialize(conn:)
        @conn = conn
      end

      # The guard's number: the needs count + the DISTINCT open-claims count
      # (the truth fixture: 22 + 0; a fresh quest: 0).
      def count(quest_id:)
        needs(quest_id).size + open_claims(quest_id).map { |r| r.fetch(:claim_id) }.uniq.size
      end

      # The prompt's listing: each side capped at `cap:` rows with the honest
      # overflow counts — never silent truncation.
      def list(quest_id:, cap:)
        needs = needs(quest_id)
        claims = open_claims(quest_id)
        {count: needs.size + claims.map { |r| r.fetch(:claim_id) }.uniq.size,
         needs: needs.first(cap), needs_more: [needs.size - cap, 0].max,
         claims: claims.first(cap), claims_more: [claims.size - cap, 0].max}
      end

      # The MAP (I05 DR-16): the SAME view filtered the other way — the
      # open questions NOT filed beside any chapter (`chapter_id IS NULL`).
      # The complement of `needs` under ONE reader (this object): filed ∪
      # unfiled is the whole open frontier and the two never overlap. The
      # unfiled are NOT owed — `count` never reads this side; a question
      # becomes owed when it is filed. The `settle` prompt's MAP line reads
      # it here, capped with the honest overflow like `list`.
      def unfiled(quest_id:, cap:)
        f = Sequel[:frontier_entries]
        entries = @conn[:v_frontier_open]
                         .where(Sequel[:v_frontier_open][:quest_id] => quest_id)
                         .join(:frontier_entries, id: :entry_id)
                         .where { f[:chapter_id] =~ nil }
                         .select(Sequel[:v_frontier_open][:claim_seq], Sequel[:v_frontier_open][:need],
                                 Sequel[:v_frontier_open][:uncertainty],
                                 Sequel[:v_frontier_open][:relevance], Sequel[:v_frontier_open][:mass])
                         .order(Sequel.desc(:mass), Sequel[:v_frontier_open][:entry_id])
                         .to_a
        {count: entries.size, entries: entries.first(cap),
         more: [entries.size - cap, 0].max}
      end

      private

      def needs(quest_id)
        f = Sequel[:frontier_entries]
        @conn[:v_frontier_open]
            .where(Sequel[:v_frontier_open][:quest_id] => quest_id)
            .join(:frontier_entries, id: :entry_id)
            .where { f[:chapter_id] !~ nil }
            .join(:chapters, id: f[:chapter_id])
            .select(Sequel[:v_frontier_open][:claim_seq], Sequel[:v_frontier_open][:need],
                    Sequel[:chapters][:position], Sequel[:chapters][:title])
            .order(Sequel.desc(:mass), Sequel[:v_frontier_open][:entry_id])
            .to_a
      end

      def open_claims(quest_id)
        l = Sequel[:chapter_claims]
        @conn[:chapter_claims]
            .where(l[:quest_id] => quest_id)
            .join(:chapters, id: l[:chapter_id])
            .where(Sequel[:chapters][:state] => "active")
            .join(:claims, id: l[:claim_id])
            .join(:v_path_status, Sequel[:v_path_status][:claim_id] => l[:claim_id])
            .where(Sequel.lit("NOT v_path_status.has_terminal AND NOT v_path_status.path_closed"))
            .select(l[:claim_id], Sequel[:claims][:quest_seq],
                    Sequel.lit("left(btrim(claims.text), 220) AS text"),
                    Sequel[:chapters][:position], Sequel[:chapters][:title])
            .order(Sequel[:claims][:quest_seq], Sequel[:chapters][:position])
            .to_a
      end
    end
  end
end
