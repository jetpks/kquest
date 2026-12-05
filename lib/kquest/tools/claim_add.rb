# frozen_string_literal: true

module Kquest
  module Tools
    # Claim creation (I05 §2/§3.1 — the claim form of the split union): the
    # claim's text + its optional typed terminal. Runs the dedup candidate
    # check BEFORE the write (exact → refuse, near → the frozen note, never
    # a refusal); stamps urns (never supplied); after a successful creation
    # the tool mints the quest-level idem-keyed claim embed job so the near
    # leg's vectors exist. Stray parameters are silently ignored — the
    # schema teaches (the union's per-label unknown-field compose died with
    # the label discriminator; a claim-side `supports_new` is
    # unrepresentable — evidence_add owns fusion).
    #
    # `chapter_position=` (optional; I01 DR-30 — ruling B′, β) records WHICH
    # QUESTION the builder was answering when it minted the claim: the row's
    # `built_for_chapter_id` — PROVENANCE, never the analysis association
    # (chapter_claims stays synthesis's). The chapter is resolved and
    # validated BEFORE the dedup probe, the lock and the insert (the
    # `frontier_file` order: unknown-chapter, then chapter-retired — through
    # the ONE helper, CreationCommon#resolve_chapter!). Omitted, the row's
    # `built_for_chapter_id` is NULL — byte-identical to before.
    class ClaimAdd < Base
      include CreationCommon

      tool_name "claim_add"

      parameters do
        {"type" => "object",
         "properties" => {
           "text" => {"type" => "string"},
           "terminal" => {},
           "chapter_position" => {"type" => "integer", "minimum" => 1}
         },
         "required" => ["text"]}
      end

      def mutates? = true

      def execute(**args)
        coerced = []
        # The boundary rule parses ONCE; the detection runs on the ORIGINAL
        # value (the rehash below replaces the string with the parsed object).
        if args.key?(:terminal) && Fields.coerced?(args[:terminal])
          coerced << "terminal:string→object"
          args[:terminal] = Fields.coerce(args[:terminal])
        end

        flat, nested, _ = Fields.partition("claim_add", args)
        text = flat[:text] || nested[:text]
        raise ArgumentError, "claim_add requires text" unless text.is_a?(String) && !text.strip.empty?
        # The byte cap fires before the dedup probe (a passage-length text
        # wastes a wire call on the embed probe and would blow the canonical
        # index at the insert — the 2026-11-29 live crash).
        validate_claim_text!(text)

        terminal = flat[:terminal] || nested[:terminal]
        validate_terminal!(terminal)

        # The chapter is the structural referent (I01 DR-30): resolved and
        # validated BEFORE the dedup probe and the write — the frontier_file
        # order, through the ONE helper.
        chapter = resolve_chapter!("claim_add", args)

        # The dedup candidate check runs BEFORE the write (R-036/I05 DR-07).
        # An EXACT duplicate in THIS quest refuses (the uq_claims_quest_
        # canonical law — cross-quest exact coexistence is the hub's law);
        # near-dups NEVER refuse — they surface the frozen note. The probe
        # (the near leg's wire call) stays OUTSIDE the allocation lock; the
        # EXACT leg is re-read UNDER the lock — a batch sibling inserting
        # the same canonical mid-flight refuses teachably instead of blowing
        # uq_claims_quest_canonical raw (the check-then-insert race).
        near = check_dedup(text)[:near]

        seq = with_quest_allocation_lock do
          exact = Kquest::Queries::DedupCandidates.new(conn: conn)
                                        .candidates(user_id: user_id, text: text)[:exact]
          if exact.any? { |r| r.quest_id == quest_id }
            existing = exact.find { |r| r.quest_id == quest_id }
            refuse("claim_add", "duplicate-label", existing: "K#{existing.quest_seq}")
          end
          _, created_seq = create_claim!(text, terminal,
                                          built_for_chapter_id: chapter && chapter[:id])
          mint_claim_embed_job!
          created_seq
        end

        notes = []
        notes << bare_note unless terminal
        notes << unreferenced_note
        notes.concat(candidate_notes(exact: [], near: near))
        notes.concat(coerced.map { |w| coercion_note(w) })
        built_for = chapter ? " — built for ch.#{chapter.fetch(:position)} \"#{chapter.fetch(:title)}\"" : ""
        "K#{seq} created #{notes.join(' ')}#{built_for}".strip
      end
    end
  end
end
