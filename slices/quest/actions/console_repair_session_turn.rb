# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/console/repair-session/turns — SUBMIT one
    # operator repair turn (I06 operator-repair-session, Lane B door 4):
    # owner gate → the open operator session is REQUIRED (teaching 422
    # naming the open-RepairSession door otherwise) →
    # OperatorWrite.enqueue_turn! (the ONLY [:briefing_turns] writer in the
    # web tree — reused, never duplicated; the blank-body refusal rides the
    # door's own Kquest::Engine::Error) → PRG redirect back with flash. NO
    # provider machinery, no spawn, no publish anywhere in this path
    # (zero-auto — the row IS the turn; the WORKER consumes and executes the
    # repair exchange).
    class ConsoleRepairSessionTurn < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        session = Kquest::Ui::OperatorWrite.current_session(conn, quest_id: quest_id)
        unless session
          halt_unprocessable(res, ["no open operator session on quest #{quest_id} — open a " \
                                   "RepairSession first (POST " \
                                   "/quests/#{quest_id}/console/repair-session); the repair " \
                                   "chat is session-bearing"])
        end

        begin
          Kquest::Ui::OperatorWrite.enqueue_turn!(conn, session: session,
                                                  body: req.params[:body].to_s)
        rescue Kquest::Engine::Error => e
          res.flash["alert"] = e.message
          halt_unprocessable(res, [e.message])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/console",
                                 notice: "Repair turn enqueued — the repair worker picks it " \
                                         "up and the agent replies in the RepairSession " \
                                         "transcript.")
      end

      private

      def conn = gateway.connection
    end
  end
end
