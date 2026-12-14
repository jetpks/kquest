# frozen_string_literal: true

# The stance vocabulary is read at the refusals' teaching line, so the tree
# reader is required rather than autoloaded (the `frontier_add` precedent).
require_relative "../queries/question_tree"

module Kquest
  module Tools
    # The proposal unit's shared law (I50 `proposal-unit`; the
    # `creation_common.rb` precedent — one home for what more than one verb
    # does). The three verbs are thin: parameters, canonical call, refusals in
    # their own voice, one write. Everything they AGREE about lives here:
    #
    #   THE ACTOR GATE (§S3.5) — `dispose` and `edit` are the operator's.
    #     The FIRST layer is the registration (I05 §8: the registration IS the
    #     restriction) — neither name is on `BRIEFING_SURFACE` nor on the
    #     phase surface — and this gate is the SECOND: at the briefing the
    #     agent runs INSIDE the operator session
    #     (`briefing_executor.rb`'s exchange), so the driver is the only
    #     thing the row can say about who is calling, and the repair
    #     executor's injected full surface is exactly the shape this gate
    #     exists to hold.
    #
    #   THE ROW RESOLUTION — a chapter by `position` (a staged row has one:
    #     `uq_chapters_quest_position`), a question by `Q`-alias through
    #     `Queries::QuestionTree#by_alias` (never a second walk). A staged
    #     question already carries its `Q<n>` (§S3.4: the alias is ranked by
    #     `opened_at`, which the accept never rewrites), so disposal can
    #     address a row that is not open yet.
    #
    #   THE STANCE WRITER — all-or-nothing, with the setter. A stance is
    #     `aspect` / `refinement` / `rival` with who chose it and the one-line
    #     why, because `ck_chapters_expansion_provenance` and
    #     `ck_frontier_expansion_provenance` make that the only representable
    #     shape: the why travels with the value.
    #
    #   THE PACE (§S3.6; note §2.2) — one or two proposals per turn. The
    #     ANCHOR is a DATABASE timestamp: the newest consumed
    #     `briefing_turns.consumed_at` for this session, else
    #     `sessions.started_at`. The COUNT is ONE SQL predicate over rows
    #     still staged (`chapters.state='proposed'` + the questions') with
    #     `created_at >= anchor`, so both sides are the database's clock and
    #     no clock skew can make the refusal unreachable. It refuses the PACE
    #     only and never the total, and it is escapable in the same turn
    #     (`operator_asked:` — recorded verbatim in the audit like every other
    #     argument: the machine records, it does not judge).
    #
    #   THE ONE-TARGET RULE — `dispose` addresses exactly one staged row;
    #     `edit` exactly one chapter; `propose` exactly one of the three
    #     shapes. No verb takes a list (the batch shape §3 rules out).
    module ProposalCommon
      # The three stances, from their ONE copy (the `frontier_add` enum's
      # source so the tools' parameters and the refusals' teaching cannot
      # disagree).
      STANCES = Kquest::Queries::QuestionTree::EXPANSIONS

      # One to three proposals per turn (BACKLOG §G V3 (1); the operator's
      # ruling, arc 3 ENTRY 3 — "each rival counts as its own proposed … extend
      # 1-2 per turn to 1-3"). A READING of the ruling, not a cap on the total:
      # the total never refuses, because the operator's disposal is the count.
      PACE_PER_TURN = 3

      # ── the actor (§S3.5) ────────────────────────────────────────────────

      # The session's driver is the only thing the row says about who is
      # calling; a repair executor's injected full surface is the caller this
      # gate actually catches.
      def operator_only!(tool)
        driver = session[:driver].to_s
        return if driver == "operator"

        refuse(tool, "operator-only", driver: driver)
      end

      # ── the rows ────────────────────────────────────────────────────────

      # The chapter `position` names, ANY state — nil-safe and loud. The
      # caller owns which states are legal for its verb.
      def chapter_at(position, tool:)
        pos = Integer(position.to_s, 10) rescue nil
        row = pos && conn[:chapters].where(quest_id: quest_id, position: pos).first
        refuse(tool, "unknown-chapter", chapter: position.to_s) unless row
        row
      end

      # The ACCEPTED chapter a proposal may file beside: `propose` refuses
      # `retired`, `further_work` AND `proposed` — a staged row is not scope
      # and no proposal nests inside another (BRIEF §6 L3).
      def accepted_chapter_at(position, tool:)
        row = chapter_at(position, tool: tool)
        return row if row.fetch(:state) == "active"

        refuse(tool, "chapter-not-accepted", position: row.fetch(:position),
                                             title: row.fetch(:title), state: row.fetch(:state))
      end

      # The question a `Q<n>` reference names, any state. Through the ONE tree
      # reader, never a second walk.
      def question_at(ref, tool:)
        row = question_tree.by_alias(quest_id: quest_id, ref: ref.to_s.strip)
        refuse(tool, "unknown-question", id: question_ref_locate(ref, :question)) unless row
        row
      end

      # The chapter a verb may write (the pen, and the accept): accepted or
      # staged. A `retired`/`further_work` chapter borrows `propose`'s
      # `chapter-not-accepted` line — the ONE frozen copy, the `frontier_file`
      # borrow precedent (no second copy of a class).
      def writable_chapter_at(position, tool:)
        row = chapter_at(position, tool: tool)
        return row if %w[active proposed].include?(row.fetch(:state))

        refuse("propose", "chapter-not-accepted", position: row.fetch(:position),
                                                 title: row.fetch(:title), state: row.fetch(:state))
      end

      # ── the stance writer (§S3.1/§S3.2/§S3.3) ───────────────────────────

      # The stance `expansion=` names — REQUIRED, and the reason is REQUIRED
      # with it: a value travels with its why.
      def stance!(tool, args, required: true)
        value = args[:expansion].to_s.strip
        reason = args[:reason].to_s.strip
        if value.empty? || (required && reason.empty?)
          refuse(tool, "stance-required", call: canonical_line(tool))
        end
        unless STANCES.include?(value)
          refuse(tool, "stance-unknown", got: value, takes: STANCES.join(" | "))
        end
        value
      end

      # The three columns, all-or-nothing, with the setter. ONE composer, so a
      # write site cannot invent a shape the CHECKs refuse.
      def stance_columns(kind, set_by:, reason:)
        {expansion_kind: kind, expansion_set_by: set_by, expansion_reason: reason}
      end

      # ── the pace (§S3.6) ────────────────────────────────────────────────

      # The turn's anchor, from the DATABASE: the newest CONSUMED turn's
      # `consumed_at` for this session, else the session's own `started_at`.
      # Both columns default to `now()` on the database, so the count and the
      # anchor are the same clock — a fixture that wrote the anchor with
      # Ruby's `Time.now` inside one transaction would put `created_at <
      # anchor` and make the refusal unreachable (which is why §S3.6 says
      # this out loud, and why the tests mint with `now()`).
      def turn_anchor
        consumed = conn[:briefing_turns]
                   .where(session_id: session.fetch(:id), state: "consumed")
                   .max(:consumed_at)
        consumed || conn[:sessions].where(id: session.fetch(:id)).get(:started_at)
      end

      # ONE SQL predicate over the rows still staged at or after the anchor.
      # A staged row that was ACCEPTED is not counted any more: the operator
      # disposed of it, and the disposal is the count.
      def staged_this_turn
        anchor = turn_anchor
        return 0 if anchor.nil?

        conn[:chapters].where(quest_id: quest_id, state: "proposed")
                       .where { created_at >= anchor }.count +
          conn[:frontier_entries].where(quest_id: quest_id, state: "proposed")
                                 .where { created_at >= anchor }.count
      end

      # The pace refusal. `operator_asked: true` escapes it for the rest of the
      # turn — the escape cannot be prose-parsed, so it is an explicit
      # assertion on the call, audited verbatim (L13).
      def enforce_pace!(tool, operator_asked:)
        return if operator_asked

        count = staged_this_turn
        return if count < PACE_PER_TURN

        refuse(tool, "proposal-pace", count: count, anchor: turn_anchor.utc.iso8601)
      end

      # ── the frozen canonical call (for a refusal's teaching line) ───────

      def canonical_line(tool)
        Kquest::Tools::Texts.canonical_calls(tool).first.to_s
      end

      # ── the ONE chapter-order law (I59 `rivals` §S1.3) ───────────────

      # `edit#move!`'s body, extracted VERBATIM so `edit` and the at-position
      # staging renumber by ONE writer (the `creation_common.rb` precedent —
      # one home for what more than one verb does). The target is `1..N` over
      # the chapters in position order (ANY state), out of range is
      # `position-unknown` (a class distinct from `unknown-chapter`, which is
      # the row's ADDRESS), and every row is rewritten contiguously. The
      # two-step renumber (+N, then 1..N) is what makes the write collision-free
      # inside the lock: `uq_chapters_quest_position` is checked per STATEMENT
      # as well as at commit, so a direct swap would raise on the intermediate
      # state. `pg_advisory_xact_lock` is re-entrant within a transaction, so a
      # caller that already holds the allocation lock (the at-position staging)
      # may call this inside it — one renumber, never two.
      def place_chapter_order!(chapter:, raw_target:, tool: "edit")
        target = Integer(raw_target.to_s, 10) rescue nil
        with_quest_allocation_lock do
          rows = conn[:chapters].where(quest_id: quest_id).order(:position).to_a
          total = rows.size
          unless target && target.between?(1, total)
            refuse(tool, "position-unknown", got: raw_target.to_s, range: "1..#{total}")
          end
          from = rows.index { |r| r.fetch(:id) == chapter.fetch(:id) }
          if from.nil?
            # The addressed row is not in the order (it was deleted under us):
            # the same class teaches it, with the range it read.
            refuse(tool, "position-unknown", got: raw_target.to_s, range: "1..#{total}")
          end
          if target - 1 == from
            return {position: conn[:chapters].where(id: chapter.fetch(:id)).get(:position),
                    total: total, unchanged: true}
          end

          order = rows.dup
          moving = order.delete_at(from)
          order.insert(target - 1, moving)
          # Two steps, inside the lock: shift EVERY row into a disjoint band,
          # then assign 1..N. `uq_chapters_quest_position` is checked per
          # statement, so a direct rewrite would collide on the intermediate
          # state (a swap is the smallest case).
          conn[:chapters].where(quest_id: quest_id)
                         .update(position: Sequel.lit("position + #{total + 1}"))
          order.each_with_index do |row, i|
            conn[:chapters].where(id: row.fetch(:id)).update(position: i + 1)
          end
          {position: target, total: total, unchanged: false}
        end
      end

      # ── the ONE staged-question writer (I59 `rivals` §S1.4, R4) ──────

      # The row `propose`'s child shape stages: `state='proposed'`, the parent
      # edge, the stance triple on the CHILD with the setter. `propose`'s child
      # shape and `frontier_add`'s `expansion=rival` staging both delegate here
      # — one insert site, one pace, one reply shape (a rival is a proposal the
      # operator disposes of, never a filing).
      def stage_child_proposal!(need_text, parent, stance, reason, setter:)
        insert_question!(need_text, state: "proposed", parent_id: parent.fetch(:id),
                                    **stance_columns(stance, set_by: setter, reason: reason))
      end

      def insert_question!(need_text, **extra)
        conn[:frontier_entries].insert_conflict(do_nothing: true).insert(
          user_id: user_id, quest_id: quest_id, need: need_text, uncertainty: 3, relevance: 3,
          spawned_by_phase_id: phase_id, **extra
        ) || refuse_duplicate_need!(need_text)
      end

      # `uq_frontier_need` is (quest_id, need) in ANY state — a staged need is
      # a need, and re-proposing one is the landed `duplicate-need` refusal
      # (borrowed from `frontier_add`: the ONE frozen copy of that class).
      def refuse_duplicate_need!(need_text)
        existing = conn[:frontier_entries].where(quest_id: quest_id, need: need_text).first
        refuse("frontier_add", "duplicate-need",
               located: "\"#{need_text}\" on #{entry_ref(existing)}") if existing
        raise Kquest::Engine::Error, "propose: the question row landed nothing and no survivor was found"
      end

      # The ONE staged-question reply: the row's alias, its stance cell read
      # off the ROW (never off the argument), its tree position, and the
      # disposal teaching. `propose`'s question shapes and `frontier_add`'s
      # rival staging answer with the same shape, byte for byte.
      def staged_reply(entry_id, frozen: "", ask: "")
        position = question_tree.position(entry_id: entry_id)
        row = conn[:frontier_entries].where(id: entry_id).first
        stanced = row && row.fetch(:expansion_kind) ?
          " (#{row.fetch(:expansion_kind)} by #{row.fetch(:expansion_set_by)})" : ""
        "proposed: #{question_alias(position)} is STAGED (state=proposed)#{stanced} — " \
          "#{position[:on_map] ? 'a map root' : "beside ch.#{position[:root_position]} " \
            "\"#{position[:root_title]}\""}#{frozen}#{ask}\n" \
          "the operator disposes of it: dispose question=#{question_alias(position)} " \
          "disposition=accept|reject — nothing owes it until then"
      end
    end
  end
end
