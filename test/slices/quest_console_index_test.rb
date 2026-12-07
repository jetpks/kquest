# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"

# GET /quests/:quest_id/console — the steering console (I17 Part 1): the
# owner gate on both sides (404 non-owner BEFORE any prop assembly), the
# parity line composed through the shared formatter, the menus derived from
# durable state, the capped listings with telemetry (surface `console`),
# the ?alert= pre-load pointer, and the empty state's generic set.
class QuestConsoleIndexTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    seed_listing_cap("console", 2)
    sign_in_as_owner
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def seed_listing_cap(surface, cap)
    key = "ui.listing_cap.#{surface}"
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: cap, text_value: nil,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  def console_get(params: {})
    inertia_get("/quests/#{@tenancy[:quest_id]}/console", params: params)
  end

  def mint_orchestrator_stop(note, state: "paused")
    conn[:quests].where(id: @tenancy[:quest_id]).update(state: state)
    conn[:quest_lifecycle_events].insert(
      user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
      from_state: "active", to_state: state, actor: "orchestrator",
      occurred_at: Time.now, note: note
    )
  end

  def test_owner_renders_the_console_page_object_with_the_shared_parity_line
    status, _, body = console_get
    assert_equal 200, status
    props = parse_json(body)["props"]
    assert_equal "Quests/Console", parse_json(body)["component"]
    assert_equal @tenancy[:quest_id], props["quest"]["id"]
    # U16(b) (2026-12-06, operator amendment): the console no longer renders
    # the `quest_status:` parity line — the State rail carries it labelled.
    # The composition law itself stays (the Quest View renders the line).
    refute props.key?("parity_line"), "the console page object drops the parity line (U16)"
    assert_equal "/quests/#{@tenancy[:quest_id]}/stream", props["stream_url"],
                 "the I15 frozen stream URL mounts the live view"
    assert_nil props["session"], "no open operator session day one"
    assert_kind_of Array, props["menus"]
    assert_kind_of Array, props["stop_rules"], "the crossed stop_rules rows are echoed"
    refute_empty props["stop_rules"], "the 19 seeded stop_rules rows are the menus' evidence"
    assert props["ladder_passes"].key?("rows"), "the ladder evidence is a capped listing"
    # The snapshot rail (2026-11-27 UI revamp): the console's derived signals
    # load from server truth — the L10 budget derivations + the knowledge
    # counts + the latest phase — and update live from the stream.
    snapshot = props["snapshot"]
    assert_kind_of Integer, snapshot["web_calls_used"]
    assert_kind_of Integer, snapshot["web_call_budget"]
    assert_kind_of Integer, snapshot["tokens_used"]
    assert_kind_of Integer, snapshot["frontier_open"]
    assert snapshot["spend_used_usd"].is_a?(String), "spend rides as string (numeric(12,4))"
    assert snapshot.key?("phase"), "the latest phase rides the snapshot"
    # U16 (2026-12-06): the rail's added truth — the four token legs, the
    # hidden caps, the dual-arm zero, and the phase's live counters.
    assert_equal %w[cache_read_tokens cache_write_tokens cost_usd input_tokens
                    output_tokens reasoning_tokens],
                 snapshot["token_legs"].keys.sort
    assert_operator snapshot["caps"]["turns"], :positive?
    assert_equal 200, snapshot["caps"]["phases"], "SR-01's seeded phase cap"
    assert_kind_of Integer, snapshot["caps"]["phases_used"]
    assert_kind_of Integer, snapshot["dual_arm_claims"]
    if snapshot["phase"]
      assert snapshot["phase"].key?("model"),
             "the phase's model rides the snapshot (U16: it never comes and goes)"
      assert snapshot["phase"].key?("turns"),
             "the turn count rides the snapshot (its cap is in caps.turns)"
      assert snapshot["phase"].key?("session_started_at"),
             "the session clock rides the snapshot (the rail's started/elapsed)"
    end
  end

  def test_active_quest_derives_no_menus_the_live_view_plus_the_pause_button
    _, _, body = console_get
    assert_empty parse_json(body)["props"]["menus"],
                 "I08 §5.2: while active NO menu — the console is the live view + pause"
  end

  def test_paused_quest_with_a_process_stop_note_derives_the_trigger_menu
    mint_orchestrator_stop(
      "PROCESS_STOP: SR-16 at phase 2 (descent) — hard bytes — route: pause-and-present"
    )
    _, _, body = console_get
    menus = parse_json(body)["props"]["menus"]
    ids = menus.map { |m| m["id"] }
    assert_includes ids, "transcript-ceiling"
    menu = menus.find { |m| m["id"] == "transcript-ceiling" }
    assert_equal "SR-16", menu["evidence"]["stop_rule"]["rule_id"],
                 "the evidence ECHOES the crossed stop_rules row"
    assert_equal "llm_providers.ceiling_hard_tokens", menu["evidence"]["stop_rule"]["config_key"]
    assert_includes ids, "model-qualification", "ANY pause carries the routing editor"
    assert(menus.flat_map { |m| m["options"] }.all? { |o| o.keys == %w[id label] },
           "no option is pre-picked/defaulted/timed out anywhere in the shape")
  end

  def test_empty_state_renders_the_generic_set_without_fabricating_a_trigger
    conn[:quests].where(id: @tenancy[:quest_id]).update(state: "paused")
    _, _, body = console_get
    # I06 amendment: the standing open-RepairSession row is a durable-state
    # door (the paused state IS the trigger) — beyond it, nothing is
    # fabricated (Grounds §6.7).
    assert_equal ["repair-session", "model-qualification"],
                 parse_json(body)["props"]["menus"].map { |m| m["id"] },
                 "Grounds §6.7: no orchestrator note — the standing doors only"
  end

  def test_the_alert_param_preloads_the_adjudication_pointer
    conn[:quests].where(id: @tenancy[:quest_id]).update(state: "paused")
    _, _, body = console_get(params: {alert: "tw_churn"})
    menu = parse_json(body)["props"]["menus"].find { |m| m["id"] == "adjudication" }
    refute_nil menu, "the ?alert= param pre-loads the adjudication pointer"
    assert_equal "tw_churn", menu["evidence"]["alert"]
    assert_equal true, menu["evidence"]["muteable"]
  end

  def test_listings_are_capped_with_showing_fields_and_telemetry
    mint_orchestrator_stop("PROCESS_STOP: SR-16 at phase 1 (decompose) — x — route: pause-and-present")
    2.times do |i|
      conn[:quest_lifecycle_events].insert(
        user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
        from_state: "active", to_state: "paused", actor: "orchestrator",
        occurred_at: Time.now - (i * 60), note: "older event #{i}"
      )
    end
    _, _, body = console_get
    lifecycle = parse_json(body)["props"]["lifecycle"]
    assert_equal 2, lifecycle["rows"].size, "the surface cap is 2 (seeded in setup)"
    assert_equal 3, lifecycle["requested"]
    assert_equal 2, lifecycle["cap"]
    telemetry = conn[:cap_records].where(user_id: @tenancy[:user_id], surface: "console")
    assert telemetry.count >= 1, "one telemetry row per capped listing request"
    assert_equal @tenancy[:quest_id], telemetry.first[:quest_id]
  end

  def test_the_quest_mute_rows_render_with_key_and_provenance
    conn[:tool_config].insert(key: "alerts.mute.#{@tenancy[:quest_id]}.tw_churn",
                              text_value: "slow local model",
                              provenance: "operator u1 2026-11-25T00:00:00Z — slow local model")
    _, _, body = console_get
    mutes = parse_json(body)["props"]["mutes"]
    assert_equal 1, mutes["rows"].size
    assert_equal "slow local model", mutes["rows"].first["text_value"]
  ensure
    conn[:tool_config].where(Sequel.like(:key, "alerts.mute.%")).delete
  end

  def test_non_owner_is_404_before_any_prop_assembly
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "not yours")
    before = conn[:cap_records].where(surface: "console").count
    status, = inertia_get("/quests/#{other[:quest_id]}/console")
    assert_equal 404, status, "existence is never leaked (the OWNER gate)"
    assert_equal before, conn[:cap_records].where(surface: "console").count,
                 "no prop assembly happened behind the 404"
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  def test_absent_quest_is_404
    status, = inertia_get("/quests/#{SecureRandom.uuid}/console")
    assert_equal 404, status
  end

  def test_anonymous_redirects_to_sign_in
    sign_out
    status, headers, = console_get
    assert_equal 302, status
    assert_equal "/", headers["location"]
  end

  # ── the I06 RepairSession panel props (Lane B) ──────────────────────────

  def with_repair_preview(hash)
    fake = Object.new
    fake.define_singleton_method(:preview_boundary) { |**_kw| hash }
    Kquest::Orchestrator::PhaseRunner.stub(
      :new, ->(conn:, supervisor:) { fake }
    ) do
      yield
    end
  end

  def open_repair_session
    quest = conn[:quests].where(id: @tenancy[:quest_id]).first
    Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @tenancy[:user_id], username: "the-operator"}, quest: quest,
      purpose: "operator_write"
    )
  end

  def test_an_open_session_gains_the_panel_props_transcript_and_repair_preview
    open_repair_session
    # The transcript reader's L15 cap row (the seeded source of record — the
    # console cap alone is seeded in setup).
    seed_listing_cap("briefing_transcript", 50)
    preview = {zeros: {bare_claims: 0, unreferenced: 0, dual_arm_claims: 1}, zeros_ok: false,
               crossed_rules: [], firing_rule: nil, transition: nil,
               verdict: :red, failing: {check: :three_zeros,
                                        values: "bare=0 unreferenced=0 dual_arm=1"}}
    status, _, body = with_repair_preview(preview) { console_get }
    assert_equal 200, status
    props = parse_json(body)["props"]
    refute_nil props["session"], "the open session state rides (the landed prop)"
    assert props.key?("session_transcript"), "the session transcript lines ride"
    assert_equal [], props["session_transcript"]["lines"],
                 "the honest empty transcript (no blob yet)"
    assert_equal 0, props["session_transcript"]["omitted"]
    assert_equal "red", props["repair_preview"]["verdict"],
                 "Lane A's ONE dry-run reader through OperatorWrite.repair_preview"
    assert_equal "bare=0 unreferenced=0 dual_arm=1",
                 props["repair_preview"]["failing"]["values"]
  end

  def test_no_session_means_no_panel_props_and_no_reader_call
    status, _, body = console_get
    assert_equal 200, status
    props = parse_json(body)["props"]
    assert_nil props["session"]
    assert_equal({"lines" => [], "omitted" => 0}, props["session_transcript"])
    assert_nil props["repair_preview"],
               "the panel renders only with an open session — the dry-run reader never runs"
  end

  def test_no_process_is_ever_spawned
    Process.stub(:spawn, ->(*_args) { flunk "the UI never spawns — the launcher owns worker boot" }) do
      console_get
    end
  end
end
