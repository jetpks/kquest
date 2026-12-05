# frozen_string_literal: true

module Kquest
  module Tools
    # Pose a claim on the scored work queue (I05 §2 / L4): need (NAMES the
    # underlying study — authors, year, venue), uncertainty and relevance
    # 1–5. The queue is computed-order (uncertainty × relevance desc) — never
    # re-add what is already open (uq_frontier_open_per_claim). The insert is
    # CONFLICT-IDEMPOTENT (I09): bare `ON CONFLICT DO NOTHING` — the one legal
    # single-clause shape, both arbiters being dedup semantics (uq_frontier_need,
    # ANY state; the partial uq_frontier_open_per_claim; the table's remaining
    # uniques are id-based). The two open-state pre-checks render first under
    # any serial order; the conflict path is the insurance: a CLOSED need
    # re-posed passes the open-only pre-checks and lands on uq_frontier_need
    # (a raw blow before I09, reachable single-threaded) — the loser triages
    # by re-read (an open entry for the same claim → frontier-re-add; else
    # the any-state need row → duplicate-need) and refuses in-band.
    #
    # `chapter_position=` (optional; I05 DR-16) is pose-and-file in ONE call:
    # the hinge question is opened ALREADY FILED beside the chapter whose
    # answer hinges on it — the same three columns `frontier_file` writes
    # (chapter_id, chapter_set_by "model", chapter_reason), the chapter
    # resolved and validated BEFORE the write in the `frontier_file` order
    # (unknown-chapter, then chapter-retired). FILING IS THE PROMOTION from
    # map to queue: the unfiled are the map; a filed question is owed by its
    # chapter's next settle round (SettleQueue's needs side IS the filed
    # set). `reason=` (optional) is the filing's audit trail; omitted, the
    # provenance sentence names the pose. Omitted `chapter_position=`, the
    # row is UNFILED exactly as before — the re-add / duplicate-need laws
    # are untouched.
    class FrontierAdd < Base
      tool_name "frontier_add"

      parameters do
        {"type" => "object",
         "properties" => {
           "claim" => {"type" => "string"},
           "need" => {"type" => "string"},
           "uncertainty" => {"type" => "integer", "minimum" => 1, "maximum" => 5},
           "relevance" => {"type" => "integer", "minimum" => 1, "maximum" => 5},
           "chapter_position" => {"type" => "integer", "minimum" => 1},
           "reason" => {"type" => "string"}
         },
         "required" => %w[claim need uncertainty relevance]}
      end

      def mutates? = true

      def execute(**args)
        claim = find_node!(args[:claim], tool: "frontier_add", param: :claim)

        u = args[:uncertainty]
        r = args[:relevance]
        unless u.is_a?(Integer) && r.is_a?(Integer) && u.between?(1, 5) && r.between?(1, 5)
          refuse("frontier_add", "score-range")
        end

        # The chapter is the structural referent: resolved BEFORE the write
        # (and before the open-state pre-checks), the `frontier_file` order.
        chapter = resolve_chapter!(args)

        if conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                         state: "open").first
          refuse("frontier_add", "frontier-re-add", alias: claim_alias(claim))
        end

        need = args[:need].to_s
        if conn[:frontier_entries].where(quest_id: quest_id, need: need, state: "open").first
          existing = conn[:frontier_entries].where(quest_id: quest_id, need: need, state: "open").first
          existing_claim = conn[:claims].where(id: existing.fetch(:claim_id)).first
          refuse("frontier_add", "duplicate-need",
                 located: "\"#{need}\" on #{claim_alias(existing_claim)}")
        end

        filing = if chapter
                   reason = args[:reason].to_s.strip
                   {chapter_id: chapter[:id], chapter_set_by: "model",
                    chapter_reason: reason.empty? ? "posed beside chapter #{chapter.fetch(:position)}" : reason}
                 else
                   {}
                 end
        id = conn[:frontier_entries].insert_conflict(do_nothing: true).insert(
          user_id: user_id, quest_id: quest_id, claim_id: claim[:id], need: need,
          uncertainty: u, relevance: r, state: "open", spawned_by_phase_id: phase_id, **filing
        )
        # The conflict triage (the pre-checks missed — a racing sibling, or
        # the closed-need re-pose the open-only pre-checks cannot see):
        # (a) an OPEN entry for the same claim → frontier-re-add;
        # (b) else the ANY-state entry with the same need → duplicate-need
        # (the survivor's claim supplies the located alias).
        if id.nil?
          if conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                           state: "open").first
            refuse("frontier_add", "frontier-re-add", alias: claim_alias(claim))
          end
          existing = conn[:frontier_entries].where(quest_id: quest_id, need: need).first
          existing_claim = conn[:claims].where(id: existing.fetch(:claim_id)).first
          refuse("frontier_add", "duplicate-need",
                 located: "\"#{need}\" on #{claim_alias(existing_claim)}")
        end
        entry = conn[:frontier_entries].where(id: id).first
        filed = chapter ? " — filed beside chapter #{chapter.fetch(:position)} " \
                          "(\"#{chapter.fetch(:title)}\") (chapter_set_by=model)" : ""
        "frontier entry opened: #{claim_alias(claim)} uncertainty=#{entry[:uncertainty]} " \
          "relevance=#{entry[:relevance]} mass=#{entry[:uncertainty] * entry[:relevance]}#{filed}"
      end

      private

      # The chapter `chapter_position=` names — nil when the parameter is
      # omitted; resolved in the `frontier_file` order (I01 DR-28): the
      # chapter is the structural referent, and when it is missing or
      # retired that is the first thing wrong. A second site of the
      # `frontier_file` resolution (the ONE-helper extraction is the third
      # site's — claim_add, the next entry — never a third copy).
      def resolve_chapter!(args)
        return nil unless args.key?(:chapter_position)

        position = Integer(args[:chapter_position].to_s, 10) rescue nil
        chapter = position && conn[:chapters].where(quest_id: quest_id, position: position).first
        unless chapter
          refuse("frontier_add", "unknown-chapter", chapter: args[:chapter_position].to_s)
        end

        if chapter.fetch(:state) != "active"
          refuse("frontier_add", "chapter-retired", position: chapter.fetch(:position),
                 title: chapter.fetch(:title), state: chapter.fetch(:state))
        end
        chapter
      end
    end
  end
end
