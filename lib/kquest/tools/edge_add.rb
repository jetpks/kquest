# frozen_string_literal: true

module Kquest
  module Tools
    # Ordered typed edge: `derives_from` claim→claim (position = max+1); a
    # wired claim carries no terminal — clear via claim_set (terminal: nil)
    # first. Evidence links to claims through node_add label=evidence, never
    # edge_add.
    class EdgeAdd < Base
      tool_name "edge_add"

      parameters do
        {"type" => "object",
         "properties" => {
           "from" => {"type" => "string"},
           "type" => {"type" => "string", "enum" => ["derives_from"]},
           "to" => {"type" => "string"}
         },
         "required" => %w[from to]}
      end

      def mutates? = true

      def execute(**args)
        from = find_claim(args[:from].to_s)
        refuse("edge_add", "unknown-node", id: args[:from].to_s) unless from

        # An evidence (E-id) or source target is the wrong-endpoint class: the
        # evidence-links-via-node_add recipe, not unknown-node.
        if args[:to].to_s.match?(/\AE\d+\z/) || args[:to].to_s.start_with?("kb:src:")
          refuse("edge_add", "wrong-endpoint", got: "got evidence")
        end

        to = find_claim(args[:to].to_s)
        refuse("edge_add", "unknown-node", id: args[:to].to_s) unless to

        refuse("edge_add", "self-derivation",
               alias: claim_alias(from)) if from[:id] == to[:id]

        # The dual-arm law, the edge_add half (the mirror of claim_set's
        # write-time refusal): a derives_from edge onto a terminal-bearing
        # claim wrote silently through the 2026-11-29 shakedown and only the
        # phase boundary's three-zeros sweep refused it — stop-loud, a whole
        # phase's momentum lost. Refuse at write time, teaching the clear
        # path (claim_set terminal: nil).
        refuse("edge_add", "dual-arm", from: claim_alias(from)) if from[:terminal_type]

        # The dup-edge recheck + the position allocation ride the per-quest
        # ALLOCATION lock: two concurrent edge_adds onto the SAME claim raced
        # the max+1 (the loser blows uq_claim_derivations_positions raw —
        # the harness rescue arms own only CHECK violations), and the
        # check-then-insert dup guard raced the same way.
        with_quest_allocation_lock do
          if conn[:claim_derivations].where(claim_id: from[:id], parent_claim_id: to[:id],
                                            quest_id: quest_id).first
            refuse("edge_add", "duplicate-edge",
                   from: claim_alias(from), to: claim_alias(to))
          end

          position = (conn[:claim_derivations].where(claim_id: from[:id]).max(:position) || 0) + 1
          conn[:claim_derivations].insert(
            user_id: user_id, quest_id: quest_id, claim_id: from[:id],
            parent_claim_id: to[:id], position: position
          )
          "#{claim_alias(from)} derives_from #{claim_alias(to)} (position #{position})"
        end
      end
    end
  end
end
