# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/briefing/dispose — THE OPERATOR'S DISPOSAL (I51
    # `briefing-pen`; Spec §S3.6/§S4.1): accept, reject, retire or restore ONE
    # addressed row, through the landed tool and the audited funnel. Address it
    # exactly as the tool does — `position=` for a chapter, `question=` for a
    # question — and the tool's own refusals teach everything else (a staged row
    # that something already holds is refused, never deleted).
    #
    # The session is REQUIRED and must be a `briefing` one; the refusal text and
    # the flash are the tool's own words.
    class BriefingDispose < Kquest::Action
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

        args = {disposition: req.params[:disposition].to_s}
        # The form names ONE target; which one it named is the tool's own
        # `target-required` law (both, or neither, teaches the shape).
        args[:position] = req.params[:position] if req.params[:position]
        args[:question] = req.params[:question] if req.params[:question]
        if req.params[:expansion]
          args[:expansion] = req.params[:expansion].to_s
          args[:reason] = req.params[:reason].to_s
        end
        outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session, tool_name: "dispose",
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
