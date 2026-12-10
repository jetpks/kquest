# frozen_string_literal: true

module Kquest
  module Queries
    # THE STANDING-BOUND-VERSION READER (I66 `continuous-acceptance`; ruling
    # R4) — ONE definition, two callers: the runner's `standing_bound_version?`
    # (the synthesis arm of `terminal_artifact?`, the contract's in-turn
    # refusal) and the guard `v_bound_version` (the crossing split's row)
    # both delegate here; never two SQL copies that can drift (the
    # `StaleStanding` shape, I65 R6b).
    #
    # A standing bound version = a `report_versions` row with
    # `standing = true AND bound_at IS NOT NULL` for the quest (EXISTENCE,
    # never coverage — the citation-coverage reader's own precondition).
    class StandingVersion
      def initialize(conn:)
        @conn = conn
      end

      def bound?(quest_id:)
        @conn[:report_versions].where(quest_id: quest_id, standing: true)
                               .exclude(bound_at: nil).count.positive?
      end
    end
  end
end
