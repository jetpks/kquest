# frozen_string_literal: true

module Kquest
  module Queries
    # THE DEFECTS BLOCK (I60 D5, §S1.10 — ONE composer, THREE homes): every
    # phase prompt's status surface (while any zero is nonzero, exempt kinds
    # included), the turn-end remediation message, and the repair prompt.
    # The sets are `StatusSnapshot#zero_violations`' OWN — the composer never
    # recomputes a zero's membership (the prompt and the gate cannot
    # disagree; the very defect I30 fixed). One line per claim in quest_seq
    # order with the fix the definition implies; `(+N more)` past the cap.
    # The header lives HERE and nowhere else (the gate greps lib/ for a
    # restatement — one frozen copy, the terminal-shape precedent).
    #
    # The excerpt is `canonical_text` whitespace-collapsed to 60 chars plus
    # `…` (L26: the claim's own words, never a re-derivation).
    module DefectsBlock
      HEADER = "DEFECTS (one line per claim — fix each with the named call; " \
               "the STATUS counts are these lines'):".freeze
      CAP = 12
      EXCERPT_CHARS = 60

      module_function

      # The block's text, or nil when NO zero is nonzero (the homes render
      # it only while a zero is red).
      def call(conn:, quest_id:, cap: CAP)
        violations = StatusSnapshot.new(conn: conn).zero_violations(quest_id: quest_id, cap: cap)
        return nil if violations.values.all? { |v| v.fetch(:count).zero? }

        claims = claims_by_seq(conn, quest_id,
                               violations.values.flat_map { |v| v.fetch(:seqs) })
        lines = [HEADER]
        violations.each do |zero, set|
          set.fetch(:seqs).each do |seq|
            lines << line_for(conn, quest_id, claims, seq, zero)
          end
          more = set.fetch(:count) - set.fetch(:seqs).size
          lines << "(+#{more} more)" if more.positive?
        end
        lines.join("\n")
      end

      # The flagged claims' rows, keyed by quest_seq (the rows the returned
      # seqs name — never a membership re-derivation).
      def claims_by_seq(conn, quest_id, seqs)
        return {} if seqs.empty?

        conn[:claims].where(quest_id: quest_id, quest_seq: seqs.uniq)
                     .select(:id, :quest_seq, :canonical_text, :terminal_type).to_a
                     .to_h { |row| [row.fetch(:quest_seq), row] }
      end

      # One line per flagged claim, the fix the zero's definition implies
      # (§S1.10's four line shapes — the frozen text).
      def line_for(conn, quest_id, claims, seq, zero)
        claim = claims.fetch(seq)
        excerpt = excerpt(claim.fetch(:canonical_text))
        case zero
        when :bare_claims
          "BARE K#{seq} \"#{excerpt}\" — no terminal, no derivation, no open entry — " \
            "fix: claim_set node:\"K#{seq}\" terminal:{\"type\":\"<definitional-mathematical|" \
            "primary-empirical|residual-uncertainty>\",\"basis\":\"…\"}, or edge_add from:\"K#{seq}\" " \
            "to:\"K<parent>\", or frontier_add claim:\"K#{seq}\" need:\"…\""
        when :unreferenced
          "UNREFERENCED K#{seq} \"#{excerpt}\" — no evidence anchor — " \
            "fix: evidence_add src:\"C<n>\" byte_start:… byte_end:… reading:\"…\" " \
            "supports:[\"K#{seq}\"] with a range a serving tool served (source_read / source_grep first)"
        when :dual_arm_claims
          "DUAL-ARM K#{seq} \"#{excerpt}\" — terminal #{claim.fetch(:terminal_type)} AND derives_from " \
            "#{first_parent_alias(conn, quest_id, claim)} — " \
            "fix: claim_set node:\"K#{seq}\" terminal:null (to derive)"
        else
          kind, count, parents = derivation_shape(conn, quest_id, claim)
          "UNDER-PARENTED K#{seq} \"#{excerpt}\" — kind #{kind} with #{count} parent(s) (#{parents}) — " \
            "a synthesis or accumulation asserts two or more — " \
            "fix: edge_add from:\"K#{seq}\" to:\"K<n>\" for each remaining parent, " \
            "or edge_add from:\"K#{seq}\" to:\"#{first_parent_alias(conn, quest_id, claim)}\" " \
            "kind:\"restatement\" to re-declare"
        end
      end

      def excerpt(canonical_text)
        text = canonical_text.to_s.gsub(/\s+/, " ").strip
        text.length > EXCERPT_CHARS ? "#{text[0, EXCERPT_CHARS]}…" : text
      end

      def first_parent_alias(conn, quest_id, claim)
        row = conn[:claim_derivations]
              .join(:claims, Sequel[:claims][:id] => Sequel[:claim_derivations][:parent_claim_id])
              .where(Sequel[:claim_derivations][:claim_id] => claim.fetch(:id),
                     Sequel[:claim_derivations][:quest_id] => quest_id)
              .order(Sequel[:claim_derivations][:position])
              .select(Sequel[:claims][:quest_seq]).first
        row ? "K#{row.fetch(:quest_seq)}" : "K<parent>"
      end

      # The claim's derivation shape: its kind (one per claim), the parent
      # count, and the parent aliases in position order.
      def derivation_shape(conn, quest_id, claim)
        rows = conn[:claim_derivations]
               .join(:claims, Sequel[:claims][:id] => Sequel[:claim_derivations][:parent_claim_id])
               .where(Sequel[:claim_derivations][:claim_id] => claim.fetch(:id),
                      Sequel[:claim_derivations][:quest_id] => quest_id)
               .order(Sequel[:claim_derivations][:position])
               .select(Sequel[:claim_derivations][:kind], Sequel[:claims][:quest_seq]).to_a
        kind = rows.first&.fetch(:kind) || "synthesis"
        aliases = rows.map { |r| "K#{r.fetch(:quest_seq)}" }.join(", ")
        [kind, rows.size, aliases]
      end
    end
  end
end
