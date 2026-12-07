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
    # `position`: a proposal is minted by `propose`, accepted or rejected by
    # `dispose`, and a chapter's `active`/`further_work`/`retired` lifecycle
    # has no door in this iteration (that is the surface's, ENTRY 2). Absent
    # fields are untouched — a call that names nothing changes nothing, and
    # says so (`no-fields`).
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
           "reason" => {"type" => "string"}
         },
         "required" => %w[position]}
      end

      def mutates? = true

      def execute(**args)
        operator_only!("edit")

        chapter = writable_chapter_at(args[:position], tool: "edit")
        columns = columns_from(args)
        conn[:chapters].where(id: chapter.fetch(:id)).update(columns)
        reply(chapter, columns)
      end

      private

      # The write set, and its two provenance laws. A blank text is refused
      # with `propose`'s frozen `text-blank` (the ONE copy of that class — the
      # `frontier_file` borrow precedent; `edit`'s frozen five do not include
      # a blank-text class and a blank title would reach
      # `ck_chapters_title` raw).
      def columns_from(args)
        named = FIELDS.select { |f| args.key?(f.to_sym) }
        if named.empty?
          refuse("edit", "no-fields", fields: FIELDS.map { |f| "#{f}=" }.join(", "))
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

      def reply(chapter, columns)
        changed = columns.keys.map { |k| k.to_s }.sort.join(", ")
        verbatim = columns[:title] ? " — \"#{columns[:title]}\"" : ""
        "edited: ch.#{chapter.fetch(:position)} — wrote #{changed}#{verbatim}; " \
          "every field the call did not name is untouched, and the chapter's state is unchanged " \
          "(#{chapter.fetch(:state)})"
      end
    end
  end
end
