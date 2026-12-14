# frozen_string_literal: true

require_relative "proposal_common"

module Kquest
  module Tools
    # Stage ONE proposal (I50 `proposal-unit`; BRIEF §6 L20, note §2.1–§2.5).
    #
    # The agent's verb on a NEW row: a ROOT CHAPTER (a `chapters` row with
    # `state='proposed'`), a ROOT-LEVEL question beside an accepted chapter
    # (a `frontier_entries` row with `state='proposed'` and its filing), or a
    # DESCENT under an open question (a `frontier_entries` row with
    # `parent_id` and its stance). A proposal materializes immediately AS THE
    # ROW IT WILL BECOME, which is why "staged ≠ owed" is a database fact and
    # not a convention: every queue, listing and total of the open frontier
    # already filters `state='open'`/`state='active'`, so a staged row is
    # invisible to them by construction.
    #
    # THE HISTORIC HEURISTIC CANNOT COME BACK. `Chapters` no longer has a
    # seeder and nothing slices a sentence: the title is text the proposer
    # wrote (`title=`), the intent is the whole question, and `title` is
    # REFUSED on the two question shapes because only a root has one.
    #
    # THE STANCE IS RECORDED, NEVER JUDGED. `expansion=` is required — a
    # stance is how the new row stands to its mover — and nothing refuses on
    # θ: `rival` is recorded as `rival` at `depth` exactly as at `breadth`
    # (note §2.4's ∀θ ruling, L15's "a refusal on a judgement call is the
    # wrong instrument"). What θ prefers is rendered by the briefing's
    # `STANCE:` line out of the one band table — the prompt's half — and never
    # gates a write: no dial reader appears in this file at all.
    #
    # THE PACE, NOT THE TOTAL. One or two per turn; the third is refused
    # unless `operator_asked=true`, and the escape is audited verbatim. The
    # total never refuses: a quest may hold a hundred staged rows.
    #
    # THE ACTOR (I51 `briefing-pen`, Spec §S4.3, D5): `actor=model|operator`
    # (default `model`) is what the row records as the setter —
    # `expansion_set_by` and `chapters.source` both name it, so
    # `propose:operator` is a row the operator minted and `propose` is the
    # agent's. It must be an EXPLICIT argument because at the briefing the agent
    # runs INSIDE the operator session (`briefing_executor.rb`'s exchange):
    # `session[:driver]` cannot tell the two writers apart. An operator's own
    # proposal is not paced (their hand is not the agent's turn) AND the escape
    # is recorded: `operator_asked` is treated as true for exactly this call.
    class Propose < Base
      include ProposalCommon

      tool_name "propose"

      # Who is proposing: the agent (the default) or the operator's own hand
      # (§S4.3). The enum is the schema's and this constant's ONE copy.
      ACTORS = %w[model operator].freeze

      parameters do
        {"type" => "object",
         "properties" => {
           "question" => {"type" => "string"},
           "title" => {"type" => "string"},
           "topic" => {"type" => "string"},
           "parent" => {"type" => "string"},
           "chapter_position" => {"type" => "integer", "minimum" => 1},
           "expansion" => {"type" => "string", "enum" => ProposalCommon::STANCES},
           "reason" => {"type" => "string"},
           "operator_asked" => {"type" => "boolean"},
           "actor" => {"type" => "string", "enum" => ACTORS}
         },
         "required" => %w[question expansion reason]}
      end

      def mutates? = true

      def execute(**args)
        question = checked_text!(args[:question], :question)
        title = args.key?(:title) ? checked_text!(args[:title], :title) : nil
        topic = args.key?(:topic) ? checked_text!(args[:topic], :topic) : nil

        shape = plain_shape!(args, title)

        # The stance is validated for EVERY shape: it is how the proposal
        # stands to its mover, whether or not the row it becomes has a column
        # for it (a root-level question has no edge — `parent_id IS NULL` — so
        # the stance rides the audited call and the chapter filing records the
        # why; see the shape comments below).
        stance = stance!("propose", args)
        reason = args[:reason].to_s.strip
        actor = actor!(args)
        # The operator's own hand is not paced — and the escape is RECORDED for
        # exactly this call (never silently implied for the agent's).
        asked = args[:operator_asked] == true || actor == "operator"

        # The anchor the shape names, resolved BEFORE the pace: an unknown
        # chapter is the first thing wrong with the call, not the third.
        anchor = resolve_anchor!(shape, args)

        enforce_pace!("propose", operator_asked: asked)

        id = nil
        placed = nil
        case shape
        when :root_chapter
          id = stage_root_chapter!(question, title, stance, reason, asked, actor)
        when :root_chapter_at
          id, placed = stage_root_chapter_at!(question, title, anchor, stance, reason,
                                              asked, actor)
        when :root_question
          id = stage_root_question!(question, anchor, stance, reason, actor)
        when :child
          # The ONE staged-question writer (I59 §S1.4) — `frontier_add`'s
          # rival staging inserts through the same method.
          id = stage_child_proposal!(question, anchor, stance, reason, setter: actor)
        end

        if topic
          conn[:quests].where(id: quest_id).update(topic: topic)
        end

        reply(shape, id, title: title, topic: topic, asked: asked, placed: placed)
      end

      private

      # ── the four shapes (§S3.1 + I59 §S1.3), exactly one per call ────────

      # ROOT CHAPTER    — `question` + `title`, no anchor.
      # ROOT CHAPTER AT — `question` + `title` + `chapter_position`: the
      #                   operator named the PLACE, so the row lands there by
      #                   the ONE chapter-order law (I59 §S1.3; the failed-tool-
      #                   calls ruling — the intent is lawful, never refused).
      # ROOT QUESTION   — `question` + `chapter_position`, no title.
      # CHILD           — `question` + `parent`, no title and no chapter.
      # Anything else is `shape-ambiguous`: the class is frozen, its predicate
      # is this method, and its `%{shapes}` teaching still names the three
      # canonical keys.
      def plain_shape!(args, title)
        has_parent = args.key?(:parent)
        has_chapter = args.key?(:chapter_position)
        has_title = !title.nil?
        return :root_chapter if has_title && !has_parent && !has_chapter
        return :root_chapter_at if has_title && has_chapter && !has_parent
        return :root_question if has_chapter && !has_parent && !has_title
        return :child if has_parent && !has_chapter && !has_title

        refuse("propose", "shape-ambiguous", got: named_shape(has_title, has_parent, has_chapter),
                                             shapes: "question+title for a root chapter; question+" \
                                                     "chapter_position for a root-level question; " \
                                                     "question+parent for a descent")
      end

      def named_shape(has_title, has_parent, has_chapter)
        named = []
        named << "title" if has_title
        named << "chapter_position" if has_chapter
        named << "parent" if has_parent
        named.empty? ? "the call (no title, no chapter_position, no parent)" : named.join(" + ")
      end

      def resolve_anchor!(shape, args)
        case shape
        when :root_question then accepted_chapter_at(args[:chapter_position], tool: "propose")
        when :root_chapter_at
          # The PLACE the operator named, validated BEFORE the pace: the index
          # is `1..N+1` (N = the quest's chapters, ANY state; `N+1` is the end
          # — the plain root chapter's `max+1`). Out of range is the pen's own
          # class, borrowed (no second copy of a class: I24 (d)).
          total = conn[:chapters].where(quest_id: quest_id).count
          target = Integer(args[:chapter_position].to_s, 10) rescue nil
          unless target && target.between?(1, total + 1)
            refuse("edit", "position-unknown", got: args[:chapter_position].to_s,
                   range: "1..#{total + 1}")
          end
          target
        when :child
          parent = question_at(args[:parent], tool: "propose")
          # L23 as amended (I59): a question and its rival are proposed
          # TOGETHER — a child may name a parent the operator ACCEPTED
          # (state=open) or one staged in this same turn (state=proposed). A
          # closed parent still cannot carry a descent.
          unless %w[open proposed].include?(parent.fetch(:state))
            refuse("propose", "parent-not-open", alias: question_alias(parent), state: parent.fetch(:state))
          end
          parent
        end
      end

      # ── the four writes ─────────────────────────────────────────────

      # `position = max+1` per quest, under the landed advisory funnel (the
      # one allocation seam — a batch sibling stages at the same instant
      # without colliding on `uq_chapters_quest_position`).
      def stage_root_chapter!(question, title, stance, reason, asked, actor)
        with_quest_allocation_lock do
          position = (conn[:chapters].where(quest_id: quest_id).max(:position) || 0) + 1
          conn[:chapters].insert(
            user_id: user_id, quest_id: quest_id, position: position, title: title,
            intent: question, state: "proposed",
            # `source` names the ACTOR when the operator's own hand minted it,
            # and keeps the landed bytes for the agent's (`propose`, or
            # `propose:operator-asked` when the agent recorded an ask).
            source: actor == "operator" ? "propose:operator" : (asked ? "propose:operator-asked" : "propose"),
            **stance_columns(stance, set_by: actor, reason: reason)
          )
        end
      end

      # THE AT-POSITION STAGING (I59 §S1.3; the failed-tool-calls ruling §3.8):
      # the row inserts at `max+1` exactly as the plain root chapter does, then
      # is PLACED at the index the operator named — by the ONE chapter-order
      # law (`place_chapter_order!`, `edit#move!`'s extracted body) INSIDE the
      # same allocation lock (the advisory lock is re-entrant within a
      # transaction, so this is ONE renumber, never two: the chapters at and
      # after the index shift, `1..N` contiguous).
      def stage_root_chapter_at!(question, title, position, stance, reason, asked, actor)
        with_quest_allocation_lock do
          at_end = (conn[:chapters].where(quest_id: quest_id).max(:position) || 0) + 1
          id = conn[:chapters].insert(
            user_id: user_id, quest_id: quest_id, position: at_end, title: title,
            intent: question, state: "proposed",
            source: actor == "operator" ? "propose:operator" : (asked ? "propose:operator-asked" : "propose"),
            **stance_columns(stance, set_by: actor, reason: reason)
          )
          placed = place_chapter_order!(chapter: conn[:chapters].where(id: id).first,
                                        raw_target: position, tool: "propose")
          [id, placed]
        end
      end

      # The question row's mass columns are NOT NULL and the proposal does not
      # name them: 3/3 is the scale's midpoint and, because `v_frontier_open`
      # filters `state='open'`, a staged row's mass is read by nothing until
      # the operator accepts it. The ROOT FILING carries the mover's stance
      # (I56 `stop-dial-conformance`, §S7.1 — migration 43's third arm made
      # the triple representable on `parent_id IS NULL AND chapter_id IS NOT
      # NULL`, the same all-or-nothing-with-a-why form the descent arm
      # reads): the why travels with the value, beside the filing provenance
      # the shape already carried. A MAP ROOT (neither parent nor chapter)
      # still carries no triple — the CHECK's first arm.
      def stage_root_question!(question, chapter, stance, reason, actor)
        insert_question!(question, state: "proposed",
                                   chapter_id: chapter.fetch(:id),
                                   chapter_set_by: actor,
                                   chapter_reason: reason,
                                   **stance_columns(stance, set_by: actor, reason: reason))
      end

      # A descent records the edge's stance on the CHILD, `set_by=model`. The
      # write is the ONE staged-question writer (I59 §S1.4) — shared with
      # `frontier_add`'s rival staging.
      def stage_child!(question, parent, stance, reason, actor)
        stage_child_proposal!(question, parent, stance, reason, setter: actor)
      end

      # ── the reply ───────────────────────────────────────────────────────

      # The reply reads the SETTER off the row (`expansion_set_by`), never off
      # the argument: the row is what the next reader sees. An at-position
      # root chapter appends the placement in the move verb's own words (I59
      # §S1.3 — the addresses are POSITIONAL, I49's stated rule).
      def reply(shape, id, title:, topic:, asked:, placed: nil)
        frozen = topic ? " — topic frozen: \"#{topic}\"" : ""
        ask = asked ? " (the operator asked for more this turn — recorded)" : ""
        case shape
        when :root_chapter, :root_chapter_at
          row = conn[:chapters].where(id: id).first
          cell = "proposed: ch.#{row.fetch(:position)} \"#{row.fetch(:title)}\" is STAGED " \
            "(state=proposed, #{row.fetch(:expansion_kind)} by #{row.fetch(:expansion_set_by)})"
          cell += " — placed at position #{placed.fetch(:position)} of #{placed.fetch(:total)}, " \
            "and the quest's chapters are renumbered 1..#{placed.fetch(:total)} contiguously " \
            "(the outline's addresses are POSITIONAL: the chapters at and after it renumber — " \
            "I49's stated rule)" if placed
          "#{cell}#{frozen}#{ask}\n" \
            "the operator disposes of it: dispose position=#{row.fetch(:position)} " \
            "disposition=accept|reject — nothing owes it until then"
        else
          staged_reply(id, frozen: frozen, ask: ask)
        end
      end

      # ── the text checks (§S3.7's `text-blank`) ──────────────────────────

      # §S4.3's actor: absent means the agent (the landed default, byte-for-byte
      # for every existing caller), and anything that is not one of the two is
      # REFUSED rather than guessed — a row must never record a setter that did
      # not write it.
      def actor!(args)
        return "model" unless args.key?(:actor)

        actor = args[:actor].to_s.strip
        return actor if ACTORS.include?(actor)

        refuse("propose", "actor-unknown", got: actor, takes: ACTORS.join(" | "))
      end

      def checked_text!(raw, field)
        text = raw.to_s
        return text unless text.strip.empty?

        refuse("propose", "text-blank", field: "#{field}=")
      end
    end
  end
end
