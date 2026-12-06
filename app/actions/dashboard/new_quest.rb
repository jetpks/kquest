# frozen_string_literal: true

module Kquest
  module Actions
    module Dashboard
      # GET /quests/new — the NEW QUEST page (U17/U18, 2026-12-06, operator
      # ruling): the create form moves off the Fleet page into its own surface.
      # ONE submit creates the quest row AND opens the briefing session, then
      # lands the operator in the live briefing (CreateQuest does the composed
      # half; `OperatorWrite.open_session!` is the landed launch gate).
      class NewQuest < Kquest::Action
        def handle(req, res)
          user = current_user(req)
          require_login(req, res)

          render_inertia(req, res, "Quests/NewQuest", props: {})
        end
      end
    end
  end
end
