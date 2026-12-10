# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/queries/chapter_coverage"

# I47 `theta-replaces-mode` re-earns I26's coverage gate (I01 DR-31) on the
# live seeded `phase_transitions`: THE BUILD'S LOOP IS θ-FREE. It REPEATS for
# EVERY θ while an ACTIVE chapter is unbuilt (none of the four signals —
# declaration, built-for claim, filed need open or closed, chapter_claims
# link — OR) or a staged source is unmined (DR-29's row, the structural
# backstop), and the θ hand-off is reached only when BOTH counters read zero
# (BRIEF §6 L3 — "the build loops until every chapter is worked" is not a
# θ-dependent law). The base's ruling (3) split — report and depth loop,
# breadth and library hand off "unchanged" at the budget — is exactly the
# mechanism that left the two live library quests with 11 of 16 chapters dark,
# and it is retired with the mode. Which repeat row a state reaches first is
# immaterial: both fire → decompose (counter-exit). The loop's backstops are
# the wildcards.
class CoverageGateTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy.fetch(:user_id)
    @quest_id = @tenancy.fetch(:quest_id)
    @stderr = StringIO.new
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
    @seq = 0
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def read_config = @runner.send(:read_config, quest_row)

  # The dial is written where the operator writes it (the quest row), and the
  # runner's live re-read sees it at the next boundary (BRIEF §6 L5).
  def dial(theta:, stop: "scope-complete")
    conn[:quests].where(id: @quest_id).update(theta: theta, stop: stop)
  end

  def chapter(position, title: "chapter #{position}", state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # An ANCHORED TERMINAL claim (a mined source's evidence edge + a typed terminal):
  # never bare, never unreferenced, never dual-arm — the three-zeros sweep stays
  # green on the boundary, so the hand-off (not the sweep) is what these tests read.
  def claim(text = "a fixture claim")
    seq = (@seq += 1)
    @anchor_source ||= OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                                        snapshot: "an anchored claim's source".ljust(256, "."))
    id = conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                              text: "#{text} ##{seq}", terminal_type: "primary-empirical",
                              terminal_basis: "fixture",
                              urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    # uq_evidence_quest_range refuses a duplicate (quest, source, range): the
    # seq-th claim anchors in its own 8-byte slot of the shared source
    offset = (seq - 1) * 8
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id, source_id: @anchor_source[:id],
                                         reading: "a reading", byte_start: offset, byte_end: offset + 8,
                                         snapshot_byte_count: 256)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: id, position: 1)
    id
  end

  # A completed decompose round — the boundary under test. Returns its id.
  def completed_decompose(round_no = 1)
    at = Time.now - 600 + round_no
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose", round_no: round_no,
                         state: "complete", started_at: at, ended_at: at + 30, created_at: at)
  end

  def complete_round(round_no)
    at = Time.now - 600 + round_no
    conn[:phases].where(quest_id: @quest_id, kind: "decompose", round_no: round_no)
                 .update(state: "complete", started_at: at, ended_at: at + 30)
    conn[:phases].where(quest_id: @quest_id, kind: "decompose", round_no: round_no).first[:id]
  end

  # The boundary of a completed round, exactly as the runner fires it.
  def boundary(phase_id, event: "phase_complete")
    @runner.evaluate_boundary(quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
                              config: read_config, event: event)
  end

  def matched(event: "phase_complete")
    @runner.preview_boundary(quest_id: @quest_id, event: event).fetch(:transition)
  end

  def latest_kind = conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at)).first[:kind]

  # The four signals, each alone (the ONE reader's vocabulary).
  def declare(chapter_id, phase_id:)
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 phase_id: phase_id, note: "worked it")
  end

  def built_for(chapter_id)
    id = claim("minted for the chapter")
    conn[:claims].where(id: id).update(built_for_chapter_id: chapter_id)
  end

  def file_need(chapter_id, phase_id:, state: "open")
    # the need text carries the claim's tail: uq_frontier_need (quest_id, need)
    # refuses two same-named questions (the uuidv7-tail discriminator)
    claim_id = claim("a filed need's claim")
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
           need: "a hinge question ##{claim_id[-8..]}",
           uncertainty: 3, relevance: 3, state: state, spawned_by_phase_id: phase_id,
           chapter_id: chapter_id, chapter_set_by: "model", chapter_reason: "hinge"}
    row.merge!(closed_at: Time.now, closure_type: "internal") if state == "closed"
    conn[:frontier_entries].insert(row)
  end

  def link(claim_id, chapter_id)
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 claim_id: claim_id, role: "supporting", set_by: "operator")
  end

  def stage_unmined_source
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "an unmined primer")
  end

  # ── the balanced band: repeat while unbuilt OR unmined, hand off when both are zero ──

  def test_a_report_quest_with_an_unbuilt_chapter_repeats_decompose_and_the_prompt_names_it
    dial(theta: "balanced")
    chapter(1, title: "the decay horizon")
    chapter(2, title: "the decay rate")
    chapter(3, title: "the worked one")
    declare(conn[:chapters].where(quest_id: @quest_id, position: 3).first[:id], phase_id: completed_decompose)

    assert_equal ["decompose", "counter-exit"], [matched.fetch(:to_phase), exit_label(matched)]
    # I66 continuous-acceptance §G6 re-aim: the decompose-region rows move +4
    assert_equal 52, matched.fetch(:ordinal), "the DR-31 coverage row fires (nothing unmined — DR-29's row is guard-false; I57 moved it below the hand-offs: nothing is owed)"

    verdict = boundary(complete_round(1))
    assert_equal :entered, verdict
    next_round = conn[:phases].where(quest_id: @quest_id, kind: "decompose", round_no: 2).first
    refute_nil next_round, "the build REPEATS — round 2 minted pending"
    assert_equal "pending", next_round[:state]

    text = instructions(next_round[:id])
    assert_includes text, 'UNBUILT CHAPTERS (2): 1 "the decay horizon", 2 "the decay rate"',
                    "the next round's prompt names the questions that have not been worked — the ONE reader's list"
    refute_includes text.lines.map(&:chomp).find { |l| l.start_with?("UNBUILT CHAPTERS") }, "the worked one",
                    "a built chapter is not listed as unbuilt (the CHAPTERS block still names it, as ever)"
  end

  def exit_label(transition) = conn[:phase_transitions].where(ordinal: transition.fetch(:ordinal)).first[:phase_kind_exit]

  def seed_prompt_rows
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
    OrchestratorFixtures.seed_preamble(conn)
  end

  def instructions(phase_id)
    seed_prompt_rows
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {}, stop_rules: []}
    ).assemble_context(0).fetch(:instructions)
  end

  # Each of the four signals ALONE makes the chapter built — with an owed
  # question (I57: the hand-off carries `v_settle_queue > 0`, so the plant
  # files one beside a SECOND chapter, keeping the signal under test the only
  # thing that builds chapter 1), the hand-off fires. The filed_open_need
  # signal already plants its own owed question.
  { "a_chapter_builds_declaration" => :declare, "a_built_for_claim" => :built_for,
    "a_filed_open_need" => :open_need, "a_filed_closed_need" => :closed_need,
    "a_chapter_claims_link" => :link }.each do |signal, kind|
    define_method("test_a_report_quest_whose_only_chapter_is_built_by_#{signal}_hands_off_to_settle") do
      dial(theta: "balanced")
      cid = chapter(1)
      phase_id = completed_decompose
      case kind
      when :declare then declare(cid, phase_id: phase_id)
      when :built_for then built_for(cid)
      when :open_need then file_need(cid, phase_id: phase_id)
      when :closed_need then file_need(cid, phase_id: phase_id, state: "closed")
      when :link then link(claim("linked only"), cid)
      end
      file_need(chapter(2), phase_id: phase_id) unless kind == :open_need # the owed plant (I57)
      # I66 continuous-acceptance (R0): a CLOSED need is a DRAFTABLE section —
      # the loop yields at the band boundary BEFORE the hand-off. The signal
      # under test is the chapter-build predicate, so the section is drafted:
      # nothing draftable and the hand-off fires for every signal alike.
      if kind == :closed_need
        closed = conn[:frontier_entries].where(quest_id: @quest_id, state: "closed").first
        conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                     section_question_id: closed[:id],
                                     deliverable: "the drafted prose of the section.", revision: 1)
      end

      assert_equal 0, Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: @quest_id), "#{signal} alone"
      assert_equal ["settle", "autonomy-handoff"], [matched.fetch(:to_phase), exit_label(matched)], signal
      assert_equal 45, matched.fetch(:ordinal), "θ's re-guarded hand-off row (I57: it carries `v_settle_queue > 0`; I66 §G6: 40 → 45)"

      assert_equal :entered, boundary(phase_id)
      assert_equal "settle", latest_kind, "#{signal}: one built chapter, nothing unmined → settle"
      assert_equal 1, conn[:phases].where(quest_id: @quest_id, kind: "decompose").count, "no repeat"
    end
  end

  def test_a_built_report_quest_with_an_unmined_source_still_repeats_on_dr_29_s_row
    dial(theta: "balanced")
    chapter(1)
    source = stage_unmined_source
    phase_id = completed_decompose
    declare(conn[:chapters].where(quest_id: @quest_id, position: 1).first[:id], phase_id: phase_id)

    assert_equal ["decompose", "counter-exit"], [matched.fetch(:to_phase), exit_label(matched)]
    assert_equal 51, matched.fetch(:ordinal), "DR-29's unmined row STILL fires — the structural backstop stays (I57: below the hand-offs, and nothing is owed; I66 §G6: 47 → 51)"

    conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id, source_id: source[:id], reading: "a reading",
                           byte_start: 0, byte_end: 8, snapshot_byte_count: "an unmined primer".bytesize)
    file_need(chapter(2), phase_id: phase_id) # an owed plant — the hand-off needs a band that owes (I57)
    assert_equal "settle", matched.fetch(:to_phase), "mined AND built AND owed → the hand-off"
    assert_equal 45, matched.fetch(:ordinal) # I66 §G6 re-aim: 40 → 45
  end

  def test_the_repeat_is_repeat_while_unbuilt_or_unmined_and_the_row_order_is_immaterial
    dial(theta: "balanced")
    chapter(1)
    source = stage_unmined_source
    phase_id = completed_decompose

    both = matched                                   # unbuilt + unmined → DR-29's row first
    assert_equal [51, "decompose", "counter-exit"], [both[:ordinal], both[:to_phase], exit_label(both)] # I66 §G6: 47 → 51

    declare(conn[:chapters].where(quest_id: @quest_id, position: 1).first[:id], phase_id: phase_id)
    unmined_only = matched                           # built + unmined → still DR-29's row
    assert_equal [51, "decompose", "counter-exit"], [unmined_only[:ordinal], unmined_only[:to_phase], exit_label(unmined_only)] # I66 §G6: 47 → 51

    conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id, source_id: source[:id], reading: "a reading",
                           byte_start: 0, byte_end: 8, snapshot_byte_count: "an unmined primer".bytesize)
    conn[:chapters].where(quest_id: @quest_id).update(state: "retired")
    chapter(2)                                       # unbuilt + mined → the DR-31 row
    unbuilt_only = matched
    assert_equal [52, "decompose", "counter-exit"], [unbuilt_only[:ordinal], unbuilt_only[:to_phase], exit_label(unbuilt_only)] # I66 §G6: 48 → 52
    assert_equal [both[:to_phase], exit_label(both)], [unbuilt_only[:to_phase], exit_label(unbuilt_only)],
                 "whichever repeat row a state reaches first, the outcome is the same: → decompose, counter-exit"

    declare(conn[:chapters].where(quest_id: @quest_id, position: 2).first[:id], phase_id: phase_id)
    file_need(chapter(3), phase_id: phase_id) # an owed plant — the hand-off needs a band that owes (I57)
    drained = matched                                # built + mined + owed → the hand-off
    assert_equal [45, "settle", "autonomy-handoff"], [drained[:ordinal], drained[:to_phase], exit_label(drained)] # I66 §G6: 40 → 45
  end

  # ── the depth band: the SAME loop, then its own hand-off ──────────────

  def test_a_depth_quest_with_an_unbuilt_chapter_repeats_decompose_and_hands_off_to_corroborate_when_built
    dial(theta: "depth")
    cid = chapter(1)
    phase_id = completed_decompose

    assert_equal ["decompose", "counter-exit"], [matched.fetch(:to_phase), exit_label(matched)]
    assert_equal 52, matched.fetch(:ordinal), "the ONE coverage row — the base's depth twin merged into it (I57: below the hand-offs, nothing owed; I66 §G6: 48 → 52)"
    assert_equal :entered, boundary(phase_id)
    assert_equal "decompose", latest_kind, "the build REPEATS at depth"

    declare(cid, phase_id: phase_id)
    stage_unmined_source # the loop is θ-free: an unmined source repeats the build at EVERY θ
    assert_equal ["decompose", "counter-exit"], [matched.fetch(:to_phase), exit_label(matched)]
    assert_equal 51, matched.fetch(:ordinal), "DR-29's unmined row — no θ exemption (I57; I66 §G6: 47 → 51)"

    conn[:quest_sources].where(quest_id: @quest_id).delete
    file_need(chapter(2), phase_id: phase_id) # an owed plant — the hand-off needs a band that owes (I57)
    assert_equal ["corroborate", "autonomy-handoff"], [matched.fetch(:to_phase), exit_label(matched)]
    assert_equal 46, matched.fetch(:ordinal), "the depth band's re-guarded hand-off (I57; I66 §G6: 41 → 46)"
  end

  # ── the breadth band: the loop applies HERE TOO (the failure this fixes) ──

  # I57: with an owed band the hand-off fires once the build holds; the loop
  # part runs with nothing owed (the loop rows are the LAST resort now).
  # I66 continuous-acceptance §G6 re-aim: the hand-off ordinals 42/41 → 47/46
  [["breadth", "explore", 47], ["depth", "corroborate", 46]].each do |theta, kind, ordinal|
    define_method("test_a_#{theta}_quest_with_an_unbuilt_chapter_loops_the_build_then_hands_off_to_#{kind}") do
      dial(theta: theta)
      cid = chapter(1)
      phase_id = completed_decompose

      assert_equal 1, Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: @quest_id)
      assert_equal ["decompose", "counter-exit"], [matched.fetch(:to_phase), exit_label(matched)],
                   "#{theta}: an unbuilt chapter loops the build"
      assert_equal :entered, boundary(phase_id)
      assert_equal "decompose", latest_kind

      declare(cid, phase_id: phase_id)
      file_need(chapter(2), phase_id: phase_id) # an owed plant (I57: the hand-off carries the conjunct)
      assert_equal [kind, "autonomy-handoff"], [matched.fetch(:to_phase), exit_label(matched)], theta
      assert_equal ordinal, matched.fetch(:ordinal), "#{theta}: its band's re-guarded hand-off row, once the build holds"
    end
  end

  # ── the edges the predicate declares ───────────────────────────────────

  def test_a_retired_or_further_work_chapter_with_nothing_does_not_repeat_the_build
    dial(theta: "balanced")
    chapter(1, state: "retired")
    chapter(2, state: "further_work")
    phase_id = completed_decompose

    # I57: nothing owed and nothing active to build → the decompose terminus,
    # never a repeat and never an empty band round
    assert_equal ["synthesis", "queue-drained-exit"], [matched.fetch(:to_phase), exit_label(matched)]
    assert_equal 54, matched.fetch(:ordinal), "the decompose scope-complete terminus (I66 §G6: 50 → 54)"
    assert_equal :entered, boundary(phase_id)
    assert_equal "synthesis", latest_kind
  end

  def test_a_quest_with_no_chapters_reads_zero_and_reaches_the_scope_complete_terminus
    dial(theta: "balanced")
    phase_id = completed_decompose

    assert_equal 0, Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: @quest_id),
                 "no skeleton → nothing unbuilt (the pre-backfill shape)"
    # I57: nothing owed, nothing to build → the terminus, never an empty band
    assert_equal "synthesis", matched.fetch(:to_phase)
    assert_equal "queue-drained-exit", exit_label(matched)
    assert_equal :entered, boundary(phase_id)
  end

  def test_the_phase_cap_backstop_still_routes_an_unbuilt_build_to_synthesis
    dial(theta: "balanced")
    chapter(1)
    conn[:quests].where(id: @quest_id)
                 .update(process_config: Sequel.lit("?::jsonb", JSON.generate("quest.max_phases" => 1)))
    phase_id = completed_decompose

    assert_equal "decompose", matched.fetch(:to_phase), "the coverage row loops the build"
    cap = matched(event: "phase_cap")
    assert_equal "synthesis", cap.fetch(:to_phase), "the wildcard backstop is unchanged — the loop is bounded"
    assert_equal :entered, boundary(phase_id, event: "phase_cap")
    assert_equal "synthesis", latest_kind
  end
end
