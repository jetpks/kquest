# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/briefing/propose — THE OPERATOR'S OWN ADD (I51
    # `briefing-pen`; Spec §S3.6/§S4.3, BRIEF §6 L20). A thin door onto the
    # audited funnel (`OperatorWrite.write!`): the row lands STAGED, exactly as
    # the agent's proposals do, and the operator disposes of it with their own
    # `dispose` — one artefact, one disposal, never a second write shape.
    #
    # The session is REQUIRED and must be a `briefing` one (the pen writes
    # through a live conversation; a repair session's door is the console). The
    # tool's own refusal text is the 422 (`frontier_add`'s shape), and the flash
    # carries the tool's own reply because it already names the next move
    # (AGENTS.md: the server says the words, the page renders them).
    class BriefingPropose < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        session = Kquest::Ui::OperatorWrite.current_session(conn, quest_id: quest_id,
                                                                  purpose: "briefing")
        unless session
          refusal = "no open briefing session — open the briefing first (POST " \
                    "/quests/#{quest_id}/briefing/session); the pen writes through a session"
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end

        args = {question: req.params[:question].to_s, expansion: req.params[:expansion].to_s,
                reason: req.params[:reason].to_s, actor: "operator"}
        args[:title] = req.params[:title].to_s if req.params[:title]
        outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session, tool_name: "propose",
                                                   args: args)
        unless outcome.fetch(:ok)
          res.flash["alert"] = outcome.fetch(:outcome)
          halt_unprocessable(res, [outcome.fetch(:outcome)])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/briefing",
                                 notice: outcome.fetch(:outcome))
      end

      private

      def conn = gateway.connection
    end
  end
end
