# frozen_string_literal: true

module Kquest
  module Tools
    # THE SECTION WRITER (I61 `section-drafts`; BRIEF §6 L21/L22/L25; θ note
    # §7.7, §8.7): a draft is a SECTION of the contracted outline with a
    # deliverable (the prose that binds) and a working container (notes and
    # reasoning, kept as provenance, NEVER bound — it cannot mint claims).
    # The address resolves through the ONE reader (`Queries::SectionDrafts`):
    # the dotted address, the landed `Q<n>` alias (a survivor or any chain
    # member — a contracted chain's questions share one section, L21), the
    # question's/chapter's uuid; anything else stages the draft UNPLACED
    # under its key (R1: visibly, never a refusal, never a silent drop).
    #
    # NO VERSION IS MINTED HERE (R4): versions are minted by `report_bind`.
    # `version=` stays optional as a coercion: nil/"draft" is a no-op; a
    # label naming a BOUND version refuses `VERSION-FROZEN` (bound versions
    # never change — a section's next revision is written by its address and
    # binds as a NEW version); any other label refuses `VERSION-NOT-DRAFT`.
    # A section carried by a bound version is freely revisable (D4): the new
    # revision is unbound until a bind carries it.
    #
    # THE PHASE GUARD RUNS ON EVERY WRITE (L12): no version is created any
    # more, so the landed guard's home (`draft_version(create:)`) is gone —
    # verification never edits, including a revise of an existing section.
    #
    # A REVISE REPLACES (the anti-P5): each region the call carries replaces
    # its stored text, an omitted region is KEPT, `revision + 1`,
    # `bound_version_id = NULL`, ONE row per section — a re-write never
    # appends a twin. A placed write whose deliverable is byte-identical to
    # an unplaced row's CONSUMES that row (R3d).
    class ReportDraft < Base
      tool_name "report_draft"

      parameters do
        {"type" => "object",
         "properties" => {
           "section" => {"type" => "string",
                         "description" => "a section of the outline: its dotted address (\"2.1\"), its " \
                                          "Q<n> alias, or the question's/chapter's uuid — the SECTIONS " \
                                          "block lists them; anything else stages the draft UNPLACED"},
           "deliverable" => {"type" => "string",
                             "description" => "the prose that binds — markdown, [^n] ordinals only (never " \
                                              "transcribe hashes), ≤ 20,000 chars per call; the old body is " \
                                              "accepted as the deliverable"},
           "working" => {"type" => "string",
                         "description" => "the working container — notes and reasoning kept as provenance, " \
                                          "NEVER bound, ≤ 20,000 chars; a claim inside it is referenced by " \
                                          "its K<n> alias, never cited as evidence"},
           "version" => {"type" => "string",
                         "description" => "\"draft\" or omitted — versions are minted by report_bind; a " \
                                          "label naming a bound version is refused frozen"},
           "body" => {"type" => "string",
                      "description" => "the old shape's name for deliverable — accepted and coerced " \
                                       "(body → deliverable); pass deliverable"}
         },
         "required" => []}
      end

      def mutates? = true

      def execute(**args)
        # (1) The phase guard on EVERY write (L12 — verification never edits).
        phase = conn[:phases].where(id: phase_id).first
        if phase && phase.fetch(:kind) != "synthesis"
          refuse("report_draft", "phase-not-synthesis",
                 phase: "#{phase.fetch(:kind)}(#{phase.fetch(:round_no)}/" \
                        "#{phase.fetch(:attempt_no)})")
        end

        # (2) The old shape is a COERCION, not a refusal (the operator's
        # principle): `body` names the deliverable of the landed calls —
        # accepted, noted in the reply, never re-learned by silence.
        coerced = !args.key?(:deliverable) && args.key?(:body)
        deliverable = coerced ? args[:body] : args[:deliverable]
        working = args[:working]
        # A region is TEXT (the house coercion; `frontier_add`'s `need.to_s`
        # is the precedent): a number renders as its string, an array of
        # strings joins as paragraphs — a Hash (a JSON object) is not text
        # and reads the frozen empty-draft below. Without it a non-string
        # region reached the cap check raw (the judge's finding F).
        deliverable = coerce_region(deliverable)
        working = coerce_region(working)

        # (3) `version` nil/"draft" is a no-op (R4): the mint moved to the bind.
        if (label = args[:version]) && label != "draft"
          if (seq = version_seq(label))
            target = conn[:report_versions].where(quest_id: quest_id, version_seq: seq).first
            refuse_bound(target[:version_seq].to_s) if target&.fetch(:standing)
          end
          refuse("report_draft", "version-not-draft", version: label.to_s)
        end

        # (4) Too little to be a draft (one class for a blank/missing section
        # AND two blank regions — never the raw ArgumentError).
        if blank?(args[:section]) || (blank?(deliverable) && blank?(working))
          refuse("report_draft", "empty-draft")
        end

        # (5) The write cap, PER REGION (`%{region}` names which one).
        cap = cfg("tools.cap_report_section_chars")
        if !deliverable.nil? && deliverable.chars.count > cap
          refuse("report_draft", "section-too-large", region: "deliverable",
                 cap: "capped at #{cap} chars")
        end
        if !working.nil? && working.chars.count > cap
          refuse("report_draft", "section-too-large", region: "working",
                 cap: "capped at #{cap} chars")
        end

        # (6) The address resolves through the ONE reader (R2a).
        cell, identity_ids = resolve_section(args[:section].to_s.strip)
        if cell
          write_placed(cell, identity_ids, deliverable, working, coerced)
        else
          write_unplaced(args[:section].to_s.strip, deliverable, working)
        end
      end

      private

      def blank?(text) = text.nil? || text.to_s.strip.empty?

      # A region is TEXT (finding F, the house coercion — never a bare
      # `.to_s` on an Array, which would write Ruby's inspect form into a
      # report section): a number renders as its string; an array of
      # strings joins as paragraphs with a blank line; a Hash (a JSON
      # object) is NOT text — the frozen empty-draft refusal (a draft's
      # regions are prose/notes text).
      def coerce_region(value)
        case value
        when nil then nil
        when Hash then refuse("report_draft", "empty-draft")
        when Array then value.map(&:to_s).join("\n\n")
        else value.to_s
        end
      end

      # The ONE reader's payload is the resolution table; the chain members
      # come from the ONE outline the reader consumed (never a second shape).
      def resolve_section(input)
        reader = Kquest::Queries::SectionDrafts.new(conn: conn)
                   .call(quest_id: quest_id, user_id: user_id)
        sections = reader[:sections]
        at = sections.find { |c| c[:address] == input }
        return identity_of(at) if at

        if (m = input.match(/\AQ([0-9]+)\z/))
          seq = m[1].to_i
          # The survivor's own alias, or ANY chain member's — a contracted
          # chain's questions share one section, therefore one draft (L21).
          at = sections.find { |c| c[:question_seq] == seq }
          at ||= begin
            outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
            chain_section = outline[:sections].find do |c|
              c[:chain].any? { |s| s[:question_seq] == seq } &&
                sections.any? { |cell| cell[:address] == c[:address] }
            end
            chain_section && sections.find { |cell| cell[:address] == chain_section[:address] }
          end
          return identity_of(at) if at
        end
        lowered = input.downcase
        at = sections.find do |c|
          c[:question_id]&.downcase == lowered || c[:chapter_id]&.downcase == lowered
        end
        return identity_of(at) if at

        # A chain MEMBER resolves to its section's SURVIVOR (L21): the ids of
        # every member of each section, from the outline's chain (question_seq
        # → id through `v_question`).
        seq_to_id = conn[:v_question].where(quest_id: quest_id)
                                     .select(:id, :question_seq).to_a
                                     .to_h { |r| [r[:question_seq], r[:id]] }
        outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
        member_cell = nil
        member_id = nil
        outline[:sections].each do |c|
          listed = sections.find { |cell| cell[:address] == c[:address] }
          next unless listed

          ids = c[:chain].filter_map { |s| seq_to_id[s[:question_seq]] }
          if (hit = ids.find { |id| id.downcase == lowered })
            member_cell = listed
            member_id = hit
            break
          end
        end
        # identity_of returns the WHOLE chain's ids (the survivor AND every
        # member), so a row stored under ANY of them is found (finding O: the
        # member's id alone missed the survivor's row and the first-insert
        # path collided with uq_section_drafts_quest_question).
        return identity_of(member_cell) if member_id

        [nil, nil]
      end

      # The section cell plus the identity ids a draft row may stand under
      # (the survivor AND every chain member — the attach law, D1).
      def identity_of(cell)
        return [nil, nil] unless cell

        if cell[:kind] == "chapter"
          [cell, [cell[:chapter_id]]]
        else
          seq_to_id = conn[:v_question].where(quest_id: quest_id)
                                       .select(:id, :question_seq).to_a
                                       .to_h { |r| [r[:question_seq], r[:id]] }
          outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
          chain_cell = outline[:sections].find { |c| c[:address] == cell[:address] }
          ids = chain_cell[:chain].filter_map { |s| seq_to_id[s[:question_seq]] }
          [cell, ids]
        end
      end

      def write_placed(cell, identity_ids, deliverable, working, coerced)
        row = placed_row(cell, identity_ids)
        if row
          revision = update_placed(row, cell, deliverable, working)
        else
          # THE FIRST INSERT UNDER THE ALLOCATION LOCK (the I08 law,
          # restored over the section shape): the duplicate pair's loser
          # re-reads INSIDE the lock — the winner's committed row takes the
          # update path there (a byte-identical loser is the no-op: ONE
          # row, no revision bump), only a genuinely-absent row inserts;
          # both calls of the pair succeed with one row, never a raw
          # uq_section_drafts_quest_question/quest_chapter violation.
          # Returns [row_or_nil, revision] — nil row = the insert happened
          # here (the winner's pre-write snapshot otherwise, for the reply's
          # kept-region flags).
          row, revision = first_insert_placed(cell, identity_ids, deliverable, working)
        end
        had_deliverable = row && !row[:deliverable].to_s.strip.empty?
        had_working = row && !row[:working].to_s.strip.empty?

        # A byte-identical placed write CONSUMES the unplaced row (R3d).
        consumed = nil
        if !deliverable.nil?
          stale = conn[:section_drafts].where(quest_id: quest_id)
                       .exclude(stage_key: nil)
                       .where(deliverable: deliverable).to_a
          unless stale.empty?
            consumed = stale.sort_by { |r| [r[:created_at], r[:id]] }.first[:stage_key]
            conn[:section_drafts].where(id: stale.map { |r| r[:id] }).delete
          end
        end

        reply(cell, revision, deliverable, working, had_deliverable, had_working,
              coerced, consumed)
      end

      # The section's draft row by IDENTITY (the survivor AND every chain
      # member — a row stored under any of them is this section's row).
      def placed_row(cell, identity_ids)
        if cell[:kind] == "chapter"
          conn[:section_drafts].where(quest_id: quest_id,
                                      section_chapter_id: cell[:chapter_id]).first
        else
          conn[:section_drafts].where(quest_id: quest_id,
                                      section_question_id: identity_ids).first
        end
      end

      # Returns [row_or_nil, revision]: nil row = the insert happened here.
      # Runs INSIDE `with_quest_allocation_lock` (see the call site).
      def first_insert_placed(cell, identity_ids, deliverable, working)
        with_quest_allocation_lock do
          winner = placed_row(cell, identity_ids)
          if winner
            if byte_identical?(winner, deliverable, working)
              [winner, winner[:revision]]
            else
              [winner, update_placed(winner, cell, deliverable, working)]
            end
          else
            conn[:section_drafts].insert(
              {user_id: user_id, quest_id: quest_id, revision: 1,
               created_session_id: session.fetch(:id), bound_version_id: nil,
               updated_at: Time.now}.merge(identity_values(cell))
                                    .merge(region_values(deliverable, working))
            )
            [nil, 1]
          end
        end
      end

      # The regions the call carries (an omitted region stores nothing).
      def region_values(deliverable, working)
        {}.tap do |values|
          values[:deliverable] = deliverable unless deliverable.nil?
          values[:working] = working unless working.nil?
        end
      end

      # The carried regions byte-equal the stored row's — the duplicate
      # pair's loser with the SAME bytes writes nothing (no revision bump,
      # no updated_at churn); the omitted regions are never compared (they
      # are kept).
      def byte_identical?(row, deliverable, working)
        (deliverable.nil? || row[:deliverable] == deliverable) &&
          (working.nil? || row[:working] == working)
      end

      # The update path: each carried region replaces, the omitted are KEPT,
      # `revision + 1`, the row unbinds (D4: a bound section stays freely
      # revisable), and a question row found through a chain MEMBER is
      # re-pointed to the SURVIVOR's id (R2b). Returns the new revision.
      def update_placed(row, cell, deliverable, working)
        values = region_values(deliverable, working).merge(
          revision: row[:revision] + 1, bound_version_id: nil, updated_at: Time.now
        )
        values[:section_question_id] = cell[:question_id] if cell[:kind] == "question"
        conn[:section_drafts].where(id: row[:id]).update(values)
        values[:revision]
      end

      def identity_values(cell)
        if cell[:kind] == "chapter"
          {section_chapter_id: cell[:chapter_id]}
        else
          {section_question_id: cell[:question_id]}
        end
      end

      def reply(cell, revision, deliverable, working, had_deliverable, had_working,
                coerced, consumed)
        q = cell[:kind] == "question" ? " (Q#{cell[:question_seq]})" : ""
        parts = []
        parts << "deliverable #{deliverable.length} chars" unless deliverable.nil?
        parts << "deliverable kept" if deliverable.nil? && had_deliverable
        parts << "working #{working.length} chars" unless working.nil?
        parts << "working kept" if working.nil? && had_working
        consumed_note = consumed ? " — consumed the unplaced draft \"#{consumed}\"" : ""
        coercion_note = coerced ? " (body → deliverable)" : ""
        "section #{cell[:address]} \"#{cell[:title]}\"#{q} — revision #{revision} " \
          "written (#{parts.join(', ')})#{coercion_note}#{consumed_note}"
      end

      # UNPLACED (R1/R3): the call carries too little outline for a section —
      # staged under the key AS WRITTEN, never bound (a section is an outline
      # row), counted by the reader, consumed by a byte-identical placed
      # write. The reply says so VISIBLY and lists the outline's sections.
      def write_unplaced(key, deliverable, working)
        row = conn[:section_drafts].where(quest_id: quest_id, stage_key: key).first
        revision =
          if row
            update_unplaced(row, deliverable, working)
          else
            # THE FIRST INSERT UNDER THE ALLOCATION LOCK (the same law as the
            # placed write, keyed (quest_id, stage_key)): the duplicate
            # pair's loser re-reads INSIDE the lock; the winner's committed
            # row takes the update path (byte-identical → the no-op), only a
            # genuinely-absent key inserts — never a raw
            # uq_section_drafts_quest_stage violation.
            with_quest_allocation_lock do
              winner = conn[:section_drafts].where(quest_id: quest_id, stage_key: key).first
              if winner
                if byte_identical?(winner, deliverable, working)
                  winner[:revision]
                else
                  update_unplaced(winner, deliverable, working)
                end
              else
                conn[:section_drafts].insert(
                  {user_id: user_id, quest_id: quest_id, stage_key: key,
                   revision: 1, created_session_id: session.fetch(:id),
                   updated_at: Time.now}.merge(region_values(deliverable, working))
                )
                1
              end
            end
          end

        reader = Kquest::Queries::SectionDrafts.new(conn: conn)
                 .call(quest_id: quest_id, user_id: user_id)
        listing = reader[:sections].map do |c|
          qq = c[:kind] == "question" ? " (Q#{c[:question_seq]})" : ""
          "#{c[:address]} \"#{c[:title]}\"#{qq}"
        end
        more = reader[:more].positive? ? " (+#{reader[:more]} more)" : ""
        "staged UNPLACED under \"#{key}\" (revision #{revision}) — no section of " \
          "the outline is addressed by it; re-issue with section:\"<address>\". " \
          "SECTIONS: #{listing.join(', ')}#{more}"
      end

      # The unplaced update path: each carried region replaces, the omitted
      # are KEPT, `revision + 1`. Returns the new revision.
      def update_unplaced(row, deliverable, working)
        values = region_values(deliverable, working).merge(
          revision: row[:revision] + 1, updated_at: Time.now
        )
        conn[:section_drafts].where(id: row[:id]).update(values)
        values[:revision]
      end

      def refuse_bound(version)
        refuse("report_draft", "version-frozen", version: "version #{version}")
      end

      # The house labels: `v1` or `1` → sequence 1; nil for anything else.
      def version_seq(label)
        label.to_s.strip.match(/\Av?(\d+)\z/) && $1.to_i
      end
    end
  end
end
