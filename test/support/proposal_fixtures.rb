# frozen_string_literal: true

require "securerandom"
require_relative "pipeline_fixtures"

# The proposal unit's fixture mint (I50 `proposal-unit`): the rows a proposal
# becomes, minted DIRECTLY so a reader can be tested independently of the door
# that writes it (§AC2: "its own way, bypassing the writers, so the readers are
# tested independently of the doors"), and the two session layers the actor
# gate distinguishes (§S3.5).
#
#   ProposalFixtures.operator_session(conn, tenancy)  → the OPERATOR session
#       hash bound to the tenancy's own decompose phase (the briefing's
#       binding phase — `ck_phases_kind` has no `briefing` kind, measured)
#   ProposalFixtures.chapter(conn, ...)               → a `chapters` row
#   ProposalFixtures.question(conn, ...)              → a `frontier_entries` row
#
# Everything rides the caller's transaction (the suite's isolation default);
# nothing here commits and nothing here writes config data.
module ProposalFixtures
  module_function

  # The OPERATOR session: `driver = 'operator'`, `mode = 'interactive'`, bound
  # to the SAME phase the agent's session is bound to (the briefing runs its
  # agent INSIDE the operator session — briefing_executor.rb — so "who is
  # calling" is a property of the row, never of the phase). `started_at` is the
  # DATABASE's clock by default: the pace anchor (§S3.6) falls back to this
  # column, and a Ruby `Time.now` here would put `created_at < anchor` on the
  # next statement inside one transaction (test_isolation.rb's ruled
  # consequence: `now()` is the TRANSACTION's start, not the statement's).
  def operator_session(conn, tenancy, started_at: :db, purpose: "briefing")
    id = conn[:sessions].insert(
      user_id: tenancy.fetch(:user_id), quest_id: tenancy.fetch(:quest_id),
      phase_id: tenancy.fetch(:phase_id), mode: "interactive", driver: "operator",
      model: "test-model", transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl",
      started_at: started_at == :db ? Sequel.lit("now()") : started_at, purpose: purpose
    )
    {id: id, user_id: tenancy.fetch(:user_id), quest_id: tenancy.fetch(:quest_id),
     phase_id: tenancy.fetch(:phase_id), model: "test-model", driver: "operator",
     purpose: purpose}
  end

  # A chapter row. Everything the DDL owns is a parameter; `state` defaults to
  # the landed `active` so a caller that only wants a skeleton says nothing.
  def chapter(conn, user_id:, quest_id:, position:, title: "chapter #{position}",
              intent: nil, state: "active", source: nil,
              expansion_kind: nil, expansion_set_by: nil, expansion_reason: nil,
              theta: nil, theta_set_by: nil, theta_reason: nil)
    conn[:chapters].insert(
      user_id: user_id, quest_id: quest_id, position: position, title: title,
      intent: intent, state: state, source: source,
      theta: theta, theta_set_by: theta_set_by, theta_reason: theta_reason,
      expansion_kind: expansion_kind, expansion_set_by: expansion_set_by,
      expansion_reason: expansion_reason
    )
  end

  # A question row. `parent_id` brings its stance (the DDL's
  # `ck_frontier_expansion_provenance` is all-or-nothing on the parent), and a
  # `chapter_id` brings its `chapter_set_by`.
  def question(conn, user_id:, quest_id:, phase_id:, need:, state: "open",
               claim_id: nil, chapter_id: nil, chapter_set_by: nil, chapter_reason: nil,
               parent_id: nil, expansion_kind: nil, expansion_set_by: nil,
               expansion_reason: nil, uncertainty: 3, relevance: 3, opened_at: :db,
               closed_at: nil, closure_type: nil, closure_note: nil)
    conn[:frontier_entries].insert(
      user_id: user_id, quest_id: quest_id, need: need, uncertainty: uncertainty,
      relevance: relevance, state: state, spawned_by_phase_id: phase_id,
      claim_id: claim_id, chapter_id: chapter_id,
      chapter_set_by: chapter_id ? (chapter_set_by || "model") : nil,
      chapter_reason: chapter_id ? chapter_reason : nil,
      parent_id: parent_id, expansion_kind: expansion_kind,
      expansion_set_by: expansion_set_by, expansion_reason: expansion_reason,
      closed_at: closed_at, closure_type: closure_type, closure_note: closure_note,
      opened_at: opened_at == :db ? Sequel.lit("now()") : opened_at
    )
  end

  # The chapter rows of a quest, position order — the shape the readers below
  # compare (§AC2's identity is "the same graph twice").
  def chapters_of(conn, quest_id)
    conn[:chapters].where(quest_id: quest_id).order(:position).to_a
  end
end
