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

        id = case shape
             when :root_chapter then stage_root_chapter!(question, title, stance, reason,
                                                         asked, actor)
             when :root_question then stage_root_question!(question, anchor, stance, reason, actor)
             when :child then stage_child!(question, anchor, stance, reason, actor)
             end

        if topic
          conn[:quests].where(id: quest_id).update(topic: topic)
        end

        reply(shape, id, title: title, topic: topic, asked: asked)
      end

      private

      # ── the three shapes (§S3.1), exactly one per call ─────────────────

      # ROOT CHAPTER  — `question` + `title`, no anchor.
      # ROOT QUESTION — `question` + `chapter_position`, no title.
      # CHILD         — `question` + `parent`, no title and no chapter.
      # Anything else is `shape-ambiguous`: the class is frozen, its predicate
      # is this method.
      def plain_shape!(args, title)
        has_parent = args.key?(:parent)
        has_chapter = args.key?(:chapter_position)
        has_title = !title.nil?
        return :root_chapter if has_title && !has_parent && !has_chapter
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
        when :child
          parent = question_at(args[:parent], tool: "propose")
          unless parent.fetch(:state) == "open"
            refuse("propose", "parent-not-open", alias: question_alias(parent), state: parent.fetch(:state))
          end
          parent
        end
      end

      # ── the three writes ────────────────────────────────────────────────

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

      # A descent records the edge's stance on the CHILD, `set_by=model`.
      def stage_child!(question, parent, stance, reason, actor)
        insert_question!(question, state: "proposed", parent_id: parent.fetch(:id),
                                   **stance_columns(stance, set_by: actor, reason: reason))
      end

      def insert_question!(need, **extra)
        conn[:frontier_entries].insert_conflict(do_nothing: true).insert(
          user_id: user_id, quest_id: quest_id, need: need, uncertainty: 3, relevance: 3,
          spawned_by_phase_id: phase_id, **extra
        ) || refuse_duplicate_need!(need)
      end

      # `uq_frontier_need` is (quest_id, need) in ANY state — a staged need is
      # a need, and re-proposing one is the landed `duplicate-need` refusal
      # (borrowed from `frontier_add`: the ONE frozen copy of that class).
      def refuse_duplicate_need!(need)
        existing = conn[:frontier_entries].where(quest_id: quest_id, need: need).first
        refuse("frontier_add", "duplicate-need",
               located: "\"#{need}\" on #{entry_ref(existing)}") if existing
        raise Kquest::Engine::Error, "propose: the question row landed nothing and no survivor was found"
      end

      # ── the reply ───────────────────────────────────────────────────────

      # The reply reads the SETTER off the row (`expansion_set_by`), never off
      # the argument: the row is what the next reader sees.
      def reply(shape, id, title:, topic:, asked:)
        frozen = topic ? " — topic frozen: \"#{topic}\"" : ""
        ask = asked ? " (the operator asked for more this turn — recorded)" : ""
        case shape
        when :root_chapter
          row = conn[:chapters].where(id: id).first
          "proposed: ch.#{row.fetch(:position)} \"#{row.fetch(:title)}\" is STAGED " \
            "(state=proposed, #{row.fetch(:expansion_kind)} by #{row.fetch(:expansion_set_by)})" \
            "#{frozen}#{ask}\n" \
            "the operator disposes of it: dispose position=#{row.fetch(:position)} " \
            "disposition=accept|reject — nothing owes it until then"
        else
          position = question_tree.position(entry_id: id)
          row = conn[:frontier_entries].where(id: id).first
          stanced = row && row.fetch(:expansion_kind) ?
            " (#{row.fetch(:expansion_kind)} by #{row.fetch(:expansion_set_by)})" : ""
          "proposed: #{question_alias(position)} is STAGED (state=proposed)#{stanced} — " \
            "#{position[:on_map] ? 'a map root' : "beside ch.#{position[:root_position]} " \
              "\"#{position[:root_title]}\""}#{frozen}#{ask}\n" \
            "the operator disposes of it: dispose question=#{question_alias(position)} " \
            "disposition=accept|reject — nothing owes it until then"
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
