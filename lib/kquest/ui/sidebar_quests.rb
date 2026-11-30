# frozen_string_literal: true

module Kquest
  module Ui
    # The shell's dynamic Quests rail (the sidebar's live quest list): the
    # operator's non-archived quests, state-grouped, most recent lifecycle
    # activity first — the SAME ordering law as the dashboard's quest cards
    # (I16 Part 3), expressed once more here because the sidebar is a
    # navigation surface, not a page: it consumes the law, not the page's
    # dataset. CappedListing surface "sidebar" (config is the only cap
    # source); the sidebar renders the total ("N of M" law applies to
    # navigation too).
    module SidebarQuests
      module_function

      def call(conn, user_id:)
        dataset = conn[:quests].where(user_id: user_id)
                               .exclude(state: "archived")
                               .select_append(Sequel.lit(
                                 "(SELECT max(occurred_at) FROM quest_lifecycle_events " \
                                 "WHERE quest_id = quests.id) AS last_activity"
                               ))
        state_group = Sequel.case(
          {"active" => 1, "paused" => 2, "complete" => 3, "stopped" => 4}, 9,
          Sequel[:quests][:state]
        )
        listing = CappedListing.call(
          conn, dataset, surface: "sidebar", user_id: user_id,
          order: [Sequel.asc(state_group), Sequel.desc(:last_activity), :id]
        )
        {
          quests: listing[:rows].map do |q|
            # I11: the standby marker rides the rail — the quest hash gains
            # `awaiting_inference_since` (nullable), the derived signal the
            # component renders as "waiting for inference since X" for an
            # active quest parked behind the inference thread. A MARKER,
            # never a lifecycle state: state moves nothing.
            {id: q[:id], topic: q[:topic], state: q[:state],
             awaiting_inference_since: q[:awaiting_inference_since]}
          end,
          total: listing[:requested]
        }
      end
    end
  end
end
