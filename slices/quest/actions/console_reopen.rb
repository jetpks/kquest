# frozen_string_literal: true

require "json"

module Quest
  module Actions
    # POST /quests/:quest_id/reopen — the lifecycle door's RE-OPEN half (quest
    # restructure stage 2, I-0 `reopen`; I02 DR-18 — operator ruling
    # 2026-12-02: "complete -> active should be a logged law amendment. the
    # system should support the work, not bind it, and an operator wanting to
    # move a quest from complete to active is valid."). A COMPLETED quest
    # re-opens onto a pending phase of the kind the operator names: ONE
    # for_update transaction — the lifecycle row (actor 'operator'), the
    # quest's `active` state, and the MINTED phase (the runner is not
    # touched; without the mint `verification → quest-done` fires again and
    # the quest bounces back to complete). The transaction is
    # OperatorWrite.reopen! — the ONE door the console control (ENTRY 2) and
    # the orchestrator proof share. Owner-only (a non-owner's quest is a 404
    # — existence never leaked); every refusal is 422 with NO row and NO
    # state change; no spawn (the launcher owns boot); reports are never
    # touched by re-opening.
    class ConsoleReopen < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::OperatorWrite.owner_quest!(
          conn, user_id: user.id, quest_id: quest_id
        )

        begin
          phase = Kquest::Ui::OperatorWrite.reopen!(
            conn, user: {id: user.id, username: user.username}, quest_id: quest_id,
            kind: req.params[:kind], note: req.params[:note]
          )
        rescue Kquest::Engine::Error => e
          # The whole transaction rolled back — no phase, no state, no row.
          res.flash["alert"] = e.message
          return halt_unprocessable(res, [e.message])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}",
                                 notice: "Re-opened — the quest is active on a new " \
                                         "#{phase.fetch(:kind)} round #{phase.fetch(:round_no)}; " \
                                         "the launcher picks it up on its next tick.")
      end

      private

      def conn = gateway.connection
    end
  end
end
