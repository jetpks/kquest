# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# θ IS READ AT EVERY BOUNDARY (I47 `theta-replaces-mode`; BRIEF §6 L5, §6 L3,
# §6 L6, §4.1/§4.2; AC4/AC5/AC6). The REAL `PhaseRunner` — `mark_phase!` then
# `evaluate_boundary` — over the live seeded `phase_transitions`, never a
# re-implementation:
#
#   * the entry kind is the BAND the resolved quest θ selects, for every θ;
#   * `decompose` loops while an active chapter is unbuilt at EVERY θ (the
#     base's mode-guarded loop is why both live library quests left 11 of 16
#     chapters dark — the failure this iteration fixes);
#   * a mid-quest θ CHANGE re-routes at the next drained boundary (the band
#     whose queue owes work, exit `theta-band-handoff`);
#   * `stop = churn` PROMOTES to the map band (`map-promote`) while the map is
#     non-empty, and an empty map is churn's honest terminus;
#   * `stop = scope-complete` with the band drained reaches `synthesis`;
#   * `quest-done` is reachable only through a clean verification — the budget
#     crossing's own proof is test/orchestrator/budget_terminus_test.rb.
class ThetaBoundaryTest < Minitest::Test
  BANDS = {"balanced" => "settle", "depth" => "corroborate", "breadth" => "explore"}.freeze

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @seq = 0
    fresh_runner
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def read_config = @runner.send(:read_config, quest_row)

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
  end


  # THE ENTRY EDGE AT ITS OWN SEAM (I51 `briefing-pen`, fence extension F-4).
  # These rigs prove the `briefing-init → band` transition ROW, and since I51
  # the RELEASE belongs to Finalize: `run_next` returns `:awaiting_briefing`
  # until a briefing is accepted (AC4.3). A finalized quest always owns a phase
  # (`open_session!` mints the binding decompose r1; `sessions.phase_id` is NOT
  # NULL with `fk_sessions_phase` and no production path deletes a phase), so the
  # `phase.nil?` branch is unreachable THROUGH `run_next` — the row is therefore
  # evaluated through the SAME reader `run_next` calls (`evaluate_transition`,
  # never a copy of the rule), and the release path is proved in
  # `briefing_purpose_test.rb` and `finalize_terminus_test.rb`.
  def enter_from_briefing_init
    @runner.send(:evaluate_transition, quest: quest_row, phase: nil,
                                       event: "phase_complete", from_phase: "briefing-init")
  end

  def dial(theta:, stop: "scope-complete")
    conn[:quests].where(id: @quest_id).update(theta: theta, stop: stop)
    fresh_runner
  end

  # The operator's own write path: a phase row and its boundary. `mark_phase!`
  # moves the planted row to `complete`; `evaluate_boundary` reads the dial.
  def complete_round(kind, round_no: 1, at: Time.now - 300)
    id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                              round_no: round_no, attempt_no: 1, state: "running",
                              started_at: at, created_at: at)
    @runner.send(:mark_phase!, conn[:phases].where(id: id).first, state: "complete")
    id
  end

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase, config: read_config, event: event)
  end

  def latest_kind = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at), Sequel.desc(:id)).first[:kind]

  # FK-safe reset (frontier_entries and chapter_builds reference phases).
  def reset!
    conn[:chapter_builds].where(quest_id: @quest_id).delete
    conn[:frontier_entries].where(quest_id: @quest_id).delete
    conn[:chapter_claims].where(quest_id: @quest_id).delete
    conn[:chapters].where(quest_id: @quest_id).delete
    conn[:claims].where(quest_id: @quest_id).delete
    conn[:phases].where(quest_id: @quest_id).delete
  end

  # An open claim under an active chapter: the settle band owes it (the ONE
  # reader's claims side), with no filed question on the map.
  def open_claim_under_chapter
    cid = chapter(position: 1)
    claim_id = claim(text: "an open claim under the chapter")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: cid,
                                 claim_id: claim_id, role: "supporting")
    claim_id
  end

  def transition_of(phase_id, event: "phase_complete")
    dry = Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
                                           .preview_boundary(quest_id: @quest_id, event: event)
    dry && dry[:transition]
  end

  def exit_of(ordinal)
    conn[:phase_transitions].where(ordinal: ordinal).first[:phase_kind_exit]
  end

  def chapter(position: 1, title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def claim(text: "a claim")
    seq = (@seq += 1)
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq, text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first[:id]
  end

  def plant_need(spawner:, beside: true, opened_at: nil)
    claim_id = claim
    # The discriminator is the id's TAIL, not its prefix: a uuidv7's leading hex
    # is the mint's unix millisecond (I52 migration 39), so a prefix is not
    # unique under same-millisecond minting — `uq_frontier_need (quest_id, need)`
    # would refuse two questions planted together.
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: claim_id, need: "a question ##{claim_id[-8..]}",
           uncertainty: 3, relevance: 3, state: "open", spawned_by_phase_id: spawner,
           chapter_id: beside ? chapter : nil, chapter_set_by: beside ? "operator" : nil}
    row[:opened_at] = opened_at if opened_at
    id = conn[:frontier_entries].insert(row)
    conn[:frontier_entries].where(id: id).first
  end

  def declare(chapter_id, phase_id:)
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 phase_id: phase_id, note: "worked it")
  end

  # ── the entry kind is the band's ──────────────────────────────────────

  def test_every_theta_enters_its_bands_kind_and_exactly_one_row_fires
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "agenda bytes", role: "agenda", title: "the agenda")
    BANDS.each do |theta, kind|
      conn[:phases].where(quest_id: @quest_id).delete
      dial(theta: theta)

      dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase), "#{theta}: the band's kind"
      assert_equal "autonomy-handoff", exit_of(dry.fetch(:transition).fetch(:ordinal))

      assert_equal :entered, enter_from_briefing_init, theta
      assert_equal kind, latest_kind
      assert_equal 1, conn[:phases].where(quest_id: @quest_id).count, "#{theta}: exactly one entry row fired"
    end
  end

  # ── the build's loop is θ-free ────────────────────────────────────────

  def test_decompose_loops_on_an_unbuilt_chapter_at_every_theta
    BANDS.each_key do |theta|
      reset!
      dial(theta: theta)
      chapter(position: 1)
      phase_id = complete_round("decompose")

      assert_equal :entered, boundary(phase_id), "#{theta}: the build loops"
      assert_equal "decompose", latest_kind
      assert_equal 2, conn[:phases].where(quest_id: @quest_id, kind: "decompose").count
    end
  end

  # I57: the hand-off carries `v_<band>_queue > 0` — with an owed band the
  # hand-off fires once the build holds; with nothing owed the boundary
  # reaches the decompose terminus instead (the same terminus the base
  # reached one empty band round later, one boundary sooner).
  def test_the_build_hands_off_once_the_chapter_is_built_at_every_theta
    BANDS.each do |theta, kind|
      # the anchored owed need leaves evidence rows the next iteration's
      # reset! must not trip over — clear the graph first (FK-safe order)
      conn[:frontier_entries].where(quest_id: @quest_id).delete
      conn[:evidence_edges].where(quest_id: @quest_id).delete
      conn[:evidence].where(quest_id: @quest_id).delete
      conn[:quest_sources].where(quest_id: @quest_id).delete
      conn[:sources].where(user_id: @user_id).delete
      reset!
      conn[:chapter_builds].where(quest_id: @quest_id).delete
      dial(theta: theta)
      cid = chapter(position: 1)
      phase_id = complete_round("decompose")
      declare(cid, phase_id: phase_id)

      # nothing owed → the scope-complete terminus, never an empty band round
      dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
      assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase),
                   "#{theta}: nothing owed, the build done → the report"
      assert_equal "queue-drained-exit",
                   conn[:phase_transitions].where(ordinal: dry.fetch(:transition).fetch(:ordinal))
                                           .get(:phase_kind_exit), "#{theta}: the terminus row"

      # an owed band → θ's hand-off fires
      file_owed_need(phase_id: phase_id, chapter_id: cid)
      dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
      assert_equal kind, dry.fetch(:transition).fetch(:to_phase), "#{theta}: the band's kind"
      assert_equal "autonomy-handoff",
                   conn[:phase_transitions].where(ordinal: dry.fetch(:transition).fetch(:ordinal))
                                           .get(:phase_kind_exit), "#{theta}: the hand-off row"
      assert_equal :entered, boundary(phase_id), theta
      assert_equal kind, latest_kind, "#{theta}: the band's kind, never a loop"
    end
  end

  # I57: an owed question whose claim reads zeros-clean at a DECOMPOSE
  # boundary — anchored and typed-terminal (the walkers' §S3.1 constraint).
  def file_owed_need(phase_id:, chapter_id:)
    cid = claim
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: cid,
           need: "an owed question ##{cid[-8..]}", uncertainty: 3, relevance: 3,
           state: "open", spawned_by_phase_id: phase_id,
           chapter_id: chapter_id, chapter_set_by: "operator"}
    conn[:frontier_entries].insert(row)
    snapshot = "an owed need's anchored source".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source[:id], reading: "a reading",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: cid, position: 1)
    conn[:claims].where(id: cid).update(terminal_type: "primary-empirical",
                                        terminal_basis: "fixture")
    cid
  end

  # ── a mid-quest θ change re-routes at a drained boundary ──────────────

  def test_a_theta_change_takes_effect_at_the_next_drained_boundary
    # an open claim under an active chapter: the SETTLE band owes it, while the
    # breadth band's own queue (posed-but-untouched filed questions) is empty
    open_claim_under_chapter
    dial(theta: "breadth")
    phase_id = complete_round("explore", at: Time.now - 120)
    assert_equal 0, guard_value("v_explore_queue"), "the running band owes nothing"
    assert_operator guard_value("v_settle_queue"), :>, 0, "the settle band does"

    drained = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
    assert_equal "synthesis", drained.fetch(:transition).fetch(:to_phase),
                 "breadth + drained + scope-complete → the report"
    assert_equal "queue-drained-exit", exit_of(drained.fetch(:transition).fetch(:ordinal))

    # the operator turns the dial mid-quest; the very next boundary re-reads it
    conn[:quests].where(id: @quest_id).update(theta: "balanced")
    fresh_runner
    rerouted = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
    assert_equal "settle", rerouted.fetch(:transition).fetch(:to_phase),
                 "the CURRENT θ is read at this boundary — the band re-routes"
    assert_equal "theta-band-handoff", exit_of(rerouted.fetch(:transition).fetch(:ordinal))

    assert_equal :entered, boundary(phase_id)
    assert_equal "settle", latest_kind
  end

  def guard_value(name)
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row, phase: nil,
                                          config: read_config, session_id: nil, watcher: nil).value(name)
  end

  # ── the terminus axis ─────────────────────────────────────────────────

  def test_churn_promotes_to_the_map_band_and_scope_complete_reaches_synthesis
    spawner = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                   round_no: 1, state: "complete", started_at: Time.now - 600,
                                   ended_at: Time.now - 540, created_at: Time.now - 600)
    plant_need(spawner: spawner, beside: false, opened_at: Time.now - 5) # the map
    phase_id = complete_round("settle", at: Time.now - 120)

    dial(theta: "balanced", stop: "churn")
    churn = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
    assert_equal "survey", churn.fetch(:transition).fetch(:to_phase), "churn promotes from the map"
    assert_equal "map-promote", exit_of(churn.fetch(:transition).fetch(:ordinal))
    assert_equal :entered, boundary(phase_id)
    assert_equal "survey", latest_kind

    # the map is turned → the promoted band's drained row is churn's honest end
    conn[:frontier_entries].where(quest_id: @quest_id).delete # the map is turned
    conn[:phases].where(quest_id: @quest_id).delete
    conn[:claims].where(quest_id: @quest_id).delete
    survey_id = complete_round("survey", at: Time.now - 60)
    empty = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
    assert_equal "synthesis", empty.fetch(:transition).fetch(:to_phase), "an empty map is churn's terminus"
    assert_equal :entered, boundary(survey_id)
    assert_equal "synthesis", latest_kind
  end

  def test_scope_complete_with_the_band_drained_reaches_synthesis
    BANDS.each do |theta, kind|
      conn[:phases].where(quest_id: @quest_id).delete
      dial(theta: theta, stop: "scope-complete")
      phase_id = complete_round(kind, at: Time.now - 60)

      dry = @runner.preview_boundary(quest_id: @quest_id, event: "phase_complete")
      assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase), "#{theta}: the work ends at the report"
      assert_equal "queue-drained-exit", exit_of(dry.fetch(:transition).fetch(:ordinal))
      assert_equal :entered, boundary(phase_id)
      assert_equal "synthesis", latest_kind
    end
  end

  # ── a re-open mints the band the CURRENT θ names ──────────────────────

  def test_a_reopen_mints_the_band_the_current_theta_names
    BANDS.each do |theta, kind|
      conn[:phases].where(quest_id: @quest_id).delete
      conn[:quests].where(id: @quest_id).update(theta: theta, state: "complete")
      user = conn[:users].where(id: @user_id).first
      minted = Kquest::Ui::OperatorWrite.reopen!(
        conn, user: {id: user[:id], username: user[:username]}, quest_id: @quest_id,
        kind: Kquest::Ui::OperatorWrite.reopen_kind_for(theta), note: "re-open at #{theta}"
      )
      assert_equal kind, minted[:kind], "#{theta}: the door mints the band's kind"
      assert_equal "active", conn[:quests].where(id: @quest_id).get(:state)
    end
  end

  # ── quest-done is reachable only through a clean verification ─────────

  def test_a_clean_verification_completes_the_quest
    dial(theta: "balanced")
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "verification",
                                    round_no: 1, attempt_no: 1, state: "complete",
                                    started_at: Time.now - 60, ended_at: Time.now - 30,
                                    created_at: Time.now - 60,
                                    result: Sequel.lit("?::jsonb", JSON.generate("verification" => {"clean" => true})))
    assert_equal :quest_done, boundary(phase_id), "the verification-terminal row is the one route"
    assert_equal "complete", quest_row[:state]
  end
end

Minitest.after_run { puts "THETA_BOUNDARY_OK" }
