# frozen_string_literal: true

require "json"

module Kquest
  module Tools
    # THE VERIFIER'S ONLY VERB (I64 `section-review`, ENTRY 2 arc 4; θ note
    # §2.7 — the accept ladder; BRIEF §6 L8, L9, L12). `section_review`
    # records ONE verdict per section per round — `accept`, or `defects` as a
    # typed list over the four MODEL kinds — and never a draft edit. The
    # MECHANICAL half (citation, warrant) is the machine's: the arm
    # (`Queries::SectionReviewArm`) runs at the mint of a scoped round and
    # its typed list rides `phases.result.section_review.mechanical` into
    # the model's first turn (L8); a call from a round whose boundary state
    # does not cover (section, revision) runs the SAME arm at the call — the
    # law never depends on which round the model judged from.
    #
    # THE RACING LAW (R8/D7): one verdict per SECTION per round, decided
    # INSIDE the harness's transaction — the loser of a same-batch pair on
    # ONE section reads the winner's verdict and refuses
    # `verdict-recorded`; on two sections both record. An acceptance is
    # written with `WHERE accepted_at IS NULL` and a 0-row update re-reads
    # (`section-accepted`) — the list and `accepted_at` are never both.
    #
    # THE ECHO (R6/D11): a `citation`/`warrant` entry in the model's list is
    # the machine's to judge — against a NON-EMPTY mechanical list it is
    # DROPPED, never recorded (the reply names the drop); against an EMPTY
    # one it is refused `machine-only-defect`. `defects=[]` on a dirty arm
    # is ACCEPTED (the machine's rows stand).
    class SectionReview < Base
      tool_name "section_review"

      parameters do
        {"type" => "object",
         "properties" => {
           "section" => {"type" => "string",
                         "description" => "the section under review: its dotted address (\"2.1\"), " \
                                          "its Q<n> alias, or the question's/chapter's uuid — exactly " \
                                          "as the round's SECTION line lists them"},
           "verdict" => {"type" => "string",
                         "description" => "\"accept\", or \"defects\" — a call carrying a non-empty " \
                                          "defects list with no verdict is inferred a defects verdict"},
           "defects" => {"type" => "array",
                         "description" => "with verdict:\"defects\": [{kind, text}] where kind is one " \
                                          "of rival, intent, prose, consistency — citation and " \
                                          "warrant are the machine's to judge, never yours"}
         },
         "required" => []}
      end

      def mutates? = true

      def execute(**args)
        # (1) A section's draft is reviewed from a VERIFICATION phase
        # (L12: synthesis never reviews its own draft; verification never edits).
        phase = conn[:phases].where(id: phase_id).first
        if phase && phase.fetch(:kind) != "verification"
          refuse("section_review", "phase-not-verification",
                 phase: "#{phase.fetch(:kind)}(#{phase.fetch(:round_no)}/" \
                        "#{phase.fetch(:attempt_no)})")
        end

        # (2) The address resolves through the ONE locator (R9/D9).
        input = args[:section].to_s.strip
        located = Kquest::Queries::SectionLocator.call(conn: conn, quest_id: quest_id,
                                                       user_id: user_id, input: input)
        if located.nil?
          refuse("section_review", "unknown-section", section: input)
        end
        if located.key?(:unplaced)
          refuse("section_review", "section-unplaced", section: input)
        end
        cell = located[:cell]
        row = draft_row(cell, located[:identity_ids])
        unless row
          refuse("section_review", "section-undrafted", section: cell[:address],
                                                           title: cell[:title])
        end
        if row[:accepted_at]
          # A verdict ALREADY standing for this section in THIS round teaches
          # one-verdict-per-round even over an acceptance (the racing loser
          # of a same-batch accept reads the winner's verdict — AC5's pinned
          # byte); an acceptance with NO verdict this round is the frozen
          # section-accepted case (a verdict landed in a PRIOR round).
          state = section_review_state
          if (prior = verdict_of(state, cell[:address]))
            refuse("section_review", "verdict-recorded", verdict: prior,
                                                         section: cell[:address])
          end
          refuse("section_review", "section-accepted", section: cell[:address],
                                                       title: cell[:title],
                                                       revision: row[:revision])
        end

        # (3) The verdict's shape (the natural shape is accepted; the
        # coercion is noted in the reply — the house principle).
        coerced = !args.key?(:verdict) && args[:defects].is_a?(Array) && !args[:defects].empty?
        verdict = coerced ? "defects" : args[:verdict]
        unless %w[accept defects].include?(verdict)
          defect = verdict.nil? ? "no verdict and no defects list" : "verdict \"#{verdict}\""
          defect = "an accept carrying a defects list" if verdict == "accept" && args.key?(:defects)
          refuse("section_review", "verdict-malformed", defect: defect)
        end
        entries = args[:defects].is_a?(Array) ? args[:defects] : nil
        if verdict == "defects" && !entries
          refuse("section_review", "verdict-malformed", defect: "a defects value that is not a list")
        end
        if entries
          entries.each_with_index do |entry, i|
            kind = entry.is_a?(Hash) ? entry[:kind] : nil
            # The SHAPE admits all six kinds: a machine-kind entry passes
            # shape and is decided by the machine-only law below (dropped
            # beside a standing list, refused against a clean one); "tone"
            # is nobody's kind.
            unless entry.is_a?(Hash) && Kquest::Queries::SectionReviewArm::KINDS.include?(kind)
              refuse("section_review", "verdict-malformed",
                     defect: "defect #{i + 1} kind #{kind.inspect} is not one of " \
                             "rival, intent, prose, consistency")
            end
            unless entry[:text].is_a?(String) && !entry[:text].strip.empty?
              refuse("section_review", "verdict-malformed", defect: "defect #{i + 1} without text")
            end
          end
        end

        # (4) ONE verdict per SECTION per round (R8/D7): the ROUND's phase
        # row FOR UPDATE lock decides INSIDE the harness's transaction — it
        # serializes BOTH the verdict decision and the verdicts map's
        # read-merge-write, so the loser of a same-batch pair on ONE section
        # waits here, reads the winner's COMMITTED verdict and refuses
        # verdict-recorded, while the same-batch pair on TWO sections
        # records both (each sees only the other's entry, never loses it).
        conn[:phases].where(id: phase_id).for_update.first
        state = section_review_state
        round_scope = state && state["section"]
        prior = verdict_of(state, cell[:address])
        if prior
          refuse("section_review", "verdict-recorded", verdict: prior,
                                                        section: cell[:address])
        end

        # (5) The mechanical list for (this draft row, its CURRENT revision):
        # the boundary state covers it on a scoped round; the SAME arm runs
        # at the call otherwise (an unscoped round, or another section).
        armed_revision = state && state["section"] == cell[:address] &&
                         state["draft_row_id"] == row[:id] ? state["draft_revision"] : nil
        if armed_revision && armed_revision != row[:revision]
          refuse("section_review", "section-revised", section: cell[:address],
                                                      now: row[:revision],
                                                      armed: armed_revision)
        end
        mechanical = if armed_revision
                       state["mechanical"].is_a?(Array) ? state["mechanical"] : []
                     else
                       run_mechanical!(row)
                     end
        c = mechanical.count { |d| d["kind"] == "citation" }
        w = mechanical.count { |d| d["kind"] == "warrant" }

        # (6) The machine's kinds are never the model's (R6/D11): dropped
        # beside a standing list, refused against a clean one.
        echo = entries.to_a.select { |e| Kquest::Queries::SectionReviewArm::MACHINE_KINDS.include?(e[:kind]) }
        model = entries.to_a.reject { |e| Kquest::Queries::SectionReviewArm::MACHINE_KINDS.include?(e[:kind]) }
        if echo.any? && mechanical.empty?
          refuse("section_review", "machine-only-defect", kind: echo.first[:kind])
        end

        # (7) A defects verdict must carry a defect SOMEWHERE (the machine's
        # or the model's — never an empty teaching).
        if verdict == "defects" && model.empty? && mechanical.empty?
          refuse("section_review", "verdict-malformed",
                 defect: "a defects verdict with an empty list on a clean mechanical list")
        end

        # (8) An accept over unresolved mechanical defects teaches the list.
        if verdict == "accept"
          open = open_machine_rows(row)
          unless open.empty?
            counts = Kquest::Queries::SectionReviewArm::MACHINE_KINDS.map do |k|
              "#{open.count { |r| r[:kind] == k }} #{k}"
            end
            refuse("section_review", "mechanical-defects-open",
                   section: cell[:address], n: open.size, revision: row[:revision],
                   list: counts.join(", "))
          end
        end

        # (9) RECORD — the accept's UPDATE carries the guard so the racing
        # loser of two accepts re-reads `section-accepted`; the model rows
        # and the phase's verdict land in the SAME transaction (L8/L9).
        if verdict == "accept"
          updated = conn[:section_drafts]
                    .where(id: row[:id], accepted_at: nil)
                    .update(accepted_at: Sequel.lit("now()"), updated_at: Sequel.lit("now()"))
          if updated.zero?
            fresh = conn[:section_drafts].where(id: row[:id]).first
            refuse("section_review", "section-accepted", section: cell[:address],
                                                         title: cell[:title],
                                                         revision: fresh&.fetch(:revision))
          end
        else
          model.each do |entry|
            conn[:section_defects].insert(
              user_id: user_id, quest_id: quest_id, section_draft_id: row[:id],
              draft_revision: row[:revision], kind: entry[:kind], text: entry[:text],
              raised_by_phase_id: phase_id, raised_by: "model"
            )
          end
        end
        record_verdict!(cell[:address], verdict, round_scope)

        reply_for(cell, verdict, row, c, w, model, echo, coerced)
      end

      private

      # The section's draft row by IDENTITY (the survivor AND every chain
      # member — one row per section, D1).
      def draft_row(cell, identity_ids)
        scope = if cell[:kind] == "chapter"
                  conn[:section_drafts].where(quest_id: quest_id,
                                              section_chapter_id: cell[:chapter_id])
                else
                  conn[:section_drafts].where(quest_id: quest_id,
                                              section_question_id: identity_ids)
                end
        scope.order(Sequel.desc(:revision)).first
      end

      # The boundary phase's `section_review` state (D12) — read as TEXT and
      # JSON-parsed (the jsonb→ruby typing varies by connection).
      def section_review_state
        text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
        return nil unless text

        JSON.parse(text)["section_review"]
      rescue JSON::ParserError
        nil
      end

      # The verdict ALREADY recorded for the address this round: the
      # verdicts map's entry, else the round's own when its scope names it.
      def verdict_of(state, address)
        return nil unless state

        verdicts = state["verdicts"].is_a?(Hash) ? state["verdicts"] : {}
        return verdicts[address] if verdicts.key?(address)

        state["verdict"] if state["verdict_section"] == address
      end

      # The SAME arm at the call (D3): supersede the draft's still-open
      # older list, run the arm, insert the machine rows (raised_by
      # "machine", raised_by_phase_id THIS round's phase). The mint of a
      # scoped round runs the identical shape (phase_runner).
      def run_mechanical!(row)
        conn[:section_defects].where(section_draft_id: row[:id], resolved_at: nil)
                              .update(resolved_at: Time.now, resolution: "superseded")
        arm = Kquest::Queries::SectionReviewArm.new(conn: conn)
        list = arm.call(user_id: user_id, quest_id: quest_id, phase_id: phase_id,
                        deliverable: row[:deliverable].to_s)
        list.each do |defect|
          conn[:section_defects].insert(
            user_id: user_id, quest_id: quest_id, section_draft_id: row[:id],
            draft_revision: row[:revision], kind: defect[:kind], text: defect[:text],
            raised_by_phase_id: phase_id, raised_by: "machine"
          )
        end
        list.map { |d| {"kind" => d[:kind].to_s, "text" => d[:text]} }
      end

      # The machine's unresolved rows at the draft's CURRENT revision (the
      # open list is the current revision's — D2).
      def open_machine_rows(row)
        conn[:section_defects]
          .where(section_draft_id: row[:id], resolved_at: nil, raised_by: "machine",
                 draft_revision: row[:revision])
          .order(:created_at, :id).to_a
      end

      # The verdict into the phase's state (D12): the verdicts map gains the
      # address; the ROUND's own verdict + verdict_section move only when
      # the verdict is the scoped section's (an off-task verdict inside a
      # scoped round is recorded but never CLOSES the scoped round — D7's
      # wedge), or the round is unscoped (the last recorded).
      def record_verdict!(address, verdict, round_scope)
        state = section_review_state || {}
        verdicts = state["verdicts"].is_a?(Hash) ? state["verdicts"].dup : {}
        verdicts[address] = verdict
        updated = {section: state["section"], draft_row_id: state["draft_row_id"],
                   draft_revision: state["draft_revision"], mechanical: state["mechanical"],
                   verdicts: verdicts}.compact
        if round_scope.nil? || round_scope == address
          updated[:verdict] = verdict
          updated[:verdict_section] = address
        end
        conn[:phases].where(id: phase_id).update(
          result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                             JSON.generate("section_review" => updated))
        )
        nil
      end

      def reply_for(cell, verdict, row, c, w, model, echo, coerced)
        q = cell[:kind] == "question" ? " (Q#{cell[:question_seq]})" : ""
        head = "section #{cell[:address]} \"#{cell[:title]}\"#{q}"
        if verdict == "accept"
          "#{head} accepted at revision #{row[:revision]} — mechanical checks: " \
            "#{c} citation, #{w} warrant; model defects this round: none; the loop returns"
        else
          mine = Kquest::Queries::SectionReviewArm::MODEL_KINDS.map do |k|
            n = model.count { |e| e[:kind] == k }
            n.positive? ? "#{n} #{k}" : nil
          end.compact
          line = "#{head} — verdict: defects at revision #{row[:revision]} — mechanical " \
                 "(the machine's): #{c} citation, #{w} warrant; model (yours): " \
                 "#{mine.empty? ? 'none' : mine.join(', ')}; " \
                 "the next round is a synthesis revise of this section"
          if echo.any?
            kinds = Kquest::Queries::SectionReviewArm::MACHINE_KINDS.select do |k|
              echo.any? { |e| e[:kind] == k }
            end.join(", ")
            line += " — dropped #{echo.size} machine-kind entries from your list " \
                    "(#{kinds}): the graph-side checks are the machine's and its rows already stand"
          end
          line += " (verdict inferred: defects)" if coerced
          line
        end
      end
    end
  end
end
