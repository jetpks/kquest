# frozen_string_literal: true

require_relative "contracted_outline"

module Kquest
  module Queries
    # THE BLIND-SPOT METRIC (I59 `rivals` §S1.5; BRIEF §6 L23 as amended, L17):
    # a rival is its own proposal at every θ and is COUNTED, never owed — this
    # reader answers "how many questions have no rival", the metric the brief
    # names, and nothing else: no gate, no route, no refusal. The public
    # surface is `call` alone.
    #
    #   a question HAS a rival iff a child row with `expansion_kind = 'rival'`
    #   exists in scope (`open` or `closed` — a closed rival counts as
    #   considered: its closure is the record); a `proposed` rival does NOT
    #   count (a staged row is not scope — accepting it flips the number, not
    #   before). A chapter is a root question whose children are the
    #   root-level filings beside it (`chapter_id`, `parent_id NULL`) with the
    #   `rival` stance.
    #
    # MEMBERS in scope: every non-`proposed` `v_question` row (closed included)
    # and every non-`proposed` chapter. The SECTION of a question is the
    # contracted section whose `chain` holds it (the caller's ONE outline
    # payload — I49's rule: this reader derives, it never re-derives the
    # document); a chapter section's member is the chapter itself; map
    # questions (`root_chapter_id NULL`) ride under `map`.
    #
    # WHOLE DOCUMENT OR NOTHING: when the passed document was capped
    # (`outline[:more] > 0`) the reader reads the WHOLE document once more
    # through the same reader (`cap: WHOLE_DOCUMENT`) — the metric is whole or
    # it is not the metric. `quest` is the sum of the sections and the map, so
    # the three answers cannot disagree.
    #
    # DERIVED, NEVER STORED (L17): no column, no table, no write — one read
    # beside the outline's own, computed at read time.
    class BlindSpot
      # The frozen sentence the pages render beside the number (the house law:
      # the server says the words, the page detects nothing).
      LABEL = "a question has a rival when a rival child of it is in scope " \
              "(open or closed — a closed rival counts: its closure is the record); " \
              "a staged rival is not scope and does not count, so accepting one moves " \
              "the number; nothing owes a rival — questions with no rival are counted, " \
              "never refused".freeze

      # The cap the whole-document re-read uses (the outline's own L15 cap).
      WHOLE_DOCUMENT = Kquest::Queries::ContractedOutline::OUTLINE_CAP

      def initialize(conn:)
        @conn = conn
      end

      def call(quest_id:, outline: nil)
        payload = outline
        if payload.nil? || payload.fetch(:more, 0).positive?
          payload = Kquest::Queries::ContractedOutline.new(conn: @conn)
                                                     .call(quest_id: quest_id, cap: WHOLE_DOCUMENT)
        end

        index = rival_index(quest_id)
        chapter_id_by_position = @conn[:chapters].where(quest_id: quest_id)
                                                 .exclude(state: "proposed")
                                                 .select(:id, :position)
                                                 .to_h { |r| [r[:position], r[:id]] }

        sections = payload.fetch(:sections).map do |s|
          if s.fetch(:kind) == "chapter"
            has_rival = index[:rival_chapter_ids].include?(chapter_id_by_position.fetch(s.dig(:chapter, :position), nil))
            {address: s.fetch(:address), kind: "chapter", questions: 1,
             without_rival: has_rival ? 0 : 1}
          else
            chain = s.fetch(:chain)
            without = chain.count { |step| !index[:rival_parent_seqs].include?(step.fetch(:question_seq)) }
            {address: s.fetch(:address), kind: "question", questions: chain.size,
             without_rival: without}
          end
        end

        map_rows = index[:rows].select { |r| r[:root_chapter_id].nil? }
        map_without = map_rows.count { |r| !index[:rival_parent_ids].include?(r[:id]) }

        section_questions = sections.sum { |s| s.fetch(:questions) }
        section_without = sections.sum { |s| s.fetch(:without_rival) }
        questions = section_questions + map_rows.size
        without_rival = section_without + map_without

        {
          quest_id: quest_id,
          quest: {questions: questions, without_rival: without_rival,
                  considered: questions - without_rival},
          sections: sections,
          map: {questions: map_rows.size, without_rival: map_without},
          whole_document: true,
          label: LABEL
        }
      end

      private

      # ONE read of the quest's in-scope questions (the outline's own view and
      # its own exclusion), indexed three ways: which questions carry a rival
      # child (by id and by `question_seq` — the payload's chain steps carry
      # the rank, not the id), which chapters have a rival filing beside them,
      # and the map's own rows.
      def rival_index(quest_id)
        rows = @conn[:v_question].where(quest_id: quest_id).exclude(state: "proposed").to_a
        children_by_parent = rows.select { |r| r[:parent_id] }.group_by { |r| r[:parent_id] }
        rival_parent_ids = children_by_parent
                           .select { |_, kids| kids.any? { |k| k[:expansion_kind] == "rival" } }
                           .keys
        rival_chapter_ids = rows.select { |r| r[:parent_id].nil? && r[:chapter_id] &&
                                                    r[:expansion_kind] == "rival" }
                                .map { |r| r[:chapter_id] }.uniq
        seq_by_id = rows.to_h { |r| [r[:id], r[:question_seq]] }
        {rows: rows, rival_parent_ids: rival_parent_ids,
         rival_parent_seqs: rival_parent_ids.map { |id| seq_by_id.fetch(id) },
         rival_chapter_ids: rival_chapter_ids}
      end
    end
  end
end
