# frozen_string_literal: true

module Kquest
  module Tools
    # File an OPEN frontier question BESIDE the chapter whose answer hinges on
    # it (quest restructure stage 2, I19 `settle`; I05 DR-11; parent plan §6
    # as reframed by the operator's delegation ruling — "this is exactly the
    # kind of work i would expect an llm to be good at"). The filing is the
    # READER's hinge judgment (K111 — a relation matters when it is
    # exceptional under a description), performed in-session with a reason;
    # provenance is `model`. Filed questions are the MAP: a filing makes the
    # question owed only because the chapter's question derives the queue
    # (v_settle_queue), never by a computed promotion; the anchor-sharing
    # computation stays an operator cross-check, never a gate. A MOVE (the
    # entry already beside ANOTHER chapter) rewrites the filing; the same
    # chapter refuses (`already-beside`). Every refusal precedes the write;
    # the write rides the harness's mutation transaction (the `tool_calls`
    # audit row + the transcript append — DR-10) and its one-writer guard.
    class FrontierFile < Base
      tool_name "frontier_file"

      parameters do
        {"type" => "object",
         "properties" => {
           "entry" => {"type" => "string"},
           "beside" => {"type" => "integer", "minimum" => 1},
           "reason" => {"type" => "string"}
         },
         "required" => %w[entry beside reason]}
      end

      def mutates? = true

      def execute(**args)
        reason = args[:reason].to_s
        refuse("frontier_file", "reason-empty") if reason.strip.empty?

        claim = find_node!(args[:entry], tool: "frontier_file", param: :entry)

        open = conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                             state: "open").first
        unless open
          refuse("frontier_file", "entry-closed", alias: claim_alias(claim))
        end

        beside = args[:beside]
        position = Integer(beside.to_s, 10) rescue nil
        chapter = position && conn[:chapters].where(quest_id: quest_id, position: position).first
        unless chapter
          refuse("frontier_file", "unknown-chapter", chapter: beside.to_s)
        end

        if chapter.fetch(:state) != "active"
          refuse("frontier_file", "chapter-retired", position: chapter.fetch(:position),
                 title: chapter.fetch(:title), state: chapter.fetch(:state))
        end

        if open[:chapter_id] && open[:chapter_id] == chapter[:id]
          refuse("frontier_file", "already-beside", alias: claim_alias(claim),
                 position: chapter.fetch(:position), title: chapter.fetch(:title))
        end

        conn[:frontier_entries].where(id: open[:id]).update(
          chapter_id: chapter[:id], chapter_set_by: "model", chapter_reason: reason.strip
        )
        "#{claim_alias(claim)} frontier entry filed beside chapter #{chapter.fetch(:position)} " \
          "(\"#{chapter.fetch(:title)}\") — chapter_set_by=model"
      end
    end
  end
end
