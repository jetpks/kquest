# frozen_string_literal: true

require "json"

module Kquest
  module Tools
    # Record the briefing's topic questions (I18 the §8 amendment — the
    # AGENT's write, steered conversationally): merge
    # `{"topic_questions": […]}` into the binding decompose round-1 phase's
    # `result` jsonb (the I03 DR-14 carrier — the ground truth the
    # mechanical relevance embeds need-texts against) with the landed merge
    # shape, and when `topic` is given also update `quests.topic` (the
    # recorded topic freeze — now the agent's write). BOTH writes ride the
    # harness's ONE audited transaction (the harness-owned Sequel
    # transaction the tool's writes join — I01 §3.15).
    #
    # THE SKELETON IS SEEDED HERE (operator ruling 2026-12-03: *"the agenda
    # questions… should have become chapters right then"*) — the same
    # transaction calls `Kquest::Queries::ChapterSeed#seed!(resync: true)`, so
    # one chapter per question exists the moment the questions are recorded,
    # and a revised agenda (the conversation may record its questions more
    # than once before it freezes) replaces the prior seeds while they are
    # untouched and unreferenced. The answer's last line says what became of
    # the skeleton.
    #
    # NO frozen I05 fixture (the Grounds law): in-code canonical-call
    # description (the T-CALL shape) + teaching refusals raised as
    # `Kquest::Engine::Error` with the census-able rule-id token as
    # `error_class` — audited ok=false through the standard harness path.
    class TopicQuestions < Base
      tool_name "topic_questions"

      CANONICAL_CALL = 'topic_questions questions=["…", "…"] topic="…"'.freeze

      DESCRIPTION = <<~DESC.freeze
        ```#{CANONICAL_CALL}``` — record the briefing's topic questions (and
        optionally freeze the topic) as the outcome of this conversation.
        `questions` is REQUIRED: a non-empty array of non-empty strings — the
        questions the decompose round will answer. `topic` is optional: when
        given it freezes the quest's topic. Both land in the binding phase's
        durable record (phases.result) in ONE audited write. The questions
        ARE the skeleton: one chapter per question, in order, is seeded by
        this same write (the report's chapters; a revised agenda re-seeds them).
      DESC

      parameters do
        {"type" => "object",
         "properties" => {"questions" => {"type" => "array",
                                          "items" => {"type" => "string"}},
                          "topic" => {"type" => "string"}},
         "required" => ["questions"]}
      end

      def description = DESCRIPTION

      def mutates? = true

      def execute(**args)
        questions = checked_questions!(args[:questions])
        topic = checked_topic!(args[:topic])

        merged = JSON.generate({"topic_questions" => questions})
        conn[:phases].where(id: phase_id)
                     .update(result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb", merged))
        topic_line = " — the carrier is the binding phase's phases.result"
        if topic
          conn[:quests].where(id: quest_id).update(topic: topic)
          topic_line = " — topic frozen: \"#{topic}\" (the carrier is the binding phase's phases.result)"
        end

        numbered = questions.each_with_index.map { |q, i| "#{i + 1}. #{q}" }.join("\n")
        seeded = Kquest::Queries::ChapterSeed.new(conn: conn)
                                         .seed!(quest_id: quest_id, user_id: user_id, resync: true)
        "topic_questions: recorded #{questions.size} question(s)#{topic_line}\n#{numbered}\n" \
          "#{skeleton_line(seeded, questions.size)}"
      end

      private

      # The answer's last line: what the same write did to the skeleton.
      def skeleton_line(seeded, asked)
        n = seeded[:chapters]
        case seeded[:skipped]
        when nil
          if seeded[:resynced]
            "skeleton: re-seeded to #{n} chapter(s) — the revised agenda replaced the prior seeds " \
            "(nothing referenced them)"
          else
            "skeleton: #{n} chapter(s) seeded — one per question, in order; the questions ARE the report's chapters"
          end
        when :unchanged then "skeleton: unchanged — #{asked} chapter(s) already match these questions"
        when :operator_owned
          "skeleton: left alone — this quest's chapters are operator-owned (an edited or non-seed " \
          "chapter exists); revise them on the Frontier page"
        when :referenced
          "skeleton: left alone — a chapter is already referenced (a filed need, a linked claim, or an " \
          "embedding); revise it on the Frontier page"
        else "skeleton: not seeded (#{seeded[:skipped]})"
        end
      end

      # The teaching refusals (422-class, audited ok=false): a missing or
      # empty array, non-string entries, blank entries; a blank topic.
      def checked_questions!(raw)
        unless raw.is_a?(Array) && !raw.empty?
          raise Kquest::Engine::Error.new(
            "REFUSAL: QUESTIONS-REQUIRED: `questions` must be a non-empty array of non-empty " \
            "strings — #{CANONICAL_CALL}; the topic questions are the decompose round's ground " \
            "truth and are recorded only through this tool",
            error_class: "QUESTIONS-REQUIRED"
          )
        end
        unless raw.all? { |q| q.is_a?(String) }
          raise Kquest::Engine::Error.new(
            "REFUSAL: QUESTIONS-ENTRY: every entry of `questions` must be a non-empty STRING — " \
            "#{CANONICAL_CALL} (one question per entry, in the operator's own words)",
            error_class: "QUESTIONS-ENTRY"
          )
        end
        unless raw.all? { |q| !q.strip.empty? }
          raise Kquest::Engine::Error.new(
            "REFUSAL: QUESTIONS-ENTRY: every entry of `questions` must be a non-empty STRING — " \
            "#{CANONICAL_CALL} (blank entries record nothing; drop them or write the question)",
            error_class: "QUESTIONS-ENTRY"
          )
        end
        raw
      end

      def checked_topic!(raw)
        topic = raw.to_s
        if raw && topic.strip.empty?
          raise Kquest::Engine::Error.new(
            "REFUSAL: TOPIC-BLANK: a blank `topic` freezes nothing — omit the key entirely or " \
            "carry the agreed topic text (#{CANONICAL_CALL})",
            error_class: "TOPIC-BLANK"
          )
        end
        topic.strip.empty? ? nil : topic
      end
    end
  end
end
