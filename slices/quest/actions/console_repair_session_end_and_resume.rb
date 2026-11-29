# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/console/repair-session/end-and-resume — the
    # AUDIT-GUARDED end-and-resume door (I06 operator-repair-session, Lane B
    # door 2; the plan's audit-is-a-guard pre-ruling: red = no flip). The
    # open operator session is REQUIRED (teaching 422 otherwise — the
    # console_session_end shape). The audit runs FIRST and is a GUARD:
    # Lane A's ONE dry-run reader — PhaseRunner#preview_boundary through
    # OperatorWrite.repair_preview (the frozen cross-lane interface) —
    # verdict :red → ZERO writes (no ended_at, no state change, no lifecycle
    # row, no budget/config change — the session STAYS OPEN) and 422
    # rendering the failing check with its values (e.g. `three_zeros:
    # bare=0 unreferenced=0 dual_arm=2`). Verdict :green → ONE for_update
    # transaction composing the doors' own param law via the SHARED
    # ConsoleOverrideParams module (never duplicated): the only-raise budget
    # edits, the shallow config merges, note-required-on-override — then
    # end_session! (bank + the dead-letter mark), the state-appropriate flip
    # (paused → active, resume semantics / stopped → active, restart
    # semantics) plus reset_phase_counters! (both doors' 2026-11-28 law),
    # and ONE lifecycle row (from_state = the actual current state, actor
    # operator, the note naming the door + every changed key from→to +
    # who/why + the audit-green note). Refusals land BEFORE any write (the
    # budget checks precede their update) — a refused request commits
    # NOTHING and the session stays open. A plain session end NEVER resumes
    # — the existing console_session_end door is untouched.
    class ConsoleRepairSessionEndAndResume < Kquest::Action
      include Kquest::Deps["db.gateway"]
      include ConsoleOverrideParams

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::OperatorWrite.owner_quest!(
          conn, user_id: user.id, quest_id: quest_id
        )

        session = Kquest::Ui::OperatorWrite.current_session(conn, quest_id: quest_id)
        unless session
          refusal = "no open operator session on quest #{quest_id} — end-and-resume composes " \
                    "the RepairSession's sign-off with the ledgered flip; open a RepairSession " \
                    "first (POST /quests/#{quest_id}/console/repair-session)"
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end

        # THE AUDIT IS A GUARD (the plan's pre-ruling: red = no flip). The ONE
        # dry-run reader over the FULL live config re-read; a red verdict
        # writes NOTHING anywhere.
        preview = Kquest::Ui::OperatorWrite.repair_preview(conn, quest_id: quest_id)
        if preview.fetch(:verdict) != :green
          failing = preview.fetch(:failing) || {}
          refusal = "the boundary audit is RED — #{failing[:check]}: #{failing[:values]} — " \
                    "the quest cannot resume until the boundary is clean; the RepairSession " \
                    "stays open (zero writes landed)"
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end

        from_state = nil
        refusal = nil
        conn.transaction do
          quest = conn[:quests].where(id: quest_id).for_update.first
          from_state = quest && quest.fetch(:state)
          unless %w[paused stopped].include?(from_state)
            refusal = "the end-and-resume door flips from paused or stopped (state " \
                      "#{from_state.inspect}) — the flip is the ledgered resume/restart pair"
            next
          end
          begin
            refusal = validate(req)
            next if refusal

            changes = []
            apply_budget_raises!(quest, req, changes)
            apply_config_merges!(quest, req, changes)
            Kquest::Ui::OperatorWrite.end_session!(conn, quest_id: quest_id)
            conn[:quests].where(id: quest_id).update(state: "active")
            Kquest::Ui::OperatorWrite.reset_phase_counters!(conn, quest_id)
            conn[:quest_lifecycle_events].insert(
              user_id: user.id, quest_id: quest_id,
              from_state: from_state, to_state: "active", actor: "operator",
              occurred_at: Time.now,
              note: "#{ledger_note(user, req, changes, door: 'RepairSession end-and-resume')} — " \
                    "boundary audit green (the three zeros hold, no stop rule firing, the " \
                    "transition matched) — phase retry counters reset + active stop " \
                    "directives cleared"
            )
          rescue Refusal => e
            refusal = e.message
          end
        end

        # Redirect OUTSIDE the transaction — res.redirect_to throws :halt and
        # must never unwind through a Sequel block.
        if refusal
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end
        verb = from_state == "stopped" ? "restarted" : "resumed"
        redirect_back_with_flash(
          req, res, fallback: "/quests/#{quest_id}/console",
          notice: "RepairSession ended and the quest #{verb} → active — the boundary audit " \
                  "was green; the launcher picks it up on its next tick."
        )
      end

      private

      def conn = gateway.connection
    end
  end
end
