# frozen_string_literal: true

module Kquest
  module Tools
    # Ordered typed edge: `derives_from` claim→claim (position = max+1); a
    # wired claim carries no terminal — clear via claim_set (terminal: nil)
    # first. Evidence links to claims through node_add label=evidence, never
    # edge_add.
    #
    # The optional `kind` is the deriving claim's DERIVATION KIND (I20
    # corroborate, DR-25; amended 2026-12-08 by I60 `first-try-tools` — D2/R2,
    # a logged instrument change): restatement (exactly one parent —
    # inherits, adds nothing) | accumulation (two or more independent lines
    # onto the claim) | synthesis (a structure none of its parents asserts).
    # A claim's CURRENT kind is the kind on its existing derivation rows —
    # one kind per claim, so a re-declaration rewrites EVERY row (the audit
    # trail is the call); an omitted kind inherits it (restatement for a
    # first parent). THE PARENT-COUNT LAW IS THE SWEEP'S (operator ruling b):
    # a first-parent edge ACCEPTS kind accumulation|synthesis and names the
    # count ("1 of ≥ 2 parents wired; add the rest") — the model's natural
    # batch shape lands on the first try, and the integrity sweep refuses the
    # boundary while the claim is under-parented (the fourth zero
    # `under_parented`). The re-declare route (R2): a duplicate pair re-issued
    # WITH a kind different from the claim's current kind RE-DECLARES —
    # validated by the same derivation_kind! over the EXISTING rows, every
    # row's kind rewritten, nothing inserted, no position allocated; the
    # reply names the change ("re-declared from <old>"). A duplicate with NO
    # kind, or with the claim's CURRENT kind, keeps the frozen
    # duplicate-edge refusal. The dup probe and the rewrite/insert ride the
    # per-quest ALLOCATION lock (the concurrent max+1 and check-then-insert
    # races), so a re-declare sees the same funnel-serialized rows the
    # position allocation reads.
    class EdgeAdd < Base
      tool_name "edge_add"

      DERIVATION_KINDS = %w[restatement accumulation synthesis].freeze

      parameters do
        {"type" => "object",
         "properties" => {
           "from" => {"type" => "string",
                      "description" => "the deriving claim — its K-alias (K3) or kb:claim: urn; it must not " \
                                       "carry a terminal (a claim TERMINATES or DERIVES, never both)"},
           "type" => {"type" => "string", "enum" => ["derives_from"],
                      "description" => "the edge type — always \"derives_from\""},
           "to" => {"type" => "string",
                    "description" => "the parent claim (what K<from> derives from) — its K-alias (K1) or " \
                                     "kb:claim: urn; a claim, never an evidence (E<n>) or a source (kb:src:)"},
           "kind" => {"type" => "string", "enum" => DERIVATION_KINDS,
                      "description" => "the deriving claim's DERIVATION KIND: restatement (exactly one parent) | " \
                                       "accumulation | synthesis (two or more independent lines — accepted on the " \
                                       "FIRST parent; the reply names the count and the rest are owed before the " \
                                       "boundary); omitted, the claim keeps its current kind. A duplicate edge " \
                                       "re-issued WITH a different kind re-declares the claim's kind on every row"}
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

        # The dup-edge recheck, the re-declare route (R2) and the position
        # allocation ride the per-quest ALLOCATION lock: two concurrent
        # edge_adds onto the SAME claim raced the max+1 (the loser blows
        # uq_claim_derivations_positions raw — the harness rescue arms own
        # only CHECK violations), and the check-then-insert dup guard raced
        # the same way.
        with_quest_allocation_lock do
          rows = conn[:claim_derivations].where(claim_id: from[:id], quest_id: quest_id)
          # the claim's CURRENT kind: the kind on its existing rows (one kind
          # per claim); a claim without rows has none
          current_kind = rows.order(:position).first&.fetch(:kind)

          if (dup = conn[:claim_derivations].where(claim_id: from[:id], parent_claim_id: to[:id],
                                                   quest_id: quest_id).first)
            # R2's re-declare route: a duplicate pair re-issued WITH a kind
            # different from the claim's current kind re-declares — the same
            # derivation_kind! over the EXISTING rows (parent_count = the
            # rows already there), every row's kind rewritten, nothing
            # inserted, no position allocated; the reply names the change.
            given = args[:kind]
            if given && current_kind && given != current_kind
              kind = derivation_kind!(given, current_kind: current_kind,
                                                parent_count: rows.count, from: from)
              rows.update(kind: kind, kind_set_by: "model")
              next "#{claim_alias(from)} derives_from #{claim_alias(to)} " \
                   "(position #{dup.fetch(:position)}, kind #{kind} — re-declared from #{current_kind})"
            end
            refuse("edge_add", "duplicate-edge",
                   from: claim_alias(from), to: claim_alias(to))
          end

          kind = derivation_kind!(args[:kind], current_kind: current_kind,
                                                    parent_count: rows.count + 1, from: from)

          # a re-declaration rewrites the claim's kind on every existing row
          rows.update(kind: kind, kind_set_by: "model") if current_kind && current_kind != kind

          first_parent = rows.count.zero?
          position = (rows.max(:position) || 0) + 1
          conn[:claim_derivations].insert(
            user_id: user_id, quest_id: quest_id, claim_id: from[:id],
            parent_claim_id: to[:id], position: position, kind: kind, kind_set_by: "model"
          )
          suffix = kind == "restatement" ? "" : ", kind #{kind}"
          # D2: a first parent carrying an asserting kind names the count —
          # the batch shape's wasted round-trip is gone (the finding §3.2).
          suffix += " — 1 of ≥ 2 parents wired; add the rest" if first_parent && kind != "restatement"
          "#{claim_alias(from)} derives_from #{claim_alias(to)} (position #{position}#{suffix})"
        end
      end

      private

      # The call's derivation kind K (DR-25's parent-count law, amended I60
      # D2/R2): a given kind outside the enum refuses; K is the call's kind,
      # else the claim's current kind, else restatement (a first parent).
      # accumulation and synthesis on a FIRST parent are ACCEPTED (D2 — the
      # count is named in the reply and the boundary's under_parented zero
      # refuses while the claim is under-parented); a restatement derives
      # from exactly one — N >= 2 refuses restatement-one-parent (both on a
      # new parent and on R2's re-declare path, where parent_count is the
      # rows already there). A nil kind is an omitted argument (JSON null
      # never reaches the enum refusal).
      def derivation_kind!(given, current_kind:, parent_count:, from:)
        unless given.nil? || DERIVATION_KINDS.include?(given)
          refuse("edge_add", "kind-unknown", got: given)
        end
        kind = given || current_kind || "restatement"
        if kind == "restatement" && parent_count >= 2
          refuse("edge_add", "restatement-one-parent", from: claim_alias(from))
        end
        kind
      end
    end
  end
end
