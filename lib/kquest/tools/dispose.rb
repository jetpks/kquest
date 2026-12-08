# frozen_string_literal: true

require_relative "proposal_common"

module Kquest
  module Tools
    # Dispose of ONE staged row (I50 `proposal-unit`; BRIEF §6 L15/L20, note
    # §2.1/§2.2). The operator's verb, and only the operator's.
    #
    # ACCEPT is the smallest write the law allows: a chapter's
    # `state='proposed' → 'active'`, a question's `'proposed' → 'open'` —
    # nothing else. The title, the intent, the position, the `Q` alias and the
    # stance stay the proposal's, because accepting a proposal is not
    # rewriting it (`edit` is the pen, and it is a separate door).
    #
    # REJECT DELETES the staged row: it never became anything, so there is
    # nothing to retire and the audit row is the record. The
    # `proposal-referenced` tripwire stands in front of the delete — a filed
    # need, a linked claim, a build declaration or a built-for claim naming
    # the row would vanish from under whatever holds it. Every writer refuses
    # a staged chapter (§S2 row 25) and the one operator door that could file
    # beside one is shut (§S2 row 28), so the tripwire is insurance, not the
    # defence.
    #
    # THE STANCE OVERRIDE IS THE OPERATOR'S, ON THE TWO PARENT EDGES: a
    # stance triple rides an EDGE — `chapters.expansion_*` for a root chapter,
    # `frontier_entries.expansion_*` for a descent — so `expansion=` with
    # `reason=` at accept writes those three columns with
    # `expansion_set_by='operator'` and the operator's own why on exactly
    # those two shapes. No read rewrites it (the readers never write) and no
    # later `edit` of an unrelated field touches it.
    #
    # THE LIFECYCLE DISPOSITIONS (I51 `briefing-pen`, Spec §S4.1): `retire`
    # takes an `active` chapter to `retired` and `restore` takes it back. A
    # retired chapter is NOT OWED and NOT A SECTION of the accepted scope
    # (BRIEF §6 L3/L22): the outline counts it `out_of_scope`, every queue of its
    # questions stops asking, and the rows under it KEEP their state — the
    # downward routing of a retired chapter is not built (note §2.7 Hazard 5; arc
    # 4). The reply says what stands under it (the filed questions, the linked
    # claims) so the operator retires with the number in hand, never blind.
    # A QUESTION is not retirable here: its lifecycle is accept | reject, and
    # question-level retirement has no door in this arc (`not-proposed`'s line
    # teaches both shapes).
    #
    # A MAP ROOT IS NOT ONE OF THEM (I56 §S7.3: the refusal NARROWED — before
    # migration 43's third arm a root filing carried no triple either):
    # `ck_frontier_expansion_provenance`'s three arms give the map root —
    # `parent_id` AND `chapter_id` both NULL — no triple, while a ROOT FILING
    # (chapter_id SET, parent_id NULL) carries the same all-or-nothing triple
    # a descent does, so the operator's override is WRITTEN there with
    # `expansion_set_by=operator`. There is no edge on the map root to
    # override, so an override on that shape is REFUSED here — before the
    # write — with a frozen class that names the fix, never a raw CHECK
    # violation out of the UPDATE.
    class Dispose < Base
      include ProposalCommon

      tool_name "dispose"

      DISPOSITIONS = %w[accept reject retire restore].freeze

      parameters do
        {"type" => "object",
         "properties" => {
           "position" => {"type" => "integer", "minimum" => 1},
           "question" => {"type" => "string"},
           "disposition" => {"type" => "string", "enum" => DISPOSITIONS},
           "expansion" => {"type" => "string", "enum" => ProposalCommon::STANCES},
           "reason" => {"type" => "string"}
         },
         "required" => %w[disposition]}
      end

      def mutates? = true

      def execute(**args)
        operator_only!("dispose")

        target = one_target!(args)
        override = override_columns(args)
        disposition = args[:disposition].to_s.strip
        unless DISPOSITIONS.include?(disposition)
          refuse("dispose", "target-required",
                 got: "disposition=#{args[:disposition].to_s.inspect} (the four are " \
                      "#{DISPOSITIONS.join(' | ')})")
        end

        case target
        when :chapter then dispose_chapter!(args[:position], disposition, override)
        else dispose_question!(args[:question], disposition, override)
        end
      end

      private

      # Exactly ONE target (§S3.2). Both, or neither, is `target-required` —
      # the class names the shape the call must take.
      def one_target!(args)
        has_position = args.key?(:position)
        has_question = args.key?(:question)
        return :chapter if has_position && !has_question
        return :question if has_question && !has_position

        refuse("dispose", "target-required",
               got: has_position ? "position= AND question=" : "the call (no position=, no question=)",
               disposition: "accept | reject")
      end

      # The operator's stance override, or empty. An override needs both the
      # value and the why: `stance-unknown` is the class that teaches the
      # shape (an override with no reason records nothing — the DDL's
      # all-or-nothing provenance is exactly that law).
      def override_columns(args)
        return {} unless args.key?(:expansion) || args.key?(:reason)

        value = args[:expansion].to_s.strip
        reason = args[:reason].to_s.strip
        if value.empty? || reason.empty?
          got = if value.empty? then "reason= with no expansion="
                elsif reason.empty? then "expansion=#{value} with no reason="
                else "(no override)"
                end
          refuse("dispose", "stance-unknown", got: got, takes: ProposalCommon::STANCES.join(" | "))
        end
        unless ProposalCommon::STANCES.include?(value)
          refuse("dispose", "stance-unknown", got: value, takes: ProposalCommon::STANCES.join(" | "))
        end
        stance_columns(value, set_by: "operator", reason: reason)
      end

      # The override's ADDRESS law (I56 §S7.3): a stance is stored on an EDGE
      # or a filing — the root CHAPTER, the DESCENT (parent_id SET) and, since
      # migration 43's third arm, the ROOT FILING (chapter_id SET, parent_id
      # NULL) all carry the triple. Only the MAP ROOT (parent_id AND
      # chapter_id both NULL) can carry no triple at all, so ITS override is
      # refused here rather than thrown at
      # `ck_frontier_expansion_provenance` by the UPDATE (a raw
      # `Sequel::CheckConstraintViolation` names no fix and is not a frozen
      # class). `stance-unknown` is the class §S3.7 designates for an
      # override; its line teaches the three shapes that carry one and the
      # map root that does not.
      def refuse_edgeless_override!(question, override)
        # `question` may arrive as a v_question row (the view names the
        # BRANCH's chapter `root_chapter_id`, never the filing's own
        # `chapter_id`) — the address law reads the TABLE's own columns.
        row = conn[:frontier_entries].where(id: question.fetch(:id)).first
        return if override.empty? || !(row[:parent_id].nil? && row[:chapter_id].nil?)

        refuse("dispose", "stance-unknown",
               got: "expansion=#{override.fetch(:expansion_kind)} on the MAP ROOT " \
                    "#{question_alias(question)} (parent_id IS NULL AND chapter_id IS NULL)",
               takes: ProposalCommon::STANCES.join(" | "))
      end

      # ── a staged chapter ────────────────────────────────────────────────

      def dispose_chapter!(position, disposition, override)
        chapter = chapter_at(position, tool: "dispose")
        return retire_chapter!(chapter) if disposition == "retire"
        return restore_chapter!(chapter) if disposition == "restore"

        unless chapter.fetch(:state) == "proposed"
          refuse("dispose", "not-proposed", target: "ch.#{chapter.fetch(:position)} " \
                                               "\"#{chapter.fetch(:title)}\"",
                                            state: chapter.fetch(:state))
        end

        if disposition == "accept"
          # ACCEPT CHANGES ONLY `state` — plus the operator's override when
          # they gave one. Nothing else is written, so the title, the intent,
          # the position and the proposal's stance survive byte for byte.
          conn[:chapters].where(id: chapter.fetch(:id)).update(state: "active", **override)
          "accepted: ch.#{chapter.fetch(:position)} \"#{chapter.fetch(:title)}\" is ACTIVE — " \
            "it is scope now#{override.empty? ? '' : ' (the stance override is the operator\'s)'}; " \
            "every reader sees it, and every queue of its questions is owed"
        else
          refuse_referenced!("ch.#{chapter.fetch(:position)} \"#{chapter.fetch(:title)}\"",
                             chapter_references(chapter))
          conn[:chapters].where(id: chapter.fetch(:id)).delete
          "rejected: ch.#{chapter.fetch(:position)} \"#{chapter.fetch(:title)}\" is DELETED — " \
            "a staged row never became anything, so nothing is retired; position " \
            "#{chapter.fetch(:position)} is free again and the audit row is the record"
        end
      end

      # ── a staged question ───────────────────────────────────────────────

      def dispose_question!(ref, disposition, override)
        question = question_at(ref, tool: "dispose")
        # A QUESTION is disposed of by accept | reject only: §S4.1's deliberate
        # narrowing — `retire`/`restore` name a CHAPTER's lifecycle, and a
        # question-level retirement has no door in this arc. `not-proposed` is
        # the frozen class; its line teaches both lifecycles.
        if %w[retire restore].include?(disposition) ||
           question.fetch(:state) != "proposed"
          refuse("dispose", "not-proposed", target: question_alias(question),
                                            state: question.fetch(:state))
        end

        if disposition == "accept"
          refuse_edgeless_override!(question, override)
          conn[:frontier_entries].where(id: question.fetch(:id)).update(state: "open", **override)
          where = question[:on_map] ? "a map root: on the frontier, unowed by any chapter" \
                                    : "beside ch.#{question[:root_position]}"
          override_cell = override.empty? ? "" : " (the stance override is the operator's)"
          "accepted: #{question_alias(question)} is OPEN — it is owed now (#{where})" \
            "#{override_cell}; the alias is unchanged — it was ranked when the row was staged"
        else
          refuse_referenced!(question_alias(question), question_references(question))
          begin
            conn[:frontier_entries].where(id: question.fetch(:id)).delete
          rescue Sequel::ForeignKeyConstraintViolation
            # THE RACE'S BACKSTOP (I59 §S1.7.6, D12): `PROPOSAL-REFERENCED`
            # read the children, then a child LANDED under the row before the
            # delete — `fk_frontier_parent` is the arbiter and the operator
            # never reads a raw error; the frozen class names the fix. The
            # agent's side of the same race reads the harness's frozen
            # TOOL-FAILURE line and retries into `PARENT-NOT-OPEN`.
            refuse("dispose", "proposal-referenced", target: question_alias(question),
                   held: "a descent that landed under it in the same instant (fk_frontier_parent)")
          end
          "rejected: #{question_alias(question)} is DELETED — a staged row never became anything, " \
            "so nothing is retired; the audit row is the record"
        end
      end

      # ── the lifecycle dispositions (§S4.1) ──────────────────────────────

      # `active` → `retired`. Anything else is the frozen `not-active` class,
      # whose line names the state it found and the two doors that fit it.
      def retire_chapter!(chapter)
        unless chapter.fetch(:state) == "active"
          refuse("dispose", "not-active", target: chapter_label(chapter),
                                          state: chapter.fetch(:state))
        end
        conn[:chapters].where(id: chapter.fetch(:id)).update(state: "retired")
        under = downward_numbers(chapter)
        "retired: #{chapter_label(chapter)} is RETIRED — it is NOT owed and NOT a section of " \
          "the accepted scope (the outline counts it out_of_scope), and every queue of its " \
          "questions stops asking; the rows under it keep their state (#{under[:questions]} " \
          "filed question(s), #{under[:claims]} linked claim(s)) — the downward routing of a " \
          "retired chapter is NOT built (note §2.7 Hazard 5; arc 4). restore it with " \
          "disposition=restore"
      end

      # `retired` → `active`. Anything else is the frozen `not-retired` class.
      def restore_chapter!(chapter)
        unless chapter.fetch(:state) == "retired"
          refuse("dispose", "not-retired", target: chapter_label(chapter),
                                           state: chapter.fetch(:state))
        end
        conn[:chapters].where(id: chapter.fetch(:id)).update(state: "active")
        "restored: #{chapter_label(chapter)} is ACTIVE again — it is scope and it is owed " \
          "exactly as it was (the rows under it never moved); retire it again with " \
          "disposition=retire"
      end

      def chapter_label(chapter)
        "ch.#{chapter.fetch(:position)} \"#{chapter.fetch(:title)}\""
      end

      # WHAT STANDS UNDER THE CHAPTER — the two counts the operator retires with
      # (note §2.7 Hazard 5): the questions filed beside its branch (open AND
      # closed) and the claims linked to it, the `claims.built_for_chapter_id`
      # column included through the SAME union the coverage reader uses.
      def downward_numbers(chapter)
        {questions: conn[:frontier_entries].where(quest_id: quest_id,
                                                  chapter_id: chapter.fetch(:id)).count,
         claims: Kquest::Queries::ChapterCoverage.new(conn: conn)
                                                 .effective_links(quest_id: quest_id)
                                                 .count { |l| l[:chapter_id] == chapter.fetch(:id) }}
      end

      # ── the tripwire (§S3.2) ────────────────────────────────────────────

      def refuse_referenced!(target, held)
        return if held.nil?

        refuse("dispose", "proposal-referenced", target: target, held: held)
      end

      # What already points at the staged chapter — the four producers the
      # build/pose/filing doors write. NIL when nothing does.
      def chapter_references(chapter)
        id = chapter.fetch(:id)
        if (need = conn[:frontier_entries].where(quest_id: quest_id, chapter_id: id).first)
          return "a filed need (#{entry_ref(need)})"
        end
        return "a linked claim (chapter_claims)" if conn[:chapter_claims].where(quest_id: quest_id, chapter_id: id).any?
        return "a build declaration (chapter_builds)" if conn[:chapter_builds].where(quest_id: quest_id, chapter_id: id).any?
        if conn[:claims].where(quest_id: quest_id, built_for_chapter_id: id).any?
          return "a claim minted for it (claims.built_for_chapter_id)"
        end

        nil
      end

      # What already points at the staged question: a descent hangs off it.
      def question_references(question)
        child = conn[:frontier_entries].where(quest_id: quest_id, parent_id: question.fetch(:id)).first
        child ? "a descent (#{question_alias(question_tree.position(entry_id: child.fetch(:id)))})" : nil
      end
    end
  end
end
