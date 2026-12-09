# frozen_string_literal: true

module Kquest
  module Tools
    # The write tools' shared-private machinery (the creation-union split's common
    # core, carried behavior-for-behavior): the dedup candidate check run
    # BEFORE any write (exact → refuse, near → the frozen note, never a
    # refusal — R-036/I05 DR-07), the probe vector, the fused-terminal
    # validation, the canonical snapshot read, the claim insert (urns
    # stamped, quest_seq = max+1), and the quest-level idem-keyed claim
    # embed-job mint. Refusal VOICE: terminal-shape has ONE frozen copy —
    # claim_add's — borrowed by every consumer (the one-copy borrow
    # precedent: no second frozen copy). The verbatim-span machinery
    # (the span-verify-or-refuse helpers — L1 §3.8) retired with the
    # byte-citation flip: the anchor is the served byte range, not a
    # reproduced text (evidence_add owns the range + containment laws).
    module CreationCommon
      # The claim text byte cap (the 2026-11-29 shakedown crash: the model
      # pasted a passage as the claim text and the insert blew
      # PG::ProgramLimitExceeded — index row 2752 > btree v4 max 2704 on
      # uq_claims_quest_canonical; canonical_text is a generated
      # NFC/whitespace-collapsed copy of text, so the BOUND is bytes, never
      # chars — char counts lie under multibyte). 2048 leaves generous
      # headroom under the ~2670-byte canonical index bound (NFC can expand
      # a little; the whitespace collapse only shrinks). A claim is ONE
      # ATOMIC STATEMENT — a passage belongs in evidence with a byte-range
      # citation. ONE frozen copy — claim_add's fixture — borrowed by every
      # consumer (the terminal-shape precedent: no second frozen copy).
      CLAIM_TEXT_BYTE_CAP = 2048

      # The three typed terminals (BRIEF §3 — they stay three; a fourth was
      # left to the operator and is not ruled in).
      TERMINAL_TYPES = %w[definitional-mathematical primary-empirical residual-uncertainty].freeze

      def validate_claim_text!(text)
        bytes = text.to_s.bytesize
        if bytes > CLAIM_TEXT_BYTE_CAP
          refuse("claim_add", "text-too-long", bytes: bytes)
        end
      end

      # ── the ONE terminal coercion + validation (I60 D9; the finding
      #    §3.6: the landed refusal recited the shape and never said the
      #    type is unknown) ──────────────────────────────────────────────

      # The shorthand coercion: `terminal:"<T>"` + a basis (top-level on
      # claim_add, beside terminal in claim_set's fields, inside an
      # evidence_add fused entry) turns into the object — the JSON-looking
      # string arms are Fields.coerce's (run by the callers BEFORE this);
      # what reaches here as a String is the bare-type shorthand. Returns
      # [object_or_nil, note_or_nil]; nil is legal (an unterminated claim).
      def coerce_terminal(terminal, basis:)
        return [terminal, nil] unless terminal.is_a?(String)

        [{ "type" => terminal.strip, "basis" => basis.to_s },
         "terminal:string→object"]
      end

      # The ACTUAL defect (located, never a recital): an unknown type BY
      # NAME; a missing type; a blank basis on a typed terminal; a
      # non-object. The order is the model's reading order: the type is
      # wrong before the basis is missing.
      def terminal_defect(terminal)
        unless terminal.is_a?(Hash)
          return "terminal must be an object {\"type\":T,\"basis\":\"…\"}"
        end
        type = terminal["type"]
        if type.nil?
          return "terminal carries no type — one of definitional-mathematical | " \
                 "primary-empirical | residual-uncertainty"
        end
        unless TERMINAL_TYPES.include?(type.to_s)
          return "type `#{type}` is not a terminal type — one of " \
                 "definitional-mathematical | primary-empirical | residual-uncertainty"
        end
        if !terminal["basis"].is_a?(String) || terminal["basis"].strip.empty?
          return "type `#{type}` needs a non-blank basis (what warrants it)"
        end
        nil
      end

      # ONE validate_terminal! — every terminal site (claim_add, claim_set,
      # the evidence_add fused legs) rides this; ClaimSet's private copy is
      # deleted. Returns the LAWFUL object (the shorthand coerced), so the
      # caller stores what was validated — never a re-derivation.
      def validate_terminal!(terminal, basis: nil)
        return nil if terminal.nil?

        object, note = coerce_terminal(terminal, basis: basis)
        if (defect = terminal_defect(object))
          refuse("claim_add", "terminal-shape", defect: defect)
        end
        [object, note]
      end

      # The claim INSERT alone — CONFLICT-IDEMPOTENT on the canonical
      # arbiter (I09): the callers still own their dedup laws (claim_add's
      # exact pre-check renders first under the funnel, byte-identical to
      # today; the fused legs carry NO probe), so this insert rides `ON
      # CONFLICT ON CONSTRAINT uq_claims_quest_canonical DO NOTHING` — the
      # NAMED arbiter, never bare DO NOTHING (bare would also swallow
      # uq_claims_quest_seq allocation conflicts and silently drop a claim
      # the model then cites by K-alias). When the insert returns no row the
      # loser re-reads the committed survivor (the arbiter wait resolved it —
      # Read Committed sees it) and refuses claim_add's frozen
      # duplicate-label with the existing K-alias. The ledger's own law is
      # the precedent it inverts: "uniqueness is the law, contiguity is not"
      # (transcript_ledger.rb#record_tool_call!'s savepoint-retry) — but the
      # domain guards do NOT retry: the conflict IS the dedup law working,
      # so the loser refuses teachably instead of re-attempting (the in-tree
      # FetchBody precedent: insert_conflict … do_nothing + re-read,
      # fetch_body.rb). Returns [claim_id, quest_seq]; urn stamped, never
      # supplied.
      def create_claim!(text, terminal, built_for_chapter_id: nil)
        seq = (conn[:claims].where(quest_id: quest_id).max(:quest_seq) || 0) + 1
        claim_id = conn[:claims].insert_conflict(constraint: :uq_claims_quest_canonical).insert(
          user_id: user_id, quest_id: quest_id, quest_seq: seq, text: text,
          terminal_type: terminal && terminal["type"], terminal_basis: terminal && terminal["basis"],
          urn: mint_claim_urn(canonicalize(text)), created_session_id: session.fetch(:id),
          built_for_chapter_id: built_for_chapter_id
        )
        unless claim_id
          survivor = conn[:claims].where(quest_id: quest_id,
                                         canonical_text: canonicalize(text)).first
          refuse("claim_add", "duplicate-label", existing: "K#{survivor.fetch(:quest_seq)}")
        end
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

      # ── the canonical snapshot read ──────────────────────────────────────

      # The ONE canonical read (Kquest::Pipeline::ReadSnapshot — retag,
      # scrub, serve text): the same bytes the serve receipts, the chunk
      # coordinates, and every render-time slice address. The byte-citation
      # law replaced the per-tool blob read the span law needed.
      def read_snapshot(source)
        Kquest::Pipeline::ReadSnapshot.call(user_id: user_id,
                                            source_urn: source.fetch(:urn))
      end

      # ── the chapter resolution (I01 DR-30 — ruling B′) ──────────────────────

      # The chapter `chapter_position=` names — nil when the parameter is
      # omitted. The ONE helper extracted at the THIRD site (the `find_node!`
      # precedent; `claim_add` and `chapter_build` are its callers). The
      # `frontier_file` order: the chapter is the structural referent, so
      # when it is missing or retired that is the first thing wrong —
      # unknown-chapter, then chapter-retired — refused in the CALLING
      # tool's voice (each tool's fixture owns its line; the two landed
      # copies in frontier_file.rb / frontier_add.rb are re-homed here by a
      # later entry — out of this one's bounds, never a third copy).
      def resolve_chapter!(tool, args)
        return nil unless args.key?(:chapter_position)

        position = Integer(args[:chapter_position].to_s, 10) rescue nil
        chapter = position && conn[:chapters].where(quest_id: quest_id, position: position).first
        unless chapter
          refuse(tool, "unknown-chapter", chapter: args[:chapter_position].to_s)
        end

        if chapter.fetch(:state) != "active"
          refuse(tool, "chapter-retired", position: chapter.fetch(:position),
                 title: chapter.fetch(:title), state: chapter.fetch(:state))
        end
        chapter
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
