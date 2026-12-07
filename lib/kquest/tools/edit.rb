# frozen_string_literal: true

require_relative "proposal_common"

module Kquest
  module Tools
    # The operator's pen on ONE chapter (I50 `proposal-unit`; BRIEF §6 L20,
    # note §2.3). Accepted (`active`) or staged (`proposed`) — the pen is
    # shared, and what it writes is the skeleton's own vocabulary: `title`,
    # `intent`, `theta` and the stance.
    #
    # ONE DOOR PER TRANSITION (§S9). `edit` carries NO `state` and NO
    # `position` — the ADDRESS is the chapter's, and a chapter's
    # `active`/`retired` lifecycle is `dispose`'s (`retire`/`restore`, I51
    # §S4.1). Absent fields are untouched — a call that names nothing changes
    # nothing, and says so (`no-fields`).
    #
    # `move_to` IS THE ORDER, NOT A FIELD (I51 `briefing-pen`, Spec §S4.2): the
    # target index `1..N` over the quest's chapters in `position` order (ANY
    # state — a staged row keeps its place too), and the renumber is contiguous:
    # the row leaves the order, re-enters at the target, and every row is
    # rewritten `1..N` under the quest's allocation lock (the `propose` funnel —
    # `uq_chapters_quest_position` is `(quest_id, position)`, so a renumber that
    # did not serialize would collide with itself). A `move_to` equal to the
    # current position is a SUCCESS that says so: the operator is pressing the
    # same arrow. The reply states the consequence out loud — the outline's
    # addresses are POSITIONAL (I49's stated rule), so the sections after the
    # moved row renumber.
    #
    # THE WHY TRAVELS WITH THE VALUE: `theta=` and `expansion=` each require
    # `reason=`, and the columns then carry `theta_set_by=operator` /
    # `expansion_set_by=operator`. An override is a visible disposition, never
    # an invisible column (note §2.1).
    #
    # NO SENTENCE-SLICING EXISTS ANYWHERE: the title is text the operator
    # wrote, as given, however long.
    class Edit < Base
      include ProposalCommon

      tool_name "edit"

      FIELDS = %w[title intent theta expansion].freeze

      parameters do
        {"type" => "object",
         "properties" => {
           "position" => {"type" => "integer", "minimum" => 1},
           "title" => {"type" => "string"},
           "intent" => {"type" => "string"},
           "theta" => {"type" => "string", "enum" => Kquest::Queries::Theta::THETAS},
           "expansion" => {"type" => "string", "enum" => ProposalCommon::STANCES},
           "reason" => {"type" => "string"},
           "move_to" => {"type" => "integer", "minimum" => 1}
         },
         "required" => %w[position]}
      end

      def mutates? = true

      def execute(**args)
        operator_only!("edit")

        chapter = writable_chapter_at(args[:position], tool: "edit")
        moved = args.key?(:move_to) ? move!(chapter, args[:move_to]) : nil
        columns = columns_from(args)
        conn[:chapters].where(id: chapter.fetch(:id)).update(columns) unless columns.empty?
        reply(chapter, columns, moved: moved)
      end

      private

      # The write set, and its two provenance laws. A blank text is refused
      # with `propose`'s frozen `text-blank` (the ONE copy of that class — the
      # `frontier_file` borrow precedent; `edit`'s frozen five do not include
      # a blank-text class and a blank title would reach
      # `ck_chapters_title` raw).
      def columns_from(args)
        named = FIELDS.select { |f| args.key?(f.to_sym) }
        if named.empty? && !args.key?(:move_to)
          refuse("edit", "no-fields", fields: (FIELDS + %w[move_to]).map { |f| "#{f}=" }.join(", "))
        end

        columns = {}
        columns[:title] = text!(args[:title], "title") if args.key?(:title)
        columns[:intent] = text!(args[:intent], "intent") if args.key?(:intent)

        if args.key?(:theta)
          theta = args[:theta].to_s.strip
          unless Kquest::Queries::Theta::THETAS.include?(theta)
            refuse("edit", "theta-unknown", got: theta,
                                            takes: Kquest::Queries::Theta::THETAS.join(" | "))
          end
          columns.merge!(theta: theta, theta_set_by: "operator",
                         theta_reason: why!(args, "theta="))
        end

        if args.key?(:expansion)
          value = args[:expansion].to_s.strip
          # The stance's own unknown-value class lives in `propose`'s fixture
          # (the ONE copy — `edit`'s frozen five name none, and a second copy
          # of a class is the thing I24 (d) forbids).
          unless ProposalCommon::STANCES.include?(value)
            refuse("propose", "stance-unknown", got: value,
                                                takes: ProposalCommon::STANCES.join(" | "))
          end
          columns.merge!(stance_columns(value, set_by: "operator",
                                               reason: why!(args, "expansion=")))
        end
        columns
      end

      # The value's own why, REQUIRED (`reason-required`): a value with no
      # reason violates the provenance CHECKs, and the tool teaches first.
      def why!(args, field)
        reason = args[:reason].to_s.strip
        return reason unless reason.empty?

        refuse("edit", "reason-required", field: field)
      end

      def text!(raw, field)
        text = raw.to_s
        return text unless text.strip.empty?

        refuse("propose", "text-blank", field: "#{field}=")
      end

      def reply(chapter, columns, moved: nil)
        written = columns.empty? ? "no field" : columns.keys.map { |k| k.to_s }.sort.join(", ")
        verbatim = columns[:title] ? " — \"#{columns[:title]}\"" : ""
        "#{move_sentence(chapter, moved)} — wrote #{written}#{verbatim}; " \
          "every field the call did not name is untouched, and the chapter's state is unchanged " \
          "(#{chapter.fetch(:state)})"
      end

      # §S4.2's consequence, said out loud (the addresses are positional).
      def move_sentence(chapter, moved)
        return "edited: ch.#{chapter.fetch(:position)}" unless moved
        return "moved: #{chapter_label(chapter)} stays at position #{moved.fetch(:position)} " \
               "(nothing to renumber — the call named the place it already holds)" if
          moved.fetch(:unchanged)

        "moved: #{chapter_label(chapter)} → position #{moved.fetch(:position)} of " \
          "#{moved.fetch(:total)}, and the quest's chapters are renumbered 1..#{moved.fetch(:total)} " \
          "contiguously; the outline's addresses are POSITIONAL — the sections at and after it " \
          "renumber (I49's stated rule), and nothing else moves"
      end

      def chapter_label(chapter)
        "ch.#{chapter.fetch(:position)} \"#{chapter.fetch(:title)}\""
      end

      # ── the order (§S4.2) ────────────────────────────────────────────────

      # Reorder under the quest's allocation lock: the target is `1..N` over the
      # chapters in position order (ANY state), out of range is `position-unknown`
      # (a class distinct from `unknown-chapter`, which is the row's ADDRESS),
      # and every row is rewritten contiguously. The two-step renumber (+N, then
      # 1..N) is what makes the write collision-free inside the lock:
      # `uq_chapters_quest_position` is checked per STATEMENT as well as at
      # commit, so a direct swap would raise on the intermediate state.
      def move!(chapter, raw)
        target = Integer(raw.to_s, 10) rescue nil
        with_quest_allocation_lock do
          rows = conn[:chapters].where(quest_id: quest_id).order(:position).to_a
          total = rows.size
          unless target && target.between?(1, total)
            refuse("edit", "position-unknown", got: raw.to_s, range: "1..#{total}")
          end
          from = rows.index { |r| r.fetch(:id) == chapter.fetch(:id) }
          if from.nil?
            # The addressed row is not in the order (it was deleted under us):
            # the same class teaches it, with the range it read.
            refuse("edit", "position-unknown", got: raw.to_s, range: "1..#{total}")
          end
          if target - 1 == from
            return {position: row_position(chapter), total: total, unchanged: true}
          end

          order = rows.dup
          moving = order.delete_at(from)
          order.insert(target - 1, moving)
          # Two steps, inside the lock: shift EVERY row into a disjoint band,
          # then assign 1..N. `uq_chapters_quest_position` is checked per
          # statement, so a direct rewrite would collide on the intermediate
          # state (a swap is the smallest case).
          conn[:chapters].where(quest_id: quest_id)
                         .update(position: Sequel.lit("position + #{total + 1}"))
          order.each_with_index do |row, i|
            conn[:chapters].where(id: row.fetch(:id)).update(position: i + 1)
          end
          {position: target, total: total, unchanged: false}
        end
      end

      def row_position(chapter)
        conn[:chapters].where(id: chapter.fetch(:id)).get(:position)
      end
    end
  end
end
