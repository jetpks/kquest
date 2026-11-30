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
    #   receipt containment → duplicate → write + overlap note.
    # Range validity: in-snapshot (0 ≤ start < end ≤ snapshot_byte_count)
    # and character-boundary-aligned (since the snapshot is valid UTF-8,
    # the slice's validity IS the alignment — a boundary never splits a
    # multibyte character). Receipt containment: the cited range ⊆ the
    # union of this quest's serve_receipts ranges for the source
    # (Kquest::Queries::ServedRanges — multi-receipt coverage is legal,
    # any session counts). Duplicate: exact (quest, source, start, end)
    # equality names the existing E-alias. Overlapping-but-distinct ranges
    # ingest with the §3.9 overlap note (a SUCCESS note, never a refusal).
    # Stray parameters are silently ignored — the schema teaches.
    # `terminal` arrives only INSIDE `supports_new` entries (a bare
    # terminal on this call is a stray).
    class EvidenceAdd < Base
      include CreationCommon

      tool_name "evidence_add"

      parameters do
        {"type" => "object",
         "properties" => {
           "src" => {"type" => "string"},
           "byte_start" => {"type" => "integer"},
           "byte_end" => {"type" => "integer"},
           "reading" => {"type" => "string"},
           "supports_new" => {},
           "supports" => {}
         },
         "required" => ["src", "byte_start", "byte_end", "reading"]}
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
        reading = flat[:reading] || nested[:reading]
        byte_start = flat[:byte_start] || nested[:byte_start]
        byte_end = flat[:byte_end] || nested[:byte_end]
        unless src_ref && reading && byte_start && byte_end
          raise ArgumentError, "evidence_add requires src, byte_start, byte_end, reading"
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

        # ── the write: evidence + fused claims + edges, one call ──────────
        # The whole allocation+write phase rides the per-quest ALLOCATION
        # lock (the 2026-11-30 display race: five concurrent evidence_adds
        # in one batch each counted only COMMITTED rows and all reported
        # E158 while the rows saved correctly): batch siblings serialize on
        # the advisory funnel, so the duplicate-range recheck (belt-and-braces
        # over the conflict-idempotent insert below — a lost race re-reads the
        # survivor and refuses in-band, funnel or not, never a raw
        # uq_evidence_quest_range blow), the fused claims' quest_seq, the edge
        # positions, and the E-ordinal dense rank all come out exact. The
        # fused near-dup probe (a WIRE
        # call) never runs inside the lock — it is hoisted below, and its
        # near-note is advisory either way.
        answer_base, overlap_note = with_quest_allocation_lock do
          # ── duplicate: the uq_evidence_quest_range law, located ─────────
          if (dup = conn[:evidence].where(quest_id: quest_id, source_id: source.fetch(:id),
                                          byte_start: byte_start, byte_end: byte_end).first)
            refuse("evidence_add", "duplicate-range",
                   located: "E#{evidence_ordinal(dup)} on #{src_ref}, bytes #{byte_start}–#{byte_end}")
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
            refuse("evidence_add", "duplicate-range",
                   located: "E#{evidence_ordinal(dup)} on #{src_ref}, bytes #{byte_start}–#{byte_end}")
          end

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
                 (wired_rows.any? ? " supports #{wired_rows.map { |r| claim_alias(r) }.join(',')}" : "")
          [base, overlap]
        end

        notes = []
        # the fused near-dup probe (the wire call) — OUTSIDE the lock, after
        # the write: the near-note is advisory, exact duplicates of the
        # fused claims were refused above, and a wire call never holds the
        # allocation funnel.
        notes << dedup_note(rendered_candidates(check_dedup_for_fused(fused))) if fused&.any?
        notes.concat(coerced.map { |w| coercion_note(w) })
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
    end
  end
end
