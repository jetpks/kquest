# frozen_string_literal: true

module Kquest
  module Tools
    # Ordered typed edge: `derives_from` claim→claim (position = max+1); a
    # wired claim carries no terminal — clear via claim_set (terminal: nil)
    # first. Evidence links to claims through node_add label=evidence, never
    # edge_add.
    #
    # The optional `kind` is the deriving claim's DERIVATION KIND (I20
    # corroborate, DR-25): restatement (exactly one parent — inherits, adds
    # nothing) | accumulation (two or more independent lines onto the claim)
    # | synthesis (a structure none of its parents asserts). A claim's
    # CURRENT kind is the kind on its existing derivation rows — one kind
    # per claim, so a re-declaration rewrites EVERY row (the audit trail is
    # the call); an omitted kind inherits it (restatement for a first
    # parent). The parent-count law is tool-time (a row CHECK cannot see a
    # claim's sibling rows): the kind refusals ride AFTER the duplicate-edge
    # refusal, inside the allocation lock, so N — the parent count after
    # this write — is read under the same funnel as the position, and a
    # duplicate re-issue keeps its frozen duplicate-edge refusal.
    class EdgeAdd < Base
      tool_name "edge_add"

      DERIVATION_KINDS = %w[restatement accumulation synthesis].freeze

      parameters do
        {"type" => "object",
         "properties" => {
           "from" => {"type" => "string"},
           "type" => {"type" => "string", "enum" => ["derives_from"]},
           "to" => {"type" => "string"},
           "kind" => {"type" => "string", "enum" => DERIVATION_KINDS}
         },
         "required" => %w[from to]}
      end

      def mutates? = true

      def execute(**args)
        from = find_node!(args[:from], tool: "edge_add", param: :from)

        # An evidence (E-id) or source target is the wrong-endpoint class: the
        # evidence-links-via-node_add recipe, not unknown-node.
        if args[:to].to_s.match?(/\AE\d+\z/) || args[:to].to_s.start_with?("kb:src:")
          refuse("edge_add", "wrong-endpoint", got: "got evidence")
        end

        to = find_node!(args[:to], tool: "edge_add", param: :to)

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

          rows = conn[:claim_derivations].where(claim_id: from[:id], quest_id: quest_id)
          # the claim's CURRENT kind: the kind on its existing rows (one kind
          # per claim); a claim without rows has none
          current_kind = rows.order(:position).first&.fetch(:kind)
          kind = derivation_kind!(args[:kind], current_kind: current_kind,
                                                    parent_count: rows.count + 1, from: from)

          # a re-declaration rewrites the claim's kind on every existing row
          rows.update(kind: kind, kind_set_by: "model") if current_kind && current_kind != kind

          position = (rows.max(:position) || 0) + 1
          conn[:claim_derivations].insert(
            user_id: user_id, quest_id: quest_id, claim_id: from[:id],
            parent_claim_id: to[:id], position: position, kind: kind, kind_set_by: "model"
          )
          suffix = kind == "restatement" ? "" : ", kind #{kind}"
          "#{claim_alias(from)} derives_from #{claim_alias(to)} (position #{position}#{suffix})"
        end
      end

      private

      # The call's derivation kind K (DR-25's parent-count law, tool-time):
      # a given kind outside the enum refuses; K is the call's kind, else the
      # claim's current kind, else restatement (a first parent). accumulation
      # and synthesis assert two or more parents — N == 1 refuses
      # lines-required; a restatement derives from exactly one — N >= 2
      # refuses restatement-one-parent. A nil kind is an omitted argument
      # (JSON null never reaches the enum refusal).
      def derivation_kind!(given, current_kind:, parent_count:, from:)
        unless given.nil? || DERIVATION_KINDS.include?(given)
          refuse("edge_add", "kind-unknown", got: given)
        end
        kind = given || current_kind || "restatement"
        if %w[accumulation synthesis].include?(kind) && parent_count == 1
          refuse("edge_add", "lines-required", from: claim_alias(from), kind: kind)
        end
        if kind == "restatement" && parent_count >= 2
          refuse("edge_add", "restatement-one-parent", from: claim_alias(from))
        end
        kind
      end
    end
  end
end
