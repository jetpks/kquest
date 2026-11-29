# frozen_string_literal: true

module Quest
  module Actions
    # GET /quests/:quest_id/console/repair-session/preview — the JSON
    # resumeability preview (I06 operator-repair-session, Lane B door 3):
    # Lane A's ONE dry-run reader — PhaseRunner#preview_boundary through
    # OperatorWrite.repair_preview (the frozen cross-lane interface) —
    # rendered VERBATIM (the frozen shape: zeros, zeros_ok, crossed_rules,
    # firing_rule, transition, verdict, failing). The console panel's
    # end-and-resume area refetches this door as the repair turns land (SSE
    # triggers the refresh; the door is the live audit read). Owner-gated —
    # 404 non-owner BEFORE any reader call. ZERO writes, ZERO publishes by
    # the reader's own law.
    class ConsoleRepairSessionPreview < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::OperatorWrite.owner_quest!(
          conn, user_id: user.id, quest_id: quest_id
        )

        render_json(res, Kquest::Ui::OperatorWrite.repair_preview(conn, quest_id: quest_id))
      end

      private

      def conn = gateway.connection
    end
  end
end
