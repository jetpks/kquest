# frozen_string_literal: true

module Kquest
  module Queries
    # THE ONE STAGED-COUNT READER (I56 `stop-dial-conformance`; Spec §S2.1,
    # AC7). `v_staged_proposals` — the guard the table's `staged-wait` rows
    # read — resolves ONLY through this object: the quest's `chapters` rows
    # in `state = 'proposed'` plus its `frontier_entries` rows in
    # `state = 'proposed'`.
    #
    # NO ANCHOR: the pace's anchored count
    # (`ProposalCommon#staged_this_turn`, proposal_common.rb) answers a
    # different question — how many rows were staged SINCE the session's
    # turn anchor — and is not re-pointed. The staged-wait reads ALL of the
    # quest's undisposed proposals, whatever turn staged them: the three
    # dev quests found holding 40 staged rows were paused long after their
    # staging turns.
    #
    # A staged-wait is a PAUSE WITH A STATED REASON, never a refusal (the
    # θ-radius finding's addendum: "a terminus that reads the staged count —
    # a signal, never a refusal"). The count is what the frozen reason
    # names; nothing gates on it. An accept flips `state`, a reject deletes
    # the row, so a disposal leaves the count on the same write.
    class StagedProposals
      def initialize(conn:)
        @conn = conn
      end

      # The guard's number: proposed chapters + proposed questions (one
      # `counts` read — evaluating the pair twice ran four queries per read).
      def count(quest_id:)
        staged = counts(quest_id:)
        staged.fetch(:chapters) + staged.fetch(:questions)
      end

      # The pair the frozen staged-wait reason names (`%{chapters}`,
      # `%{questions}`) — one reader, two tables, no second SQL copy.
      def counts(quest_id:)
        {chapters: @conn[:chapters].where(quest_id: quest_id, state: "proposed").count,
         questions: @conn[:frontier_entries].where(quest_id: quest_id, state: "proposed").count}
      end
    end
  end
end
