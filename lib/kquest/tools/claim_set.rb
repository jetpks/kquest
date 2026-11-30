# frozen_string_literal: true

module Kquest
  module Tools
    # Field updates on one claim (I05 §2 — the renamed claim updater; same `node`
    # argument, same classes): values flat at the top level or nested under
    # `fields:` (one container name — DR-03); a nested null deletes an
    # optional field; a claim TERMINATES or DERIVES, never both (the
    # dual-arm refusal); urns are stamped, never supplied.
    class ClaimSet < Base
      tool_name "claim_set"

      parameters do
        {"type" => "object",
         "properties" => {
           "node" => {"type" => "string"},
           "fields" => {"type" => "object"},
           "text" => {"type" => "string"},
           "terminal" => {}
         },
         "required" => ["node"]}
      end

      def mutates? = true

      def execute(**args)
        # The boundary rule parses ONCE at the COMPLEX-TYPE parameters only —
        # a String field value (text) is stored verbatim (T6).
        args[:fields] = Fields.coerce(args[:fields]) if args.key?(:fields)
        node = find_claim(args[:node].to_s)
        refuse("claim_set", "unknown-node", id: args[:node].to_s) unless node

        flat, nested, colliding = Fields.partition("claim_set", args)
        if args.key?(:urn)
          refuse("claim_set", "stamped-field")
        end

        unless colliding.empty?
          key = colliding.first
          refuse("claim_set", "flat-nested-collision",
                 collision: "#{key} given twice (flat \"#{flat[key]}\" and fields: \"#{nested[key]}\")")
        end

        fields = flat.merge(nested)
        legal = Fields::LEGAL_FIELDS.fetch("claim")
        stray = fields.keys - legal.map(&:to_sym)
        if stray.any?
          refuse("claim_set", "unknown-field",
                 named: "UNKNOWN-FIELD: #{stray.first} is not",
                 of: "is not a field of claim",
                 legal: "legal fields: #{legal.join(', ')}")
        end

        updates = {}
        notes = []
        if fields.key?(:text) && !fields[:text].nil?
          # The claim-text byte cap (claim_add's frozen copy — the
          # terminal-shape borrow precedent: claim_set freezes no second
          # copy). The index blow reaches this door the same way: text is
          # stored verbatim (T6) and canonical_text regenerates from it.
          bytes = fields[:text].to_s.bytesize
          if bytes > Kquest::Tools::CreationCommon::CLAIM_TEXT_BYTE_CAP
            raise Kquest::Engine::Error.new(
              Texts.refusal("claim_add", "text-too-long", bytes: bytes),
              error_class: "TEXT-TOO-LONG"
            )
          end
          # The canonical-collision guard (I09): ON CONFLICT is insert-only —
          # this is an UPDATE, and storing text regenerates the generated
          # canonical_text, so a collision with ANOTHER claim's canonical
          # would blow uq_claims_quest_canonical raw (reachable single-
          # threaded before I09). The guard runs BEFORE the write (the
          # file's "all BEFORE any write" law, right after the byte cap),
          # self-excluded (an unchanged-own-text update still succeeds),
          # comparing canonicalize(new_text) — the generated column's
          # mirror. The refusal borrows claim_add's frozen duplicate-label
          # (the one-copy borrow precedent: text-too-long and terminal-shape
          # are claim_add's classes this same file already borrows; claim_set
          # freezes no second copy) — the audit row carries tool claim_set,
          # error_class DUPLICATE-LABEL, and the claim's own text is
          # unchanged (a refusal creates nothing).
          if (dup = conn[:claims].where(quest_id: quest_id,
                                        canonical_text: canonicalize(fields[:text]))
                                .exclude(id: node.fetch(:id)).first)
            refuse("claim_add", "duplicate-label", existing: "K#{dup.fetch(:quest_seq)}")
          end
          updates[:text] = fields[:text]
        end
        if fields.key?(:terminal)
          terminal = Fields.coerce(fields[:terminal])
          if Fields.coerced?(fields[:terminal])
            notes << coercion_note("terminal:string→object")
          end
          if terminal.nil?
            updates[:terminal_type] = nil
            updates[:terminal_basis] = nil
          else
            validate_terminal!(terminal)
            updates[:terminal_type] = terminal["type"]
            updates[:terminal_basis] = terminal["basis"]
          end
        end

        # The dual-arm law: a claim TERMINATES or DERIVES, never both.
        if updates[:terminal_type] && deriving?(node)
          refuse("claim_set", "dual-arm", alias: claim_alias(node))
        end

        conn[:claims].where(id: node.fetch(:id)).update(updates) unless updates.empty?
        "#{claim_alias(node)} updated#{notes.map { |n| " #{n}" }.join}"
      end

      private

      def deriving?(node)
        conn[:claim_derivations].where(claim_id: node.fetch(:id)).count.positive?
      end

      def validate_terminal!(terminal)
        unless terminal.is_a?(Hash) &&
               %w[definitional-mathematical primary-empirical residual-uncertainty].include?(terminal["type"]) &&
               terminal["basis"].is_a?(String) && !terminal["basis"].strip.empty?
          # The frozen terminal-shape teaching text (claim_add's fixture is
          # the contract for this exact shape — claim_set freezes no second
          # copy).
          raise Kquest::Engine::Error.new(Texts.refusal("claim_add", "terminal-shape"),
                                          error_class: "TERMINAL-SHAPE")
        end
      end
    end
  end
end
