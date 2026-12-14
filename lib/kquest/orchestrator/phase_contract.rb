# frozen_string_literal: true

require_relative "../tools"
require_relative "phase_runner"

module Kquest
  module Orchestrator
    # Prompt assembly (I06 §10.1, R-063): every phase prompt is ASSEMBLED at
    # session start from exactly FOUR parts, nothing else —
    #   1. the phase-kind task text (the seeded `phase_task_text.<kind>`
    #      tool_config rows, transcribed from I06 §9's Task lines),
    #   2. quest-local law overlay text (`quests.process_config["overlays"]`:
    #      an array of {name, phase_kinds, text} — applied ONLY to their
    #      target kinds; overlays TEACH, never widen gates),
    #   3. the status/gate surface (exactly the I05 parity fields +
    #      `quest_status` — the agent sees exactly what the gate enforces),
    #   4. boundary state (frontier top / unmined list / mass snapshot / the
    #      carried stop markers).
    # NEVER in a prompt: model/config identity strings (E-NOECHO — the
    # LoopDriver enforces), report bodies (I02 DR-11), stale artifacts. An
    # assembled prompt is a pure function of durable state + then-current
    # config (L13: config reads live at boundaries).
    class PhaseContract
      # The per-session turn cap — a BACKSTOP, never the bound (I04 DR-14, I31
      # `turn-cap-and-wall`; operator ruling 2026-12-05: "we should raise the
      # turn cap to 128 as well. the bounding shouldn't be turns, it should be
      # the context window" / "finishers cap riding to 128 yes"). 64 ended four
      # of 28 live sessions before any reached the wall; the context wall
      # (FM-02 hard) is the bound for EVERY kind — the finishers ride the same
      # cap. The quest-local `phase.max_turns` override keeps its shape.
      DEFAULT_MAX_TURNS = 128

      # The THREE-ZERO DEFINITIONS (I06-RS A4 — defined ONCE here;
      # RepairContract and the turn-end remediation message reference this
      # constant, never re-word it). This is the round-4 misdefinition case
      # killed at the root: the model read `bare_claims=2` as "claims lacking
      # a source anchor" (that's `unreferenced`) and dismissed it — the
      # definitions ride EVERY phase prompt and every remediation.
      THREE_ZERO_DEFINITIONS =
        "bare_claims = a claim with NO terminal, NO derives_from edge, and NO open " \
        "frontier entry — neither terminated, nor derived, nor marked open work; " \
        "unreferenced = a claim with NO evidence anchor; dual_arm_claims = a claim " \
        "carrying BOTH a terminal AND derives_from edges — a claim " \
        "TERMINATES or DERIVES, never both (clear the terminal via claim_set first)".freeze

      # THE PARENT-COUNT LAW (I60 D4 — amended 2026-12-08, operator ruling (b);
      # a logged instrument change): the fourth zero rides BESIDE the frozen
      # definitions — byte-identity is the one-definition law (I06-RS A4:
      # this constant is "never re-word it"), so the new condition is its own
      # constant, rendered right after the definitions in every home that
      # prints them (status_surface, terminal_remediation, and
      # RepairContract#zero_laws).
      UNDER_PARENTED_LAW =
        "under_parented = a claim whose derivation kind is synthesis or accumulation with " \
        "FEWER than two derives_from parents — the kind asserts two or more lines " \
        "(edge_add accepts the kind on a first parent and names the count; add the rest " \
        "before the boundary, or re-declare restatement on the existing edge)".freeze

      # ── the turn-end three-zeros guard (I06-RS A4) ────────────────────

      # The remediation cap: quest-local (`process_config["phase.repair_teach_
      # cap"]`, an Integer) or the design default 2. Bounded remediation —
      # past the cap the terminal is accepted and the boundary refuses
      # exactly as today (graph_invalid stop-loud).
      REPAIR_TEACH_CAP_KEY = "phase.repair_teach_cap".freeze
      REPAIR_TEACH_CAP_DEFAULT = 2

      # The LoopDriver's respond_to?-guarded seam (the FM-27 teachable-moment
      # shape): consulted BEFORE a phase-ending terminal is accepted.
      #
      # I56 `stop-dial-conformance` (§S5.1): the IN-TURN FINISH REFUSAL comes
      # FIRST — before the zeros logic, so the zeros cap cannot let an
      # artifact-less terminal through. When the round's kind is `synthesis`
      # and NO standing bound version exists for the quest, the refusal rides
      # this seam (a USER message, a durable transcript `teaching` line, an
      # assurance alert) and the loop CONTINUES — the model is told the
      # finish condition while it can still act, which is the depth-synthesis
      # finding's whole point (the correct refusal used to be emitted only
      # after the attempt could no longer be saved). UNBOUNDED: the context
      # window is the bound (BRIEF §6 L16) — `repair_teach_cap` bounds the
      # zeros arm, never this one; `verification` is NEVER refused in-turn
      # (its artifact is the runner's, landed after the loop — an arm there
      # would refuse forever), and work kinds, BriefingContract and
      # RepairContract have no arm. The predicate is ONE:
      # `standing_bound_version?` — the synthesis arm of the runner's
      # `terminal_artifact?`, never a second SQL copy; `mark_phase!` remains
      # the write-time backstop (§S5.3 item 5).
      def terminal_remediation
        # I64 D8 — the scoped verification round's IN-TURN refusal (the
        # finish-refusal precedent, UNBOUNDED): a scoped round ends only
        # with a verdict on the scoped section; a text-only ending before a
        # verdict is refused while the model can still act. A STALE draft is
        # exempt (the boundary re-arms at the new revision — nothing to
        # judge here).
        if @phase&.fetch(:kind) == "verification"
          state = section_review_state
          # I65 §S1/AC2 — a verdict-less LEVEL round is refused in-turn
          # (LEVEL-UNJUDGED; the section-unjudged shape).
          if level_round_state?(state) && state["verdict"].nil?
            return Kquest::Tools::Texts.refusal("section_review", "level-unjudged",
                                                level: state["level"])
          end
          if scoped_section_review?(state) && !scoped_verdict?(state) && !scoped_stale?(state)
            return Kquest::Tools::Texts.refusal("section_review", "section-unjudged",
                                                section: state["section"])
          end
        end

        if @phase&.fetch(:kind) == "synthesis" &&
           !repair_runner.standing_bound_version?(quest_id: quest_id)
          # I66 §S2 (R5) — a SCOPED synthesis round ends with its section's
          # DRAFT; the UNSCOPED round keeps I56's refusal byte-identical.
          state = section_review_state
          scoped = scoped_section_review?(state) ? section_cell(state["section"]) : nil
          if scoped_section_review?(state)
            # a scoped round WITH its deliverable ends on the draft (the zeros arm below, as landed)
            return nil if scoped && scoped[:deliverable]

            return Kquest::Tools::Texts.refusal("report_draft", "section-draft-required",
                                                section: state["section"],
                                                title: scoped ? scoped[:title] : "?")
          end
          return Kquest::Tools::Texts.refusal("report_bind", "finish-requires-bound-version")
        end

        @repair_teaches ||= 0
        return nil if @repair_teaches >= repair_teach_cap

        preview = repair_runner.preview_boundary(quest_id: quest_id,
                                                 event: "phase_complete")
        return nil if preview.fetch(:zeros_ok)

        @repair_teaches += 1
        zeros = preview.fetch(:zeros)
        defects = Kquest::Queries::DefectsBlock.call(conn: @conn,
                                                     quest_id: @session.fetch(:quest_id))
        "REMEDIATION: the three-zeros sweep is RED at the phase boundary — " \
          "bare_claims=#{zeros[:bare_claims]} unreferenced=#{zeros[:unreferenced]} " \
          "dual_arm_claims=#{zeros[:dual_arm_claims]} under_parented=#{zeros[:under_parented]}.\n" \
          "DEFINITIONS: #{THREE_ZERO_DEFINITIONS}\n" \
          "#{UNDER_PARENTED_LAW}\n" \
          "#{defects}\n" \
          "REPAIR DIRECTIVE: repair the graph now with your tools; end the phase " \
          "only when all three zeros hold (remediation #{@repair_teaches}/" \
          "#{repair_teach_cap})"
      end

      # conn:, quest: (row), phase: (row), session: (tenancy hash),
      # config: the runner's live re-read ({engine:, tools:, process:, ...}).
      def initialize(conn:, quest:, phase:, session:, config:)
        @conn = conn
        @quest = quest
        @phase = phase
        @session = session
        @config = config
      end

      # The LoopDriver's contract half (a): the assembled context.
      def assemble_context(turn)
        # The portable prompt shape (the 2026-11-28 mlx-vlm finding: the
        # 122b server REJECTED instructions-only requests with a 500 — "No
        # user query found in messages" — while tensorfold tolerated them,
        # and the briefing always carried the operator's user message,
        # which is why it worked). The full assembly ALSO rides as the
        # turn's user message: every OpenAI-compatible server accepts the
        # shape. (The instructions stay in the system slot too — the
        # single-copy tightening is a future prompt-budget decision, not
        # tonight's correctness fix.)
        {instructions: instructions,
         messages: [Fast::Completions::Message.user(instructions)]}
      end

      # Terminal on the no-tool stop WITH content — the model's own text-only
      # completion, an ASSISTANT message (FM-27, 2026-11-29: the driver's
      # kept-tool-call corrective rides the conversation as a USER message —
      # a teaching note as the last message is a CONTINUE, never a terminal;
      # before the role guard the note's text would have ended the phase
      # with the hallucinated call un-re-issued). An EMPTY completion is
      # never terminal: the FM-01 retry (fresh seed, next turn) is the
      # loop's own answer — the I13 test contracts pin the same shape
      # (content-bearing text final), and the briefing window the slow turn
      # buys (the launch-gate race) rides it.
      def terminal?(turn:, chat:)
        return false unless chat.complete? && turn >= 1

        message = chat.messages.last
        return false unless message
        return false unless message.respond_to?(:assistant?) && message.assistant?

        Array(message.content).any? do |block|
          block.is_a?(Hash) && block[:type] == :text && !block[:text].strip.empty?
        end
      end

      def max_turns
        process_value("phase.max_turns") || DEFAULT_MAX_TURNS
      end

      private

      # The remediation consult's runner (lazy — the reader uses only the
      # connection; supervisor/publisher stay out of the dry-run's reach by
      # construction: zero writes, zero publishes).
      def repair_runner
        @repair_runner ||= Kquest::Orchestrator::PhaseRunner.new(conn: @conn,
                                                                 supervisor: nil)
      end

      # The ONE θ reader (I47 `theta-replaces-mode`; BRIEF §6 L5): the round's
      # band and every chapter's resolved θ come from Kquest::Queries::Theta —
      # the prompt never re-derives a θ→kind mapping (AC3).
      def theta_reader
        @theta_reader ||= Kquest::Queries::Theta.new(conn: @conn)
      end

      def repair_teach_cap
        Integer(@config.fetch(:process)[REPAIR_TEACH_CAP_KEY])
      rescue TypeError, ArgumentError
        REPAIR_TEACH_CAP_DEFAULT
      end

      def instructions
        [task_text, topic_text, section_review_block, level_assembly_block, sections_block,
         overlay_text, status_surface, boundary_state].compact.join("\n")
      end

      # ── part 1.4a: the accept loop's blocks (I64 `section-review`, §S2.5)
      #
      # The scoped round's contract — the loop's facts ride the prompt (L10:
      # the prompt is the codebook; D3/D12: the mechanical list is the
      # machine's, computed at the mint, NEVER re-derived by the round).
      # Present ONLY on a scoped phase (the scoped `verification` review and
      # the scoped `synthesis` revise); an unscoped prompt carries neither
      # block. Every listing is capped at 20 lines with the honest (+N more)
      # (L17).
      SECTION_REVIEW_CAP = 20

      def section_review_block
        state = section_review_state
        return nil unless scoped_section_review?(state)

        cell = section_cell(state["section"])
        row = cell && cell[:row_id] && @conn[:section_drafts].where(id: cell[:row_id]).first
        if @phase.fetch(:kind) == "synthesis" && cell && row.nil?
          return scoped_draft_block(cell) # I66 §S2 — the band boundary's DRAFT round
        end
        return nil unless cell && row

        if @phase.fetch(:kind) == "verification"
          scoped_verification_block(state, cell, row)
        else
          scoped_synthesis_block(state, cell, row)
        end
      end

      def scoped_verification_block(state, cell, row)
        mechanical = state["mechanical"].is_a?(Array) ? state["mechanical"] : []
        c = mechanical.count { |d| d["kind"] == "citation" }
        w = mechanical.count { |d| d["kind"] == "warrant" }
        rounds = Kquest::Queries::SectionDrafts.new(conn: @conn)
                 .review_rounds(quest_id, cell[:address])
        cap = Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT
        lines = [
          "SECTION UNDER REVIEW: #{cell[:address]} \"#{cell[:title]}\"#{alias_of(cell)} — " \
          "draft revision #{row[:revision]}; review round #{rounds + 1} of at most #{cap}.",
          "INTENT: #{intent_of(cell)}",
          "DELIVERABLE (revision #{row[:revision]}):",
          row[:deliverable].to_s,
          "WORKING CONTAINER (provenance — where the rivals-addressed reading lives; " \
          "never bound): #{row[:working].to_s.strip.empty? ? 'none' : row[:working]}",
          "WARRANTING CLAIMS: #{warranting_claims(row, cell)}",
        ]
        if mechanical.empty?
          lines << "MECHANICAL CHECKS: clean"
        else
          lines << "MECHANICAL CHECKS (the machine's — never re-derive them): " \
                   "#{c} citation, #{w} warrant"
          shown = mechanical.first(SECTION_REVIEW_CAP)
          shown.each { |d| lines << "   - #{d['kind']}: #{d['text']}" }
          lines << "   (+#{mechanical.size - shown.size} more)" if mechanical.size > shown.size
        end
        lines << "YOUR VERDICT: section_review section:\"#{cell[:address]}\" " \
                 "verdict:\"accept\", or verdict:\"defects\" with defects:[{kind, text}] — " \
                 "kinds rival, intent, prose, consistency (citation and warrant are the " \
                 "machine's)"
        lines.join("\n")
      end

      # I66 §S2 (R1/R5/R8) — the DRAFT round's block: the section's intent,
      # its closed questions and the graph's claims for them (the report is
      # written FROM the graph); the round writes exactly this section.
      DRAFT_CAP = 20

      def scoped_draft_block(cell)
        outline = Kquest::Queries::ContractedOutline.new(conn: @conn).call(quest_id: quest_id)
        prefix = "#{cell[:address]}."
        cells = outline[:sections].select do |c|
          c[:kind] == "question" && (c[:address] == cell[:address] || c[:address].start_with?(prefix))
        end
        questions = cells.flat_map { |c| c[:chain] }.uniq { |q| q[:question_seq] }
        lines = [
          "SECTION TO DRAFT: #{cell[:address]} \"#{cell[:title]}\"#{alias_of(cell)} — its questions' " \
          "paths have terminated; this round writes exactly this section (report_draft " \
          "section:\"#{cell[:address]}\" deliverable:<the prose that binds, every material claim " \
          "cited [^n]> working:<the working container>), then ends with a short summary — never " \
          "report_bind here (the accepted set binds at the quest's terminus); its review follows " \
          "in the next round.",
          "INTENT: #{intent_of(cell)}",
          "QUESTIONS (the section's, all closed): #{questions.first(DRAFT_CAP).map { |q| "Q#{q[:question_seq]}" }.join(', ')}",
          "THE GRAPH'S CLAIMS FOR THEM (cite by K<n> — the section's warrant): #{section_claims(questions)}"
        ]
        lines.join("\n")
      end

      def section_claims(questions)
        seqs = questions.map { |q| q[:question_seq] }
        ids = seqs.empty? ? [] : @conn[:v_question].where(quest_id: quest_id, question_seq: seqs)
                                                 .select_map(:claim_id).compact
        return "none" if ids.empty?

        grades = Kquest::Queries::ClaimGrade.new(conn: @conn).rows(quest_id: quest_id)
                                            .to_h { |g| [g[:claim_id], g] }
        cells = ids.filter_map { |id| g = grades[id]; g && "K#{g[:quest_seq]} (#{g[:grade]})" }.uniq
        return "none" if cells.empty?

        shown = cells.first(DRAFT_CAP)
        listed = shown.join(", ")
        listed += " (+#{cells.size - shown.size} more)" if cells.size > shown.size
        listed
      end

      def scoped_synthesis_block(state, cell, row)
        open = @conn[:section_defects].where(section_draft_id: row[:id], resolved_at: nil)
                                     .order(:created_at, :id).to_a
        lines = [
          "SECTION TO REVISE: #{cell[:address]} \"#{cell[:title]}\"#{alias_of(cell)} — " \
          "draft revision #{row[:revision]}; revise exactly this section " \
          "(report_draft section:\"#{cell[:address]}\" deliverable:… working:…), " \
          "answering each open defect — OPEN DEFECTS (#{open.size}):"
        ]
        shown = open.first(SECTION_REVIEW_CAP)
        shown.each { |d| lines << "[#{d[:kind]}] #{d[:text]}" }
        lines << "(+#{open.size - shown.size} more)" if open.size > shown.size
        lines << "INTENT: #{intent_of(cell)}"
        lines << "DELIVERABLE (revision #{row[:revision]}):"
        lines << row[:deliverable].to_s
        lines.join("\n")
      end


      # ── part 1.4b: the ladder's level blocks (I65 `ladder-assembly`) ────
      #
      # THE ONE FROZEN TABLE (§S2.2): each criterion with its SIDE — the
      # model's judgment vs the machine's checks — ONE row per criterion,
      # four per level. The gate counts the `side:` sites; the prompt
      # renders the table (the codebook law) and never re-derives a side.
      LEVEL_CRITERIA = [
        {level: "chapter", criterion: "sections cohere", side: :model},
        {level: "chapter", criterion: "no cross-section contradiction", side: :model},
        {level: "chapter", criterion: "the chapter's question is actually answered", side: :model},
        {level: "chapter", criterion: "no accepted question silently dropped", side: :mechanical},
        {level: "report", criterion: "cross-chapter consistency", side: :model},
        {level: "report", criterion: "duplicate claims reconciled", side: :model},
        {level: "report", criterion: "every report claim traces to the graph", side: :mechanical},
        {level: "report", criterion: "the front matter honest", side: :mechanical}
      ].freeze

      def level_assembly_block
        state = section_review_state
        return nil unless level_round_state?(state)

        if state["level_defects"].is_a?(Array) && !state["level_defects"].empty?
          return level_redraft_block(state)
        end

        state["level"] == "chapter" ? chapter_assembly_block(state) : report_assembly_block(state)
      end

      # The criteria table's rendered half for the round's level.
      def level_criteria_lines(level)
        LEVEL_CRITERIA.select { |row| row[:level] == level }.map do |row|
          "- #{row[:criterion]} (#{row[:side]})"
        end
      end

      def chapter_assembly_block(state)
        chapter = state["chapter"]
        cell = Kquest::Queries::ContractedOutline.new(conn: @conn).call(quest_id: quest_id)
                                                  .dig(:sections)&.find do |c|
          c[:kind] == "chapter" && c[:address] == chapter
        end
        title = cell ? cell[:title] : chapter
        rounds = state["assembled"].is_a?(Array) && state["assembled"].any? ? 1 : 1
        cap = Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT
        lines = [
          "CHAPTER ASSEMBLY: #{chapter} \"#{title}\" — round #{rounds} of at most #{cap}.",
          "INTENT: #{cell ? chapter_intent(cell) : "the chapter's question"}",
        ]
        lines.concat(assembled_lines(state))
        lines.concat(not_assembled_line(chapter))
        lines.concat(mechanical_line(state))
        lines.concat(level_criteria_lines("chapter").map { |l| "CRITERION #{l}" })
        lines << "YOUR VERDICT: section_review level:\"chapter\" verdict:\"accept\", or " \
                 "verdict:\"defects\" with defects:[{kind, text, section}] over consistency " \
                 "and intent"
        lines.join("\n")
      end

      def report_assembly_block(state)
        outline = Kquest::Queries::ContractedOutline.new(conn: @conn).call(quest_id: quest_id)
        chapters = outline[:sections].select { |c| c[:kind] == "chapter" }
        lines = ["REPORT ASSEMBLY: the accepted set, grouped by chapter.",
                 "INTENT: the quest's — #{@quest.fetch(:topic)}"]
        lines.concat(assembled_lines(state))
        chapters.each do |ch|
          lines.concat(not_assembled_line(ch[:address]))
        end
        lines.concat(mechanical_line(state))
        coverage = Kquest::Queries::SectionCoverage.new(conn: @conn)
                     .call(quest_id: quest_id, user_id: @quest.fetch(:user_id))
        lines << "COVERAGE: accepted coverage: #{coverage[:accepted]} of #{coverage[:promised]} " \
                 "promised sections accepted"
        theta = theta_reader.chapters(quest_id: quest_id)
        lines << "THETA PER CHAPTER (root question, with provenance): " \
                 "#{theta.map { |c| "\"#{c.fetch(:title)}\" — #{c.fetch(:theta)}, set by #{c.fetch(:set_by)}" }.join('; ')}"
        lines.concat(level_criteria_lines("report").map { |l| "CRITERION #{l}" })
        lines << "YOUR VERDICT: section_review level:\"report\" verdict:\"accept\", or " \
                 "verdict:\"defects\" with defects:[{kind, text, section}] over consistency " \
                 "and intent"
        lines.join("\n")
      end

      # The ASSEMBLED listing: one block per section — its line then its
      # deliverable, capped at 20 lines per section with the honest
      # (+N more) (L17).
      def assembled_lines(state)
        lines = ["ASSEMBLED (accepted, in outline order):"]
        (state["assembled"] || []).each do |a|
          lines << "#{a["address"]} \"#{a["title"]}\" — revision #{a["draft_revision"]}"
          row = @conn[:section_drafts].where(id: a["draft_row_id"]).first
          next unless row

          text = row[:deliverable].to_s
          shown = text.lines.first(20)
          lines.concat(shown.map(&:chomp))
          more = text.lines.size - shown.size
          lines << "(+#{more} more)" if more.positive?
        end
        lines
      end

      # The NOT ASSEMBLED line: the chapter's non-accepted promised sections
      # by address and state (a gap here is recorded without section:).
      def not_assembled_line(chapter)
        reader = Kquest::Queries::SectionDrafts.new(conn: @conn)
                 .call(quest_id: quest_id, user_id: @quest.fetch(:user_id))
        cells = reader[:sections].select do |c|
          c[:kind] != "chapter" && c[:address].start_with?("#{chapter}.") &&
            c[:state] != "accepted"
        end
        named = cells.map { |c| "#{c[:address]} (#{c[:state] || 'undrafted'})" }
        if named.empty?
          ["NOT ASSEMBLED (promised, not accepted — a gap here is recorded without section:): none"]
        else
          ["NOT ASSEMBLED (promised, not accepted — a gap here is recorded without section:): " +
           named.join(", ")]
        end
      end

      def mechanical_line(state)
        mechanical = state["mechanical"].is_a?(Array) ? state["mechanical"] : []
        c = mechanical.count { |d| d["kind"] == "citation" }
        w = mechanical.count { |d| d["kind"] == "warrant" }
        return ["MECHANICAL CHECKS (the machine's — never re-derive them): clean"] if mechanical.empty?

        lines = ["MECHANICAL CHECKS (the machine's — never re-derive them): " \
                 "#{c} citation, #{w} warrant"]
        shown = mechanical.first(SECTION_REVIEW_CAP)
        shown.each do |d|
          lines << "   - #{d['kind']}#{d['section'] ? " (#{d['section']})" : ''}: #{d['text']}"
        end
        lines << "   (+#{mechanical.size - shown.size} more)" if mechanical.size > shown.size
        lines
      end

      def chapter_intent(cell)
        intent = cell[:chapter_id] && @conn[:chapters].where(id: cell[:chapter_id]).get(:intent)
        intent.to_s.strip.empty? ? "the chapter's title is its intent: #{cell[:title]}" : intent
      end

      # THE REDRAFT ROUND (R1 — an unscoped synthesis carrying the level's
      # un-named list; each entry counted ONCE): the visibility is the
      # point — the drafting round sees exactly the level's list.
      def level_redraft_block(state)
        label = state["level"] == "chapter" ? "chapter #{state['chapter']}" : "report"
        lines = ["LEVEL DEFECTS TO ANSWER (#{label}):"]
        state["level_defects"].each do |d|
          lines << "[#{d['kind']}] #{d['text']}"
        end
        lines.join("\n")
      end

      # The reader's cell for an address (the ONE source of cells — the
      # title, the alias and the row id are the reader's facts).
      def section_cell(address)
        Kquest::Queries::SectionDrafts.new(conn: @conn)
          .call(quest_id: quest_id, user_id: @quest.fetch(:user_id))
          .dig(:sections)&.find { |c| c[:address] == address }
      end

      def alias_of(cell)
        cell[:question_seq] ? " (Q#{cell[:question_seq]})" : ""
      end

      # The intent (§S2.5): a question section names the survivor's need and
      # its chain (Q3 → Q7); a chapter section names chapters.intent, else
      # its title.
      def intent_of(cell)
        if cell[:kind] == "chapter"
          intent = cell[:chapter_id] && @conn[:chapters].where(id: cell[:chapter_id]).get(:intent)
          intent.to_s.strip.empty? ? "the chapter's title is its intent: #{cell[:title]}" : intent
        else
          need = cell[:question_id] && @conn[:frontier_entries].where(id: cell[:question_id]).get(:need)
          chain = section_chain(cell)
          "#{need || cell[:title]}#{chain ? " (#{chain})" : ''}"
        end
      end

      def section_chain(cell)
        return nil unless cell[:question_seq]

        cell_key = @conn[:v_question].where(id: cell[:question_id]).get(:question_seq)
        outline = Kquest::Queries::ContractedOutline.new(conn: @conn).call(quest_id: quest_id)
        chain_cell = outline[:sections].find do |c|
          c[:kind] != "chapter" && c[:chain].any? { |s| s[:question_seq] == cell_key }
        end
        chain_cell && chain_cell[:chain].map { |s| "Q#{s[:question_seq]}" }.join(" → ")
      end

      # The claims anchored on the section's cited sources (§S2.5): the
      # cited corpus ordinals of the deliverable → the sources → the
      # `supports`-anchored claims, each with its ClaimGrade grade (the ONE
      # grade reader). `none` at zero; capped at the block cap with the
      # honest (+N more).
      def warranting_claims(row, cell)
        binder = Kquest::Queries::ReportBinding.new(conn: @conn)
        index = binder.citation_index(user_id: @quest.fetch(:user_id), quest_id: quest_id)
        ordinals = row[:deliverable].to_s.scan(Kquest::Queries::ReportBinding::ORDINAL_TOKEN)
                                        .map { |t| t[0].to_i }
                                        .select { |n| n.between?(1, index.size) }
                                        .uniq
        source_ids = ordinals.map { |n| index[n - 1][:id] }
        return "none" if source_ids.empty?

        anchored = @conn[:evidence_edges]
                   .join(:evidence, Sequel[:evidence][:id] => Sequel[:evidence_edges][:evidence_id])
                   .where(relation: "supports", Sequel[:evidence][:source_id] => source_ids)
                   .distinct.select(Sequel[:evidence_edges][:claim_id])
                   .map { |r| r[:claim_id] }
        return "none" if anchored.empty?

        grades = Kquest::Queries::ClaimGrade.new(conn: @conn).rows(quest_id: quest_id)
                                            .to_h { |r| [r[:claim_id], r] }
        cells = anchored.filter_map do |claim_id|
          g = grades[claim_id]
          g && "K#{g[:quest_seq]} (#{g[:grade]})"
        end
        return "none" if cells.empty?

        shown = cells.first(SECTION_REVIEW_CAP)
        listed = shown.join(", ")
        listed += " (+#{cells.size - shown.size} more)" if cells.size > shown.size
        listed
      end

      # The phase's `section_review` state (D12) — TEXT read + JSON parse
      # (the jsonb→ruby typing varies by connection).
      def section_review_state
        text = @conn[:phases].where(id: @phase.fetch(:id)).get(Sequel.lit("result::text"))
        return nil unless text

        JSON.parse(text)["section_review"]
      rescue JSON::ParserError
        nil
      end

      # The phase carries a LEVEL round (I65 D1) — `section` nil, so the
      # scoped predicate reads false and the landed loop blocks never fire.
      def level_round_state?(state)
        state.is_a?(Hash) && state["level"].is_a?(String) && !state["level"].empty?
      end

      def scoped_section_review?(state)
        state.is_a?(Hash) && state["section"].is_a?(String) && !state["section"].empty?
      end

      # The scoped section's verdict THIS round (the verdicts map's entry,
      # else the round's own when its scope names the section).
      def scoped_verdict?(state)
        address = state["section"]
        verdicts = state["verdicts"].is_a?(Hash) ? state["verdicts"] : {}
        return true if verdicts[address]

        !state["verdict"].nil? && state["verdict_section"] == address
      end

      # The scoped draft MOVED after the round's arm read it (the re-arm —
      # the in-turn refusal exempts a stale draft; the boundary re-arms).
      def scoped_stale?(state)
        row = @conn[:section_drafts].where(id: state["draft_row_id"]).first
        row && row[:revision] != state["draft_revision"]
      end

      # ── part 1.4: the SECTIONS block (I61 `section-drafts`, R10/D11) ────
      #
      # The contract's LISTING of the report's outline — never a tool (the
      # census stays 31). Read at phase start from the ONE section reader
      # (`Queries::SectionDrafts`); each `report_draft` reply and the bind's
      # counts update the model's picture in-turn. SYNTHESIS-phase prompts
      # only (L12's other face — a verification prompt carries no SECTIONS
      # line), and ABSENT — no heading, no blank line (I60's finding E) —
      # when the quest has no sections and no unplaced drafts.
      SECTIONS_CAP = 20

      def sections_block
        return nil unless @phase[:kind] == "synthesis"

        reader = Kquest::Queries::SectionDrafts.new(conn: @conn)
                 .call(quest_id: quest_id, user_id: @quest.fetch(:user_id))
        return nil if reader[:sections].empty? && reader[:unplaced].empty?

        lines = ["SECTIONS (the report's outline — draft each by address: " \
                 "report_draft section:\"<address>\" deliverable:… working:…; " \
                 "only the deliverable binds):"]
        shown = reader[:sections].first(SECTIONS_CAP)
        shown.each do |cell|
          alias_part = cell[:question_seq] ? " (Q#{cell[:question_seq]})" : ""
          lines << "#{cell[:address]} \"#{cell[:title]}\"#{alias_part} — #{section_state(cell)}"
        end
        lines << "(+#{reader[:sections].size - shown.size} more)" if reader[:sections].size > shown.size
        unless reader[:unplaced].empty?
          keys = reader[:unplaced].first(SECTIONS_CAP)
                                   .map { |r| "\"#{r[:key]}\" r#{r[:revision]}" }
          unplaced_line = "UNPLACED (staged under a key that is no section — re-issue by " \
                          "address): #{keys.join(', ')}"
          unplaced_line += " (+#{reader[:unplaced].size - keys.size} more)" if reader[:unplaced].size > keys.size
          lines << unplaced_line
        end
        lines.join("\n")
      end

      # The state cell of the listing: `undrafted` | `drafted r<n>
      # (deliverable[, working])` | `bound v<seq>` — the reader's precedence
      # (accepted > bound > drafted) renders verbatim.
      def section_state(cell)
        case cell[:state]
        when "bound"   then "bound v#{cell[:bound_version_seq]}"
        when "accepted" then "accepted"
        when "drafted"
          # the reader's booleans — a false must never render as a word
          regions = [[cell[:deliverable], "deliverable"], [cell[:working], "working"]]
                    .select { |present, _| present }.map { |_, name| name }
          base = "drafted r#{cell[:revision]} (#{regions.join(', ')})"
          # I64 §S2.5: a drafted cell with an open list names it — the loop's
          # visible state in the round's own listing (never silence).
          if cell[:defects_open].to_i.positive?
            "#{base} — #{cell[:defects_open]} open defects (#{cell[:review_rounds]} rounds)"
          else
            base
          end
        else
          "undrafted"
        end
      end

      # ── part 1.5: the topic (the 2026-11-28 shakedown fix) ─────────────
      #
      # The prompt used to carry the task ("enumerate the topic's
      # clusters…") WITHOUT EVER NAMING THE TOPIC — the agent reached for
      # the only topic-like text in its context (Brinson examples baked
      # into the I05 tool fixtures) and confabulated an asset-allocation
      # research brief, correctly flagging its own guess as fabricated.
      # The phase prompt now carries the quest's topic and the briefing's
      # topic questions (the DR-14 carrier — the newest phase result
      # that holds them), numbered for conversational reference.
      def topic_text
        questions = topic_questions
        lines = ["TOPIC: #{@quest.fetch(:topic)}"]
        unless questions.empty?
          lines << "TOPIC_QUESTIONS (the accepted skeleton's questions — your anchors):"
          questions.each_with_index { |q, i| lines << "#{i + 1}. #{q}" }
        end
        lines.concat(chapter_lines)
        lines.join("\n")
      end

      # THE SKELETON (I05 DR-16): the chapter list from the `chapters` TABLE —
      # the source of truth, and since I50 `proposal-unit` the ONLY one (the
      # seeder's `plan` and the `phases.result` carrier are gone). Rendered under the topic
      # questions for EVERY kind, because every prompt is assembled through
      # this one method: `chapter N answers question N`. Before this the
      # prompt carried TOPIC_QUESTIONS 1..N and never said a skeleton
      # existed — decompose r1 believed "no chapters yet" nineteen minutes
      # after they were seeded. A chapter that is not `active` says so; a
      # quest with no chapter rows says that too — never silence.
      def chapter_lines
        # EXCL (§S2 row 18): the round's context is the ACCEPTED skeleton. A
        # staged chapter is not scope, and the pairing below is positional, so
        # the exclusion here is what keeps `chapter N answers question N`
        # literally true.
        chapters = @conn[:chapters].where(quest_id: quest_id).exclude(state: "proposed")
                          .order(:position).to_a
        return ["CHAPTERS: none seeded"] if chapters.empty?

        resolved = theta_reader.chapters(quest_id: quest_id).to_h { |c| [c.fetch(:id), c] }
        ["CHAPTERS (the skeleton — chapter N answers question N above):"] +
          chapters.map do |c|
            state = c.fetch(:state) == "active" ? "" : " (#{c.fetch(:state)})"
            theta_cell = " [theta=#{resolved.fetch(c.fetch(:id)).fetch(:theta)}]"
            "CHAPTER #{c.fetch(:position)} — \"#{c.fetch(:title)}\"#{state}#{theta_cell}"
          end
      end

      # THE COVERAGE LINE (I01 DR-31 — the operator's coverage ruling (2),
      # 2026-12-04: OR over the four signals): the ACTIVE chapters no round
      # has worked, read through the ONE reader the guard variable
      # `v_unbuilt_chapters` reads (Kquest::Queries::ChapterCoverage — the
      # prompt and the gate cannot disagree), position order, capped with
      # the honest (+N more); zero renders `none` — never silence. Decompose
      # ONLY: the one kind whose boundary repeats while the count is
      # positive. A fixed cap, like FRONTIER TOP's 5 — never a config
      # dependency the decompose prompt's assembly would newly require.
      UNBUILT_CHAPTERS_CAP = 12

      def unbuilt_chapters_line
        unbuilt = Kquest::Queries::ChapterCoverage.new(conn: @conn).unbuilt(quest_id: quest_id)
        return "UNBUILT CHAPTERS: none" if unbuilt.empty?

        shown = unbuilt.first(UNBUILT_CHAPTERS_CAP)
        line = "UNBUILT CHAPTERS (#{unbuilt.size}): " \
               "#{shown.map { |c| "#{c.fetch(:position)} \"#{c.fetch(:title)}\"" }.join(', ')}"
        line += " (+#{unbuilt.size - shown.size} more)" if unbuilt.size > shown.size
        line
      end

      # REPOINTED (§S2 row 20; note §3, G5): the questions are the ACCEPTED
      # chapters' own text — `intent || title`, in `position` order — never a
      # `phases.result["topic_questions"]` array. This is the re-point that
      # makes deleting the seeder lawful: `intent` is written by `propose` (and
      # by the operator's `edit`), so the relevance the mechanical ranking
      # embeds (`chapters.intent || title`) and the anchors the prompt names
      # are the SAME text, from the SAME row.
      #
      # A staged chapter contributes to neither line: the nth question line
      # and the nth chapter line name the same row, which is what makes
      # "chapter N answers question N" a fact rather than a hope.
      def topic_questions
        @conn[:chapters].where(quest_id: quest_id).exclude(state: "proposed")
             .order(:position).select_map([:intent, :title])
             .map { |intent, title| intent || title }
      end

      # ── part 1: the phase-kind task text ────────────────────────────────

      def task_text
        key = "phase_task_text.#{@phase.fetch(:kind)}"
        line = tool_config[key]
        text = line && Kquest::Tools.config_value(tool_config, key)
        unless text
          raise Kquest::Engine::Error,
                "the phase task text row `#{key}` is missing (tool_config) — the phase prompt's " \
                "first part cannot assemble; seed the row (config/db/seeds.rb) — a config " \
                "defect is caught loud at assembly, never silently"
        end
        "TASK: #{band_text("#{preamble_text}\n\n#{text}")}"
      end

      # THE CLOSED θ PLACEHOLDER VOCABULARY (I47 `theta-replaces-mode`; BRIEF §6
      # L5/L10): the seeded instruments are band-parameterised, and the round's
      # shape reaches them through exactly four names — `%{theta}`,
      # `%{fan_out}`, `%{effort}`, `%{order}` — substituted from the ONE band
      # table (Kquest::Queries::Theta) at the ONE load site. A text naming any
      # OTHER name is a teaching refusal, never a silent `format` no-op: the
      # same law the missing-row raise above follows (a config defect is caught
      # loud at assembly). A literal `%` in a future text ("50% of the field")
      # is caught the same way — Ruby's `format` refuses it, and the refusal
      # names the four admitted placeholders and the escaping rule.
      PLACEHOLDERS = %w[theta fan_out effort order].freeze

      def band_text(text)
        strays = text.scan(/%\{([a-zA-Z_][a-zA-Z0-9_]*)\}/).flatten.uniq - PLACEHOLDERS
        unless strays.empty?
          raise Kquest::Engine::Error,
                "the phase task text names %{#{strays.first}} — the closed θ placeholder " \
                "vocabulary is #{PLACEHOLDERS.map { |p| "%{#{p}}" }.join(', ')} (I47; seed the row " \
                "with one of those, or write the literal without a %)"
        end

        values = theta_reader.values(quest_id: quest_id)
        band = values.fetch(:band)
        format(text, theta: values.fetch(:theta), fan_out: band.fetch(:fan_out),
                     effort: band.fetch(:effort), order: band.fetch(:order))
      rescue ArgumentError, TypeError, KeyError => e
        raise Kquest::Engine::Error,
              "the phase task text carries a '%' that is not one of the four θ placeholders " \
              "(#{(PLACEHOLDERS.map { |p| "%{#{p}}" }).join(', ')}) — #{e.message}; a literal " \
              "percent is written '%%' (I47; the prompt is the codebook, BRIEF §6 L10)"
      end

      # The SHARED PREAMBLE (quest restructure stage 2, I19 `settle`; I01
      # DR-24): ONE seeded, versioned row rides EVERY kind's task text,
      # prepended here at the ONE load site. The prompt is the codebook
      # (K69; truth-report §7.7) — every edit to the row is a logged
      # instrument change. A missing row is a config defect caught loud at
      # assembly, exactly like a missing kind text.
      PREAMBLE_KEY = "phase_task_text.system-preamble".freeze

      def preamble_text
        line = tool_config[PREAMBLE_KEY]
        text = line && Kquest::Tools.config_value(tool_config, PREAMBLE_KEY)
        unless text
          raise Kquest::Engine::Error,
                "the system preamble row `#{PREAMBLE_KEY}` is missing (tool_config) — every " \
                "kind's task text carries it (I19); seed the row (config/db/seeds.rb) — a " \
                "config defect is caught loud at assembly, never silently"
        end
        text
      end

      # ── part 2: quest-local law overlays (R-064) ────────────────────────

      def overlay_text
        overlays = Array(@config.fetch(:process).fetch("overlays", nil))
        mine = overlays.select do |o|
          next false unless o.is_a?(Hash)

          kinds = Array(o["phase_kinds"])
          kinds.empty? || kinds.include?(@phase.fetch(:kind))
        end
        return nil if mine.empty?

        mine.map { |o| "OVERLAY #{o['name']}: #{o['text']}" }.join("\n")
      end

      # ── part 3: the status/gate surface (the parity fields, exactly) ────

      # The zero-laws block is KIND-AWARE (quest restructure stage 2, I19;
      # the per-kind boundary contract — PhaseRunner::ZEROS_EXEMPT_KINDS): a
      # kind the sweep does not halt is TAUGHT the contract it runs under,
      # never the refusal — the dry-run, the boundary and the prompt read
      # ONE list. Every other kind's text is byte-identical to the landed
      # line.
      def zero_laws_text
        exempt = @phase &&
                 PhaseRunner::ZEROS_EXEMPT_KINDS.include?(@phase.fetch(:kind))
        if exempt
          "GRAPH ZERO LAWS: the boundary's three-zeros sweep does NOT halt this " \
          "phase kind — bare_claims / unreferenced / dual_arm_claims on the STATUS " \
          "line are reported, and the queue below is what is owed: close what you " \
          "can; what you cannot close honestly stays open and the next round " \
          "sees it."
        else
          "GRAPH ZERO LAWS: the boundary's three-zeros sweep demands bare_claims=0, " \
          "unreferenced=0, dual_arm_claims=0 before a phase may end."
        end
      end

      def status_surface
        snapshot = Kquest::Queries::StatusSnapshot.new(conn: @conn)
        status = snapshot.status_fields(user_id: @session.fetch(:user_id),
                                        quest_id: @session.fetch(:quest_id))
        quest_status = snapshot.quest_fields(user_id: @session.fetch(:user_id),
                                             quest_id: @session.fetch(:quest_id),
                                             session_id: @session.fetch(:id))
        defects = Kquest::Queries::DefectsBlock.call(conn: @conn,
                                                     quest_id: @session.fetch(:quest_id))
        "STATUS: #{status.map { |k, v| "#{k}=#{v}" }.join(' ')}\n" \
          "QUEST_STATUS: #{quest_status.map { |k, v| "#{k}=#{v}" }.join(' ')}\n" \
          "#{zero_laws_text} DEFINITIONS: " \
          "#{THREE_ZERO_DEFINITIONS}. #{UNDER_PARENTED_LAW} The STATUS line above carries " \
          "all three values — read them, do not guess them.\n" \
          "#{defects}\n" \
          "BUDGETS: the quest's web_calls=/tokens=/spend_usd= lines are the QUEST's " \
          "cumulative spend ledger — shared across every phase, generous by " \
          "design, and NOT yours to ration. YOUR constraint is THIS session's " \
          "context window: keep turns purposeful, complete the phase's bounded " \
          "goal, and never skip a needed read to 'save tokens' (the " \
          "2026-11-28 clarification — agents were conflating the two)."
      end

      # ── part 4: boundary state + carried stop markers ───────────────────

      def boundary_state
        kind = @phase.fetch(:kind)
        parts = []
        parts.concat(theta_lines)
        mass_row = @conn[:v_frontier_mass].where(quest_id: quest_id).first
        parts << "MASS: open=#{mass_row ? mass_row.fetch(:open_entries) : 0} " \
                 "mass=#{mass_row ? mass_row.fetch(:mass) : 0}"
        # THE TREE (I48 `question-tree`; BRIEF §3, §6 L17): every kind, beside
        # MASS — the quest's roots and its descents in ONE line, so the round
        # can see at the boundary whether it is working a chapter's root or a
        # question's child. Read through the ONE tree reader (its `counts` is
        # the same summary the operator's page reads), chapters in position
        # order capped at the house 12 with the honest (+N more), `none open`
        # at zero — never silence.
        parts << tree_line
        if kind == "decompose"
          unmined = @conn[:v_unmined_sources].where(quest_id: quest_id).to_a
          parts << "UNMINED: #{unmined.map { |r| "#{r.fetch(:urn)} #{r.fetch(:title)}" }.join('; ')}"
          parts << unbuilt_chapters_line
        end
        if kind == "descent"
          top = @conn[:v_frontier_open].where(quest_id: quest_id).limit(5).to_a
          parts << "FRONTIER TOP: #{top.map do |r|
                                          "K#{r.fetch(:claim_seq)} #{r.fetch(:need)} " \
                                          "(u#{r.fetch(:uncertainty)}r#{r.fetch(:relevance)})"
                                        end.join('; ')}"
        end
        if kind == "descent-drain"
          # The ENDGAME DRAIN boundary (I06 §4.3, I12): the FULL mass-ordered
          # open queue (v_frontier_open is already mass-ordered), capped at
          # the existing ui.listing_cap.frontier with the honest (+N more)
          # overflow — never silent truncation — and per-item AGE: the count
          # of completed descent boundaries since the entry opened (the
          # operator-ruled touch mechanism as a displayed fact: an item that
          # has survived many descent rounds and whose primary refuses
          # retrieval is a residual-uncertainty, not a grind target).
          cap = Kquest::Tools.config_value(tool_config, "ui.listing_cap.frontier")
          open = @conn[:v_frontier_open].where(quest_id: quest_id).to_a
          shown = open.first(cap)
          descent_ends = @conn[:phases].where(quest_id: quest_id, kind: "descent",
                                              state: "complete")
                                       .select_map(:ended_at).compact
          items = shown.map do |r|
            age = descent_ends.count { |t| t > r.fetch(:opened_at) }
            "K#{r.fetch(:claim_seq)} #{r.fetch(:need)} " \
              "(u#{r.fetch(:uncertainty)}r#{r.fetch(:relevance)} age #{age})"
          end
          line = "FRONTIER QUEUE (mass order): #{items.join('; ')}"
          line += " (+#{open.size - shown.size} more)" if open.size > shown.size
          parts << line
        end
        if %w[settle corroborate].include?(kind)
          # The SETTLE QUEUE (quest restructure stage 2, I19): the derived
          # queue — the TWO counts v_settle_queue sums — listed the way the
          # drain block lists its open needs (mass order, capped at
          # ui.listing_cap.frontier with the honest (+N more) — never silent
          # truncation). Needs first (owed questions filed beside a chapter),
          # then claims (claims under active chapters that neither terminate
          # nor close by derivation). Read through the ONE query the guard
          # reads (SettleQueue): the prompt and v_settle_queue cannot
          # disagree.
          cap = Kquest::Tools.config_value(tool_config, "ui.listing_cap.frontier")
          queue = Kquest::Queries::SettleQueue.new(conn: @conn).list(quest_id: quest_id, cap: cap)
          needs = queue.fetch(:needs).map do |r|
            "#{question_cell(r)} #{r.fetch(:need)} (#{tree_cell(r)})"
          end
          needs << "(+#{queue.fetch(:needs_more)} more)" if queue.fetch(:needs_more).positive?
          needs = ["none open"] if needs.empty?
          parts << "SETTLE QUEUE (#{queue.fetch(:count)} owed): NEEDS: #{needs.join('; ')}"
          claims = queue.fetch(:claims).map do |r|
            "K#{r.fetch(:claim_seq)} #{r.fetch(:text)} (under ch.#{r.fetch(:position)} " \
            "\"#{r.fetch(:title)}\")"
          end
          claims << "(+#{queue.fetch(:claims_more)} more)" if queue.fetch(:claims_more).positive?
          claims = ["none open"] if claims.empty?
          parts << "SETTLE QUEUE CLAIMS: #{claims.join('; ')}"
        end
        if kind == "settle"
          # THE MAP (quest restructure stage 2, ENTRY 1 `map-visibility`;
          # I05 DR-16 — the operator's ruling: settle may file; it's the
          # honest shape): the UNFILED open questions beside the SETTLE
          # QUEUE — the SAME reader's complement (SettleQueue#unfiled reads
          # the one view filtered `chapter_id IS NULL`), mass order, the
          # same cap and the honest (+N more). The unfiled are NOT owed
          # (v_settle_queue never counts them); they become owed when the
          # phase files one beside a chapter. `none unfiled` when empty.
          cap = Kquest::Tools.config_value(tool_config, "ui.listing_cap.frontier")
          map = Kquest::Queries::SettleQueue.new(conn: @conn).unfiled(quest_id: quest_id, cap: cap)
          unfiled = map.fetch(:entries).map do |r|
            "#{question_cell(r)} #{r.fetch(:need)} (u#{r.fetch(:uncertainty)} " \
              "r#{r.fetch(:relevance)} mass#{r.fetch(:mass)}) [#{tree_cell(r)}]"
          end
          unfiled << "(+#{map.fetch(:more)} more)" if map.fetch(:more).positive?
          unfiled = ["none unfiled"] if unfiled.empty?
          parts << "MAP (unfiled, #{map.fetch(:count)}): #{unfiled.join('; ')}"
        end
        if kind == "corroborate"
          # The CORROBORATE LINES (quest restructure stage 2, I20 `corroborate`;
          # I01 DR-25): the depth queue's LINES side — the closed accumulations
          # and syntheses under active chapters whose terminal leaves reach
          # fewer than two channels (K140: lines, not links; K60: a copy adds
          # nothing) — in quest_seq then chapter order, each with its kind and
          # its channel count, capped and overflowed like the settle listing.
          # Read through the ONE query the guard reads (CorroborateQueue): the
          # prompt and v_corroborate_queue cannot disagree.
          cap = Kquest::Tools.config_value(tool_config, "ui.listing_cap.frontier")
          queue = Kquest::Queries::CorroborateQueue.new(conn: @conn)
                                                .list(quest_id: quest_id, cap: cap)
          lines = queue.fetch(:lines).map do |r|
            channels = r.fetch(:channels)
            "K#{r.fetch(:quest_seq)} #{r.fetch(:text)} (#{r.fetch(:kind)}, #{channels} " \
              "channel#{channels == 1 ? '' : 's'}, under ch.#{r.fetch(:position)} " \
              "\"#{r.fetch(:title)}\")"
          end
          lines << "(+#{queue.fetch(:lines_more)} more)" if queue.fetch(:lines_more).positive?
          lines = ["none owed"] if lines.empty?
          parts << "CORROBORATE LINES (#{queue.fetch(:lines_count)} owed): #{lines.join('; ')}"
        end
        if %w[explore survey].include?(kind)
          # The BREADTH / LIBRARY QUEUE (quest restructure stage 2, I21
          # `explore-survey`; I01 DR-26): the map's never-worked entries in
          # production order (the archive's order), bounded to the entries
          # filed beside a chapter for `explore` (posed-but-untouched) and
          # unbounded for `survey` (the whole map) — capped at
          # ui.listing_cap.frontier with the honest (+N more), never silent
          # truncation. Read through the ONE query the guard reads
          # (ExploreQueue / SurveyQueue — one "untouched" predicate): the
          # prompt and v_explore_queue / v_survey_queue cannot disagree.
          # Each entry names the chapter it sits beside when it has one.
          cap = Kquest::Tools.config_value(tool_config, "ui.listing_cap.frontier")
          queue = if kind == "explore"
                    Kquest::Queries::ExploreQueue.new(conn: @conn).list(quest_id: quest_id, cap: cap)
                  else
                    Kquest::Queries::SurveyQueue.new(conn: @conn).list(quest_id: quest_id, cap: cap)
                  end
          label = kind == "explore" ? "EXPLORE QUEUE" : "SURVEY QUEUE"
          entries = queue.fetch(:entries).map do |r|
            "#{question_cell(r)} #{r.fetch(:need)} (#{tree_cell(r)})"
          end
          entries << "(+#{queue.fetch(:more)} more)" if queue.fetch(:more).positive?
          entries = ["none owed"] if entries.empty?
          parts << "#{label} (#{queue.fetch(:count)} owed, production order): #{entries.join('; ')}"
        end
        if kind == "remediate"
          # THE VIOLATIONS (I30 `remediate`, I01 DR-32): the three zeros NAMED
          # — each zero's claims by K-name (quest_seq), the counts the STATUS
          # line's own (StatusSnapshot#zero_violations reads the same three
          # datasets the counts read — the prompt and the gate cannot
          # disagree), capped at a fixed 12 per zero with the honest
          # (+N more) (the UNBUILT CHAPTERS shape); `none` at zero — never
          # silence. Then the refused kind this round returns to when the
          # zeros hold (the return row's own guard value, read through the
          # SAME GuardValues the boundary reads), never a guessed kind.
          parts.concat(violations_lines)
        end
        # THE THIN-SET SIGNAL (I65 §S2.8 — D9: a VALUE in the boundary
        # state, never a guard, never a pause; signals never act — L15).
        thin_set_line = thin_set_signal_line
        parts << thin_set_line if thin_set_line
        markers = carried_stop_markers
        parts << "STOP MARKERS: #{markers.join(' | ')}" unless markers.empty?
        parts.join("\n")
      end

      # The thin-set signal (I65 §S2.8): ONE line when sections are still
      # unaccepted AND the greatest of the four budgets' spent fractions is
      # >= 0.80 (a 0 budget is OFF and skipped). NO guard reads it — the
      # transition table's greps prove that (thin_set is NOT a vocabulary
      # word).
      def thin_set_signal_line
        coverage = Kquest::Queries::SectionCoverage.new(conn: @conn)
                     .call(quest_id: quest_id, user_id: @quest.fetch(:user_id))
        return nil unless coverage[:promised] - coverage[:accepted] > 0

        fraction = budget_spent_fractions.compact.max
        return nil unless fraction && fraction >= BigDecimal("0.80")

        format("SIGNAL: %d sections draftable, budget at %d %%",
               coverage[:promised] - coverage[:accepted], (fraction * 100).round)
      end

      def budget_spent_fractions
        budgets = {
          "quest.web_call_budget" => values_for_signal.value("web_calls_used"),
          "quest.token_budget" => values_for_signal.value("tokens_used"),
          "quest.spend_budget_usd" => values_for_signal.value("spend_used_usd"),
          "quest.max_phases" => values_for_signal.value("phases_launched")
        }
        budgets.filter_map do |key, used|
          # A config line the boundary cannot resolve is an OFF line (the
          # 0 = OFF convention; the signal never acts, never raises).
          cap = values_for_signal.config_value(key)
        rescue StandardError
          next
        else
          next if cap.nil? || cap.zero?

          BigDecimal(used.to_s) / BigDecimal(cap.to_s)
        end
      end

      def values_for_signal
        @values_for_signal ||= Kquest::Orchestrator::GuardValues.new(
          conn: @conn, quest: @quest, phase: @phase, config: @config,
          session_id: nil, watcher: nil
        )
      end

      # THE ROUND'S SHAPE, NAMED (I47 `theta-replaces-mode`; BRIEF §6 L5, §4.2;
      # AC9): every boundary state carries the resolved shape — θ, the band's
      # kind, the effort band, the fan-out ceiling and the traversal order,
      # plus the terminus axis — because θ is read at EVERY boundary and the
      # round the agent is about to work IS that shape. A chapter whose own θ
      # differs from the quest's is named too, one line each, position order:
      # an override is a visible disposition, never an invisible column
      # (note-20261207T0018Z §2.1), capped with the house's honest (+N more).
      def theta_lines
        values = theta_reader.values(quest_id: quest_id)
        band = values.fetch(:band)
        lines = ["THETA: #{theta_cell(band, theta: values.fetch(:theta))} stop=#{values.fetch(:stop)}"]
        overrides = theta_reader.chapters(quest_id: quest_id).reject { |c| c.fetch(:inherited) }
        return lines if overrides.empty?

        shown = overrides.first(UNBUILT_CHAPTERS_CAP)
        shown.each do |c|
          lines << "THETA OVERRIDES: ch.#{c.fetch(:position)} \"#{c.fetch(:title)}\" " \
                   "theta=#{c.fetch(:theta)} set_by=#{c.fetch(:set_by)} " \
                   "reason=\"#{c.fetch(:reason)}\" #{theta_cell(theta_reader.band(c.fetch(:theta)))}"
        end
        if overrides.size > shown.size
          lines << "THETA OVERRIDES: (+#{overrides.size - shown.size} more)"
        end
        lines
      end

      # ── the question tree (I48 `question-tree`) ─────────────────────────

      # THE TREE LINE (§S5.2): every chapter's OPEN question count and deepest
      # live descent, in position order, then the map's own — read through the
      # ONE tree reader (`QuestionTree#counts`, the same summary the operator's
      # page reads), capped at the house 12 with the honest (+N more),
      # `none open` at zero. This is what tells the agent, at the boundary,
      # whether the quest is working roots or descents.
      def tree_line
        counts = Kquest::Queries::QuestionTree.new(conn: @conn).counts(quest_id: quest_id)
        chapters = counts.fetch(:chapters)
        map = counts.fetch(:map)
        return "TREE: none open" if chapters.empty? && map.fetch(:open).zero?

        shown = chapters.first(UNBUILT_CHAPTERS_CAP)
        cells = shown.map do |c|
          cell = "ch.#{c.fetch(:position)} \"#{c.fetch(:title)}\" open=#{c.fetch(:open)}"
          c.fetch(:open).positive? ? "#{cell} depth=#{c.fetch(:max_depth)}" : cell
        end
        cells << "map open=#{map.fetch(:open)}"
        line = "TREE: #{cells.join(' · ')}"
        line += " (+#{chapters.size - shown.size} more)" if chapters.size > shown.size
        line
      end

      # The question's own address: `Q<n>` with its subject claim's `K<m>`
      # when it has one — never a bare `K` with no number.
      def question_cell(row)
        row[:claim_seq] ? "Q#{row.fetch(:question_seq)} (K#{row[:claim_seq]})" : "Q#{row.fetch(:question_seq)}"
      end

      # THE POSITION CELL on a queue line (§S5.1): `beside ch.3 "…", root` /
      # `beside ch.3 "…", from Q7 refinement, depth 2` / `map root` /
      # `map, from Q11 aspect, depth 1` — from the row the queue already
      # carries, never a second walk.
      def tree_cell(row)
        roots = row[:root_chapter_id].nil? ? "map" : "ch.#{row[:root_position]} \"#{row[:root_title]}\""
        if row[:parent_seq]
          "#{roots}, from Q#{row[:parent_seq]} #{row[:expansion_kind]}, depth #{row[:depth]}"
        elsif row[:root_chapter_id].nil?
          "map root"
        else
          "beside #{roots}, root"
        end
      end

      def theta_cell(band, theta: nil)
        prefix = theta ? "theta=#{theta} " : ""
        "#{prefix}band=#{band.fetch(:kind)} effort=#{band.fetch(:effort)} " \
          "fan-out=#{band.fetch(:fan_out)} order=#{band.fetch(:order)}"
      end

      VIOLATIONS_CAP = 12
      VIOLATION_LABELS = {bare_claims: "BARE CLAIMS", unreferenced: "UNREFERENCED CLAIMS",
                          dual_arm_claims: "DUAL-ARM CLAIMS"}.freeze

      def violations_lines
        violations = Kquest::Queries::StatusSnapshot.new(conn: @conn)
                                                    .zero_violations(quest_id: quest_id, cap: VIOLATIONS_CAP)
        lines = ["VIOLATIONS (the three zeros this round must clear — K<n> is the claim's quest_seq; " \
                 "the counts are the STATUS line's own):"]
        VIOLATION_LABELS.each do |zero, label|
          set = violations.fetch(zero)
          shown = set.fetch(:seqs).map { |seq| "K#{seq}" }
          line = "#{label} (#{set.fetch(:count)}): "
          line += if shown.empty?
                    "none"
                  else
                    shown.join(" ") + (set.fetch(:count) > shown.size ? " (+#{set.fetch(:count) - shown.size} more)" : "")
                  end
          lines << line
        end
        values = Kquest::Orchestrator::GuardValues.new(conn: @conn, quest: @quest, phase: @phase,
                                                       config: @config, session_id: nil, watcher: nil)
        resumes = values.value("resumes_kind")
        lines << if resumes
                   "RESUMES: #{resumes} — when the zeros hold, the boundary returns to a NEW round of this kind; " \
                     "while they are red it starts another remediate round, up to the cap."
                 else
                   "RESUMES: none — no refused kind is recorded on this row; when the zeros hold the " \
                     "boundary pauses loudly for the operator."
                 end
        lines
      end

      # The stop markers carried as provenance (I06 §5 item 4): the quest's
      # firing phases' result markers — the report says what kind of arc
      # produced it. Read from the durable `phases.result` rows, fetched as
      # TEXT and JSON-parsed (the jsonb→ruby typing varies by extension
      # load order across connections; the text form is the honest constant).
      def carried_stop_markers
        @conn[:phases].where(quest_id: quest_id).exclude(result: nil).order(:created_at)
                      .select(:id, Sequel.lit("result::text AS result_text")).to_a
                      .filter_map do |row|
          stop = parse_marker(row.fetch(:result_text))
          next unless stop

          "PROCESS_STOP: #{stop['rule_id']} at phase #{stop['phase_no']} " \
            "(#{stop['phase_kind']}) — #{stop['reason']} — #{STOP_LABEL} #{stop['route']}"
        end
      end

      def parse_marker(text)
        hash = JSON.parse(text.to_s)
        hash && hash["stop"]
      rescue JSON::ParserError, TypeError
        nil
      end

      # The loud line's route label, composed so the runner never carries a
      # bare `route: <literal>` token (the frozen negative-leg grep scans for
      # encoded-route literals; the LABEL is vocabulary, the VALUE is table
      # data — see phase_runner.rb).
      STOP_LABEL = "route".freeze

      def quest_id = @session.fetch(:quest_id)

      def process_value(key)
        raw = @config.fetch(:process)[key]
        raw.is_a?(Numeric) ? raw : nil
      end

      def tool_config
        @tool_config ||= Kquest::Tools.config(@conn)
      end
    end
  end
end
