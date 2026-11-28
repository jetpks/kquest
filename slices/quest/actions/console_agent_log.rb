# frozen_string_literal: true

module Quest
  module Actions
    # GET /quests/:quest_id/console/agent-log — the console's AGENT pane
    # (2026-11-27): the latest orchestrator session's transcript mapped to
    # thinking + tool calls + results (Kquest::Ui::ConsoleAgentLog), for
    # the console's polling pane. OWNER-gated like the console itself;
    # JSON, not a page.
    class ConsoleAgentLog < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        # The scroll-up cursor (the windowed pane): `before=<seq>` returns the
        # window ending at that line — the pane pages upward through history.
        before = req.params[:before]
        before = before.to_s =~ /\A\d+\z/ ? before.to_i : nil
        render_json(res, Kquest::Ui::ConsoleAgentLog.for_quest(conn, quest_id, before: before))
      end

      private

      def conn = gateway.connection
    end
  end
end
