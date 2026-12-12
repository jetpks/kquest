# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require "json"

# POST /quests/:quest_id/reopen — the lifecycle door's RE-OPEN half (I18
# `reopen`; I02 DR-18 — operator ruling 2026-12-02): a COMPLETED quest
# re-opens through the ledgered `complete → active` pair in ONE for_update
# transaction that also MINTS the pending phase the work resumes onto
# (round_no = that kind's count + 1 — the runner's own enter_phase! insert,
# performed by the door because the runner is not touched). The kinds are
# read from the LIVE ck_phases_kind (no Ruby kind list in the door); every
# refusal is a teaching 422 with NO row, NO state change and NO phase; a
# non-owner's quest is a 404 (existence never leaked); no spawn; reports are
# never touched by re-opening.
class QuestConsoleReopenTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, state: "complete", web_call_budget: 16)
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

  def post_reopen(params) = post("/quests/#{@tenancy[:quest_id]}/reopen", params: params)

  # A completed phase planted strictly EARLIER (latest_phase orders by
  # created_at DESC, round_no DESC; now() is the transaction start, so
  # same-transaction rows tie — explicit created_at is the only honest order).
  def plant_completed_phase(kind, round_no: 1, earlier_s: 120)
    created = Time.now - earlier_s
    conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                         kind: kind, round_no: round_no, state: "complete",
                         started_at: created + 30, ended_at: created + 60,
                         created_at: created)
  end

  def ledger_rows
    conn[:quest_lifecycle_events].where(quest_id: @tenancy[:quest_id]).all
  end

  def quest_state = conn[:quests].where(id: @tenancy[:quest_id]).get(:state)

  def phase_count = conn[:phases].where(quest_id: @tenancy[:quest_id]).count

  def test_reopen_is_the_ledgered_complete_to_active_pair_and_mints_the_named_phase
    plant_completed_phase("verification")
    status, = post_reopen(kind: "descent")
    assert_equal 302, status
    assert_equal "active", quest_state
    rows = ledger_rows
    assert_equal 1, rows.size, "exactly ONE ledger row"
    row = rows.first
    assert_equal "complete", row[:from_state]
    assert_equal "active", row[:to_state]
    assert_equal "operator", row[:actor]
    assert_nil row[:verification_phase_id], "no archive fields — the pairs bind archive targets"
    assert_nil row[:claims_at_archive]
    assert_nil row[:graph_fingerprint]
    assert_includes row[:note], "ui reopen door"
    assert_includes row[:note], "minted descent round 1"
    refute_includes row[:note], "why:", "no note given — no why clause"
    phases = conn[:phases].where(quest_id: @tenancy[:quest_id], kind: "descent").all
    assert_equal 1, phases.size, "exactly ONE descent phase"
    minted = phases.first
    assert_equal 1, minted[:round_no]
    assert_equal "pending", minted[:state]
    assert_nil minted[:started_at], "pending — the launcher/runner owns the start"
    assert_equal 1, minted[:attempt_no]
    assert_equal @tenancy[:user_id], minted[:user_id]
  end

  def test_round_no_is_the_kind_count_plus_one
    plant_completed_phase("decompose", round_no: 1)
    plant_completed_phase("decompose", round_no: 2, earlier_s: 240)
    plant_completed_phase("verification")
    status, = post_reopen(kind: "decompose")
    assert_equal 302, status
    minted = conn[:phases].where(quest_id: @tenancy[:quest_id], kind: "decompose")
                          .order(Sequel.desc(:created_at)).first
    assert_equal 3, minted[:round_no], "the kind's count (2) + 1"
  end

  def test_every_kind_the_schema_admits_is_reopenable
    kinds = Kquest::Ui::OperatorWrite.phase_kinds(conn)
    assert_equal %w[decompose frontier-build descent synthesis verification descent-drain settle corroborate
                    explore survey remediate],
                 kinds, "the catalog's ARRAY order — no Ruby kind list in the door (I30 added remediate)"
    kinds.each do |kind|
      conn[:quests].where(id: @tenancy[:quest_id]).update(state: "complete")
      status, = post_reopen(kind: kind)
      assert_equal 302, status, "#{kind}: the CHECK admits it — the door re-opens"
      minted = conn[:phases].where(quest_id: @tenancy[:quest_id], kind: kind).all
      assert_equal 1, minted.size, "#{kind}: exactly one phase of the kind"
      assert_equal 1, minted.first[:round_no], "#{kind}: first of its kind mints round 1"
    end
  end

  def test_the_note_rides_the_lifecycle_row
    plant_completed_phase("verification")
    status, = post_reopen(kind: "descent", note: "K19 — a new question re-opens the regress")
    assert_equal 302, status
    assert_includes ledger_rows.first[:note],
                    "why: K19 — a new question re-opens the regress"
  end

  def test_a_kind_the_schema_does_not_admit_refuses_422_teaching_with_no_row
    plant_completed_phase("verification")
    # `settle` was the not-admitted probe until I19 admitted it — `mining`
    # (the I01 checker's own never-a-kind word) is the probe now; the door
    # reads the LIVE catalog, so the teaching line lists the eleven kinds (I21
    # added explore and survey; I30 added remediate).
    status, _, body = post_reopen(kind: "mining")
    assert_equal 422, status
    joined = parse_json(body)["errors"].join(" ")
    assert_match(/'mining' is not a phase kind this quest's schema admits \(ck_phases_kind: decompose, frontier-build, descent, synthesis, verification, descent-drain, settle, corroborate, explore, survey, remediate\) — re-open onto one of those/, joined)
    assert_empty ledger_rows, "no row"
    assert_equal "complete", quest_state, "no state change"
    assert_equal 1, phase_count, "no phase — only the planted one"
  end

  def test_a_missing_kind_refuses_422_teaching_with_no_row
    plant_completed_phase("verification")
    status, _, body = post_reopen({})
    assert_equal 422, status
    joined = parse_json(body)["errors"].join(" ")
    assert_match(/kind is required — name the phase kind the quest re-opens onto \(ck_phases_kind: /, joined)
    assert_empty ledger_rows
    assert_equal 1, phase_count
  end

  def test_a_non_complete_quest_refuses_422_naming_the_state_and_the_next_step
    plant_completed_phase("verification")
    {
      "paused" => "resume it instead (POST /quests/#{@tenancy[:quest_id]}/console/resume)",
      "stopped" => "restart it instead (POST /quests/#{@tenancy[:quest_id]}/console/restart)",
      "active" => "it is already running — there is nothing to re-open",
      "archived" => "archive is the freeze — a re-open never leaves it"
    }.each do |state, next_step|
      conn[:quests].where(id: @tenancy[:quest_id]).update(state: state)
      status, _, body = post_reopen(kind: "descent")
      assert_equal 422, status, state
      joined = parse_json(body)["errors"].join(" ")
      assert_includes joined, "quest is not complete (state \"#{state}\")", state
      assert_includes joined, next_step, state
      assert_empty ledger_rows, state
      assert_equal 1, phase_count, state
      assert_equal state, quest_state, "#{state}: the state is unchanged"
    end
  end

  def test_a_live_operator_session_holding_the_quest_refuses_naming_the_holder
    plant_completed_phase("verification")
    quest = conn[:quests].where(id: @tenancy[:quest_id]).first
    session = Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @tenancy[:user_id], username: "the-operator"}, quest: quest,
      purpose: "operator_write"
    )
    status, _, body = post_reopen(kind: "descent")
    assert_equal 422, status
    joined = parse_json(body)["errors"].join(" ")
    assert_includes joined, "WRITE-GUARD"
    assert_includes joined, session.fetch(:id).to_s
    assert_empty ledger_rows
    assert_equal "complete", quest_state
    assert_equal 1, phase_count, "the only phase is the planted one"
  end

  def test_non_owner_is_404
    other = OrchestratorFixtures.mint_tenancy(conn, state: "complete", topic: "not yours")
    status, = post("/quests/#{other[:quest_id]}/reopen", params: {kind: "descent"})
    assert_equal 404, status
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_an_unknown_quest_is_404
    status, = post("/quests/#{SecureRandom.uuid}/reopen", params: {kind: "descent"})
    assert_equal 404, status
  end

  def test_the_standing_report_is_untouched_by_reopening
    synthesis_id = plant_completed_phase("synthesis")
    created = Time.now - 120
    session_id = conn[:sessions].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                        phase_id: synthesis_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model",
                                        started_at: created, ended_at: created + 30)
    vid = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: vid, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id], version_seq: 1,
      synthesis_phase_id: synthesis_id, created_session_id: session_id,
      model: "test-model", body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id], report_handle: vid, version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest("bound"), quest_fingerprint: "a" * 64,
      standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
    )
    before = conn[:report_versions].where(id: vid).first
    status, = post_reopen(kind: "descent")
    assert_equal 302, status
    assert_equal [before], conn[:report_versions].where(id: vid).to_a,
                 "the standing bound report is byte-identical after the re-open"
    assert_equal 1, conn[:report_versions].count
  end

  def test_no_process_is_ever_spawned
    plant_completed_phase("verification")
    Process.stub(:spawn, ->(*_args) { flunk "the UI never spawns — the launcher owns worker boot" }) do
      post_reopen(kind: "descent")
    end
  end
end
