# frozen_string_literal: true

require "json"

module Quest
  module Actions
    # POST /quests/:quest_id/console/restart — the steering door's RESTART
    # half (I17 Part 2): `stopped → active` (the graph_invalid repair
    # precedent — I02's ledgered pair), carrying the SAME recorded-merge
    # params as the steering resume: only-raise budgets ("a cap may only
    # RAISE on resume", I06 §6.2 — the law names the resume-shaped doors),
    # shallow jsonb config merges, a REQUIRED note on change. ONE
    # for_update transaction, ONE quest_lifecycle_events row (actor
    # 'operator', the note recording the door + every changed key from→to +
    # who/why); refusals 422 with NO row; a live operator session holding
    # the quest refuses 422 naming the holder. NO spawn (the launcher owns
    # boot) — the recorded transition is the whole action.
    #
    # I06 Lane B: the override-param law is EXTRACTED into
    # ConsoleOverrideParams — composed here, never duplicated. Behavior
    # byte-preserved; the frozen tests stay green unamended.
    class ConsoleRestart < Kquest::Action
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
          if quest.nil? || quest.fetch(:state) != "stopped"
            refusal = "quest is not stopped (state #{quest ? quest.fetch(:state).inspect : 'absent'}) " \
                      "— the restart door is the ledgered stopped → active pair"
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
              # The 2026-11-28 law (same as the resume door): the operator
              # restarting IS the decision to try again — counters reset,
              # active stop directives cleared, the lifecycle audit intact.
              Kquest::Ui::OperatorWrite.reset_phase_counters!(conn, quest_id)
              conn[:quest_lifecycle_events].insert(
                user_id: user.id, quest_id: quest_id,
                from_state: "stopped", to_state: "active", actor: "operator",
                occurred_at: Time.now,
                note: "#{ledger_note(user, req, changes, door: 'restart')} — phase retry " \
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
                                 notice: "Restarted — the launcher picks it up on its next tick.")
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
