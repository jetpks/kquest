# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"

# THE PIPELINE'S ACCEPTED-SCOPE LEAK, CLOSED (I51 `briefing-pen`; AC10,
# Spec §S6.1, §S2.0's "a vector index is ACCEPTED-SCOPE").
#
# `Pipeline::EmbedBody#need_targets` enumerated EVERY `frontier_entries` row —
# no state filter — so a STAGED question was vectorised: a row the operator had
# not disposed of, that no queue, total or report reads, and whose vector would
# outlive its own rejection. The leg's own order is the need's LEDGER order (not
# the work queue's liveness), which is why the exclusion is a STATE filter and
# not a liveness one: an OPEN need and a CLOSED need both keep their vectors.
class EmbedNeedTargetsTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = @tenancy.fetch(:user_id)
    @quest_id = @tenancy.fetch(:quest_id)
    @phase_id = @tenancy.fetch(:phase_id)
  end

  def teardown
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def need(text, state:)
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: @phase_id, need: text, state: state,
                                    closed_at: state == "closed" ? Sequel.lit("now()") : nil,
                                    closure_type: state == "closed" ? "internal" : nil)
  end

  # What the job would embed, read through the REAL enumeration (never a copy of
  # its SQL): `enumerate_targets` is the body's own seam.
  def targets
    body = Kquest::Pipeline::EmbedBody.new(conn: conn)
    row = {user_id: @user_id, quest_id: @quest_id}
    body.send(:need_targets, row)
  end

  def test_a_staged_need_is_not_vectorised_while_open_and_closed_ones_are
    open_id = need("an open need", state: "open")
    closed_id = need("a closed need", state: "closed")
    staged_id = need("a staged need", state: "proposed")

    enumerated = targets

    assert_includes enumerated.map { |t| t[:id] }, open_id, "an open need is accepted scope"
    assert_includes enumerated.map { |t| t[:id] }, closed_id,
                    "a CLOSED need keeps its vector — the leg's order is the ledger's, " \
                    "not the work queue's liveness"
    refute_includes enumerated.map { |t| t[:id] }, staged_id,
                    "a STAGED need is not scope: the operator has not disposed of it"
    refute_includes enumerated.map { |t| t[:text] }, "a staged need"
  end

  def test_the_whole_enumerator_carries_the_exclusion
    need("a staged need", state: "proposed")
    row = {user_id: @user_id, quest_id: @quest_id, target_kind: "frontier_need"}

    targets = Kquest::Pipeline::EmbedBody.new(conn: conn).send(:enumerate_targets, row)

    assert_empty targets,
                 "the job's own target list (not just the private leg) carries the filter"
  end
end

Minitest.after_run { puts "EMBED_NEEDS_OK" }
