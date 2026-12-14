# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/console/repair-session — OPEN the RepairSession
    # (I06 operator-repair-session, Lane B door 1). By quest state:
    #   paused/stopped → OperatorWrite.open_session! DIRECTLY (the plan's
    #     ruling: no differentiation — the write gate is held; NO lifecycle
    #     row, the session row is its own audit, the open_session!
    #     precedent). A live holder of another session raises the
    #     supervisor's FROZEN write-guard refusal — rendered 422 verbatim.
    #   active → the COMPOSED pause+open (Grounds ruling 7), composed in
    #     OperatorWrite.pause_and_open_repair_session!: ONE transaction,
    #     quests-row for_update FIRST, the ledgered active → paused flip +
    #     its lifecycle row, then open_session! in the same transaction. A
    #     live orchestrator holder (the in-flight attempt) commits the pause
    #     and redirects with the HELD-GATE flash — NOT a 422 (the composed
    #     action did the thing it could; the flash names the pause, the held
    #     gate, and the re-open path).
    #   complete/archived → the teaching 422 (a finished quest has nothing
    #     to repair). An absent quest row 404s through the owner gate
    #     BEFORE anything (existence never leaked — the module's own law).
    class ConsoleRepairSessionOpen < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        case quest.fetch(:state)
        when "paused", "stopped"
          begin
            Kquest::Ui::OperatorWrite.open_session!(
              conn, user: {id: user.id, username: user.username}, quest: quest,
              purpose: "repair"
            )
          rescue Kquest::Engine::Error => e
            res.flash["alert"] = e.message
            halt_unprocessable(res, [e.message])
          end
          redirect_back_with_flash(
            req, res, fallback: "/quests/#{quest_id}/console",
            notice: "RepairSession open — the operator holds the write gate; the repair " \
                    "worker serves your turns at the console panel."
          )
        when "active"
          begin
            result = Kquest::Ui::OperatorWrite.pause_and_open_repair_session!(
              conn, user: {id: user.id, username: user.username}, quest: quest
            )
          rescue Kquest::Engine::Error => e
            res.flash["alert"] = e.message
            halt_unprocessable(res, [e.message])
          end
          if result.fetch(:held)
            redirect_back_with_flash(
              req, res, fallback: "/quests/#{quest_id}/console",
              notice: "Quest paused for repair — the write gate is still held by the " \
                      "in-flight attempt until it exits; re-open the RepairSession from " \
                      "this console once it completes."
            )
          else
            redirect_back_with_flash(
              req, res, fallback: "/quests/#{quest_id}/console",
              notice: "Quest paused and RepairSession open — both writes are ledgered; " \
                      "direct the repair from the console panel."
            )
          end
        else
          refusal = "a RepairSession opens on a paused or stopped quest — state " \
                    "#{quest.fetch(:state).inspect} has nothing to repair (pause or stop " \
                    "an active quest first; a complete quest is done)"
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end
      end

      private

      def conn = gateway.connection
    end
  end
end
