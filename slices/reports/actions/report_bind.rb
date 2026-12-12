# frozen_string_literal: true

module Reports
  module Actions
    # POST /quests/:quest_id/report/bind — the operator's BIND (I17 Part 5;
    # I61 `section-drafts`): through the LANDED report_bind tool — the
    # mechanical binding gate over the quest's unbound section deliverables
    # (citation index → inline ordinals → report_citations rows → footnote
    # block → the standing flip INSIDE the tool's own transaction, I02 §9);
    # the tool's refusals (`nothing-to-bind`, `version-standing`,
    # `hash-transcription`, `import-unmarked`, `ordinal-unbound`) apply
    # verbatim, audited — the tool's NOTHING-TO-BIND is the teaching line
    # (R5), rendered 422 from the outcome (never a 500, never a separate
    # precondition). OWNER-gated.
    class ReportBind < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        # THE LAUNCH GATE'S WORDS, ANSWERED (I59 §S1.8; R3): `open_session!`
        # RAISES the WriteGuard when a live holder of another session is
        # visible — the house rescue (briefing_session.rb's four lines)
        # renders it 422 verbatim instead of the raw 500.
        session = begin
          Kquest::Ui::OperatorWrite.open_session!(
            conn, user: {id: user.id, username: user.username}, quest: quest,
            purpose: "operator_write"
          )
        rescue Kquest::Engine::Error => e
          res.flash["alert"] = e.message
          halt_unprocessable(res, [e.message])
        end

        # The tool's NOTHING-TO-BIND IS the teaching line (I61 §G4 R5): no
        # separate 422 precondition — the refusal rides the write!, audited
        # ok=false, rendered verbatim.
        outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session,
                                                   tool_name: "report_bind", args: {})
        unless outcome.fetch(:ok)
          res.flash["alert"] = outcome.fetch(:outcome)
          halt_unprocessable(res, [outcome.fetch(:outcome)])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/report",
                                 notice: outcome.fetch(:outcome))
      end

      private

      def conn = gateway.connection
    end
  end
end
