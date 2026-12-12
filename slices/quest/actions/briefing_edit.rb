# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/briefing/edit — THE OPERATOR'S PEN ON ONE CHAPTER
    # (I51 `briefing-pen`; Spec §S3.6/§S4.2, BRIEF §6 L20): `title`, `intent`,
    # `theta` (with its `reason`), `expansion` (with its `reason`) and the ORDER
    # (`move_to`), at any level, while the briefing is open — and after it,
    # through pause → edit → resume (an edit is the pen at work, never a
    # re-accept: the chapter's state does not move).
    #
    # The session is REQUIRED and must be a `briefing` one; the tool's own
    # refusals teach every shape it will not take (`no-fields`,
    # `reason-required`, `position-unknown`, …).
    class BriefingEdit < Kquest::Action
      include Kquest::Deps["db.gateway"]

      WRITABLE = %w[title intent theta expansion reason move_to].freeze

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

        # `req.params` is a SYMBOL-keyed read in this tree (every door's own
        # usage): the field name arrives as a string, the lookup does not.
        args = {position: req.params[:position]}
        WRITABLE.each do |field|
          key = field.to_sym
          next unless req.params[key]

          args[key] = req.params[key]
        end
        outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session, tool_name: "edit",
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
