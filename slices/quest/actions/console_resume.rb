# frozen_string_literal: true

require "json"

module Quest
  module Actions
    # POST /quests/:quest_id/console/resume — the steering resume (I17 Part 2;
    # the WEB_BUDGET_RAISE generalization — script/scripted_quest_run.rb's
    # pattern, I06 §6.2: "a cap may only RAISE on resume"). EVERY steering
    # override executes ONLY through a ledgered transition (Grounds §6.2):
    # ONE for_update transaction — the row lock, the only-raise budget
    # edits, the shallow jsonb config merges, the paused → active state, and
    # ONE quest_lifecycle_events row whose note names the door + EVERY
    # changed key with from→to + who/why. Refusals are 422 with NO row, NO
    # state change, NO config change. A live operator session holding the
    # quest refuses 422 with the supervisor's FROZEN write-guard text naming
    # the holder (end the session first — the hand-off is explicit). NO
    # spawn (the launcher owns boot), NO session/phase/tool_calls writes;
    # there is NO bare config-edit action.
    #
    # I06 Lane B: the override-param law (only-raise budgets, shallow merges,
    # note-required-on-override, the ledger-note composer) is EXTRACTED into
    # ConsoleOverrideParams — composed here, never duplicated. Behavior
    # byte-preserved; the frozen tests stay green unamended.
    class ConsoleResume < Kquest::Action
      include Kquest::Deps["db.gateway"]
      include ConsoleOverrideParams

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::OperatorWrite.owner_quest!(
          conn, user_id: user.id, quest_id: quest_id
        )

        refusal = nil
        conn.transaction do
          quest = conn[:quests].where(id: quest_id).for_update.first
          if quest.nil? || quest.fetch(:state) != "paused"
            refusal = "quest is not paused (state #{quest ? quest.fetch(:state).inspect : 'absent'}) " \
                      "— paused → active is a ledgered transition from paused"
          elsif (holder = live_holder(quest_id))
            refusal = holder_refusal(quest_id, holder)
          else
            begin
              refusal = validate(req)
              next if refusal

              changes = []
              apply_budget_raises!(quest, req, changes)
              apply_config_merges!(quest, req, changes)
              conn[:quests].where(id: quest_id).update(state: "active")
              # The 2026-11-28 law (same as the restart door): the operator
              # resuming IS the decision to try again — phase retry
              # counters reset, active stop directives cleared (the carried
              # PROCESS_STOP markers were teaching every fresh session to
              # refuse; the counts survived every door).
              Kquest::Ui::OperatorWrite.reset_phase_counters!(conn, quest_id)
              conn[:quest_lifecycle_events].insert(
                user_id: user.id, quest_id: quest_id,
                from_state: "paused", to_state: "active", actor: "operator",
                occurred_at: Time.now,
                note: "#{ledger_note(user, req, changes, door: 'resume')} — phase retry " \
                      "counters reset + active stop directives cleared"
              )
            rescue Refusal => e
              refusal = e.message
            end
          end
        end

        # Redirect OUTSIDE the transaction — res.redirect_to throws :halt and
        # must never unwind through a Sequel block.
        if refusal
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/console",
                                 notice: "Resumed — the launcher picks it up on its next tick.")
      end

      private

      def conn = gateway.connection

      def live_holder(quest_id)
        Kquest::Engine::SessionSupervisor.new(conn: conn).live_holder(quest_id)
      end

      def holder_refusal(quest_id, holder)
        Kquest::Engine::SessionSupervisor.new(conn: conn).write_guard_refusal(
          quest_id: quest_id, session_id: holder[:id], driver: holder[:driver]
        ) + " — end the session first (the hand-off is explicit)"
      end
    end
  end
end
