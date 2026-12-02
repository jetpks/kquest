# frozen_string_literal: true

module Kquest
  module Queries
    # Seeds the SKELETON (chapters) from a quest's briefing: one chapter per
    # entry of the binding phase's `phases.result.topic_questions`, in order —
    # stage 1 step (2) of the quest restructure. Idempotent per quest: a quest
    # that already has chapters is left alone (the operator owns them from
    # here). Dry by default; `seed!` writes. Driven by
    # `script/seed_chapters_from_topic_questions.rb`.
    class ChapterSeed
      TITLE_MAX = 120
      # A lead boundary: a sentence end followed by a capital (so "vs. text"
      # and "(stack? plus" do not cut), or a lead-in `:` / `—` before the
      # elaboration. The briefing's questions are dense and multi-part; the
      # title is the lead, the intent keeps the whole.
      FIRST_SENTENCE = /(?<=[.?!])\s+(?=[A-Z"“(])|:\s+|—\s+/.freeze
      TRAILING_LEAD_IN = /[:—,;\s]+\z/.freeze

      def initialize(conn:)
        @conn = conn
      end

      # The chapter title for a topic question: its first sentence, capped.
      # The briefing's questions are dense and multi-part; the title is the
      # lead clause, the intent keeps the whole.
      def self.title_for(question)
        first = question.to_s.split(FIRST_SENTENCE).first.to_s.sub(TRAILING_LEAD_IN, "").strip
        return first if first.length <= TITLE_MAX

        first[0, TITLE_MAX - 1].rstrip + "…"
      end

      # The seed plan for a quest: one row per topic question.
      # [{phase_id:, position:, title:, intent:, source:}] — [] when the
      # quest carries no topic_questions.
      def plan(quest_id:)
        phase = binding_phase(quest_id)
        return [] unless phase

        phase[:topic_questions].each_with_index.map do |q, i|
          {phase_id: phase[:id], position: i + 1, title: self.class.title_for(q),
           intent: q, source: "topic_questions[#{i}]"}
        end
      end

      def seeded?(quest_id:)
        !@conn[:chapters].where(quest_id: quest_id).empty?
      end

      # Idempotent write. Returns {chapters: n} or {skipped: :already_seeded
      # | :no_topic_questions, chapters: 0}.
      def seed!(quest_id:, user_id:)
        return {skipped: :already_seeded, chapters: 0} if seeded?(quest_id: quest_id)

        rows = plan(quest_id: quest_id)
        return {skipped: :no_topic_questions, chapters: 0} if rows.empty?

        rows.each do |r|
          @conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: r[:position],
                                  title: r[:title], intent: r[:intent], state: "active", source: r[:source])
        end
        {chapters: rows.length}
      end

      # The quest's phases that carry topic_questions, earliest round first.
      def binding_phase(quest_id)
        row = @conn[:phases].where(quest_id: quest_id)
                            .where(Sequel.pg_jsonb_op(:result).has_key?("topic_questions"))
                            .order(:round_no, :created_at)
                            .first
        return nil unless row

        row.merge(topic_questions: row[:result]["topic_questions"])
      end
    end
  end
end
