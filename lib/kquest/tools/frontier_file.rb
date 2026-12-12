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
    # ADDRESSING A QUESTION (I48 `question-tree`; BRIEF §3, §6 L20): exactly
    # ONE of `claim=` (byte-identical behaviour — the claim's OPEN entry) or
    # `question=Q<n>` (the question's own alias, the only address a question
    # with no subject claim has).
    #
    # A BRANCH IS FILED BY ITS ROOT. A question that carries a `parent_id` is
    # REFUSED here with a teaching line naming its root — its chapter is
    # inherited by the walk, and writing a chapter on a descent would be the
    # second tree position `ck_frontier_parent_exclusive` makes
    # unrepresentable (never a DB CHECK 500).
    #
    # The fields are named for what they accept (I05 DR-14, the stage-2 live
    # observation on quest 58020251): `claim` (a claim alias/URN — the tool
    # finds that claim's OPEN entry), `question` (a `Q<n>` — the same, by the
    # question's own alias) and `chapter_position` (a chapter position, 1, 2,
    # … — the old `beside`). The task texts' examples carry the same names.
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
           "question" => {"type" => "string"},
           "chapter_position" => {"type" => "integer", "minimum" => 1},
           "reason" => {"type" => "string"}
         },
         "required" => %w[chapter_position reason]}
      end

      def mutates? = true

      def execute(**args)
        reason = args[:reason].to_s
        refuse("frontier_file", "reason-empty") if reason.strip.empty?

        # Exactly one address (I48) — the same law as frontier_close's.
        if args.key?(:claim) == args.key?(:question)
          got = if args.key?(:claim)
                  "claim+question"
                else
                  "(neither claim nor question)"
                end
          refuse("frontier_file", "anchor-required", got: got)
        end

        # The CLAIM resolves first, exactly as before (the base's refusal order
        # is a landed law): an unknown alias is the first thing wrong.
        claim = args.key?(:claim) ? find_node!(args[:claim], tool: "frontier_file", param: :claim) : nil

        position = Integer(args[:chapter_position].to_s, 10) rescue nil
        chapter = position && conn[:chapters].where(quest_id: quest_id, position: position).first
        unless chapter
          refuse("frontier_file", "unknown-chapter", chapter: args[:chapter_position].to_s)
        end

        if chapter.fetch(:state) != "active"
          refuse("frontier_file", "chapter-retired", position: chapter.fetch(:position),
                 title: chapter.fetch(:title), state: chapter.fetch(:state))
        end

        entry, label = claim ? open_claim_entry(claim) : question_entry(args[:question])

        if entry[:chapter_id] && entry[:chapter_id] == chapter[:id]
          refuse("frontier_file", "already-beside", alias: label,
                 position: chapter.fetch(:position), title: chapter.fetch(:title))
        end

        conn[:frontier_entries].where(id: entry[:id]).update(
          chapter_id: chapter[:id], chapter_set_by: "model", chapter_reason: reason.strip
        )
        "#{label} frontier entry filed beside chapter #{chapter.fetch(:position)} " \
          "(\"#{chapter.fetch(:title)}\") — chapter_set_by=model"
      end

      private

      # The claim's OPEN entry (the landed path). `label` is the claim's K —
      # every refusal line renders it exactly as before.
      def open_claim_entry(claim)
        open = conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                             state: "open").first
        refuse("frontier_file", "entry-closed", alias: claim_alias(claim)) unless open
        [open, claim_alias(claim)]
      end

      # The question's OPEN row by its own alias; a DESCENT is refused with
      # the branch-filing teaching line (its chapter is its root's).
      def question_entry(ref)
        row = find_question!(ref, tool: "frontier_file", param: :question)
        if row[:parent_id]
          refuse("frontier_file", "descent-not-filable", alias: question_alias(row),
                 root: "Q#{row[:root_seq]}")
        end
        unless row.fetch(:state) == "open"
          refuse("frontier_file", "entry-closed", alias: question_alias(row))
        end
        # A ROOT question's own chapter IS its branch's root chapter (the walk
        # says so and the DDL forbids the two from differing): the
        # `already-beside` comparison reads the one field.
        [row.merge(chapter_id: row[:root_chapter_id]), question_alias(row)]
      end
    end
  end
end
