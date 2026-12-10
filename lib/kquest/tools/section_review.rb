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
                                          "warrant are the machine's to judge, never yours"},
           "level" => {"type" => "string",
                       "description" => "\"chapter\" | \"report\" — the assembly levels, judged in their own " \
                                        "rounds (the route assembles them once their sections are " \
                                        "accepted); absent or \"section\" is a section round's verdict"}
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

        # (L1 — I65 ladder-assembly §S2.3, S-a) a NON-level round refuses a
        # level: call — the section arms follow byte-for-byte otherwise. The
        # LEVEL-UNJUDGED shape teaches the round's own ending; here the
        # wrong door is named before any resolution runs.
        state = section_review_state
        if level_round?(state)
          return execute_level(args, state)
        end
        if !args[:level].nil? && args[:level] != "section"
          refuse("section_review", "level-round-required", level: args[:level])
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
        # I66 §S2 (R3) — the band return rides the round's state through the
        # verdict (the record rewrites `section_review`; the carrier keys are
        # carried, never dropped).
        updated[:return_to] = state["return_to"] if state["return_to"]
        if state["entered_from_phase_id"]
          updated[:entered_from_phase_id] = state["entered_from_phase_id"]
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

      # ── THE LEVEL ARM (I65 `ladder-assembly` §S2.3; rulings R1–R8, S-b) ──
      #
      # A level round is a `verification` phase whose `section_review` state
      # carries `level` (and, for a chapter, `chapter`) and NO `section` —
      # the landed loop rows never match it. ONE verdict per round; a
      # `defects` verdict over {consistency, intent}; an entry carrying
      # `section:` names an ACCEPTED section OF THIS ROUND'S ASSEMBLED set
      # and re-opens it (the defect rows staged FIRST, then ONE update clears
      # accepted_at AND bound_version_id — `Queries::SectionReopen`); an
      # entry without one is the level's own (`level_defects`). An `accept`
      # over an unresolved MECHANICAL list is refused.
      LEVEL_KINDS = %w[consistency intent].freeze

      def level_round?(state)
        state.is_a?(Hash) && state["level"].is_a?(String) && !state["level"].empty?
      end

      def execute_level(args, state)
        level = state["level"]
        chapter = state["chapter"]
        assembled = state["assembled"].is_a?(Array) ? state["assembled"] : []
        mechanical = state["mechanical"].is_a?(Array) ? state["mechanical"] : []

        # (L2) S-b: the model's SECTION-shaped call inside a level round is
        # COERCED to the level's named-defect shape (the top-level `section`
        # as the default for every list item that carries none; an `accept`
        # so shaped is the level's accept); the reply names the coercion.
        coerced = false
        named_level = args[:level]
        if named_level.nil? || named_level == "section"
          if args[:section]
            coerced = true
            entries = args[:defects].is_a?(Array) ? args[:defects].map do |e|
              e.is_a?(Hash) && e[:section].nil? ? e.merge(section: args[:section]) : e
            end : nil
            verdict_infer = args[:verdict]
            verdict_infer = "defects" if verdict_infer.nil? && entries.is_a?(Array) && !entries.empty?
            args = args.merge(verdict: verdict_infer, defects: entries)
          end
        elsif named_level != level
          # the OTHER level named in this round
          refuse("section_review", "verdict-malformed",
                 defect: "level \"#{named_level}\" in a #{level} round")
        end

        # (L3) the verdict's shape (the landed coercion and verdict-malformed
        # arms; a level admits accept and defects over the two kinds).
        verdict = args[:verdict]
        unless %w[accept defects].include?(verdict)
          defect = verdict.nil? ? "no verdict and no defects list" : "verdict \"#{verdict}\""
          defect = "an accept carrying a defects list" if verdict == "accept" && args.key?(:defects)
          refuse("section_review", "verdict-malformed", defect: defect)
        end
        entries = args[:defects].is_a?(Array) ? args[:defects] : nil
        if verdict == "defects" && !entries
          refuse("section_review", "verdict-malformed", defect: "a defects value that is not a list")
        end

        # (L5) each entry: the kind vocabulary, the text, the section
        # resolution — the assembled set decides (a level defect re-opens an
        # ASSEMBLED section; anything else teaches why it is not one).
        entries&.each_with_index do |entry, i|
          kind = entry.is_a?(Hash) ? entry[:kind] : nil
          unless entry.is_a?(Hash) && LEVEL_KINDS.include?(kind)
            refuse("section_review", "level-kind", kind: kind.to_s, level: level)
          end
          unless entry[:text].is_a?(String) && !entry[:text].strip.empty?
            refuse("section_review", "verdict-malformed", defect: "defect #{i + 1} without text")
          end
          next unless entry[:section]

          input = entry[:section].to_s.strip
          located = Kquest::Queries::SectionLocator.call(conn: conn, quest_id: quest_id,
                                                         user_id: user_id, input: input)
          refuse("section_review", "unknown-section", section: input) if located.nil?
          refuse("section_review", "section-unplaced", section: input) if located.key?(:unplaced)
          cell = located[:cell]
          address = cell[:address]
          armed = assembled.find { |a| a.is_a?(Hash) && a["address"] == address }
          if armed.nil?
            refuse("section_review", "level-section-not-accepted",
                   section: address, title: cell[:title], level: level,
                   why: assembled_why(cell, level, chapter))
          end
          row = conn[:section_drafts].where(id: armed.fetch("draft_row_id")).first
          if row.nil?
            refuse("section_review", "level-section-not-accepted",
                   section: address, title: cell[:title], level: level,
                   why: "it has no draft")
          end
          if row[:revision] != armed.fetch("draft_revision")
            refuse("section_review", "section-revised", section: address,
                   now: row[:revision], armed: armed.fetch("draft_revision"))
          end
        end

        # (L4) ONE verdict per round — the ROUND's phase row FOR UPDATE lock
        # decides inside the harness's transaction (the landed racing law;
        # the racing loser of a same-batch pair reads the winner's verdict).
        conn[:phases].where(id: phase_id).for_update.first
        state = section_review_state
        if state.is_a?(Hash) && state["verdict"]
          refuse("section_review", "verdict-recorded", verdict: state["verdict"],
                 section: level == "chapter" ? chapter : "the report")
        end

        c = mechanical.count { |d| d["kind"] == "citation" }
        w = mechanical.count { |d| d["kind"] == "warrant" }

        # (L6) an accept over an unresolved MECHANICAL list teaches the list.
        if verdict == "accept" && !mechanical.empty?
          counts = Kquest::Queries::SectionReviewArm::MACHINE_KINDS.map do |k|
            n = mechanical.count { |d| d["kind"] == k }
            n.positive? ? "#{n} #{k}" : nil
          end.compact
          refuse("section_review", "mechanical-defects-open",
                 section: mechanical.first["section"] || (chapter || "the report"),
                 n: mechanical.size, revision: assembled.map { |a| a["draft_revision"] }.max || 1,
                 list: counts.join(", "))
        end

        # (I65-R22 — §S2.3 L3, the landed arm (7) in its LEVEL shape) a
        # defects verdict must carry a defect SOMEWHERE — never an empty
        # teaching (a clean mechanical list carries nothing for the round).
        if verdict == "defects" && entries.to_a.empty? && mechanical.empty?
          refuse("section_review", "verdict-malformed",
                 defect: "a defects verdict with an empty list on a clean mechanical list")
        end

        # (L7) RECORD — inside the harness's one transaction. The NAMED
        # entries re-open their sections through `SectionReopen` (the defect
        # rows staged FIRST, then ONE update clears both columns), grouped
        # by section in outline order; the un-named entries are the LEVEL's
        # (`level_defects`); either verdict writes verdict + verdict_level.
        named_rows = []
        if verdict == "defects"
          named = entries.select { |e| e[:section] }
          grouped = named.group_by do |e|
            armed = assembled.find { |a| a["address"] == e[:section].to_s.strip }
            armed.fetch("address")
          end
          order = assembled.map { |a| a["address"] }
          grouped.keys.sort_by { |addr| order.index(addr) }.each do |address|
            armed = assembled.find { |a| a["address"] == address }
            row = conn[:section_drafts].where(id: armed.fetch("draft_row_id")).first
            list = grouped.fetch(address).map { |e| {kind: e[:kind], text: e[:text]} }
            Kquest::Queries::SectionReopen.call(conn: conn, user_id: user_id,
                                                quest_id: quest_id, phase_id: phase_id,
                                                row: row, entries: list)
            named_rows << {address: address, title: armed["title"], entries: list}
          end
        end
        un_named = verdict == "defects" ? entries.reject { |e| e[:section] }
                                        .map { |e| {"kind" => e[:kind], "text" => e[:text]} } : []
        record_level_verdict!(state, level, chapter, verdict, un_named)

        level_reply(level, chapter, verdict, assembled, mechanical, c, w,
                    named_rows, un_named, coerced)
      end

      # The %{why} values of level-section-not-accepted (§S1), from the
      # section's READER state — never guessed: undrafted · drafted-unaccepted
      # · escalated · another chapter, in that order.
      def assembled_why(cell, level, chapter)
        return "it has no draft" unless cell[:row_id]

        # An ACCEPTED section the round did not assemble is one of ANOTHER
        # chapter's (a report round assembles every accepted section — the
        # case cannot arise there); the accepted-but-not-assembled reading
        # says so in the frozen vocabulary.
        return "it is escalated" if cell[:escalated]

        # I65 judge hold F4: a RETURN (the discarded expression read an accepted section of
        # another chapter as drafted-unaccepted); the escalated arm is read FIRST.
        return "it belongs to another chapter" if cell[:state] == "accepted"

        "it is drafted-unaccepted"
      end

      # The verdict into the LEVEL's phase row: verdict + verdict_level (the
      # verdicts map stays empty — one verdict per round; the named sections'
      # re-open is legible from the minted revise's `reopened_by`, never
      # duplicated here). I65-R13's sibling: the UN-NAMED list rides the
      # round's state as `level_defects` — the redraft's mint and the return
      # pick read it from HERE (R1: the list is served once, by the unscoped
      # redraft round, then the level re-runs). The landed record never
      # wrote it, so the redraft was unreachable (the level-redraft row
      # itself never fired before R12 — the first exercise of the route
      # found both).
      def record_level_verdict!(state, level, chapter, verdict, un_named)
        merged = (state || {}).slice("level", "chapter", "assembled", "mechanical")
        merged["level_defects"] = un_named unless un_named.empty?
        merged["verdict"] = verdict
        merged["verdict_level"] = level
        conn[:phases].where(id: phase_id).update(
          result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                             JSON.generate("section_review" => merged))
        )
        nil
      end

      # The level's ONE-line reply (§S1). %{level} = `chapter <address>
      # "<title>"` or `the report`; %{next} is the boundary's pick, read from
      # the SAME owed reader the mint uses (GuardValues).
      def level_reply(level, chapter, verdict, assembled, mechanical, c, w,
                      named_rows, un_named, coerced)
        name = if level == "chapter"
                 title = conn[:chapters].where(quest_id: quest_id,
                                              position: chapter.to_i).get(:title) || chapter
                 "chapter #{chapter} \"#{title}\""
               else
                 "the report"
               end
        if verdict == "accept"
          list_addrs = assembled.map { |a| a["address"] }
          shown = list_addrs.first(20)
          list = " (#{shown.join(', ')})"
          list += " (+#{list_addrs.size - shown.size} more)" if list_addrs.size > shown.size
          "#{name} assembled and ACCEPTED — #{assembled.size} accepted section(s)#{list}; " \
            "mechanical checks: #{c} citation, #{w} warrant; model defects this round: none; " \
            "#{level_next(level)}"
        else
          mine = LEVEL_KINDS.map do |k|
            n = named_rows.flat_map { |r| r[:entries] }.count { |e| e[:kind].to_s == k } +
                un_named.count { |e| e["kind"] == k }
            n.positive? ? "#{n} #{k}" : nil
          end.compact
          named = named_rows.map do |r|
            counts = r[:entries].group_by { |e| e[:kind] }
                                .map { |k, es| "#{k} \u00d7#{es.size}" }.join(", ")
            n = r[:entries].size
            "#{r[:address]} \"#{r[:title]}\" (#{n} defect#{n == 1 ? '' : 's'}: #{counts})"
          end.join(", ")
          redraft = un_named.empty? ? "" : " — a drafting round follows"
          line = "#{name} — verdict: defects — mechanical (the machine's): #{c} citation, " \
                 "#{w} warrant; model (yours): #{mine.empty? ? 'none' : mine.join(', ')}"
          line += " — RE-OPENED: #{named} — their loops re-enter at a synthesis revise" unless named.empty?
          line += "; un-named (the level's): #{un_named.size}#{redraft}" unless un_named.empty?
          line += " (coerced to the #{level} round's verdict: a section-shaped call)" if coerced
          line
        end
      end

      # The boundary's pick, from the same owed reader the mint uses — the
      # chapter-next mint picks the next owed chapter, else the report round
      # assembles (I65-R9); the report's accept binds the accepted set when
      # the standing version is stale, else the quest's closing audit.
      def level_next(level)
        # GuardValues rides inside phase_runner.rb (a nested class, not a
        # Zeitwerk path): load the runner before the reply reads the owed
        # facts (the mint's own reader).
        unless defined?(Kquest::Orchestrator::GuardValues)
          require_relative "../orchestrator/phase_runner"
        end
        values = Kquest::Orchestrator::GuardValues.new(
          conn: conn, quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: phase_id).first,
          config: {engine: {}, tools: {}, process: {}, stop_rules: []},
          session_id: nil, watcher: nil
        )
        if level == "chapter"
          values.value("v_chapters_to_assemble").positive? ? "the next chapter assembles" : "the report assembles"
        elsif values.value("v_stale_standing").positive?
          "the accepted set binds"
        else
          "the quest's closing audit follows"
        end
      end
    end
  end
end
