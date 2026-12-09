# frozen_string_literal: true

require_relative "contracted_outline"
require_relative "section_drafts"

module Kquest
  module Queries
    # THE ONE SECTION RESOLVER (I64 `section-review`, D9/R9): the writer's
    # landed `resolve_section`/`identity_of` logic MOVED OUT UNCHANGED IN
    # BEHAVIOUR (the writer and the new verifier are its two callers — one
    # module, never a second copy). An address resolves through the ONE
    # reader (`Queries::SectionDrafts`):
    #   · the dotted address ("2.1"),
    #   · the landed `Q<n>` alias — a survivor or any chain member (a
    #     contracted chain's questions share one section, L21),
    #   · the question's/chapter's uuid,
    #   · a chain MEMBER's uuid (resolves to its section's survivor),
    # and an EXISTING `stage_key` (an unplaced draft row) is reported as
    # `{unplaced:}` — the verifier's `SECTION-UNPLACED` teaching names that
    # case; anything else is `nil` (`UNKNOWN-SECTION`).
    #
    # `call` answers ONE of three shapes:
    #   {cell:, identity_ids:} — a placed section cell plus the identity ids
    #     a draft row may stand under (the survivor AND every chain member);
    #   {unplaced: <stage_key>} — the key names an unplaced draft row;
    #   nil — no section of the outline and no unplaced row under the key.
    class SectionLocator
      # The section cell plus the identity ids a draft row may stand under
      # (the survivor AND every chain member — the attach law, D1).
      def self.call(conn:, quest_id:, user_id:, input:)
        reader = SectionDrafts.new(conn: conn).call(quest_id: quest_id, user_id: user_id)
        sections = reader[:sections]
        at = sections.find { |c| c[:address] == input }
        return identity_of(conn: conn, quest_id: quest_id, cell: at) if at

        if (m = input.match(/\AQ([0-9]+)\z/))
          seq = m[1].to_i
          # The survivor's own alias, or ANY chain member's — a contracted
          # chain's questions share one section, therefore one draft (L21).
          at = sections.find { |c| c[:question_seq] == seq }
          at ||= begin
            outline = ContractedOutline.new(conn: conn).call(quest_id: quest_id)
            chain_section = outline[:sections].find do |c|
              c[:chain].any? { |s| s[:question_seq] == seq } &&
                sections.any? { |cell| cell[:address] == c[:address] }
            end
            chain_section && sections.find { |cell| cell[:address] == chain_section[:address] }
          end
          return identity_of(conn: conn, quest_id: quest_id, cell: at) if at
        end
        lowered = input.downcase
        at = sections.find do |c|
          c[:question_id]&.downcase == lowered || c[:chapter_id]&.downcase == lowered
        end
        return identity_of(conn: conn, quest_id: quest_id, cell: at) if at

        # A chain MEMBER resolves to its section's SURVIVOR (L21): the ids of
        # every member of each section, from the outline's chain (question_seq
        # → id through `v_question`).
        seq_to_id = conn[:v_question].where(quest_id: quest_id)
                                     .select(:id, :question_seq).to_a
                                     .to_h { |r| [r[:question_seq], r[:id]] }
        outline = ContractedOutline.new(conn: conn).call(quest_id: quest_id)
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
        return identity_of(conn: conn, quest_id: quest_id, cell: member_cell) if member_id

        # An EXISTING stage_key is an unplaced draft (I64: the verifier's
        # teaching names the case; the writer stages/consumes as landed).
        return {unplaced: input} if conn[:section_drafts]
                                    .where(quest_id: quest_id, stage_key: input).first

        nil
      end

      # The section cell plus the identity ids a draft row may stand under
      # (the survivor AND every chain member — the attach law, D1).
      def self.identity_of(conn:, quest_id:, cell:)
        return nil unless cell

        if cell[:kind] == "chapter"
          {cell: cell, identity_ids: [cell[:chapter_id]]}
        else
          seq_to_id = conn[:v_question].where(quest_id: quest_id)
                                       .select(:id, :question_seq).to_a
                                       .to_h { |r| [r[:question_seq], r[:id]] }
          outline = ContractedOutline.new(conn: conn).call(quest_id: quest_id)
          chain_cell = outline[:sections].find { |c| c[:address] == cell[:address] }
          ids = chain_cell[:chain].filter_map { |s| seq_to_id[s[:question_seq]] }
          {cell: cell, identity_ids: ids}
        end
      end
    end
  end
end
