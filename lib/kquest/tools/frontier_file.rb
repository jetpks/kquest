# frozen_string_literal: true

module Kquest
  module Tools
    # File an OPEN frontier question BESIDE the chapter whose answer hinges on
    # it (quest restructure stage 2, I19 `settle`; I05 DR-11; parent plan §6
    # as reframed by the operator's delegation ruling — "this is exactly the
    # kind of work i would expect an llm to be good at"). The filing is the
    # READER's hinge judgment (K111 — a relation matters when it is
    # exceptional under a description), performed in-session with a reason;
    # provenance is `model`. FILING IS THE PROMOTION from map to queue (I05
    # DR-16): the UNFILED questions are the map; a filed question is OWED by
    # its chapter's next settle round — v_settle_queue counts it because
    # SettleQueue's needs side IS the filed set. `frontier_add
    # chapter_position=` is the one-call pose-and-file form; this tool files
    # an entry that already exists. The anchor-sharing computation stays an
    # operator cross-check, never a gate. A MOVE (the
    # entry already beside ANOTHER chapter) rewrites the filing; the same
    # chapter refuses (`already-beside`). Every refusal precedes the write;
    # the write rides the harness's mutation transaction (the `tool_calls`
    # audit row + the transcript append — DR-10) and its one-writer guard.
    #
    # The fields are named for what they accept (I05 DR-14, the stage-2 live
    # observation on quest 58020251): `claim` (a claim alias/URN — the tool
    # finds that claim's OPEN entry; the old `entry` was named for what the
    # tool does) and `chapter_position` (a chapter position, 1, 2, … — the
    # old `beside`). The task texts' examples carry the same names.
    #
    # The chapter is resolved BEFORE the entry (I01 DR-28, the same
    # observation's compounding cause ii): the chapter is the structural
    # referent, and when it is missing or retired that is the first thing
    # wrong — a model that named a chapter that did not exist was refused
    # ENTRY-CLOSED and sent to re-pose a question that had nowhere to file.
    class FrontierFile < Base
      tool_name "frontier_file"

      parameters do
        {"type" => "object",
         "properties" => {
           "claim" => {"type" => "string"},
           "chapter_position" => {"type" => "integer", "minimum" => 1},
           "reason" => {"type" => "string"}
         },
         "required" => %w[claim chapter_position reason]}
      end

      def mutates? = true

      def execute(**args)
        reason = args[:reason].to_s
        refuse("frontier_file", "reason-empty") if reason.strip.empty?

        claim = find_node!(args[:claim], tool: "frontier_file", param: :claim)

        position = Integer(args[:chapter_position].to_s, 10) rescue nil
        chapter = position && conn[:chapters].where(quest_id: quest_id, position: position).first
        unless chapter
          refuse("frontier_file", "unknown-chapter", chapter: args[:chapter_position].to_s)
        end

        if chapter.fetch(:state) != "active"
          refuse("frontier_file", "chapter-retired", position: chapter.fetch(:position),
                 title: chapter.fetch(:title), state: chapter.fetch(:state))
        end

        open = conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                             state: "open").first
        unless open
          refuse("frontier_file", "entry-closed", alias: claim_alias(claim))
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
