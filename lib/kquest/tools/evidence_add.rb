# frozen_string_literal: true

module Kquest
  module Tools
    # Evidence byte-range citation (ENTRY 2, the plan's chunk-parcels law):
    # a [byte_start, byte_end) range of a saved source's immutable snapshot
    # + its reading; `supports_new` fuses the cited evidence + its claims +
    # their edges in ONE call (a refusal creates nothing — L1/L5/L6, R-036).
    # The model supplies NO bytes: the anchor is the range a serving tool
    # actually rendered to this quest (the chunk parcel's absolute byte
    # coordinates — the model copies them), never a text to reproduce.
    #
    # The check order, all BEFORE any write (the savepoint law):
    #   resolve source → fused/supports shape → range validity →
    #   receipt containment → independence/relation declarations →
    #   duplicate → attach-or-refuse →
    #   write (+ the source's independence declaration) + overlap note.
    # Range validity: in-snapshot (0 ≤ start < end ≤ snapshot_byte_count)
    # and character-boundary-aligned (since the snapshot is valid UTF-8,
    # the slice's validity IS the alignment — a boundary never splits a
    # multibyte character). Receipt containment: the cited range ⊆ the
    # union of this quest's serve_receipts ranges for the source
    # (Kquest::Queries::ServedRanges — multi-receipt coverage is legal,
    # any session counts). Duplicate: exact (quest, source, start, end)
    # equality names the existing E-alias. An edges-requesting already-cited
    # call ATTACHES to the existing evidence node — exact and overlapping
    # ranges alike (the lowest-E-ordinal intersecting row), never a clone:
    # byte-shaving gains nothing. A no-edges call is the byte-preserved
    # world: the exact duplicate refuses, and an overlapping-but-distinct
    # range ingests with the §3.9 overlap note (a SUCCESS note, never a
    # refusal). Stray parameters are silently ignored — the schema teaches.
    # `terminal` arrives only INSIDE `supports_new` entries (a bare
    # terminal on this call is a stray).
    #
    # The corroboration declarations (I20 corroborate, DR-25): `relation`
    # (default supports) is the relation written on EVERY edge the call lands —
    # the create path's insert AND the attach path's, whose skip-guard reads the
    # call's relation; `independence` (+ `independence_of` for the two
    # referencing kinds) is a claim about how the CITED source could err,
    # declared on ITS row (`src`) inside the allocation lock as part of a
    # SUCCESSFUL write only — an omitted `independence` never clobbers a
    # declaration, a refused call writes nothing. The declarations validate
    # AFTER the existing refusals and BEFORE any write; independence_of
    # resolves through the same quest-scoped source lookup as src (an unknown
    # reference raises the same never-raw UNKNOWN-SOURCE error).
    class EvidenceAdd < Base
      include CreationCommon

      tool_name "evidence_add"

      INDEPENDENCE_KINDS = %w[independent derives-from same-sphere unknown].freeze
      EVIDENCE_RELATIONS = %w[supports contradicts undercuts explains-away].freeze

      parameters do
        {"type" => "object",
         "properties" => {
           "src" => {"type" => "string",
                     "description" => "the cited source — its C-id (C13) or kb:src: urn (source_list shows " \
                                      "the staged corpus)"},
           "byte_start" => {"type" => "integer",
                            "description" => "the citation's start byte — copied EXACTLY from a served chunk " \
                                             "parcel's [byte_start, byte_end) header (0 ≤ start < end ≤ snapshot " \
                                             "bytes); never guessed"},
           "byte_end" => {"type" => "integer",
                          "description" => "the citation's end byte (exclusive) — copied exactly from a served " \
                                           "chunk parcel header; a range a serving tool actually rendered to this quest"},
           "reading" => {"type" => "string",
                         "description" => "what this range says, in your own words — one sentence that " \
                                          "SUPPORTS the claim it wires; never a verbatim copy of the text"},
           "independence" => {"type" => "string", "enum" => INDEPENDENCE_KINDS,
                              "description" => "a claim about how the CITED source could err, declared ONCE on " \
                                               "its row: independent | derives-from | same-sphere | unknown; the two " \
                                               "referencing kinds name their source — the one-argument form " \
                                               "\"derives-from:C7\" carries the pair in one argument; an omitted " \
                                               "independence never clobbers a declaration"},
           "independence_of" => {"type" => "string",
                                 "description" => "the OTHER source (what the cited source derives from or " \
                                                  "shares a sphere with) — its C-id or kb:src: urn; NEVER the " \
                                                  "cited source itself, never an evidence id (E<n>)"},
           "relation" => {"type" => "string", "enum" => EVIDENCE_RELATIONS,
                          "description" => "what the cited evidence does to every claim this call wires: " \
                                           "supports (default) | contradicts | undercuts | explains-away"},
           "supports_new" => {"description" => "fuse new claims in ONE call — a non-empty array of field " \
                                               "objects [{\"text\":\"…\",\"terminal\":{\"type\":…,\"basis\":\"…\"}}]; " \
                                               "a JSON-encoded string that parses is coerced"},
           "supports" => {"description" => "existing claims this evidence wires — an array of K-aliases " \
                                           "([\"K7\"]); a bare alias (\"K7\") is coerced to [\"K7\"]; re-issuing a " \
                                           "cited range with supports attaches to the existing evidence node"}
         },
         "required" => ["src", "byte_start", "byte_end", "reading"]}
      end

      def mutates? = true

      def execute(**args)
        coerced = []
        # D9 (I60): fused entries carry the terminal shorthand's coercion
        # notes out of the funnel (the create and attach paths append).
        @fused_terminal_notes = []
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
        reading = flat[:reading] || nested[:reading]
        byte_start = flat[:byte_start] || nested[:byte_start]
        byte_end = flat[:byte_end] || nested[:byte_end]
        unless src_ref && reading && byte_start && byte_end
          raise ArgumentError, "evidence_add requires src, byte_start, byte_end, reading"
        end

        # A section's WORKING CONTAINER is provenance, never evidence (I61
        # `section-drafts` R9): the ONE predicate in the one place `src` is
        # parsed refuses it BEFORE the source lookup and before any write —
        # the reads keep their landed UNKNOWN-SOURCE class (D13: one
        # predicate, so the tools cannot drift).
        if Fields.container_reference?(src_ref.to_s)
          refuse("evidence_add", "container-not-evidence", ref: src_ref.to_s)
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
          # D8 (I60): the model's natural shape — a bare claim reference —
          # coerces into the one-element array (the finding §3.5: 32
          # FUSED-SHAPE failures, 12 % recovery); any other String keeps
          # the frozen fused-shape refusal.
          if supports.match(/\AK\d+\z/) || supports.start_with?("kb:claim:")
            args[:supports] = [supports]
            coerced << "supports:string→array"
            supports = args[:supports]
          else
            refuse("evidence_add", "fused-shape")
          end
        end
        # The attach predicate (ENTRY 3), computed ONCE before the funnel:
        # edges are requested iff the call carries `supports` refs or fused
        # claims (`supports_new`). Every already-cited branch below consumes
        # it identically — attach when edges are requested, the byte-
        # preserved refusal/note world when they are not.
        edges_requested = Array(fused).any? || Array(supports).any?
        # The fused claims' text cap rides the pre-write validation phase
        # ("all BEFORE any write" — the codebase's own law for this leg): a
        # passage-length fused claim blows the canonical index the same way,
        # and the refusal lands before the evidence row is spent (the harness
        # savepoint would roll it back anyway — this keeps the rig, the law,
        # and production agreeing).
        Array(fused).each do |entry|
          validate_claim_text!(entry.is_a?(Hash) ? entry["text"] : entry)
        end

        # ── range validity (one frozen class, all failure modes) ──────────
        snapshot = read_snapshot(source)
        byte_count = source.fetch(:snapshot_byte_count)
        slice = nil
        if byte_start >= 0 && byte_end > byte_start && byte_end <= byte_count
          # the CANONICAL snapshot bytes — the same bytes receipts and chunk
          # coordinates address; a valid slice IS a character-aligned one
          slice = snapshot.byteslice(byte_start, byte_end - byte_start)
        end
        unless slice&.valid_encoding?
          refuse("evidence_add", "invalid-range",
                 bad: "byte range #{byte_start}..#{byte_end}",
                 bounds: "0..#{byte_count} bytes",
                 src: source.fetch(:urn))
        end

        # ── receipt containment (the anti-hallucination guard) ────────────
        served = Kquest::Queries::ServedRanges.new(conn: conn)
        unless served.covered?(quest_id: quest_id, source_id: source.fetch(:id),
                               byte_start: byte_start, byte_end: byte_end)
          nearest = served.nearest_served(quest_id: quest_id, source_id: source.fetch(:id),
                                          byte_start: byte_start, byte_end: byte_end)
          refuse("evidence_add", "unread-range",
                 cited: "bytes #{byte_start}–#{byte_end}",
                 served: "served so far: #{nearest ? "#{nearest[0]}–#{nearest[1]}" : "nothing yet"}",
                 src: source.fetch(:urn))
        end

        # ── the corroboration declarations (all BEFORE any write) ──────────
        # `relation` (default supports) rides every edge the call lands;
        # `independence` is written on the CITED source's row only when the
        # call declares one (an omitted argument never clobbers it).
        relation, declaration = resolve_corroboration_args!(
          source, src_ref.to_s,
          independence: flat[:independence] || nested[:independence],
          independence_of: flat[:independence_of] || nested[:independence_of],
          relation: flat[:relation] || nested[:relation]
        )

        # ── the write: evidence + fused claims + edges, one call ──────────
        # The whole allocation+write phase rides the per-quest ALLOCATION
        # lock (the 2026-11-30 display race: five concurrent evidence_adds
        # in one batch each counted only COMMITTED rows and all reported
        # E158 while the rows saved correctly): batch siblings serialize on
        # the advisory funnel, so the duplicate-range recheck (belt-and-braces
        # over the conflict-idempotent insert below — a lost race re-reads the
        # survivor and refuses in-band, or attaches to that survivor when the
        # call requests edges; funnel or not, never a raw
        # uq_evidence_quest_range blow), the fused claims' quest_seq, the edge
        # positions, and the E-ordinal dense rank all come out exact. The
        # fused near-dup probe (a WIRE
        # call) never runs inside the lock — it is hoisted below, and its
        # near-note is advisory either way.
        answer_base, overlap_note = with_quest_allocation_lock do
          # ── duplicate: the uq_evidence_quest_range law, located ─────────
          # The exact probe read stays byte-identical; the branch is the
          # attach law: an edges-requesting re-issue ATTACHES to the exact
          # row (the helper below), and only a no-edges call renders the
          # frozen duplicate-range refusal.
          if (dup = conn[:evidence].where(quest_id: quest_id, source_id: source.fetch(:id),
                                          byte_start: byte_start, byte_end: byte_end).first)
            next attach_edges_to!(dup, src_ref, fused, supports,
                                  source: source, relation: relation, declaration: declaration) if edges_requested

            refuse("evidence_add", "duplicate-range",
                   located: "E#{evidence_ordinal(dup)} on #{src_ref}, bytes #{byte_start}–#{byte_end}")
          end

          # ── the overlap-attach probe (ENTRY 3, §3.9's own choice) ────────
          # Runs ONLY when edges are requested — the no-edges world stays
          # byte-preserved (an overlapping-but-distinct citation with nothing
          # to attach ingests below with the §3.9 note). A shaved or widened
          # range carrying edges attaches to the LOWEST-E-ordinal intersecting
          # row — never inserted, never cloned, so byte-shaving gains nothing.
          if edges_requested &&
             (near = conn[:evidence]
                     .where(quest_id: quest_id, source_id: source.fetch(:id))
                     .where(Sequel.lit("byte_start < ? AND ? < byte_end", byte_end, byte_start))
                     .order(:created_at, :id).first)
            next attach_edges_to!(near, src_ref, fused, supports,
                                  source: source, relation: relation, declaration: declaration)
          end

          evidence_id = conn[:evidence].insert_conflict(constraint: :uq_evidence_quest_range).insert(
            user_id: user_id, quest_id: quest_id, source_id: source.fetch(:id),
            snapshot_byte_count: byte_count,
            byte_start: byte_start, byte_end: byte_end, reading: reading,
            created_session_id: session.fetch(:id),
            # clock_timestamp(), NOT the column's now() default: now() is
            # TRANSACTION-START time, so a concurrent batch's rows all carry
            # ~the same created_at and the E-ordinal's (created_at, id) rank
            # tiebreaks on the RANDOM uuid — duplicate ordinals even under
            # the allocation lock (the rig caught this). Statement time is
            # monotonic across the lock-serialized inserts, so the dense
            # rank == insertion position — and later re-ranks (the agent-log
            # window, the overlap note's lowest-ordinal read) agree.
            created_at: Sequel.lit("clock_timestamp()")
          )
          # the conflict path (the pre-check above missed — a racing
          # sibling's row committed after our read): re-read the survivor
          # and render the SAME frozen refusal the probe path renders,
          # byte-identical, the located E-ordinal derived from the survivor
          # row. The downstream write set runs only when the insert landed.
          if evidence_id.nil?
            dup = conn[:evidence].where(quest_id: quest_id, source_id: source.fetch(:id),
                                        byte_start: byte_start, byte_end: byte_end).first
            # the survivor is the committed row the arbiter wait resolved —
            # the SAME outcome class as the probe hit: attach when edges are
            # requested, the frozen refusal when they are not
            next attach_edges_to!(dup, src_ref, fused, supports,
                                  source: source, relation: relation, declaration: declaration) if edges_requested

            refuse("evidence_add", "duplicate-range",
                   located: "E#{evidence_ordinal(dup)} on #{src_ref}, bytes #{byte_start}–#{byte_end}")
          end

          created = []
          new_claims = Array(fused).map do |entry|
            terminal = entry.is_a?(Hash) ? entry["terminal"] : nil
            object, shorthand_note = validate_terminal!(terminal, basis: entry.is_a?(Hash) ? entry["basis"] : nil)
            @fused_terminal_notes << shorthand_note if shorthand_note
            text = entry.is_a?(Hash) ? entry["text"] : entry
            cid, seq = create_claim!(text, object)
            created << "K#{seq}"
            [cid, seq]
          end

          wired_rows = Array(supports).map { |ref| find_claim(ref.to_s) }.compact
          target_ids = new_claims.map { |cid, _| cid } + wired_rows.map { |r| r.fetch(:id) }
          target_ids.each do |cid|
            position = (conn[:evidence_edges].where(evidence_id: evidence_id).max(:position) || 0) + 1
            conn[:evidence_edges].insert(
              user_id: user_id, quest_id: quest_id, evidence_id: evidence_id,
              relation: relation, claim_id: cid, position: position
            )
          end
          # the cited source's independence declaration — after the last
          # refusal of this path (the savepoint law), inside the funnel
          declare_independence!(source, declaration)
          mint_claim_embed_job!

          # the overlap note (§3.9): a SUCCESS note naming the lowest-E-ordinal
          # intersecting row — a different reading of an overlapping range is
          # independently citable; exact duplicates were already refused.
          overlap =
            if (other = conn[:evidence]
                          .where(quest_id: quest_id, source_id: source.fetch(:id))
                          .exclude(id: evidence_id)
                          .where(Sequel.lit("byte_start < ? AND ? < byte_end", byte_end, byte_start))
                          .order(:created_at, :id).first)
              Texts.overlap_note(
                "E#{evidence_ordinal(other)}, bytes #{other.fetch(:byte_start)}–#{other.fetch(:byte_end)}"
              )
            end
          e_id = "E#{evidence_ordinal(conn[:evidence].where(id: evidence_id).first)}"
          base = "#{e_id} created on #{src_ref}" +
                 (created.any? ? " claims #{created.join(',')}" : "") +
                 (wired_rows.any? ? " #{relation} #{wired_rows.map { |r| claim_alias(r) }.join(',')}" : "")
          [base, overlap]
        end

        notes = []
        # the fused near-dup probe (the wire call) — OUTSIDE the lock, after
        # the write: the near-note is advisory, exact duplicates of the
        # fused claims were refused above, and a wire call never holds the
        # allocation funnel.
        notes << dedup_note(rendered_candidates(check_dedup_for_fused(fused))) if fused&.any?
        notes.concat(coerced.map { |w| coercion_note(w) })
        notes.concat(@fused_terminal_notes.compact.map { |w| coercion_note(w) })
        notes << overlap_note if overlap_note
        notes.compact!
        notes.empty? ? answer_base : "#{answer_base} #{notes.join(' ')}"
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

      # The attach mechanics (ENTRY 3): given an ALREADY-CITED evidence row
      # and an edges-requesting call, attach the call's edges to the EXISTING
      # node — never insert, never clone. Runs inside the allocation funnel.
      # Fused claims ride the converted conflict-idempotent claim insert
      # exactly as the create path's map (a canonical dup still refuses
      # in-band and the whole call rolls back — the savepoint owns it); wired
      # refs resolve through the shared claim lookup + compact (a dropped
      # unknown ref is visible in the answer, the existing law). The
      # skip-guard IS the duplicate-edge law: no pair arbiter exists on
      # (evidence_id, claim_id) and schema change is barred, so an existing
      # edge with the CALL's relation is SKIPPED, never re-minted, and the funnel serializes
      # the concurrent check-then-insert. Positions are max+1 per evidence
      # row — the funnel's own allocation family, exactly the create path's
      # shape. The embed-job mint runs exactly as on the create path
      # (idempotent by its idem-key law), and the cited source's independence
      # declaration is written after the last refusal, exactly as on the create
      # path. Returns the funnel block's pair
      # with NO overlap note: the answer itself names the existing node, and
      # the E-ordinal is the target row's own.
      def attach_edges_to!(target, src_ref, fused, supports, source:, relation:, declaration:)
        target_id = target.fetch(:id)
        created = []
        new_claims = Array(fused).map do |entry|
          terminal = entry.is_a?(Hash) ? entry["terminal"] : nil
          object, shorthand_note = validate_terminal!(terminal, basis: entry.is_a?(Hash) ? entry["basis"] : nil)
          @fused_terminal_notes << shorthand_note if shorthand_note
          text = entry.is_a?(Hash) ? entry["text"] : entry
          cid, seq = create_claim!(text, object)
          created << "K#{seq}"
          [cid, seq]
        end

        wired_rows = Array(supports).map { |ref| find_claim(ref.to_s) }.compact
        landed = []
        pre_existing = []
        target_claims = new_claims.map { |cid, _| cid } +
                        wired_rows.map { |r| r.fetch(:id) }
        target_claims.each do |cid|
          if conn[:evidence_edges].where(evidence_id: target_id, claim_id: cid,
                                         relation: relation).first
            pre_existing << cid
          else
            position = (conn[:evidence_edges].where(evidence_id: target_id).max(:position) || 0) + 1
            conn[:evidence_edges].insert(
              user_id: user_id, quest_id: quest_id, evidence_id: target_id,
              relation: relation, claim_id: cid, position: position
            )
            landed << cid
          end
        end
        declare_independence!(source, declaration)
        mint_claim_embed_job!

        base = "E#{evidence_ordinal(target)} attached on #{src_ref}" +
               (created.any? ? " claims #{created.join(',')}" : "")
        newly = wired_rows.select { |r| landed.include?(r.fetch(:id)) }
        if newly.any?
          aliases = newly.map { |r| claim_alias(r) }.join(',')
          base += " #{relation} #{aliases}"
        end
        already = wired_rows.select { |r| pre_existing.include?(r.fetch(:id)) }
        if already.any?
          aliases = already.map { |r| claim_alias(r) }.join(',')
          base += " (already attached: #{aliases})"
        end
        [base, nil]
      end

      # ── the corroboration declarations (I20 corroborate, DR-25) ──────────

      # The call's relation and its independence declaration, validated in
      # the fixture order — all BEFORE any write. `relation` defaults to
      # supports. I60 D8 (amended 2026-12-08, a logged instrument change):
      # `independence` accepts the ONE-ARGUMENT form `"<kind>:<C-id>"` for
      # the two referencing kinds (the model's natural pairing — the finding
      # §3.4), split here into the pair; a call carrying BOTH the embedded
      # reference and an explicit independence_of refuses
      # independence-of-invalid naming both. independence_of is validated
      # under INDEPENDENCE-OF-INVALID ALONE (R3 — the renamed class over
      # three located defects; UNKNOWN-SOURCE is never raised for it again):
      # the cited source itself; an evidence id (located with its source
      # when the ordinal resolves); a source not staged in this quest.
      # Returns [relation, declaration] where the declaration is nil when
      # `independence` is omitted (the source row is never touched) and
      # otherwise {kind:, of: <uuid or nil>}.
      def resolve_corroboration_args!(source, src_ref, independence:, independence_of:, relation:)
        # the one-argument form first: `"<referencing kind>:<C-id>"` splits
        # into the pair; anything else goes to the enum refusal unchanged
        if independence.is_a?(String) && (pair = independence.match(/\A(derives-from|same-sphere):(.+)\z/))
          if independence_of && independence_of.to_s != pair[2]
            refuse("evidence_add", "independence-of-invalid",
                   src: src_ref,
                   defect: "the call names two different sources (`#{pair[2]}` inside independence, " \
                           "`#{independence_of}` in independence_of) — pass one")
          end
          independence_of = pair[2]
          independence = pair[1]
        end
        unless independence.nil? || INDEPENDENCE_KINDS.include?(independence)
          refuse("evidence_add", "independence-unknown", got: independence)
        end
        unless relation.nil? || EVIDENCE_RELATIONS.include?(relation)
          refuse("evidence_add", "relation-unknown", got: relation)
        end
        referencing = %w[derives-from same-sphere].include?(independence)
        if referencing && independence_of.nil?
          refuse("evidence_add", "independence-of-required", kind: independence, src: src_ref)
        end
        if !independence_of.nil? && !referencing
          refuse("evidence_add", "independence-of-forbidden", src: src_ref)
        end
        return [relation || "supports", nil] if independence.nil?

        of_id = nil
        unless independence_of.nil?
          of_id = resolve_independence_of!(source, src_ref, independence_of.to_s)
        end
        [relation || "supports", {kind: independence, of: of_id}]
      end

      # The referenced source, validated under INDEPENDENCE-OF-INVALID
      # alone (R3): the cited source itself; an evidence ordinal (located
      # with its source when the E-id resolves); a source not staged in
      # this quest. Returns the referenced source's id.
      def resolve_independence_of!(source, src_ref, ref)
        if ref.match(/\AE\d+\z/)
          defect = "`#{ref}` is an evidence id — independence_of names a SOURCE by its " \
                   "C-id or kb:src: urn"
          if (row = evidence_by_ordinal(ref.delete_prefix("E").to_i))
            cited = conn[:sources].where(id: row.fetch(:source_id)).first
            defect += " (#{ref} cites C#{Kquest::Queries.source_index(conn, user_id: user_id,
                                                          quest_id: quest_id)
                                                          .index { |r| r[:id] == row.fetch(:source_id) }.to_i + 1})" if cited
          end
          refuse("evidence_add", "independence-of-invalid", src: src_ref, defect: defect)
        end
        referenced = Kquest::Queries.resolve_source(conn, user_id: user_id, quest_id: quest_id, ref: ref)
        if referenced.nil?
          refuse("evidence_add", "independence-of-invalid", src: src_ref,
                 defect: "`#{ref}` is not a source staged in this quest — source_list shows the staged corpus")
        end
        if referenced.fetch(:id) == source.fetch(:id)
          refuse("evidence_add", "independence-of-invalid", src: src_ref,
                 defect: "`#{ref}` names the cited source itself — independence_of is the OTHER source")
        end
        referenced.fetch(:id)
      end

      # The E-ordinal's reverse lookup (the dense rank's nth row in the
      # (created_at, id) order — evidence_ordinal's own ranking).
      def evidence_by_ordinal(n)
        return nil if n < 1

        conn[:evidence].where(user_id: user_id, quest_id: quest_id)
                       .order(:created_at, :id).offset(n - 1).first
      end

      # The cited source's independence declaration — written ONLY as part
      # of a successful write, ONLY when the call declared one, after the
      # last refusal of its path (the savepoint law: a refused call writes
      # nothing).
      def declare_independence!(source, declaration)
        return unless declaration

        conn[:sources].where(id: source.fetch(:id)).update(
          independence_kind: declaration.fetch(:kind),
          independence_of: declaration.fetch(:of),
          independence_set_by: "model"
        )
      end
    end
  end
end
