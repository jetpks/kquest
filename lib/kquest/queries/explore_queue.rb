# frozen_string_literal: true

module Kquest
  module Queries
    # THE BREADTH QUEUE (quest restructure stage 2, I21 `explore-survey`;
    # parent plan §2 — the breadth row; §5 — lightly is a three-valued filed
    # note; stage-2 note §7 ruling (f)).
    #
    # ONE reader of the POSED-BUT-UNTOUCHED questions: the guard variable
    # `v_explore_queue` (PhaseRunner::GuardValues) and the `explore` prompt's
    # EXPLORE QUEUE listing both read it here — never re-derived.
    #
    #   owed = an OPEN need whose BRANCH IS FILED (`v_question.root_chapter_id
    #   IS NOT NULL` — the reader's hinge judgment, the SettleQueue needs
    #   bound: the question was judged to hang on a chapter's answer, and a
    #   DESCENT inherits its root's chapter, derived by the walk, never
    #   copied — I48 `question-tree`) that no session ever WORKED —
    #   SurveyQueue's ONE "untouched" predicate (ruling (f)), never a second
    #   definition.
    #
    #   A filed-beside-chapter need a session already touched is the MAP,
    #   not owed (the next work on it is settle's); an unfiled need is the
    #   map too (nobody judged a chapter's answer to hinge on it) — the
    #   library question's territory (SurveyQueue), never breadth's. So
    #   v_explore_queue ≤ v_survey_queue always.
    #
    # ORDER: production order (the archive's order — SurveyQueue's).
    class ExploreQueue
      def initialize(conn:)
        @conn = conn
        @survey_queue = SurveyQueue.new(conn: conn)
      end

      def entries(quest_id:)
        @survey_queue.entries(quest_id:).exclude(Sequel[:v_question][:root_chapter_id] => nil)
      end

      # The guard's number.
      def count(quest_id:)
        entries(quest_id:).count
      end

      # The prompt's listing: capped at `cap:` rows with the honest overflow
      # count — never silent truncation.
      def list(quest_id:, cap:)
        rows = entries(quest_id:).to_a
        {count: rows.size, entries: rows.first(cap), more: [rows.size - cap, 0].max}
      end
    end
  end
end
