# frozen_string_literal: true

module Kquest
  module Tools
    # Evidence span anchoring (I05 §2/§3.1, the fused arm of the former
    # creation union): a VERBATIM span from a saved source + its reading;
    # `supports_new` fuses evidence + its claims + their edges in ONE call
    # (a refusal creates nothing — L1/L5/L6, R-036). The span is proven
    # byte-present in the snapshot blob BEFORE any write (verify-or-derive);
    # the dedup candidate check runs before the write. `supports` wires the
    # evidence to EXISTING claims. Stray parameters are silently ignored —
    # the schema teaches (the union's per-label unknown-field compose died
    # with the label discriminator). `terminal` arrives only INSIDE
    # `supports_new` entries (a bare terminal on this call is a stray).
    class EvidenceAdd < Base
      include CreationCommon

      tool_name "evidence_add"

      parameters do
        {"type" => "object",
         "properties" => {
           "src" => {"type" => "string"},
           "span" => {"type" => "string"},
           "span_start" => {"type" => "integer"},
           "span_end" => {"type" => "integer"},
           "reading" => {"type" => "string"},
           "supports_new" => {},
           "supports" => {}
         },
         "required" => ["src", "reading"]}
      end

      def mutates? = true

      def execute(**args)
        coerced = []
        # The boundary rule parses ONCE; the detection runs on the ORIGINAL
        # value (the rehash below replaces the string with the parsed object).
        %i[terminal supports_new supports].each do |key|
          next unless args.key?(key)

          next unless Fields.coerced?(args[key])

          coerced << {terminal: "terminal:string→object",
                      supports_new: "supports_new:string→array",
                      supports: "supports:string→array"}[key]
          args[key] = Fields.coerce(args[key])
        end

        flat, nested, _ = Fields.partition("evidence_add", args)
        src_ref = flat[:src] || nested[:src]
        span = flat[:span] || nested[:span]
        reading = flat[:reading] || nested[:reading]
        span_start = flat[:span_start] || nested[:span_start]
        span_end = flat[:span_end] || nested[:span_end]
        unless src_ref && reading && (span || (span_start && span_end))
          raise ArgumentError, "evidence_add requires src, span (or offsets), reading"
        end

        source = Kquest::Queries.resolve_source(conn, user_id: user_id, quest_id: quest_id, ref: src_ref.to_s)
        unless source
          raise Kquest::Engine::Error.new(
            Texts.refusal("source_read", "unknown-source", src: src_ref.to_s),
            error_class: "UNKNOWN-SOURCE"
          )
        end

        # Fused claims are validated BEFORE any write (a refusal creates
        # nothing). supports_new/supports are STRUCTURAL keys (the fusion
        # trigger) — they ride the call's top level, never the field
        # partition. A plain-string edge value is refused (T5 — never
        # silently Array()ed).
        fused = validate_fused!(args[:supports_new])
        supports = args[:supports] || []
        if supports.is_a?(String)
          refuse("evidence_add", "fused-shape")
        end

        snapshot = read_snapshot(source)
        span_start, span_end, span_text = locate_span!(span, source, snapshot, span_start, span_end)

        # duplicate-span: the uq_evidence_quest_span law, located (the
        # existing evidence's E-id + its source).
        if (dup = conn[:evidence].where(quest_id: quest_id, source_id: source.fetch(:id),
                                        span_start: span_start, span_end: span_end).first)
          refuse("evidence_add", "duplicate-span",
                 located: "E#{evidence_ordinal(dup)} on #{src_ref}")
        end

        # ── the write: evidence + fused claims + edges, one call ──────────
        evidence_id = conn[:evidence].insert(
          user_id: user_id, quest_id: quest_id, source_id: source.fetch(:id),
          snapshot_char_count: source.fetch(:snapshot_char_count),
          span_start: span_start, span_end: span_end, span_text: span_text, reading: reading,
          created_session_id: session.fetch(:id)
        )

        created = []
        new_claims = Array(fused).map do |entry|
          terminal = entry.is_a?(Hash) ? entry["terminal"] : nil
          validate_terminal!(terminal)
          text = entry.is_a?(Hash) ? entry["text"] : entry
          cid, seq = create_claim!(text, terminal)
          created << "K#{seq}"
          [cid, seq]
        end

        wired_rows = Array(supports).map { |ref| find_claim(ref.to_s) }.compact
        target_ids = new_claims.map { |cid, _| cid } + wired_rows.map { |r| r.fetch(:id) }
        target_ids.each do |cid|
          position = (conn[:evidence_edges].where(evidence_id: evidence_id).max(:position) || 0) + 1
          conn[:evidence_edges].insert(
            user_id: user_id, quest_id: quest_id, evidence_id: evidence_id,
            relation: "supports", claim_id: cid, position: position
          )
        end
        mint_claim_embed_job!

        notes = []
        notes << dedup_note(rendered_candidates(check_dedup_for_fused(fused))) if fused&.any?
        notes.concat(coerced.map { |w| coercion_note(w) })
        e_id = "E#{evidence_ordinal(conn[:evidence].where(id: evidence_id).first)}"
        answer = "#{e_id} created on #{src_ref}" +
                 (created.any? ? " claims #{created.join(',')}" : "") +
                 (wired_rows.any? ? " supports #{wired_rows.map { |r| claim_alias(r) }.join(',')}" : "")
        notes.empty? ? answer : "#{answer} #{notes.join(' ')}"
      end

      private

      def validate_fused!(fused)
        return nil if fused.nil?

        unless fused.is_a?(Array) && !fused.empty? && fused.all? do |e|
                 e.is_a?(Hash) && e["text"].is_a?(String) && !e["text"].strip.empty?
               end
          refuse("evidence_add", "fused-shape")
        end
        fused
      end
    end
  end
end
