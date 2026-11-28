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
          quests: listing[:rows].map { |q| {id: q[:id], topic: q[:topic], state: q[:state]} },
          total: listing[:requested]
        }
      end
    end
  end
end
