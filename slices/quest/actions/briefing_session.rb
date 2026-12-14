# frozen_string_literal: true

module Quest
  module Actions
    # POST /quests/:quest_id/briefing/session — OPEN the briefing session
    # (I17 Part 3 / I06 §8): OperatorWrite.open_session! — the LANDED launch
    # gate (mode `interactive`, driver `operator`, the decompose round-1
    # mint per I01 DR-13). This is the operator SEIZING the write gate (L13
    # one-active-writer): on an `active` quest the worker's autonomous launch
    # is refused naming this holder — the law working as designed (Grounds
    # §6.8). A live holder → the supervisor's FROZEN refusal rendered 422,
    # verbatim.
    #
    # THE DOOR ALSO NAMES THE CONTRACT (I51 `briefing-pen`, note §2.10): it
    # opens a session with `purpose: "briefing"`, so the runner serves the
    # BRIEFING exchange whatever the quest's lifecycle state is — the reported
    # defect was this door's session on a `paused` quest being served as a
    # repair, whose prompt has no `TOPIC:` line at all. The door opens on
    # `active`, `paused` and `stopped` (briefings are plural, and the operator
    # does not translate their intent into the lifecycle's vocabulary) and
    # refuses only `complete`/`archived`. NO lifecycle write on any branch: no
    # pause, no resume, no state change.
    class BriefingSession < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        if %w[complete archived].include?(quest.fetch(:state))
          refusal = "a briefing opens on an active, paused or stopped quest — state " \
                    "#{quest.fetch(:state).inspect} has nothing to brief (a finished quest's " \
                    "skeleton is not editable in this arc)"
          res.flash["alert"] = refusal
          halt_unprocessable(res, [refusal])
        end

        begin
          Kquest::Ui::OperatorWrite.open_session!(conn, user: {id: user.id, username: user.username},
                                                  quest: quest, purpose: "briefing")
        rescue Kquest::Engine::Error => e
          res.flash["alert"] = e.message
          halt_unprocessable(res, [e.message])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/briefing",
                                 notice: "Briefing session open — the operator holds the write gate.")
      end

      private

      def conn = gateway.connection
    end
  end
end
