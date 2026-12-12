# frozen_string_literal: true

module Kquest
  module Queries
    # THE BRIEFING'S DERIVED STATE — ONE reader (I51 `briefing-pen`, Spec
    # §S1.4; note §2.6, BRIEF §6 L3/L17/L22).
    #
    # The terminus of the briefing is **Finalize**, and the fact it writes lives
    # on the BRIEFING SESSION's own row (`sessions.finalized_at`, migration 38) —
    # `quests.state` is never written, and `ck_quests_state` keeps its five
    # values. Everything else is derived from durable columns, here and nowhere
    # else:
    #
    #   finalized?    EXISTS a briefing session with `finalized_at IS NOT NULL`
    #   build_begun?  EXISTS a phase on the quest with `started_at IS NOT NULL`
    #   awaiting?     `!build_begun? && !finalized?`.
    #
    # TWO CONSUMERS, NO THIRD COPY (§S1.4, D3/D4): `PhaseRunner`'s
    # `:awaiting_briefing` gate and `Launcher`'s `quests_with_work` both read
    # THIS object, so the worker and the launcher cannot disagree about whether
    # the build may start — the drift class I50's digest names. The briefing page
    # reads `#terminus` for the same reason: the door's refusals and the page's
    # `can_finalize` are composed from the SAME four preconditions, in this file,
    # so the page never guesses and the two can never say different things.
    #
    # `finalized_at` is read HERE and in the migration only (a gate greps for it):
    # a second derivation would be a second truth about whether a skeleton was
    # accepted.
    class BriefingState
      # The four preconditions Finalize refuses on, in the door's own order —
      # each a teaching line naming the fix (AGENTS.md: the server says the
      # words; the page renders them, it does not invent them).
      NO_SESSION = "no open briefing session — open the briefing first (POST " \
                   "/quests/%s/briefing/session); Finalize ends a briefing, it never opens one"
      NOT_A_BRIEFING = "the open session is a %s session — a repair session stewards the graph " \
                       "and cannot accept a skeleton; finalize from the briefing door"
      TERMINAL_QUEST = "a complete/archived quest has nothing to brief (state %s) — finalize " \
                       "opens no door there"
      EMPTY_SCOPE = "no chapter is accepted — a finalized skeleton with nothing accepted owes " \
                    "nothing (BRIEF §6 L3), so the build would start with no scope: accept at " \
                    "least one staged chapter (dispose disposition=accept) and finalize again"

      # The FROZEN sentences (the I49 `LABELS` posture: the server says the
      # words). `terminus` says what Finalize IS; `signal` says what a count can
      # and cannot mean — staged rows are not scope, the budget is what bounds
      # the build, and NOTHING refuses on a count (note §2.2, BRIEF §6 L15: no
      # count formula, no cap, anywhere).
      LABELS = {
        terminus: "the skeleton is ACCEPTED when you Finalize — that ends this briefing and " \
                  "releases the pen to the agent for the build; closing the session without " \
                  "Finalize leaves the quest in briefing and the build does not start " \
                  "(BRIEF §6 L3, note §2.6)",
        signal: "a STAGED row is not scope: nothing owes it and no total counts it — accept it " \
                "(dispose disposition=accept) and it becomes scope. What bounds the build is the " \
                "quest's budget (web calls, tokens, spend), never the number of staged or " \
                "accepted chapters: nothing here refuses on a count (note §2.2, BRIEF §6 L15)"
      }.freeze

      # The two CONVERSATIONS a session can be (note §2.10): the only sessions
      # the worker has something to serve. `phase` is the autonomous loop's own
      # and `operator_write` is a steering write with no conversation at all.
      CONVERSATIONS = %w[briefing repair].freeze

      def initialize(conn:)
        @conn = conn
      end

      # ── the derived predicates (the ONE copy) ─────────────────────────────

      # A briefing has been ACCEPTED on this quest when any of its briefing
      # sessions carries `finalized_dat`. Briefings are plural (note §2.10): the
      # second one's Finalize accepts the skeleton as it then stands.
      def finalized?(quest_id:)
        !finalized_session(quest_id:).nil?
      end

      # The build has begun when any phase on the quest has STARTED — a fact
      # about `phases.started_at`, never about the agenda: a quest that has begun
      # building is never "awaiting briefing", whatever is staged.
      def build_begun?(quest_id:)
        @conn[:phases].where(quest_id: quest_id).exclude(started_at: nil).count.positive?
      end

      # In briefing: no build has begun and no briefing has been accepted. This
      # is the release gate (D4) — `agenda_staged` keeps its own job in the
      # transition table and stops being the hand-off.
      def awaiting?(quest_id:)
        !build_begun?(quest_id:) && !finalized?(quest_id: quest_id)
      end

      # ── the Finalize preconditions (the door's refusals, and the page's) ──

      # The FIRST unmet precondition as a teaching line, or nil when Finalize
      # would succeed. `OperatorWrite.finalize_briefing!` raises exactly this
      # string, so the door and the page cannot disagree (Spec §S1.4).
      def finalize_refusal(quest_id:)
        session = open_session(quest_id:)
        return format(NO_SESSION, quest_id) unless session
        return format(NOT_A_BRIEFING, session.fetch(:purpose)) unless session.fetch(:purpose) == "briefing"

        state = @conn[:quests].where(id: quest_id).get(:state)
        return format(TERMINAL_QUEST, state.inspect) if %w[complete archived].include?(state)
        return EMPTY_SCOPE if accepted_count(quest_id:).zero?

        nil
      end

      # The count of ACCEPTED chapters — the zero guard's read, and the page's
      # `accepted` number. It is a COUNT over `chapters` with the accepted-scope
      # predicate (§S2.0: an accepted row is `state = 'active'`), deliberately
      # not a count of rendered sections: the outline's document list is capped
      # (`ContractedOutline::OUTLINE_CAP`), and a capped list would undercount a
      # sixty-chapter skeleton — the very fixture AC7 uses to prove there is no
      # count refusal.
      def accepted_count(quest_id:)
        @conn[:chapters].where(quest_id: quest_id, state: "active").count
      end

      # The open operator session, with the contract it is served by — the page
      # must be able to say WHICH contract is live (a repair session is not a
      # briefing).
      def open_session(quest_id:)
        @conn[:sessions].where(quest_id: quest_id, driver: "operator", ended_at: nil)
                        .order(Sequel.desc(:started_at), Sequel.desc(:id)).first
      end

      # Is the open session (if any) a CONVERSATION? The worker's boot guard and
      # the runner's `:operator_hold` answer yes/no from this one question, so
      # neither reads `sessions.purpose` itself.
      def open_conversation?(quest_id:)
        session = open_session(quest_id:)
        !session.nil? && CONVERSATIONS.include?(session.fetch(:purpose))
      end

      # The quests holding an OPEN conversation (`purpose ∈ briefing|repair`) —
      # the launcher's session read, purpose-scoped (S1.7: an `operator_write`
      # session must not summon a worker; it has nothing to serve).
      def conversational_quest_ids(quest_ids = nil)
        dataset = @conn[:sessions].where(driver: "operator", ended_at: nil,
                                         purpose: CONVERSATIONS)
        dataset = dataset.where(quest_id: quest_ids) if quest_ids
        dataset.select_map(:quest_id)
      end

      # ── the launcher's selection (S1.7) ──────────────────────────────────

      # Which of these quests have WORK: the build may run (`finalized?` or
      # `build_begun?`) OR a live conversation is waiting to be served. The
      # derived state REPLACES `agenda_staged` and the inline phase-shape test
      # as the release gate (D4) — a staged agenda no longer hands the build
      # off, Finalize does — while the conversation conjunct stays CONVERSATION-
      # scoped: an inert `operator_write` session has no turn to serve, and a
      # briefing on an active quest does (without it, `briefing_turn` would
      # enqueue a row no worker ever consumes).
      #
      # ONE read for the launcher's three clauses, so the selection cannot drift
      # from the two predicates the runner and the door use.
      def quest_ids_with_work(quest_ids)
        ids = Array(quest_ids)
        return [] if ids.empty?

        accepted = @conn[:sessions].where(quest_id: ids, purpose: "briefing")
                                  .exclude(finalized_at: nil).select_map(:quest_id)
        begun = @conn[:phases].where(quest_id: ids).exclude(started_at: nil).select_map(:quest_id)
        (accepted + begun + conversational_quest_ids(ids)).uniq
      end

      # ── the surface payload ───────────────────────────────────────────────

      # The whole read, ONCE (§S1.4). `staged:`/`accepted:` come from the
      # caller's `outline:` when it passes one — the briefing action already
      # computed the payload, so the counts ride the SAME read of `chapters`
      # (`staged` is the reader's own staged rows) — and are nil without it: a
      # reader that has not computed the outline does not get a number it did
      # not read.
      def terminus(quest_id:, outline: nil)
        session = open_session(quest_id:)
        finalized_session = finalized_session(quest_id:)
        refusal = finalize_refusal(quest_id:)
        quest = @conn[:quests].where(id: quest_id).first

        {
          finalized: !finalized_session.nil?,
          finalized_at: finalized_session && finalized_session.fetch(:finalized_at).utc.iso8601,
          finalized_session_id: finalized_session&.fetch(:id),
          open_session: session && {id: session.fetch(:id), purpose: session.fetch(:purpose),
                                    started_at: session.fetch(:started_at).utc.iso8601},
          build_begun: build_begun?(quest_id:),
          awaiting: awaiting?(quest_id:),
          staged: outline && Array(outline[:staged]).size,
          accepted: outline && accepted_count(quest_id:),
          budget: {web_calls: quest&.fetch(:web_call_budget),
                   tokens: quest&.fetch(:token_budget),
                   spend_usd: quest && quest.fetch(:spend_budget_usd).to_f},
          can_finalize: refusal.nil?,
          finalize_refusal: refusal,
          label: LABELS
        }
      end

      private

      # The newest ACCEPTED briefing session (`ck_sessions_finalized` makes
      # `purpose='briefing'` the only shape that can carry the stamp).
      def finalized_session(quest_id:)
        @conn[:sessions].where(quest_id: quest_id, purpose: "briefing")
                        .exclude(finalized_at: nil)
                        .order(Sequel.desc(:finalized_at), Sequel.desc(:id)).first
      end
    end
  end
end
