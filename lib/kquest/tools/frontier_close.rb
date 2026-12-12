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
    # the grade likely / possible / not-diagnostic), a mechanism closure may
    # carry an OPTIONAL note (operator ruling (a), I60 D7 — how the need was
    # resolved, plus what was found; a blank note stores none, and
    # ck_frontier_closure_note's re-cut keeps every unrepresentable shape
    # unrepresentable; the refusals below keep every write on the lawful
    # side of that CHECK).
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
    # law above: a verdict closure carries its note, a mechanism closure may
    # carry one.
    class FrontierClose < Base
      tool_name "frontier_close"

      MECHANISM_CLOSURES = %w[fetch internal refusal].freeze
      VERDICT_CLOSURES = %w[undetermined not-checkable].freeze

      parameters do
        {"type" => "object",
         "properties" => {
           "claim" => {"type" => "string",
                       "description" => "the claim whose open frontier entry closes — its K-alias (K12) or " \
                                        "kb:claim: urn; exactly ONE of claim and question, never both"},
           "question" => {"type" => "string",
                          "description" => "the question's own alias (Q9) — the only address a question " \
                                           "WITHOUT a subject claim has; exactly ONE of claim and question, never both"},
           "closure_type" => {"type" => "string",
                              "enum" => MECHANISM_CLOSURES + VERDICT_CLOSURES,
                              "description" => "the decision procedure: found something → undetermined with " \
                                               "closure_note (the grade likely | possible | not-diagnostic, what you " \
                                               "found, what you did not); could not check → not-checkable with " \
                                               "closure_note (why); answered by reading a fetched source → fetch; " \
                                               "answered from the corpus or your own reasoning → internal; declined → " \
                                               "refusal. Omitted, the closure is internal"},
           "closure_note" => {"type" => "string",
                              "description" => "REQUIRED for undetermined | not-checkable (a verdict closure IS " \
                                               "its note); OPTIONAL for fetch | internal | refusal (what was found — " \
                                               "stored with the closure); a blank note stores none"}
         },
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
          # Ruling (a), I60 D7: a mechanism closure MAY carry an optional
          # note — how the need was resolved, plus what was found. A blank
          # note is no note (stored NULL; the blank-but-non-null shape stays
          # unrepresentable by ck_frontier_closure_note's re-cut). The
          # landed CLOSURE-NOTE-FORBIDDEN refusal retired with the branch
          # that raised it (the finding §3.1: 96 failures, 3 % recovery, the
          # dominant recovery mislabelling answered questions undetermined).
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
          closure_note: note.empty? ? nil : note
        )
        note.empty? ? "#{claim_alias(claim)} frontier entry closed (#{closure_type})" :
                      "#{claim_alias(claim)} frontier entry closed (#{closure_type}) — note: #{note}"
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
          closure_note: note.empty? ? nil : note
        )
        base = "#{question_cell(position)} frontier entry closed (#{closure_type})"
        note.empty? ? base : "#{base} — note: #{note}"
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
