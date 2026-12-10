# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../../lib/kquest/tools/dispose"

# THE BUILD YIELDS TO THE OWED BANDS, AND A DRAINED BAND RETURNS TO THE BUILD
# (I57 `build-yields-to-owed`; Spec §S4, AC1/AC2/AC3). The REAL
# `PhaseRunner#evaluate_boundary` over the seeded 88-row table, with the full
# effects asserted end to end — the finding's shape first: on the base table a
# quest whose agent keeps staging sources ran six consecutive `decompose`
# rounds over 24 accepted, owed questions (the build's two loop rows sat above
# the θ hand-offs); here the same shape mints a SETTLE round, and a drained
# band with build work left returns to the build — a route, never a stop, and
# never synthesis over unbuilt or unmined work. The decompose termini close
# the fall-through in I56's form (staged-wait → queue-drained-exit →
# map-empty-exit), the shadowed block (ordinals 53–56) never fires, and no
# note ever carries PROCESS_BOUNDARY. The stop_dial_boundary_test chassis:
# the real PhaseRunner over a real SessionSupervisor, planted history with
# explicit timestamps. All keyless. `decompose` is NOT zeros-exempt, so every
# planted claim is anchored (an evidence edge) and never bare after its
# question closes (a typed terminal) — the same zeros constraint the walker
# plants under.
class BuildReturnTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    fresh_runner
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def teardown
    puts format("BUILD_RETURN[%s]: %.2f s", name, Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0)
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def fresh_runner
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
  end

  def quest_row = conn[:quests].where(id: @quest_id).first

  def read_config = @runner.send(:read_config, quest_row)

  def boundary(phase_id, event: "phase_complete")
    phase = conn[:phases].where(id: phase_id).first
    @runner.evaluate_boundary(quest: quest_row, phase: phase, config: read_config, event: event)
  end

  def preview(event: "phase_complete") = @runner.preview_boundary(quest_id: @quest_id, event: event)

  def dial(theta:, stop:)
    conn[:quests].where(id: @quest_id).update(theta: theta, stop: stop)
    fresh_runner
  end

  def plant(kind, at: Time.now - 600)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                         round_no: conn[:phases].where(quest_id: @quest_id, kind: kind).count + 1,
                         attempt_no: 1, state: "complete",
                         started_at: at, ended_at: at + 60, created_at: at)
  end

  def chapter(position: 1, state: "active", title: "the chapter")
    existing = conn[:chapters].where(quest_id: @quest_id, position: position).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
  end

  def declare_built(chapter_id, phase_id:)
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 phase_id: phase_id, note: "worked it")
  end

  def claim(text: "a posed question's claim")
    seq = conn[:claims].where(quest_id: @quest_id).max(:quest_seq).to_i + 1
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first[:id]
  end

  # A question whose claim is ANCHORED and TYPED-TERMINAL: `decompose` is not
  # zeros-exempt, so the planted claims must read zeros-clean at any decompose
  # boundary this file evaluates (the walker's §S3.1 constraint). Anchoring
  # clears `unreferenced` (evidence_count = 0); the typed terminal keeps
  # `bare` false after the question's entry closes.
  def planted_question(spawner:, beside:, state: "open", touched: false)
    cid = claim
    id = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: cid,
      need: "a posed question ##{cid[-8..]}", uncertainty: 3, relevance: 3,
      state: state, spawned_by_phase_id: spawner,
      chapter_id: beside ? chapter : nil, chapter_set_by: beside ? "operator" : nil,
      opened_at: Time.now - 5
    )
    snapshot = "build-return anchor bytes".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source.fetch(:id), reading: "the anchor",
                                         byte_start: 0, byte_end: 8,
                                         snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: cid, position: 1)
    conn[:claims].where(id: cid).update(terminal_type: "primary-empirical",
                                        terminal_basis: "probe")
    if touched
      # the untouched predicate names a LATER session's write tool: the session
      # hangs on a phase OTHER than the question's spawner (any other row),
      # stamped OLDER than the boundary so it never becomes the quest's latest
      # phase (preview_boundary reads the latest row's kind)
      touch_phase = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                         round_no: 99, attempt_no: 1, state: "complete",
                                         started_at: Time.now - 400, ended_at: Time.now - 390,
                                         created_at: Time.now - 400)
      session_id = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                          phase_id: touch_phase,
                                          mode: "autonomous", driver: "orchestrator",
                                          model: "m", started_at: Time.now - 1)
      conn[:tool_calls].insert(user_id: @user_id, quest_id: @quest_id, session_id: session_id,
                               seq: 1, tool: "claim_set",
                               args: Sequel.lit("?::jsonb", JSON.generate("node" =>
                                 "K#{conn[:claims].where(id: cid).get(:quest_seq)}")),
                               result: Sequel.lit("'{}'::jsonb"), ok: true,
                               created_at: Time.now - 1)
    end
    conn[:frontier_entries].where(id: id).first
  end

  def unmined_source
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "an unmined citable source's bytes")
  end

  def guard_value(name)
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row, phase: nil,
                                          config: read_config, session_id: nil,
                                          watcher: nil).value(name)
  end

  def stop_marker_of(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    text ? JSON.parse(text)["stop"] || {} : {}
  end

  def exit_label(dry)
    conn[:phase_transitions].where(ordinal: dry.fetch(:transition).fetch(:ordinal)).get(:phase_kind_exit)
  end

  def matched_ordinal(dry) = dry.fetch(:transition).fetch(:ordinal)

  def minted(kind) = conn[:phases].where(quest_id: @quest_id, kind: kind).count

  def lifecycle_notes
    conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(:occurred_at).select_map(:note)
  end

  def assembled_prompt_for(phase_id)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: read_config
    ).assemble_context(0).fetch(:instructions)
  end

  def dispose_tool
    session = {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
               phase_id: conn[:phases].where(quest_id: @quest_id)
                                    .order(Sequel.desc(:created_at)).first[:id],
               model: "test-model", driver: "operator"}
    Kquest::Tools.build("dispose", conn: conn, session: session, ledger: nil,
                                 config: Kquest::Tools::DEFAULT_CONFIG.dup)
  end

  # ── §S4.1 THE FINDING'S SHAPE: owed + unbuilt + unmined → the owed band ──

  def test_the_finding_shape_yields_to_the_owed_band_at_every_theta
    ["balanced", "depth", "breadth"].zip(%w[settle corroborate explore]).each do |theta, band|
      reset_graph!
      dial(theta: theta, stop: "churn")
      spawner = plant("decompose", at: Time.now - 300)
      3.times { planted_question(spawner: spawner, beside: true) } # settle = corroborate = explore = 3
      4.times { planted_question(spawner: spawner, beside: false) } # survey = 4 (unfiled, unowed)
      chapter(position: 2, title: "an unbuilt chapter") # chapter 1 is built by the filed needs
      unmined_source
      fresh_runner
      assert_equal 3, guard_value("v_settle_queue"), "#{theta}: the accepted questions are owed"
      assert_equal 3, guard_value("v_corroborate_queue"), "#{theta}: corroborate ⊇ settle"
      assert_equal 3, guard_value("v_explore_queue"), "#{theta}: the filed untouched questions"
      assert_equal 7, guard_value("v_survey_queue"), "#{theta}: the map reads filed ∧ unfiled open untouched — the finding's survey=28 over 24 filed"
      assert_equal 1, guard_value("v_unbuilt_chapters"), "#{theta}: the second chapter is unbuilt"
      assert_equal 1, guard_value("v_decompose_remaining"), "#{theta}: the staged source is unmined"

      dry = preview
      assert_equal band, dry.fetch(:transition).fetch(:to_phase),
                   "#{theta}: θ's own band is entered — never decompose"
      assert_equal "autonomy-handoff", exit_label(dry), "#{theta}: the hand-off's exit"
      assert_equal :green, dry.fetch(:verdict), "#{theta}: the preview's verdict"
      # I66 continuous-acceptance §G6 re-aim: the hand-off rows 40–42 → 45–47
      # (the decompose band-entry row joins at 44, R0)
      assert_operator matched_ordinal(dry), :<=, 47, "#{theta}: a re-guarded θ hand-off fired"

      assert_equal :entered, boundary(spawner)
      assert_equal 1, minted(band), "#{theta}: the band round is minted"
      assert_equal "pending", conn[:phases].where(quest_id: @quest_id, kind: band).get(:state)
      assert_empty stop_marker_of(spawner), "#{theta}: no quest.stop marker on the boundary row"
      assert_empty lifecycle_notes, "#{theta}: no quest_lifecycle_events row"
      refute_includes @stderr.string, "PROCESS_STOP", "#{theta}: no stderr stop line"
      assert_equal "active", quest_row[:state], "#{theta}: the quest stays active"
    end
  end

  # ── §S4.2 θ's own band empty, another owed — the θ-free rows ─────────

  def test_the_theta_free_owed_band_rows_fire_in_the_tables_band_order
    # θ=balanced, settle empty, the depth side owes a LINE → corroborate (49;
    # I66 continuous-acceptance §G6 re-aim: was 44 — the five band-entry rows
    # joined and R7's deletion absorbed one)
    reset_graph!
    dial(theta: "balanced", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    chapter_id = chapter
    declare_built(chapter_id, phase_id: spawner)
    plant_owed_line(chapter_id, spawner)
    fresh_runner
    assert_equal 0, guard_value("v_settle_queue"), "the settled claims are closed by derivation"
    assert_operator guard_value("v_corroborate_queue"), :>, 0, "the line is owed"
    dry = preview
    assert_equal "corroborate", dry.fetch(:transition).fetch(:to_phase)
    assert_equal 49, matched_ordinal(dry), "the θ-free corroborate row (I66 §G6: 44 → 49)"
    assert_equal :entered, boundary(spawner)
    assert_empty stop_marker_of(spawner), "every route is silent"

    # a filed untouched question at balanced: settle AND explore both owe
    # (explore ⊆ settle's needs — the readers' predicates), so θ's OWN
    # hand-off (40) fires settle first. MEASURED FINDING (the code's reading
    # wins over the plan's): the θ-free explore row (45) is unreachable by
    # the readers' arithmetic — `v_explore_queue > 0` requires an open
    # untouched FILED question, which the settle queue's needs side counts,
    # so `settle = 0 ∧ explore > 0` never holds and rows 43/44 always precede
    # a true 45. The row stays landed (§S1.3's frozen design — the band order
    # "changes which band is visited first, never the terminus": when explore
    # is owed, settle is owed too, and settle is entered first); the breadth
    # route into explore below proves the band the plan named.
    reset_graph!
    dial(theta: "balanced", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    chapter_id = chapter
    declare_built(chapter_id, phase_id: spawner)
    planted_question(spawner: spawner, beside: true)
    fresh_runner
    assert_equal 1, guard_value("v_settle_queue"), "the filed untouched question owes settle"
    assert_equal 1, guard_value("v_explore_queue"), "and explore — explore ⊆ settle's needs"
    dry = preview
    assert_equal "settle", dry.fetch(:transition).fetch(:to_phase)
    assert_equal 45, matched_ordinal(dry), "θ=balanced: the owed settle side is entered via the hand-off (I66 §G6: 40 → 45)"
    assert_equal :entered, boundary(spawner)

    # θ=breadth with a filed untouched question: breadth's OWN hand-off (47;
    # I66 §G6: was 42) fires explore — the band the filed-untouched work names
    reset_graph!
    dial(theta: "breadth", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    chapter_id = chapter
    declare_built(chapter_id, phase_id: spawner)
    planted_question(spawner: spawner, beside: true)
    fresh_runner
    assert_equal 1, guard_value("v_explore_queue")
    dry = preview
    assert_equal "explore", dry.fetch(:transition).fetch(:to_phase)
    assert_equal 47, matched_ordinal(dry), "θ=breadth: the filed untouched work enters the breadth band (I66 §G6: 42 → 47)"
    assert_equal :entered, boundary(spawner)

    # the nothing-owed twin (a fresh plant with the question closed):
    # nothing owed, the build done, nothing staged → the scope-complete
    # terminus (50) — the same terminus the base reached one empty band round
    # later, one boundary sooner
    reset_graph!
    dial(theta: "breadth", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    chapter_id = chapter
    declare_built(chapter_id, phase_id: spawner)
    q = planted_question(spawner: spawner, beside: true)
    conn[:frontier_entries].where(id: q[:id]).update(
      state: "closed", closed_at: Time.now, closure_type: "fetch"
    )
    # I66 continuous-acceptance (R0): the closed question is a DRAFTABLE
    # section — the loop yields BEFORE the terminus. The twin's law (the
    # terminus one boundary sooner) reads AFTER the loop's work: the draft
    # row exists, so nothing is draftable and the terminus fires.
    conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                 section_question_id: q[:id],
                                 deliverable: "the drafted prose of the section.", revision: 1)
    fresh_runner
    assert_equal 0, guard_value("v_explore_queue"), "the closed question owes nothing"
    dry = preview
    assert_equal "synthesis", dry.fetch(:transition).fetch(:to_phase),
                 "nothing owed → the terminus, never an empty band round"
    assert_equal 54, matched_ordinal(dry), "the decompose queue-drained terminus (I66 §G6: 50 → 54)"
    assert_equal :entered, boundary(spawner)

    # θ=depth with only filed untouched questions: θ hand-off 41 fires FIRST
    reset_graph!
    dial(theta: "depth", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    chapter_id = chapter
    declare_built(chapter_id, phase_id: spawner)
    planted_question(spawner: spawner, beside: true)
    fresh_runner
    assert_equal 1, guard_value("v_settle_queue")
    assert_equal 1, guard_value("v_corroborate_queue"), "corroborate ⊇ settle — θ's own band owes"
    dry = preview
    assert_equal "corroborate", dry.fetch(:transition).fetch(:to_phase)
    assert_equal 46, matched_ordinal(dry), "θ's hand-off fires before the θ-free rows (I66 §G6: 41 → 46)"
    assert_equal :entered, boundary(spawner)

    # θ=breadth with only a filed WORKED question: explore = 0, settle > 0 → settle (48; I66 §G6: 43 → 48)
    reset_graph!
    dial(theta: "breadth", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    chapter_id = chapter
    declare_built(chapter_id, phase_id: spawner)
    planted_question(spawner: spawner, beside: true, touched: true)
    fresh_runner
    assert_equal 1, guard_value("v_settle_queue"), "the worked question still owes settle"
    assert_equal 0, guard_value("v_explore_queue"), "a worked question is off the breadth queue"
    dry = preview
    assert_equal "settle", dry.fetch(:transition).fetch(:to_phase)
    assert_equal 48, matched_ordinal(dry), "the θ-free settle row — breadth's hand-off is empty (I66 §G6: 43 → 48)"
    assert_equal :entered, boundary(spawner)
    assert_empty stop_marker_of(spawner)
  end

  # ── §S4.3 A DRAINED BAND RETURNS TO THE BUILD — for either stop ──────

  def test_a_drained_band_returns_to_the_build_for_either_stop_and_never_to_synthesis
    BANDS.each do |band|
      %w[scope-complete churn].each do |stop|
        ["unbuilt", "unmined"].each do |build_kind|
          reset_graph!
          dial(theta: "balanced", stop: stop)
          band_id = plant(band, at: Time.now - 100)
          if build_kind == "unbuilt"
            chapter(position: 1, title: "an unbuilt chapter") # no signal, nothing owed
          else
            declare_built(chapter(position: 1, title: "a built chapter"), phase_id: band_id)
            unmined_source
          end
          fresh_runner
          assert_equal 0, guard_value(BAND_QUEUES.fetch(band)), "#{band} drained (#{stop}/#{build_kind})"
          assert_equal build_kind == "unbuilt" ? 1 : 0, guard_value("v_unbuilt_chapters")
          assert_equal build_kind == "unmined" ? 1 : 0, guard_value("v_decompose_remaining")

          dry = preview
          assert_equal "decompose", dry.fetch(:transition).fetch(:to_phase),
                       "#{band} (#{stop}/#{build_kind}): the build-return"
          assert_equal "counter-exit", exit_label(dry)
          assert_equal :green, dry.fetch(:verdict)
          assert_equal :entered, boundary(band_id)
          assert_equal 1, minted("decompose"), "#{band}: the build round is minted"
          assert_equal "pending", conn[:phases].where(quest_id: @quest_id, kind: "decompose").get(:state)
          assert_empty stop_marker_of(band_id), "#{band}: no marker — a route, not a stop"
          assert_empty lifecycle_notes, "#{band}: no lifecycle row"
          refute_includes @stderr.string, "PROCESS_STOP", "#{band}: no stderr stop line"
          assert_equal "active", quest_row[:state]
          phases_after = conn[:phases].where(quest_id: @quest_id).order(:id).map { |p| [p[:kind], p[:state]] }
          assert_equal [[band, "complete"], ["decompose", "pending"]], phases_after,
                       "#{band}: exactly one new phases row, the decompose round — nothing else"
          refute stop_marker_of(band_id).key?("stop"), "#{band}: no result->'stop'"
          refute_includes @stderr.string, "remediate", "#{band}: no remediate anywhere"
        end
      end
    end
  end

  # §S4.3's control: the same drained bands with the build DONE route exactly
  # as I56 froze — in the same file so the contrast is one diff.
  def test_the_control_drained_bands_with_the_build_done_route_as_i56_froze
    # scope-complete, nothing owed, build done → queue-drained-exit
    reset_graph!
    dial(theta: "balanced", stop: "scope-complete")
    band_id = plant("settle", at: Time.now - 100)
    declare_built(chapter(position: 1), phase_id: band_id)
    fresh_runner
    dry = preview
    assert_equal ["synthesis", "queue-drained-exit"], [dry.fetch(:transition).fetch(:to_phase), exit_label(dry)]
    assert_equal :entered, boundary(band_id)
    assert_empty stop_marker_of(band_id), "the drained route is a route, NOT a stop — no marker"

    # churn, the map empty → map-empty-exit with the blind-spot marker
    reset_graph!
    dial(theta: "balanced", stop: "churn")
    band_id = plant("settle", at: Time.now - 100)
    declare_built(chapter(position: 1), phase_id: band_id)
    fresh_runner
    dry = preview
    assert_equal "map-empty-exit", exit_label(dry)
    assert_equal :entered, boundary(band_id)
    marker = stop_marker_of(band_id)
    assert_equal "map-empty-exit", marker["rule_id"]
    assert marker["reason"].start_with?("map empty, budget unspent")

    # churn, the map non-empty → the map-promote divert (I56's rule 3)
    reset_graph!
    dial(theta: "balanced", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    band_id = plant("settle", at: Time.now - 100)
    declare_built(chapter(position: 1), phase_id: band_id)
    planted_question(spawner: spawner, beside: false) # one unfiled open question
    fresh_runner
    dry = preview
    assert_equal ["survey", "map-promote"], [dry.fetch(:transition).fetch(:to_phase), exit_label(dry)],
                 "the divert precedes the build-return and the termini"
    assert_equal :entered, boundary(band_id)
    assert_empty stop_marker_of(band_id)

    # staged rows block the terminus, never the build-return (I56's D1, kept)
    reset_graph!
    dial(theta: "balanced", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    band_id = plant("settle", at: Time.now - 100)
    declare_built(chapter(position: 1), phase_id: band_id)
    staged_q = planted_question(spawner: spawner, beside: false)
    conn[:frontier_entries].where(id: staged_q[:id]).update(state: "proposed")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 2,
                           title: "a staged chapter", state: "proposed", source: "test")
    fresh_runner
    dry = preview
    assert_equal ["paused", "staged-wait"], [dry.fetch(:transition).fetch(:to_phase), exit_label(dry)]
    assert_equal :paused, boundary(band_id)
    assert_equal "paused", quest_row[:state]
  end

  # ── §S4.5 THE DECOMPOSE TERMINI, with the full effects ───────────────

  def test_the_decompose_termini_close_the_fall_through_with_the_full_effects
    # the staged-wait at the decompose boundary: the ledgered pause, the note
    # byte-equal, the marker — and it frees on a real dispose reject
    reset_graph!
    dial(theta: "balanced", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    declare_built(chapter(position: 1), phase_id: spawner)
    staged_q = planted_question(spawner: spawner, beside: false)
    conn[:frontier_entries].where(id: staged_q[:id]).update(state: "proposed")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 2,
                           title: "a staged chapter", state: "proposed", source: "test")
    fresh_runner
    counts = Kquest::Queries::StagedProposals.new(conn: conn).counts(quest_id: @quest_id)
    assert_equal({chapters: 1, questions: 1}, counts)
    dry = preview
    assert_equal "paused", dry.fetch(:transition).fetch(:to_phase)
    assert_equal "staged-wait", exit_label(dry)
    rendered = format(Kquest::Orchestrator::PhaseRunner::STAGED_WAIT_REASON, **counts)
    assert_equal :paused, boundary(spawner)
    note = lifecycle_notes.last
    assert_equal "PROCESS_STOP: staged-wait at phase #{conn[:phases].where(id: spawner).get(:round_no)} (decompose) — #{rendered} — route: staged-wait",
                 note, "the ledgered pause's note is the frozen reason with the counts, at (decompose)"
    assert_equal "staged-wait", stop_marker_of(spawner)["rule_id"]

    # the operator REJECTS both staged rows through the real dispose...
    staged = conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").all
    assert_equal 1, staged.size
    dispose_chapter_position = conn[:chapters].where(quest_id: @quest_id, state: "proposed").get(:position)
    tool = dispose_tool
    out = Sync { tool.execute(question: "Q#{Kquest::Queries::QuestionTree.new(conn: conn).position(entry_id: staged.first[:id])[:question_seq]}",
                              disposition: "reject") }
    assert_includes out.to_s, "DELETED"
    Sync { tool.execute(position: dispose_chapter_position, disposition: "reject") }

    # ...and re-evaluating the SAME completed round routes to synthesis —
    # the drained route adds NO NEW marker (I56's durable-provenance law)
    conn[:quests].where(id: @quest_id).update(state: "active")
    fresh_runner
    dry = preview
    assert_equal "queue-drained-exit", exit_label(dry), "the rejected rows freed the terminus"
    assert_equal 54, matched_ordinal(dry) # I66 §G6 re-aim: 50 → 54
    assert_equal :entered, boundary(spawner)
    assert_equal 1, minted("synthesis")
    assert_equal "staged-wait", stop_marker_of(spawner)["rule_id"],
                 "no NEW marker — the staged-wait marker is durable provenance"

    # churn with the map empty → map-empty-exit, the note names v_frontier_open,
    # and the minted synthesis prompt carries the STOP MARKERS line
    reset_graph!
    dial(theta: "balanced", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    declare_built(chapter(position: 1), phase_id: spawner)
    planted_question(spawner: spawner, beside: false, touched: true) # worked-but-unclosed residue
    fresh_runner
    assert_equal 0, guard_value("v_survey_queue"), "the worked question is off the map"
    assert_equal 1, guard_value("v_frontier_open"), "the worked-but-unclosed residue is open"
    dry = preview
    assert_equal "map-empty-exit", exit_label(dry)
    assert_equal :entered, boundary(spawner)
    marker = stop_marker_of(spawner)
    assert_equal "map-empty-exit", marker["rule_id"]
    assert marker["reason"].start_with?("map empty, budget unspent")
    assert_includes marker["reason"], "1 open question(s)", "the residue is named (v_frontier_open)"
    prompt = assembled_prompt_for(conn[:phases].where(quest_id: @quest_id, kind: "synthesis")
                                             .order(Sequel.desc(:id)).first[:id])
    assert_includes prompt,
                    "STOP MARKERS: PROCESS_STOP: map-empty-exit at phase #{conn[:phases].where(id: spawner).get(:round_no)} (decompose) — map empty, budget unspent",
                    "the minted synthesis round says what kind of arc produced it"

    # churn with a NON-EMPTY map and nothing else → survey, map-promote, silent
    reset_graph!
    dial(theta: "balanced", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    declare_built(chapter(position: 1), phase_id: spawner)
    planted_question(spawner: spawner, beside: false) # unfiled, untouched — the map
    fresh_runner
    assert_equal 1, guard_value("v_survey_queue")
    dry = preview
    assert_equal ["survey", "map-promote"], [dry.fetch(:transition).fetch(:to_phase), exit_label(dry)],
                 "never a terminus over the map (churn promotes first)"
    assert_equal :entered, boundary(spawner)
    assert_empty stop_marker_of(spawner)

    # scope-complete with a NON-EMPTY map → queue-drained-exit: the map is
    # UNOWED (BRIEF §6 L4 — filing is the promotion from map to queue; the
    # frontier is stored, unbounded, unowed), so the quest ends over it
    # exactly as every band boundary does (§G7 D2's reading, out loud)
    reset_graph!
    dial(theta: "balanced", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    declare_built(chapter(position: 1), phase_id: spawner)
    planted_question(spawner: spawner, beside: false)
    fresh_runner
    assert_equal 1, guard_value("v_survey_queue"), "the map is non-empty"
    dry = preview
    assert_equal ["synthesis", "queue-drained-exit"], [dry.fetch(:transition).fetch(:to_phase), exit_label(dry)],
                 "the map is unowed under scope-complete (BRIEF §6 L4)"
    assert_equal :entered, boundary(spawner)
    assert_empty stop_marker_of(spawner), "no marker on the unowed-map route"
  end

  # ── §S4.6 the shadowed block never fires and the cascade is total ────

  def test_the_shadowed_block_stays_unreachable_and_the_cascade_is_total
    reset_graph!
    dial(theta: "balanced", stop: "churn")
    spawner = plant("decompose", at: Time.now - 300)
    3.times { planted_question(spawner: spawner, beside: true) }
    chapter(position: 2, title: "an unbuilt chapter")
    unmined_source
    fresh_runner
    dry = preview
    refute SHADOWED.cover?(matched_ordinal(dry)), "the shadowed block never fires for the finding's shape"
    assert_equal :entered, boundary(spawner)

    # nothing owed + unmined → the LIVE loop row 51, never 57 (I66 §G6)
    reset_graph!
    dial(theta: "depth", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    declare_built(chapter(position: 1), phase_id: spawner)
    unmined_source
    fresh_runner
    dry = preview
    assert_equal 51, matched_ordinal(dry), "the LIVE loop row (I66 §G6 re-aim: 47 → 51)"
    refute SHADOWED.cover?(matched_ordinal(dry))
    assert_equal :entered, boundary(spawner)

    # nothing owed, built → the termini 53–55 (I66 §G6)
    reset_graph!
    dial(theta: "breadth", stop: "scope-complete")
    spawner = plant("decompose", at: Time.now - 300)
    declare_built(chapter(position: 1), phase_id: spawner)
    fresh_runner
    dry = preview
    assert_equal 54, matched_ordinal(dry) # I66 §G6 re-aim: 50 → 54
    assert_equal :entered, boundary(spawner)

    assert_empty conn[:quest_lifecycle_events]
                 .where(quest_id: @quest_id)
                 .where { Sequel.like(:note, "%PROCESS_BOUNDARY%") }
                 .all, "no note carries PROCESS_BOUNDARY — the cascade is total"
  end

  BANDS = %w[settle corroborate explore survey].freeze
  BAND_QUEUES = {"settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
                 "explore" => "v_explore_queue", "survey" => "v_survey_queue"}.freeze
  SHADOWED = (57..60).freeze # I66 continuous-acceptance §G6 re-aim: was (53..56)

  # The owed corroborate LINE (corroborate_phase_test's shape): an accumulation
  # claim under the active chapter derived from two terminal, anchored parents
  # whose sources form ONE independence channel — the depth queue's owed line.
  def plant_owed_line(chapter_id, spawner)
    root = claim(text: "the owed line's root")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 claim_id: root, role: "supporting")
    first_source = nil
    2.times do |i|
      snapshot = "line parent bytes #{i} — padded past the second evidence range"
      parent = claim(text: "a terminal parent")
      conn[:claims].where(id: parent).update(terminal_type: "primary-empirical",
                                             terminal_basis: "probe")
      source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                                snapshot: snapshot)
      if i.zero?
        first_source = source.fetch(:id)
      else
        conn[:sources].where(id: source.fetch(:id))
                      .update(independence_kind: "derives-from", independence_of: first_source,
                              independence_set_by: "model")
      end
      evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                           source_id: source.fetch(:id), reading: "a reading",
                                           byte_start: i * 16, byte_end: i * 16 + 8,
                                           snapshot_byte_count: snapshot.bytesize)
      conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                   relation: "supports", claim_id: parent, position: 1)
      conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: root,
                                      parent_claim_id: parent, position: i + 1,
                                      kind: "accumulation", kind_set_by: "model")
    end
    # the root is anchored too (the zeros constraint) — it has derivations, so
    # it is never bare, but without an edge it would read unreferenced
    snapshot = "line root anchor bytes".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id,
                                         source_id: source.fetch(:id), reading: "the line's anchor",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: root, position: 1)
    root
  end

  # FK-safe graph reset between cells (the theta_boundary_test chassis).
  def reset_graph!
    conn[:chapter_builds].where(quest_id: @quest_id).delete
    conn[:frontier_entries].where(quest_id: @quest_id).delete
    conn[:evidence_edges].where(quest_id: @quest_id).delete
    conn[:evidence].where(quest_id: @quest_id).delete
    conn[:claim_derivations].where(quest_id: @quest_id).delete
    conn[:chapter_claims].where(quest_id: @quest_id).delete
    conn[:quest_sources].where(quest_id: @quest_id).delete
    conn[:sources].where(user_id: @user_id).delete
    conn[:tool_calls].where(quest_id: @quest_id).delete
    conn[:sessions].where(quest_id: @quest_id).delete
    conn[:claims].update(built_for_chapter_id: nil) if conn[:claims].where(quest_id: @quest_id).any?
    conn[:claims].where(quest_id: @quest_id).delete
    conn[:chapters].where(quest_id: @quest_id).delete
    conn[:phases].where(quest_id: @quest_id).delete
    conn[:quest_lifecycle_events].where(quest_id: @quest_id).delete
    @stderr = StringIO.new
  end
end

Minitest.after_run { puts "BUILD_RETURN_OK" }
