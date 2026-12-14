# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../../lib/kquest/queries/report_baseline"
require_relative "../../lib/kquest/queries/outline_region"
require "json"

# THE PROMISE, THROUGH THE DOORS (I55 `frozen-artifact`; AC2, AC3, AC9's door
# arm, Spec §S4/§S10).
#
# Three facts, each through the real HTTP stack rather than a direct command
# call: (1) POSTing Finalize leaves exactly one `report_baselines` row and one
# object at the address `BlobUploader.location_for` writes; (2) when the store
# fails ONCE, Finalize answers 422 carrying its own sentence and
# `sessions.finalized_at` stays NULL — the page never says frozen over a missing
# artifact; (3) the baseline download door serves the artifact's bytes as
# markdown with the resolver's basename as the filename, and 404s a quest that
# has no promise.
class FrozenArtifactTest < Minitest::Test
  include ActionTestHelper

  class StoreGone < StandardError; end

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                     kind: "decompose")
    ProposalFixtures.chapter(conn, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                   position: 1, title: "the accepted scope", state: "active")
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def quest_id = @tenancy[:quest_id]

  def open_briefing
    session_id = conn[:sessions].insert(user_id: @tenancy[:user_id], quest_id: quest_id,
                                        phase_id: @phase_id, mode: "interactive",
                                        driver: "operator", model: "briefing-test",
                                        purpose: "briefing")
    session_id
  end

  def post_finalize = post("/quests/#{quest_id}/briefing/finalize", params: {})

  def baseline_row = Kquest::Queries::ReportBaseline.for_quest(conn, quest_id: quest_id)

  def baseline_address
    Kquest::Queries::ReportBaseline.location(conn, id: baseline_row.fetch(:id))
  end

  # ── 1. the door writes the promise, once ───────────────────────────────

  def test_the_finalize_door_writes_exactly_one_row_and_one_object
    open_briefing
    assert_nil baseline_row, "nothing before the terminus"

    status, headers, = post_finalize

    assert_equal 302, status, "the terminus is a PRG"
    assert headers["location"]
    row = baseline_row
    refute_nil row, "the terminus wrote the promise"
    assert_equal 1, conn[:report_baselines].where(quest_id: quest_id).count, "exactly once"
    parent = conn[:quests].where(id: quest_id).get(:handle)
    assert_equal Kquest::BlobUploader.location_for(:baseline, quest_handle: parent,
                                                              baseline_handle: row.fetch(:id)),
                 row.fetch(:blob_key)
    assert_equal row.fetch(:blob_key), baseline_address

    artifact = Kquest::Queries::ReportBaseline.artifact(conn, row)
    assert_equal Digest::SHA256.hexdigest(artifact), row.fetch(:sha256).strip
    payload = Kquest::Queries::OutlineRegion.parse(artifact)
    assert_equal ["the accepted scope"], chapter_titles(payload)
    assert_equal 0, payload[:totals][:with_content], "the promise is empty of content"
    refute_nil conn[:sessions].where(quest_id: quest_id, driver: "operator")
                              .exclude(finalized_at: nil).first,
               "and the session carries its acceptance"
  end

  # ── 2. a store failure is a refusal, not a stamp ───────────────────────

  def test_a_failing_store_answers_422_with_the_sentence_and_leaves_finalized_at_null
    session_id = open_briefing

    status, _, body = failing_store { post_finalize }

    assert_equal 422, status, "never a 500, never a success flash"
    text = Array(body).join
    assert_includes text, "the baseline artifact could not be written"
    assert_includes text, "Finalize is refused"
    assert_includes text, "the skeleton is still in briefing"
    assert_nil conn[:sessions].where(id: session_id).get(:finalized_at),
               "no acceptance was recorded"
    assert_nil conn[:sessions].where(id: session_id).get(:ended_at),
               "and the briefing is still open"
    assert_nil baseline_row, "no row exists"
    assert_equal 0, conn[:report_baselines].count

    # the retry succeeds and produces exactly one row and one object
    status, = post_finalize
    assert_equal 302, status
    assert_equal 1, conn[:report_baselines].where(quest_id: quest_id).count
    refute_nil conn[:sessions].where(id: session_id).get(:finalized_at)
  end

  # ── 3. the download door ───────────────────────────────────────────────

  def test_the_baseline_door_serves_the_artifact_bytes_with_the_resolvers_basename
    open_briefing
    post_finalize
    row = baseline_row
    artifact = Kquest::Queries::ReportBaseline.artifact(conn, row)

    status, headers, body = get("/quests/#{quest_id}/report/baseline")

    assert_equal 200, status
    assert_equal "text/markdown; charset=utf-8", headers["content-type"]
    filename = File.basename(baseline_address)
    assert_equal "attachment; filename=\"#{filename}\"", headers["content-disposition"]
    assert_match(/\Av000-baseline-[1-9A-HJ-NP-Za-km-z]{10}\.md\z/, filename)
    assert_equal artifact, Array(body).join, "the bytes ARE the artifact — nothing re-rendered"
    assert_equal Kquest::Queries::OutlineRegion::BEGIN_MARKER,
                 Array(body).join.lines.first.chomp,
                 "and the promise arrives with the region its reader understands"
  end

  def test_the_baseline_door_is_a_404_for_a_quest_with_no_promise
    status, = get("/quests/#{quest_id}/report/baseline")
    assert_equal 404, status, "a row's absence is the page's business; the door has nothing to serve"
  end

  def test_the_baseline_door_is_a_404_when_the_object_is_gone
    open_briefing
    post_finalize
    Kquest::BlobUploader.storages[:store].delete(baseline_address)

    status, = get("/quests/#{quest_id}/report/baseline")
    assert_equal 404, status
  end

  private

  def chapter_titles(payload)
    payload[:sections].select { |s| s[:kind] == "chapter" }.map { |s| s[:title] }
  end

  # The store fails for the baseline kind ONCE and delegates everything else, so
  # the reflection proves the FINALIZE refusal arm and not a blanket outage.
  def failing_store
    original = Kquest::BlobUploader.method(:store)
    raiser = lambda do |io, **ids|
      raise StoreGone, "the storage backend is gone" if ids[:kind] == :baseline

      original.call(io, **ids)
    end
    Kquest::BlobUploader.stub(:store, raiser) { yield }
  end
end

Minitest.after_run { puts "FROZEN_ARTIFACT_DOOR_OK" }
