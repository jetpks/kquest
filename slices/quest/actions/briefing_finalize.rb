# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/briefing/finalize — the briefing's TERMINUS (I51
    # `briefing-pen`; Spec §S3.3, note §2.6). The ONE door that accepts the
    # skeleton and releases the pen to the agent: it stamps `ended_at` and
    # `finalized_at` on the open briefing session and dead-letters that
    # session's still-`enqueued` turns — and writes NOTHING else (no `quests`
    # row, no phase, no chapter, no report version, no blob).
    #
    # OWNER-gated (404 on nil, before anything), POST, CSRF by the house
    # default, LLM-free (BRIEF §3 zero-auto: a row and a redirect, never a
    # provider call). Every refusal is `OperatorWrite.finalize_briefing!`'s own
    # teaching `Kquest::Engine::Error` — the SAME strings the page renders from
    # `Queries::BriefingState#terminus[:finalize_refusal]`, so the door and the
    # page cannot say different things — rendered 422 with the flash set (the
    # `briefing_session` door's shape).
    class BriefingFinalize < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        begin
          Kquest::Ui::OperatorWrite.finalize_briefing!(
            conn, quest_id: quest_id, user: {id: user.id, username: user.username}
          )
        rescue Kquest::Engine::Error => e
          res.flash["alert"] = e.message
          halt_unprocessable(res, [e.message])
        end
        redirect_back_with_flash(
          req, res, fallback: "/quests/#{quest_id}/briefing",
          notice: "Briefing finalized — the skeleton is accepted and the pen is the agent's; " \
                  "edits from here are the pen at work, not a re-accept."
        )
      end

      private

      def conn = gateway.connection
    end
  end
end
