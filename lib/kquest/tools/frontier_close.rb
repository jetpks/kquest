# frozen_string_literal: true

module Kquest
  module Tools
    # Close an OPEN frontier question; closed entries stay history forever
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
    #
    # ADDRESSING A QUESTION (I48 `question-tree`; BRIEF §3, §6 L20): exactly
    # ONE of `claim=` (byte-identical behaviour, the pre-I48 meaning) or
    # `question=Q<n>` — the question's own alias, which is the only address a
    # question WITHOUT a subject claim has. Both are required to be present
    # exactly once: neither is a silent default and both is an ambiguity.
    #
    # THE CLOSURE CONTRACT ON A CLAIM-LESS QUESTION IS VACUOUS, NEVER FAKED.
    # `v_claim_closure` / `claim_derivations` / "another open entry" are all
    # claim-relative; where there is no claim there is nothing to leave
    # unsatisfied, so the contract is SKIPPED — not satisfied by an invented
    # terminal and not enforced into a refusal that would make every
    # claim-less question permanently unclosable. What remains is the note
    # law above: a verdict closure carries its note, a mechanism closure
    # carries none.
    class FrontierClose < Base
      tool_name "frontier_close"

      MECHANISM_CLOSURES = %w[fetch internal refusal].freeze
      VERDICT_CLOSURES = %w[undetermined not-checkable].freeze

      parameters do
        {"type" => "object",
         "properties" => {"claim" => {"type" => "string"},
                          "question" => {"type" => "string"},
                          "closure_type" => {"type" => "string",
                                             "enum" => MECHANISM_CLOSURES + VERDICT_CLOSURES},
                          "closure_note" => {"type" => "string"}},
         "required" => []}
      end

      def mutates? = true

      def execute(**args)
        # Exactly one address (I48): a teaching refusal, never a silent pick.
        if args.key?(:claim) == args.key?(:question)
          got = if args.key?(:claim)
                  "claim+question"
                else
                  "(neither claim nor question)"
                end
          refuse("frontier_close", "anchor-required", got: got)
        end
        reference = args.key?(:question) ? args[:question].to_s : args[:claim].to_s

        closure_type = args[:closure_type] || "internal"
        note = args[:closure_note].to_s.strip
        if VERDICT_CLOSURES.include?(closure_type)
          # A filed note with no note is no filed note: the grade and the
          # found / not-found record ARE the output (K148, K235).
          refuse("frontier_close", "closure-note-required", type: closure_type,
                 alias: reference) if note.empty?
        elsif MECHANISM_CLOSURES.include?(closure_type)
          # A note on a mechanism closure would violate the biconditional —
          # refused in-band with the next step, never a DB CHECK 500.
          refuse("frontier_close", "closure-note-forbidden", type: closure_type,
                 alias: reference) unless note.empty? || args[:closure_note].nil?
        else
          # The schema's enum is the registry's teaching, not a gate (the
          # harness validates no enum — I20's relation-unknown precedent):
          # the tool refuses in-band, never the ck_frontier_closure_type 500.
          refuse("frontier_close", "closure-type-unknown", type: closure_type,
                 alias: reference)
        end

        answer = args.key?(:question) ? close_question(args, closure_type, note) :
                                        close_claim(args, closure_type, note)
        answer
      end
      private

      # The landed path, byte-identical: the claim's OPEN entry, the closure
      # contract, the write, the reply.
      def close_claim(args, closure_type, note)
        claim = find_node!(args[:claim], tool: "frontier_close", param: :claim)

        open = conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                             state: "open").first
        refuse("frontier_close", "no-open-entry", alias: claim_alias(claim)) unless open

        assert_closure_contract!(claim, open, claim_alias(claim))

        conn[:frontier_entries].where(id: open[:id]).update(
          state: "closed", closed_at: Time.now, closure_type: closure_type,
          closure_note: VERDICT_CLOSURES.include?(closure_type) ? note : nil
        )
        "#{claim_alias(claim)} frontier entry closed (#{closure_type})"
      end

      # The question's own alias (I48): the same five closure types; the
      # claim-relative contract only where the question HAS a claim (it is
      # about the claim, not about which parameter named the row — so
      # `question=` can never become a bypass of L6).
      def close_question(args, closure_type, note)
        position = find_question!(args[:question], tool: "frontier_close", param: :question)
        unless position.fetch(:state) == "open"
          refuse("frontier_close", "no-open-question", alias: question_alias(position),
                 state: position.fetch(:state))
        end

        if position[:claim_id]
          claim = conn[:claims].where(id: position[:claim_id], quest_id: quest_id).first
          assert_closure_contract!(claim, {id: position.fetch(:id)}, claim_alias(claim)) if claim
        end

        conn[:frontier_entries].where(id: position.fetch(:id)).update(
          state: "closed", closed_at: Time.now, closure_type: closure_type,
          closure_note: VERDICT_CLOSURES.include?(closure_type) ? note : nil
        )
        "#{question_cell(position)} frontier entry closed (#{closure_type})"
      end

      # The closure contract (L6): closing the LAST open entry must leave the
      # claim satisfying something — terminal ∨ derives_from ∨ another open
      # entry. Callers reach it only when the question HAS a claim.
      def assert_closure_contract!(claim, open, label)
        still = conn[:v_claim_closure].where(claim_id: claim[:id]).first
        more_open = conn[:frontier_entries]
                    .where(quest_id: quest_id, claim_id: claim[:id], state: "open")
                    .exclude(id: open[:id]).count.positive?
        return unless still[:terminal_type].nil? &&
                      conn[:claim_derivations].where(claim_id: claim[:id]).count.zero? && !more_open

        refuse("frontier_close", "closure-violation", alias: label)
      end
    end
  end
end
