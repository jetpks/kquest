# frozen_string_literal: true

require_relative "report_binding"
require_relative "claim_grade"

module Kquest
  module Queries
    # THE MECHANICAL ARM of `section_review` (I64 `section-review`, ENTRY 2 arc 4;
    # θ note §2.7 — "mechanical before judgment, always"; BRIEF §6 L8, L25).
    #
    # THIS FILE IS THE SPEC SEAT'S REFERENCE IMPLEMENTATION (standing correction
    # (28), I63 E35): the lane lands it under lib/kquest/queries/ as it stands —
    # the citation half RE-USES the landed binder's pass (`ReportBinding#bind`,
    # never re-built: the pass raises on the FIRST unresolved ordinal, so the
    # arm masks each ordinal it records and binds again — bounded by the number
    # of distinct ordinals in the deliverable); the warrant half is BLOCK-LEVEL
    # (§G4 R7): an ASSERTION UNIT is one non-heading block of the deliverable
    # (a paragraph or a list-item block); it is WARRANTED iff it carries at
    # least one `[^n]` whose source anchors at least one claim of THIS quest
    # (evidence on that source → a `supports` edge) whose `ClaimGrade` grade is
    # not `open`. The arm records ONLY `citation` and `warrant` defects — the
    # model is never asked whether a citation resolves or a warrant exists; it
    # judges `rival`, `intent`, `prose`, `consistency` (§G4 R4).
    #
    # WHAT THE ARM NEVER DOES: it edits nothing, it reads nothing from the
    # working container (L25 — the container cannot mint claims), and it never
    # raises: a defect is a typed row, never a refusal (the refusal belongs to
    # the verdict that ignores it — `mechanical-defects-open`).
    #
    # THE EXEMPTIONS, BY MEASUREMENT (§G4 R7's obligation; the numbers are in
    # Grounds §G2, D-item D-W): a block that is a HEADING, a footnote
    # DEFINITION (`[^n]: …` — the binder renders those), an HTML comment or a
    # RULE (`---`) carries no assertion and is never flagged; and the UNCITED
    # check (never the anchored checks) skips THE OPENER — the deliverable's
    # first assertion block: the landed drafts open a section by restating its
    # question or its one-line answer, a frame the outline and the intent
    # already supply — and a LEAD-IN, a block whose last line ends with a
    # colon (it introduces the cited block that follows). Measured over the
    # two real bound artifacts (60 sections, 315 blocks): 58 flags before the
    # exemptions, of which 21 were openers, 2 rules and 3 lead-ins — 32 after,
    # each an uncited assertion by the letter (a summary or topic paragraph, a
    # bold-lead claim paragraph, one cited block anchoring no claim, two
    # transcribed kb: hashes).
    class SectionReviewArm
      KINDS = %w[citation warrant rival intent prose consistency].freeze
      MACHINE_KINDS = %w[citation warrant].freeze
      MODEL_KINDS = %w[rival intent prose consistency].freeze

      BLOCK_SPLIT = /\n[ \t]*\n/
      HEADING = /\A[ \t]{0,3}\#{1,6}[ \t]/.freeze
      FOOTNOTE_DEFINITION = /\A[ \t]*\[\^[0-9]+\]:/.freeze
      HTML_COMMENT = /\A[ \t]*<!--/.freeze
      RULE = /\A[ \t]*(-{3,}|\*{3,}|_{3,})[ \t]*\z/.freeze
      LOCATE_CHARS = 72

      # THE MACHINE DEFECT LINES (typed rows, never refusals — the census never
      # counts them; §S1 pins their bytes).
      HASH_LINE = "a kb: hash is transcribed in the deliverable — the model never " \
                  "transcribes hashes; cite the source's corpus ordinal [^n] (the C<n> " \
                  "staging ordinal source_list shows)".freeze
      ALIAS_LINE = "[^%{alias}] is an alias (an evidence, claim or handle id), not a " \
                   "corpus ordinal — cite the source's [^n]; an assertion is bound to a " \
                   "claim through that citation, never by naming the claim".freeze
      UNRESOLVED_LINE = "[^%{n}] does not resolve — the quest's staged corpus holds %{held} " \
                        "sources (ordinals 1..%{held}) and the import manifest %{imports} " \
                        "more; cite inside that range or stage the source first".freeze
      UNCITED_LINE = "assertion %{i} (%{locate}) carries no citation — every assertion in " \
                     "the deliverable is bound to a claim through the source it cites; cite " \
                     "the reading's corpus ordinal [^n] or cut the assertion".freeze
      UNANCHORED_LINE = "%{cites} (%{locate}) anchor no claim of this quest — an assertion " \
                        "is bound to a claim by citing a source whose reading SUPPORTS one " \
                        "(evidence_add); cite such a source or cut the assertion".freeze
      OPEN_LINE = "%{cites} (%{locate}) anchor only OPEN claims — no terminal, no closed " \
                  "derivation; settle the claim first (a typed terminal or a derivation) " \
                  "or cut the assertion".freeze

      def initialize(conn:)
        @conn = conn
      end

      # → Array<Hash {kind:, text:}> — the typed mechanical list, in document
      # order (the citation defects, then the warrant defects block by block).
      def call(user_id:, quest_id:, phase_id:, deliverable:)
        @binder = ReportBinding.new(conn: @conn)
        @index = @binder.citation_index(user_id: user_id, quest_id: quest_id)
        @manifest = @binder.import_manifest(nil, phase_id: phase_id)
        body = deliverable.to_s
        citation_defects(user_id: user_id, quest_id: quest_id, phase_id: phase_id, body: body) +
          warrant_defects(quest_id: quest_id, body: body)
      end

      private

      # ── the citation half: the landed pass, re-used ─────────────────────

      def citation_defects(user_id:, quest_id:, phase_id:, body:)
        out = []
        if body.match?(ReportBinding::HASH_TOKEN)
          out << {kind: "citation", text: HASH_LINE}
        end
        if (alias_id = ReportBinding.alias_marker(body))
          out << {kind: "citation", text: format(ALIAS_LINE, alias: alias_id)}
        end
        scratch = body.dup
        # Bounded by the number of DISTINCT ordinals: every pass masks one
        # failing ordinal, and a masked token never resolves again.
        body.scan(ReportBinding::ORDINAL_TOKEN).map { |t| t[0].to_i }.uniq.size.times do
          begin
            @binder.bind(user_id: user_id, quest_id: quest_id, version_row: nil,
                         phase_id: phase_id, body: scratch)
            break
          rescue Kquest::Engine::Error => e
            m = e.message.match(/\Acitation \[\^([0-9]+)\] does not resolve\z/)
            raise unless m

            n = m[1]
            out << {kind: "citation",
                    text: format(UNRESOLVED_LINE, n: n, held: @index.size, imports: @manifest.size)}
            scratch = scratch.gsub("[^#{n}]", "[^masked]")
          end
        end
        out
      end

      # ── the warrant half: block-level (§G4 R7) ──────────────────────────

      # The blocks that carry assertions.
      def blocks_of(body)
        body.split(BLOCK_SPLIT).map(&:strip).reject do |block|
          block.empty? || block.match?(HEADING) || block.match?(FOOTNOTE_DEFINITION) ||
            block.match?(HTML_COMMENT) || block.match?(RULE)
        end
      end

      def locate(block)
        opener = block.gsub(/\s+/, " ")[0, LOCATE_CHARS]
        "#{opener}#{opener.length >= LOCATE_CHARS ? '…' : ''}"
      end

      # source_id → [claim_id, …] anchored through a `supports` edge on
      # evidence read from that source (the landed relation names).
      def anchored_claims(source_ids)
        return {} if source_ids.empty?

        @conn[:evidence_edges]
          .where(relation: "supports")
          .join(:evidence, Sequel[:evidence][:id] => Sequel[:evidence_edges][:evidence_id])
          .where(Sequel[:evidence][:source_id] => source_ids)
          .distinct
          .select(Sequel[:evidence][:source_id], Sequel[:evidence_edges][:claim_id])
          .to_a
          .group_by { |r| r[:source_id].to_s }
          .transform_values { |rows| rows.map { |r| r[:claim_id].to_s } }
      end

      def grades(quest_id)
        ClaimGrade.new(conn: @conn).rows(quest_id: quest_id)
                   .to_h { |r| [r[:claim_id].to_s, r[:grade]] }
      end

      def warrant_defects(quest_id:, body:)
        anchored = anchored_claims(@index.map { |s| s[:id] })
        grade_of = grades(quest_id)
        blocks_of(body).each_with_index.filter_map do |block, i|
          tokens = block.scan(ReportBinding::ORDINAL_TOKEN).map { |t| t[0].to_i }.uniq
          if tokens.empty?
            # D-W: the opener and a lead-in are frames, not assertions — the
            # anchored checks below still read a frame that DOES cite.
            next if i.zero? || block.rstrip.end_with?(":")

            next {kind: "warrant", text: format(UNCITED_LINE, i: i + 1, locate: locate(block))}
          end

          # Unresolved ordinals are the citation arm's findings; the warrant
          # half reads only ordinals this quest's corpus holds — and a block
          # whose citations are ALL unresolved is the citation half's finding
          # alone (one teaching per defect, never a duplicate warrant row).
          held = tokens.select { |n| n.between?(1, @index.size) }
          next if held.empty?
          anchored_ids = held.flat_map { |n| anchored[@index[n - 1][:id].to_s] || [] }.uniq
          warranted = anchored_ids.any? { |cid| grade_of[cid] && grade_of[cid] != "open" }
          next if warranted

          cites = "citation#{tokens.size == 1 ? '' : 's'} #{tokens.map { |n| "[^#{n}]" }.join(', ')}"
          args = {cites: cites, locate: locate(block)}
          if anchored_ids.empty?
            {kind: "warrant", text: format(UNANCHORED_LINE, **args)}
          else
            {kind: "warrant", text: format(OPEN_LINE, **args)}
          end
        end
      end
    end
  end
end
