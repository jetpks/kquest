# frozen_string_literal: true

module Kquest
  module Tools
    # Close an OPEN frontier entry; closed entries stay history forever
    # (never deleted); refuses closes that would leave the claim satisfying
    # nothing (the three legal moves are in the frozen text).
    #
    # The closure types are TWO families (quest restructure stage 2, I21
    # `explore-survey`; I05 DR-13; I01 DR-26): the three MECHANISM closures
    # (fetch | internal | refusal — how the need was resolved, byte-identical
    # to the landed behavior) and the two VERDICT closures a light pass
    # writes when it files a three-valued note (undetermined | not-checkable)
    # — a verdict closure CARRIES its note (what was found and what was not;
    # the grade likely / possible / not-diagnostic), a mechanism closure
    # carries none (ck_frontier_closure_note is the biconditional; the
    # refusals below keep every write on the lawful side of that CHECK).
    class FrontierClose < Base
      tool_name "frontier_close"

      MECHANISM_CLOSURES = %w[fetch internal refusal].freeze
      VERDICT_CLOSURES = %w[undetermined not-checkable].freeze

      parameters do
        {"type" => "object",
         "properties" => {"claim" => {"type" => "string"},
                          "closure_type" => {"type" => "string",
                                             "enum" => MECHANISM_CLOSURES + VERDICT_CLOSURES},
                          "closure_note" => {"type" => "string"}},
         "required" => ["claim"]}
      end

      def mutates? = true

      def execute(**args)
        closure_type = args[:closure_type] || "internal"
        note = args[:closure_note].to_s.strip
        if VERDICT_CLOSURES.include?(closure_type)
          # A filed note with no note is no filed note: the grade and the
          # found / not-found record ARE the output (K148, K235).
          refuse("frontier_close", "closure-note-required", type: closure_type,
                 alias: args[:claim].to_s) if note.empty?
        elsif MECHANISM_CLOSURES.include?(closure_type)
          # A note on a mechanism closure would violate the biconditional —
          # refused in-band with the next step, never a DB CHECK 500.
          refuse("frontier_close", "closure-note-forbidden", type: closure_type,
                 alias: args[:claim].to_s) unless note.empty? || args[:closure_note].nil?
        else
          # The schema's enum is the registry's teaching, not a gate (the
          # harness validates no enum — I20's relation-unknown precedent):
          # the tool refuses in-band, never the ck_frontier_closure_type 500.
          refuse("frontier_close", "closure-type-unknown", type: closure_type,
                 alias: args[:claim].to_s)
        end

        claim = find_node!(args[:claim], tool: "frontier_close", param: :claim)

        open = conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                             state: "open").first
        refuse("frontier_close", "no-open-entry", alias: claim_alias(claim)) unless open

        # The closure contract (L6): closing the LAST open entry must leave
        # the claim satisfying something — terminal ∨ derives_from ∨ another
        # open entry.
        still = conn[:v_claim_closure].where(claim_id: claim[:id]).first
        more_open = conn[:frontier_entries]
                    .where(quest_id: quest_id, claim_id: claim[:id], state: "open")
                    .exclude(id: open[:id]).count.positive?
        if still[:terminal_type].nil? &&
           conn[:claim_derivations].where(claim_id: claim[:id]).count.zero? && !more_open
          refuse("frontier_close", "closure-violation", alias: claim_alias(claim))
        end

        conn[:frontier_entries].where(id: open[:id]).update(
          state: "closed", closed_at: Time.now, closure_type: closure_type,
          closure_note: VERDICT_CLOSURES.include?(closure_type) ? note : nil
        )
        "#{claim_alias(claim)} frontier entry closed (#{closure_type})"
      end
    end
  end
end
