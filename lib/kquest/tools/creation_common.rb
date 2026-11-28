# frozen_string_literal: true

module Kquest
  module Tools
    # The write tools' shared-private machinery (the creation-union split's common
    # core, carried behavior-for-behavior): the dedup candidate check run
    # BEFORE any write (exact → refuse, near → the frozen note, never a
    # refusal — R-036/I05 DR-07), the probe vector, the fused-terminal
    # validation, the span verify-or-derive (L1 §3.8: byte-presence proven
    # before any write — a refusal creates nothing), the snapshot read, the
    # claim insert (urns stamped, quest_seq = max+1), and the quest-level
    # idem-keyed claim embed-job mint. Refusal VOICE: the span classes are
    # evidence_add's; terminal-shape has ONE frozen copy — claim_add's —
    # borrowed by every consumer (the one-copy borrow precedent: no second
    # frozen copy).
    module CreationCommon
      # terminal must be an object {"type":T,"basis":"…"} with T one of the
      # three frozen types; nil is legal (an unterminated claim is allowed at
      # creation — the bare note teaches).
      def validate_terminal!(terminal)
        return if terminal.nil?

        unless terminal.is_a?(Hash) &&
               %w[definitional-mathematical primary-empirical residual-uncertainty].include?(terminal["type"]) &&
               terminal["basis"].is_a?(String) && !terminal["basis"].strip.empty?
          refuse("claim_add", "terminal-shape")
        end
      end

      # The claim INSERT alone (no dedup — the callers own their dedup laws:
      # claim_add refuses exact dups, the fused legs only surface the near
      # note). Returns [claim_id, quest_seq]; urn stamped, never supplied.
      def create_claim!(text, terminal)
        seq = (conn[:claims].where(quest_id: quest_id).max(:quest_seq) || 0) + 1
        claim_id = conn[:claims].insert(
          user_id: user_id, quest_id: quest_id, quest_seq: seq, text: text,
          terminal_type: terminal && terminal["type"], terminal_basis: terminal && terminal["basis"],
          urn: mint_claim_urn(canonicalize(text)), created_session_id: session.fetch(:id)
        )
        [claim_id, seq]
      end

      # ── the dedup candidate check (I03 family d, BEFORE the write) ──────

      def check_dedup(text)
        vector = probe_vector(text)
        Kquest::Queries::DedupCandidates.new(conn: conn)
          .candidates(user_id: user_id, text: text, probe_vector: vector)
      end

      def check_dedup_for_fused(fused)
        texts = Array(fused).map { |e| e.is_a?(Hash) ? e["text"] : e }
        exacts = []
        nears = []
        texts.each do |t|
          c = check_dedup(t)
          exacts.concat(c[:exact])
          nears.concat(c[:near])
        end
        {exact: exacts, near: nears}
      end

      # The probe vector: ONE EmbedBridge wire call for the claim text (the
      # near leg's cosine input). No model name anywhere — the registry path.
      def probe_vector(text)
        bridge = Kquest::Queries::EmbedBridge.new(conn: conn, config: config)
        bridge.vector_for(text)
      rescue Kquest::Pipeline::Error, Fast::Embeddings::Error
        nil # no registry path reachable: the near leg degrades to exact-only
      end

      def candidate_notes(candidates)
        rendered = rendered_candidates(candidates)
        rendered.empty? ? [] : [dedup_note(rendered)]
      end

      def rendered_candidates(candidates)
        candidates[:near].map { |r| "K#{r.quest_seq} (near_dup, cosine #{r.cosine})" }
      end

      # ── the span verify-or-derive (L1 §3.8) ──────────────────────────────

      def read_snapshot(source)
        location = Kquest::BlobUploader.location_for(:snapshot, user: user_id,
                                                            source_urn: source.fetch(:urn))
        Kquest::BlobUploader.uploaded_file(JSON.generate({"id" => location, "storage" => "store"})).read
      end

      # Byte-presence proof: the span is VERBATIM from the slice. Explicit
      # 0-based half-open offsets anchor directly (proven against the
      # snapshot); a text span is located by byte search. The span's location
      # AND its authoritative text (the 2026-11-28 live catch: a
      # model-supplied span with model-supplied offsets could disagree in
      # length and the write died on ck_evidence_span_len with a raw PG
      # DETAIL row dumped into the transcript). Offsets supplied ALONE derive
      # the text FROM the snapshot — canonical, the length law can never
      # fire. Offsets WITH a span must agree exactly: the snapshot slice at
      # the offsets IS the anchor; a disagreement is refused with teaching,
      # never a raw constraint violation at the write. Returns
      # [span_start, span_end, span_text].
      def locate_span!(span, source, snapshot, span_start, span_end)
        if span_start && span_end
          unless span_end > span_start && span_end <= snapshot.length
            refuse("evidence_add", "span-beyond-snapshot",
                   offsets: "offsets #{span_start}..#{span_end}",
                   length: "length #{snapshot.length}",
                   src: source.fetch(:urn))
          end
          bracketed = snapshot[span_start...span_end]
          return [span_start, span_end, bracketed] if span.nil?

          unless bracketed == span
            refuse("evidence_add", "span-offset-mismatch",
                   span_length: "span is #{span.length} chars",
                   offsets: "offsets #{span_start}..#{span_end}",
                   bracket: "bracket #{span_end - span_start}",
                   src: source.fetch(:urn))
          end
          return [span_start, span_end, span]
        end

        index = snapshot.index(span)
        return [index, index + span.length, span] if index

        refuse_unanchored(span, snapshot, source)
      end

      # The locating refusal (§6): nearest whitespace-normalized fragments +
      # the line junction — converts the unrecoverable re-flow class into a
      # one-shot fix.
      def refuse_unanchored(span, snapshot, source)
        norm = snapshot.gsub(/\s+/, " ")
        frag1 = span.gsub(/\s+/, " ")[0, 40].to_s.strip
        frag2 = span.gsub(/\s+/, " ")[-40, 40].to_s.strip
        line1 = norm.index(frag1) ? norm[0, norm.index(frag1)].count("\n") + 1 : 1
        junction = "#{line1}–#{line1 + 1}"
        refuse("evidence_add", "unanchored-span",
               fragments: "nearest fragments: \"#{frag1}\" | \"#{frag2}\"",
               junction: "lines #{junction}",
               src_seg: "blob of #{source.fetch(:urn)}")
      end

      # The quest-level idem-keyed claim embed job (the landed Enqueue mint —
      # noop when complete) so the near leg's vectors exist without new
      # schema; the ENTRY 4+ phase machinery may re-mint idempotently.
      def mint_claim_embed_job!
        model_id = Kquest::Queries.config_value(conn, "tools.claim_embedding_model")
        Kquest::Pipeline::Enqueue.embed(model_id: model_id, target_kind: "claim",
                                        quest_id: quest_id, user_id: user_id, phase_id: phase_id)
      end
    end
  end
end
