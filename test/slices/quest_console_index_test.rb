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

  # The gate marker prints ONLY from a fully green run of THIS FILE (the
  # Minitest.after_run idiom of test/routing/builder_wiring_test.rb:20–38) —
  # never from inside one test, never at the reporter's dot-order mercy.
  RUN_RESULTS = []
  # I70 `console-compose`: the additive composition markers' measured values
  # (the state-build count behind ONE console GET; the Inventory constructions
  # across two GETs in one process).
  STATE_BUILDS = []
  TABLE_INVENTORIES = []

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "CONSOLE_INDEX_OK rules=#{Kquest::Routing::StopRules::IDS.size}"
      puts "STATE_ONCE_OK builds=#{STATE_BUILDS.first}" unless STATE_BUILDS.empty?
      unless TABLE_INVENTORIES.empty?
        puts "TABLE_CACHED_OK inventories=#{TABLE_INVENTORIES.first}"
      end
      $stdout.flush
    end
  end

  # I70 lint note: this file is CHANGED by the composition regressions, and the
  # modern-Ruby lint gate refuses the Struct constructor by name over every
  # changed file — the landed keyword_init Struct becomes its Data.define
  # value (frozen, value-equal; the same keyword construction, the same reads).
  Owner = Data.define(:id, :github_uid, :username, :name, :email, :avatar_url)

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
    refute_empty props["stop_rules"], "the 19 RUBY stop_rules rows are the menus' evidence (I68: the retired table's rows as code)"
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

  # ── I68 `router-cutover` (AC15): the surface reads the RUBY law ──────────

  # The action's rendering law for a routing number (the test recomputes
  # the expected text from the State's value — nil stays nil, a BigDecimal
  # rides as the landed fixed-point string, anything else as to_s).
  def rendered_number(v)
    return nil if v.nil?

    v.is_a?(BigDecimal) ? v.to_s("F") : v.to_s
  end

  def test_the_stop_rules_are_the_ruby_rows_with_the_quest_effective_values
    # The State's metric VALUES include clock-anchored ones (the phase
    # clocks, the unattended window — SR-05/06/07/19), so the request's
    # build and the test-side build read ONE frozen clock: two builds a
    # second apart would disagree about seconds, not about the law.
    frozen = Time.at(1_800_000_000)
    Time.stub(:now, frozen) do
      verify_ruby_stop_rules_served
    end
  end

  def verify_ruby_stop_rules_served
    status, _, body = console_get
    assert_equal 200, status
    rows = parse_json(body)["props"]["stop_rules"]
    # THE RUBY ROWS: the served ids ARE StopRules::IDS in rule order — the
    # retired table's rows as code, never a second copy.
    assert_equal Kquest::Routing::StopRules::IDS, rows.map { |r| r["rule_id"] }
    # The CONSTANT defaults ride as the landed fixed-point strings.
    Kquest::Routing::StopRules::ROWS.zip(rows).each do |row, served|
      assert_equal row.default.to_s("F"), served["default"], row.rule_id
      assert_equal row.operator, served["operator"], row.rule_id
      assert_equal row.config_key, served["config_key"], row.rule_id
      assert_equal row.action, served["action"], row.rule_id
    end
    # The quest's EFFECTIVE values — value/threshold/mode per rule — come
    # from the ONE builder's State at the latest boundary phase (here: the
    # fixture quest's briefing-init boundary, phase-less).
    quest_row = conn[:quests].where(id: @tenancy[:quest_id]).first
    state = Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: nil)
    by_id = state.stop_rules.to_h { |sr| [sr.rule_id, sr] }
    rows.each do |served|
      sr = by_id.fetch(served["rule_id"])
      [sr.value, sr.threshold, sr.mode].zip(%w[value threshold mode]).each do |want, key|
        got = rendered_number(want)
        if got.nil?
          assert_nil served[key], served["rule_id"]
        else
          assert_equal got, served[key], served["rule_id"]
        end
      end
    end
  end

  def test_the_printed_routing_table_is_the_renderers_output
    status, _, body = console_get
    assert_equal 200, status
    table = parse_json(body)["props"]["routing_table"]
    # THE PRINTED TABLE (I68 D11): byte-for-byte the renderer the rake task
    # runs — never a second copy of the law on the page.
    assert_equal Kquest::Routing::Table.render, table
    assert_match(/\A# Kquest::Routing — the routing rules \(\d+ rules/, table)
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

  # ── I70 `console-compose` (AC4): the page composes ONCE ───────────────────

  # A counting spy over `State.build` (the alias dance, restored on block
  # exit — process-safe).
  def with_state_build_spy(record)
    klazz = Kquest::Routing::State
    klazz.singleton_class.alias_method :__landed_build, :build
    klazz.singleton_class.define_method(:build) do |*args, **kw, &block|
      record[:builds] += 1
      __landed_build(*args, **kw, &block)
    end
    yield
  ensure
    klazz.singleton_class.remove_method :build
    klazz.singleton_class.alias_method :build, :__landed_build
    klazz.singleton_class.remove_method :__landed_build
  end

  # A counting spy over `Inventory#initialize` — every construction counts,
  # however it is reached (`new` or `cached`'s lazy memo).
  def with_inventory_spy(record)
    klazz = Kquest::Routing::Inventory
    klazz.alias_method :__landed_initialize, :initialize
    klazz.define_method(:initialize) do |*args, **kw, &block|
      record[:constructions] += 1
      __landed_initialize(*args, **kw, &block)
    end
    yield
  ensure
    klazz.remove_method :initialize
    klazz.alias_method :initialize, :__landed_initialize
    klazz.remove_method :__landed_initialize
  end

  def test_one_console_get_builds_the_routing_state_exactly_once
    open_repair_session
    # the transcript reader's L15 cap row (the panel's transcript renders too)
    seed_listing_cap("briefing_transcript", 50)
    record = {builds: 0}
    status, _, body = with_state_build_spy(record) { console_get }
    assert_equal 200, status
    assert_equal 1, record[:builds],
                 "ONE State.build per GET — the panel's preview derives from the page's OWN " \
                 "build through the additive state: seam, never a second build"
    props = parse_json(body)["props"]
    refute_nil props["repair_preview"], "the open-session panel still renders"
    STATE_BUILDS << record[:builds]
  end

  def test_the_printed_table_serves_the_shared_cached_inventory
    # flush the per-process memo, then TWO GETs construct at most ONE Inventory
    Kquest::Routing::Inventory.instance_variable_set(:@cached, nil)
    record = {constructions: 0}
    status_a, _, body_a = with_inventory_spy(record) { console_get }
    status_b, _, body_b = with_inventory_spy(record) { console_get }
    assert_equal 200, status_a
    assert_equal 200, status_b
    assert_equal 1, record[:constructions],
                 "at most ONE Inventory per process across GETs — the cached instance serves both"
    table = parse_json(body_a)["props"]["routing_table"]
    assert_equal parse_json(body_b)["props"]["routing_table"], table
    # the cached instance renders BYTE-IDENTICAL to a fresh derivation
    assert_equal Kquest::Routing::Table.render(inventory: Kquest::Routing::Inventory.new), table
    TABLE_INVENTORIES << record[:constructions]
  end

  def test_the_props_key_set_is_the_landed_set
    status, _, body = console_get
    assert_equal 200, status
    assert_equal %w[alert_param briefing_url coverage current_user errors flash
                    ladder_passes lifecycle menus mutes notice oauth_providers proposals
                    quest reopen repair_preview routing_table session session_transcript
                    sidebar_quests snapshot stop_rules stream_url view_url],
                 parse_json(body)["props"].keys.sort,
                 "the Inertia props KEYS are byte-compatible (no key added, none dropped)"
  end
end
