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

      # One or two proposals per turn (note §2.2). A READING of the ruling,
      # not a cap on the total: the total never refuses, because the
      # operator's disposal is the count.
      PACE_PER_TURN = 2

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
    end
  end
end
