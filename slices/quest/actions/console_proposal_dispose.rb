# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/console/proposals/dispose — THE CONSOLE'S
    # PROPOSALS DOOR (I59 `rivals` §S1.7; the ENTRY 3 amendment: proposed
    # questions need to be reviewable and acceptable on the console page
    # while the quest is active). One verb, ONE write: the carve-out's
    # audited arm (`OperatorWrite.dispose_staged!` — no WriteGuard, no turn
    # gate, the SAME funnel and audit), lawful while an orchestrator session
    # is live because the verb and the disposition name the only rows it can
    # write: `proposed` ones. `question=` or `position=` address the row
    # exactly as the briefing pen's dispose door does; the tool's own
    # refusals teach everything else (422 + the audited ok=false row). A
    # disposition outside accept|reject is THIS door's own 422 — `retire`
    # and `restore` are a chapter's lifecycle, a pen write on the work
    # (POST /quests/<id>/briefing/dispose), never routed through the arm.
    class ConsoleProposalDispose < Kquest::Action
      include Kquest::Deps["db.gateway"]

      # The carve-out's own vocabulary (§S1.7.1's predicate is the law; this
      # constant only keeps the door's teaching line ahead of the arm's
      # ArgumentError, which is a programmer error the check makes
      # unreachable).
      DISPOSITIONS = %w[accept reject].freeze

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        disposition = req.params[:disposition].to_s
        unless DISPOSITIONS.include?(disposition)
          refusal = "this door accepts disposition=accept | reject only — retire and " \
                    "restore are the briefing pen's (POST /quests/#{quest_id}/briefing/dispose)"
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end

        args = {disposition: disposition}
        args[:question] = req.params[:question] if req.params[:question]
        args[:position] = req.params[:position] if req.params[:position]

        outcome = Kquest::Ui::OperatorWrite.dispose_staged!(
          conn, user: {id: user.id, username: user.username}, quest: quest, args: args
        )
        unless outcome.fetch(:ok)
          res.flash["alert"] = outcome.fetch(:outcome)
          halt_unprocessable(res, [outcome.fetch(:outcome)])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/console",
                                 notice: outcome.fetch(:outcome))
      end

      private

      def conn = gateway.connection
    end
  end
end
