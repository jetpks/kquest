# frozen_string_literal: true

module Kquest
  module Queries
    # Seeds the SKELETON (chapters) from a quest's briefing: one chapter per
    # entry of the binding phase's `phases.result.topic_questions`, in order —
    # stage 1 step (2) of the quest restructure. Idempotent per quest: a quest
    # that already has chapters is left alone (the operator owns them from
    # here) — UNLESS the caller is the briefing itself (`resync:`, below).
    # Seeded the moment the briefing records its questions (the
    # `topic_questions` tool — operator ruling 2026-12-03: *"the agenda
    # questions… should have become chapters right then"*; the backfill script
    # stays for the old fixtures). Dry by default; `seed!` writes. Also driven by
    # `script/seed_chapters_from_topic_questions.rb`.
    class ChapterSeed
      TITLE_MAX = 120
      # A lead boundary: a sentence end followed by a capital (so "vs. text"
      # and "(stack? plus" do not cut), or a lead-in `:` / `—` before the
      # elaboration. A period after a SINGLE-LETTER token is an initial or
      # an abbreviation, never a sentence end — "D.J. Bernstein", "the U.S.
      # NIST statement", "e.g. Bernstein" stay whole (I01 DR-29's follow-up:
      # the crypto quest's chapter 4 was titled "What are D.J."). Declared
      # limit: a sentence that genuinely ends on a one-letter word does not
      # cut ("…grade a. Next") — TITLE_MAX bounds it; multi-letter
      # honorifics ("Dr. Bernstein") still cut. The briefing's questions are
      # dense and multi-part; the title is the lead, the intent keeps the
      # whole.
      FIRST_SENTENCE = /(?<=[.?!])(?<!\b[A-Za-z]\.)\s+(?=[A-Z"“(])|:\s+|—\s+/.freeze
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

      # A chapter this seeder wrote and nobody has touched since: its source
      # is a seed index and it is still active. The contract for stage 3's
      # editing doors: an operator-edited chapter must NOT carry a
      # `topic_questions[i]` source (set `source` to `operator` on edit), so the
      # briefing's re-sync can never replace the operator's work.
      SEED_SOURCE = /\Atopic_questions\[\d+\]\z/.freeze

      def untouched_seed?(row)
        SEED_SOURCE.match?(row[:source].to_s) && row[:state] == "active"
      end

      # Any chapter of the quest that something already points at (a filed
      # need, a linked claim, an embedding) — never replaced. I01 DR-30
      # (ruling B′) adds the builder's two production-time facts: a
      # `chapter_builds` declaration (γ) or a claim minted for the chapter
      # (`claims.built_for_chapter_id`, β) — or a revised agenda could replace
      # a chapter the build already worked.
      def referenced?(quest_id:)
        ids = @conn[:chapters].where(quest_id: quest_id).select(:id)
        return true if @conn[:frontier_entries].where(quest_id: quest_id, chapter_id: ids).any?
        return true if @conn[:chapter_claims].where(quest_id: quest_id, chapter_id: ids).any?
        return true if @conn[:chapter_builds].where(quest_id: quest_id, chapter_id: ids).any?
        return true if @conn[:claims].where(quest_id: quest_id, built_for_chapter_id: ids).any?
        @conn[:emb_bge_m3_1024].where(chapter_id: ids).any?
      end

      # Idempotent write. Returns {chapters: n} or {skipped: :already_seeded
      # | :no_topic_questions, chapters: 0}.
      #
      # `resync: true` is the BRIEFING's call (the `topic_questions` tool): the
      # conversation may record its questions more than once before the agenda
      # freezes (quest 58020251 did, twice), so a revision replaces the prior
      # seeds — but ONLY while every chapter is an untouched seed nobody
      # references; otherwise the chapters are the operator's and the call
      # skips (:operator_owned / :referenced). An identical plan is :unchanged
      # (no churn). Returns {chapters: n, resynced: true} on replacement.
      def seed!(quest_id:, user_id:, resync: false)
        rows = plan(quest_id: quest_id)

        unless seeded?(quest_id: quest_id)
          return {skipped: :no_topic_questions, chapters: 0} if rows.empty?
          insert_plan(rows, quest_id: quest_id, user_id: user_id)
          return {chapters: rows.length}
        end

        return {skipped: :already_seeded, chapters: 0} unless resync
        return {skipped: :no_topic_questions, chapters: 0} if rows.empty?

        existing = @conn[:chapters].where(quest_id: quest_id).order(:position).to_a
        return {skipped: :operator_owned, chapters: 0} unless existing.all? { |r| untouched_seed?(r) }
        return {skipped: :referenced, chapters: 0} if referenced?(quest_id: quest_id)

        shape = ->(r) { [r[:position], r[:title], r[:intent]] }
        return {skipped: :unchanged, chapters: 0} if existing.map(&shape) == rows.map(&shape)

        @conn.transaction do
          @conn[:chapters].where(quest_id: quest_id).delete
          insert_plan(rows, quest_id: quest_id, user_id: user_id)
        end
        {chapters: rows.length, resynced: true}
      end

      def insert_plan(rows, quest_id:, user_id:)
        rows.each do |r|
          @conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: r[:position],
                                  title: r[:title], intent: r[:intent], state: "active", source: r[:source])
        end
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
