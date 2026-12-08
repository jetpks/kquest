# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE WALKER (I56 `stop-dial-conformance`; Spec §S3, AC1 — THE SPINE). The
# REAL `PhaseRunner#evaluate_boundary` over the REAL seeded `phase_transitions`
# rows — every band `from ∈ {settle, corroborate, explore, survey}` × the 16
# atom shapes × both stops × every θ read from `Kquest::Queries::Theta::THETAS`
# (the list is read, never typed), each evaluation inside a rolled-back
# savepoint, the dial written INSIDE the savepoint before each evaluation so
# every θ sees the same plant (§S3.1). A grep is forbidden by the operator's
# ruling; a values-injected evaluator would prove the guards, not the routes —
# the walker walks the first-match table the way the boundary itself does.
#
# §S3.3 (the single-step law) is asserted at every step of every walk from the
# READ values (the queues through the real `GuardValues`, never recomputed
# from the plants); §S3.4 (the trace) follows continuations under ONE stated
# abstraction — a repeat removes the atoms feeding that queue, a hand-off or
# promotion plants a complete phase of `to` — and the terminus (verdict, exit
# label, marker rule_id) never differs by θ. The budget arm (§S3.5) crosses
# each of the four budgets from every work kind; the staged slice proves the
# staged-wait and D1's "a staged row blocks a terminus, never work"; §S3.6
# carries the two secondary assertions. Measured cell/call counts and the
# file's wall time are printed for the builder's report.
class StopDialWalkerTest < Minitest::Test
  BANDS = {"settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
           "explore" => "v_explore_queue", "survey" => "v_survey_queue"}.freeze
  ATOMS = %w[FU FT UU L].freeze
  SHAPES = (0...(1 << ATOMS.size)).map do |bits|
    ATOMS.each_with_index.select { |_a, i| bits & (1 << i) != 0 }.map(&:first)
  end.freeze
  THETAS = Kquest::Queries::Theta::THETAS
  STOPS = %w[scope-complete churn].freeze
  BUDGET_BUDGETS = %w[web tokens spend phases].freeze
  BUDGET_FROMS = %w[settle corroborate explore survey decompose].freeze
  # The shadowed block (base file lines 35–38 → live ordinals 42–45): the
  # walker proves it unreachable by never matching it in any cell (§S3.6b).
  SHADOWED_ORDINALS = (42..45).freeze
  MAX_STEPS = 10

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
    @user_ids = []
    @cells = 0
    @matched_ordinals = []
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def teardown
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0
    puts format("WALKER[%s]: %d cells, %.2f s", name, @cells, elapsed)
    @user_ids.each { |uid| OrchestratorFixtures.cleanup(conn, user_id: uid) }
  end

  # ── the plant rig (§S3.2 — the landed harness's own plants) ───────────

  def mint_walker_quest(from, shape)
    user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                  github_uid: SecureRandom.uuid,
                                  username: "w#{SecureRandom.hex(6)}",
                                  name: "Walker fixture", created_at: Time.now)
    @user_ids << user_id
    quest_id = conn[:quests].insert(
      user_id: user_id, topic: "walker #{from} #{shape.join('+')}", state: "active",
      handle: IdentityFixtures.handle(:quest), web_call_budget: 16, token_budget: 1_000_000,
      spend_budget_usd: BigDecimal("1.0"),
      process_config: Sequel.lit("'{}'::jsonb"), model_config: Sequel.lit("'{}'::jsonb")
    )
    spawner = conn[:phases].insert(user_id: user_id, quest_id: quest_id, kind: from == "decompose" ? "frontier-build" : "decompose",
                                   round_no: 1, attempt_no: 1, state: "complete",
                                   started_at: Time.now - 900, ended_at: Time.now - 800,
                                   created_at: Time.now - 900)
    boundary = conn[:phases].insert(user_id: user_id, quest_id: quest_id, kind: from,
                                    round_no: 1, attempt_no: 1, state: "complete",
                                    started_at: Time.now - 600, ended_at: Time.now - 500,
                                    created_at: Time.now - 600)
    chapter_id = conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 1,
                                        title: "the walked chapter", state: "active",
                                        source: "walker")
    atoms = {}
    atoms["FU"] = need(user_id, quest_id, spawner, chapter_id, filed: true) if shape.include?("FU")
    atoms["FT"] = need(user_id, quest_id, spawner, chapter_id, filed: true, touched: true) if shape.include?("FT")
    atoms["UU"] = need(user_id, quest_id, spawner, nil, filed: false) if shape.include?("UU")
    atoms["L"] = line(user_id, quest_id, chapter_id) if shape.include?("L")
    [user_id, quest_id, boundary, atoms]
  end

  def need(user_id, quest_id, spawner, chapter_id, filed:, touched: false)
    seq = conn[:claims].where(quest_id: quest_id).max(:quest_seq).to_i + 1
    cid = conn[:claims].insert(user_id: user_id, quest_id: quest_id, quest_seq: seq,
                               text: "walker claim ##{seq}",
                               urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    id = conn[:frontier_entries].insert(
      user_id: user_id, quest_id: quest_id, claim_id: cid,
      need: "walker need ##{cid[-8..]}", uncertainty: 3, relevance: 3,
      state: "open", spawned_by_phase_id: spawner,
      chapter_id: chapter_id, chapter_set_by: chapter_id ? "operator" : nil,
      chapter_reason: chapter_id ? "filed by the walker" : nil,
      opened_at: Time.now - 500
    )
    if touched
      # a LATER session's write tool names the claim (explore_survey_queue_test's
      # `call` shape) — the question is WORKED, so explore/survey drop it while
      # settle and corroborate still owe it.
      session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                          phase_id: conn[:phases].where(quest_id: quest_id)
                                                                   .order(Sequel.desc(:created_at)).first[:id],
                                          mode: "autonomous", driver: "orchestrator",
                                          model: "m", started_at: Time.now - 100)
      conn[:tool_calls].insert(user_id: user_id, quest_id: quest_id, session_id: session_id,
                               seq: 1, tool: "claim_set",
                               args: Sequel.lit("?::jsonb", JSON.generate("node" => "K#{seq}")),
                               result: Sequel.lit("'{}'::jsonb"), ok: true,
                               created_at: Time.now - 100)
    end
    {entry: id, claim: cid}
  end

  # The owed corroborate line (corroborate_phase_test's `plant_line` shape):
  # an accumulation claim under the active chapter, derived from two
  # terminal, anchored parents whose sources form ONE independence channel —
  # the second source DERIVES-FROM the first. Two independent sources would
  # be two channels and the line would not be owed (the depth queue's
  # `distinct_lines` arm), and a missing derivation row leaves the root an
  # OPEN claim under the chapter — settle's side feeds it and the lattice
  # collapses to FT's vector.
  def line(user_id, quest_id, chapter_id)
    seq = conn[:claims].where(quest_id: quest_id).max(:quest_seq).to_i + 1
    root = conn[:claims].insert(user_id: user_id, quest_id: quest_id, quest_seq: seq,
                                text: "walker line parent ##{seq}",
                                urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    derivations = []
    first_source = nil
    2.times do |i|
      snapshot = "walker snapshot bytes #{i} — padded past the second evidence range"
      pseq = conn[:claims].where(quest_id: quest_id).max(:quest_seq).to_i + 1
      parent = conn[:claims].insert(user_id: user_id, quest_id: quest_id, quest_seq: pseq,
                                    text: "walker terminal parent ##{pseq}",
                                    urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
                                    terminal_type: "primary-empirical", terminal_basis: "walker")
      source = OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                                snapshot: snapshot)
      if i.zero?
        first_source = source.fetch(:id)
      else
        conn[:sources].where(id: source.fetch(:id))
                      .update(independence_kind: "derives-from",
                              independence_of: first_source,
                              independence_set_by: "model")
      end
      evidence_id = conn[:evidence].insert(user_id: user_id, quest_id: quest_id,
                                           source_id: source.fetch(:id), reading: "a reading",
                                           byte_start: i * 16, byte_end: i * 16 + 8,
                                           snapshot_byte_count: snapshot.bytesize)
      conn[:evidence_edges].insert(user_id: user_id, quest_id: quest_id, evidence_id: evidence_id,
                                   relation: "supports", claim_id: parent, position: 1)
      derivations << conn[:claim_derivations].insert(user_id: user_id, quest_id: quest_id,
                                                     claim_id: root, parent_claim_id: parent,
                                                     position: i + 1, kind: "accumulation",
                                                     kind_set_by: "model")
    end
    conn[:chapter_claims].insert(user_id: user_id, quest_id: quest_id, chapter_id: chapter_id,
                                 claim_id: root, role: "supporting")
    {claim: root, derivations: derivations}
  end

  # The budget arm's FU is evidence-anchored: `decompose` is not zeros-exempt,
  # so its boundary needs all three zeros holding.
  def anchor_claim(user_id, quest_id, claim_id)
    snapshot = "walker anchor bytes"
    source = OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: user_id, quest_id: quest_id,
                                         source_id: source.fetch(:id), reading: "an anchor",
                                         byte_start: 0, byte_end: 8,
                                         snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: user_id, quest_id: quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: claim_id, position: 1)
  end

  # ── the reads (§S3.1 — through the REAL GuardValues) ──────────────────

  # The READ values, lazy: `own` always; the map only for a churn step; the
  # staged count only once own reads 0; the frontier residue only at the
  # map-empty terminus (`deep:`). Every read goes through the REAL
  # GuardValues — never recomputed from the plants (§S3.1) — it just reads
  # only the value the rule cascade needs at that step.
  def read_values(quest_id, band, stop, config, deep: false)
    quest = conn[:quests].where(id: quest_id).first
    values = Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest, phase: nil,
                                                   config: config, session_id: nil, watcher: nil)
    own = values.value(BANDS.fetch(band))
    reads = {own: own, values: values}
    reads[:survey] = values.value("v_survey_queue") if stop == "churn" || deep
    reads[:staged] = values.value("v_staged_proposals") if own.zero? || deep
    reads[:frontier_open] = values.value("v_frontier_open") if deep
    reads
  end

  def marker_of(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    stop = text && JSON.parse(text)["stop"]
    stop || {}
  rescue JSON::ParserError
    {}
  end

  def lifecycle_notes(quest_id)
    conn[:quest_lifecycle_events].where(quest_id: quest_id).select_map(:note)
  end

  # The law's own cascade (§S3.3) over the READ values: the rule that
  # applies names the row whose exit the step must carry. The step-1 preview
  # cross-checks this derivation against the real first-match table once per
  # cell; the deeper steps assert the boundary's outcome against it.
  def derive_exit(band, stop, theta, reads, quest_id, config)
    if reads[:own].positive?
      continuation_exit(band, band)
    else
      target = Kquest::Queries::Theta.new(conn: conn).band(theta).fetch(:kind)
      target_queue = BANDS[target]
      if target != band && target_queue && reads[:values].value(target_queue).positive?
        "theta-band-handoff"
      elsif stop == "churn" && reads[:survey].positive?
        "map-promote"
      elsif reads[:staged].positive?
        "staged-wait"
      elsif stop == "scope-complete"
        "queue-drained-exit"
      else
        "map-empty-exit"
      end
    end
  end

  # The exit label of the row a CONTINUATION fired: in the band block exactly
  # one row connects (from, to) — the unique-row lookup IS the fired row (the
  # first-match table cannot skip a unique applicable candidate), and the
  # law asserted around it double-checks the shape.
  def continuation_exit(from, to)
    rows = conn[:phase_transitions]
           .where(from_phase: from, event: "phase_complete", to_phase: to).all
    raise "walk derivation: #{rows.size} rows connect #{from} → #{to}" unless rows.size == 1

    rows.first[:phase_kind_exit]
  end

  # ── the trace abstraction (§S3.4): a repeat removes the atoms feeding
  #    that band's queue; a hand-off/promotion plants a complete `to` phase.

  def remove_atoms_feeding(quest_id, band, atoms)
    close = case band
            when "settle", "corroborate" then %w[FU FT] # filed open questions
            when "explore" then %w[FU]                  # filed UNTOUCHED (FT is worked)
            when "survey" then %w[FU UU]                # untouched open, filed or not
            end
    close.each do |k|
      next unless atoms[k]

      conn[:frontier_entries].where(id: atoms[k][:entry])
                             .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    end
    return unless atoms["L"]

    # settle: the open claim under the active chapter terminalised;
    # corroborate: the owed line's derivation removed AND the claim root
    # terminalised (measured: removing the derivation alone leaves the claim
    # an OPEN claim under the active chapter — settle's claims predicate
    # still counts it, the queue never drains, the trace cycles).
    conn[:claims].where(id: atoms["L"][:claim]).update(terminal_type: "primary-empirical",
                                                       terminal_basis: "walker-drain")
    conn[:claim_derivations].where(id: atoms["L"][:derivations]).delete if band == "corroborate"
  end

  def plant_complete_phase(quest_id, kind)
    conn[:phases].insert(user_id: conn[:quests].where(id: quest_id).get(:user_id),
                         quest_id: quest_id, kind: kind,
                         round_no: conn[:phases].where(quest_id: quest_id, kind: kind).count + 1,
                         attempt_no: 1, state: "complete",
                         started_at: Time.now - 30, ended_at: Time.now - 20,
                         created_at: Time.now)
  end

  # ── THE LAW (§S3.3), asserted per step from the READ values ───────────

  def assert_step_law(label, from:, stop:, reads:, exit_kind:, verdict:, quest_id:,
                      boundary_phase_id:, planted_counts: nil)
    own = reads[:own]
    survey = reads[:survey]
    staged = reads[:staged]

    refute_includes %i[quest_done stopped], verdict, "#{label}: never quest-done or stopped"
    if conn[:quests].where(id: quest_id).get(:state) == "paused"
      assert_equal "staged-wait", exit_kind,
                   "#{label}: a paused state outside the staged-wait row is forbidden"
    end

    if own.positive?
      # rule 1: continuation, the repeat — from the READ value
      assert_equal :entered, verdict, "#{label}: own=#{own} repeats"
      assert_equal exit_kind, "#{from}-repeat", "#{label}: the repeat row's exit"
      assert_empty marker_of(boundary_phase_id), "#{label}: the repeat is silent (a route is not a stop)"
    elsif exit_kind == "theta-band-handoff"
      # rule 2: a hand-off never targets an empty band (the READ target
      # queue is asserted by the caller); no marker.
      assert_equal :entered, verdict, "#{label}: the hand-off enters"
      assert_empty marker_of(boundary_phase_id), "#{label}: the hand-off is silent"
    elsif stop == "churn" && survey.positive?
      # rule 3: the promote — no marker, no lifecycle row, churn keeps digging
      assert_equal "map-promote", exit_kind, "#{label}: churn promotes"
      assert_equal :entered, verdict, "#{label}: the promote enters"
      assert_empty marker_of(boundary_phase_id), "#{label}: no marker on a promote"
      assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                   "#{label}: no lifecycle row on a promote"
    elsif staged.positive?
      # rule 4: the staged-wait — the full ledgered pause, byte-checked
      assert_equal "staged-wait", exit_kind, "#{label}: the staged-wait fires before the termini"
      assert_equal :paused, verdict, "#{label}: the staged-wait pauses"
      assert_equal "paused", conn[:quests].where(id: quest_id).get(:state), "#{label}: the quest waits"
      note = conn[:quest_lifecycle_events].where(quest_id: quest_id).order(Sequel.desc(:occurred_at))
                                          .first&.fetch(:note).to_s
      rendered = format(Kquest::Orchestrator::PhaseRunner::STAGED_WAIT_REASON,
                        **(planted_counts || {}))
      assert_equal "PROCESS_STOP: staged-wait at phase #{conn[:phases].where(id: boundary_phase_id).get(:round_no)} (#{from}) — #{rendered} — route: staged-wait",
                   note, "#{label}: the ledgered pause's note is the frozen reason with the counts"
      marker = marker_of(boundary_phase_id)
      assert_equal "staged-wait", marker["rule_id"], "#{label}: the marker's rule_id"
      refute_empty marker, "#{label}: the marker carries the reason"
    elsif stop == "scope-complete"
      # rule 5: the scope-complete terminus — a route, NOT a stop; NO marker
      assert_equal "queue-drained-exit", exit_kind, "#{label}: the drained exit"
      assert_equal :entered, verdict, "#{label}: synthesis is entered"
      assert_equal "synthesis", conn[:phases].where(quest_id: quest_id)
                                   .order(Sequel.desc(:id)).first[:kind]
      assert_empty marker_of(boundary_phase_id), "#{label}: NO marker on the scope-complete route"
    else
      # rule 6: churn's map-empty terminus — the marker carries the note and
      # names the residue (v_frontier_open, read through the real GuardValues)
      assert_equal "map-empty-exit", exit_kind, "#{label}: churn's honest terminus"
      assert_equal :entered, verdict, "#{label}: synthesis is entered"
      assert_equal "synthesis", conn[:phases].where(quest_id: quest_id)
                                   .order(Sequel.desc(:id)).first[:kind]
      marker = marker_of(boundary_phase_id)
      assert_equal "map-empty-exit", marker["rule_id"], "#{label}: the blind-spot marker"
      assert marker["reason"].to_s.start_with?("map empty, budget unspent"),
             "#{label}: the reason starts with the blind-spot note"
      open_count = reads[:values].value("v_frontier_open")
      assert_includes marker["reason"].to_s,
                      format("%{open} open question(s)", open: open_count),
                      "#{label}: the residue is named, never silent"
    end
  end
  def walk(quest_id:, from:, stop:, theta:, boundary:, atoms:, label:, planted_counts: {})
    terminus = nil
    conn.transaction(savepoint: true) do
      conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
      config = @runner.send(:read_config, conn[:quests].where(id: quest_id).first)
      phase_id = boundary
      current = from
      steps = 0
      loop do
        steps += 1
        flunk("#{label}: the trace failed at #{MAX_STEPS} steps — a cycle") if steps > MAX_STEPS

        reads = read_values(quest_id, current, stop, config)
        # THE LAW'S OWN CASCADE over the READ values names the expected exit —
        # the same cascade §S3.3 asserts. §S3.1's instrument: at the CELL
        # (the walk's first step) the matched row comes through
        # preview_boundary immediately before the real call, CROSS-CHECKING
        # this derivation against the real first-match table; every later
        # step asserts the boundary's outcome against the derived exit.
        exit_kind = derive_exit(current, stop, theta, reads, quest_id, config)
        if steps == 1
          dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
          ordinal = dry.dig(:transition, :ordinal)
          row = ordinal && conn[:phase_transitions].where(ordinal: ordinal).first
          assert_equal exit_kind, row && row[:phase_kind_exit],
                       "#{label} step 1: the derived cascade matches the real first-match table"
          @matched_ordinals << ordinal
        end

        verdict = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: phase_id).first,
          config: config,
          event: "phase_complete"
        )
        @cells += 1

        marker = marker_of(phase_id)
        if verdict == :paused || marker.any?
          assert_step_law("#{label} step #{steps}", from: current, stop: stop, reads: reads,
                          exit_kind: exit_kind, verdict: verdict, quest_id: quest_id,
                          boundary_phase_id: phase_id, planted_counts: planted_counts)
          terminus = [verdict, exit_kind, marker["rule_id"]]
          raise Sequel::Rollback
        end
        minted = conn[:phases].where(quest_id: quest_id).order(Sequel.desc(:id)).first[:kind]
        if minted == "synthesis"
          assert_step_law("#{label} step #{steps}", from: current, stop: stop, reads: reads,
                          exit_kind: exit_kind, verdict: verdict, quest_id: quest_id,
                          boundary_phase_id: phase_id, planted_counts: planted_counts)
          terminus = [:entered, exit_kind, marker["rule_id"]]
          raise Sequel::Rollback
        end

        # a continuation: derive the fired row's exit from the unique
        # (from, to) band row and assert the law's shape around it.
        if minted == current
          exit_kind = continuation_exit(current, minted)
          assert_equal "#{current}-repeat", exit_kind, "#{label} step #{steps}: the repeat row's exit"
          assert_empty marker, "#{label} step #{steps}: the repeat is silent"
          assert_equal "active", conn[:quests].where(id: quest_id).get(:state)
          remove_atoms_feeding(quest_id, current, atoms)
        else
          exit_kind = continuation_exit(current, minted)
          if exit_kind == "map-promote"
            assert_equal "churn", stop, "#{label} step #{steps}: the promote fires under churn"
            assert_operator reads[:survey], :>, 0,
                            "#{label} step #{steps}: the map is non-empty (the READ value)"
            assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                         "#{label} step #{steps}: no lifecycle row on a promote"
          else
            assert_equal "theta-band-handoff", exit_kind,
                         "#{label} step #{steps}: a band-to-band continuation is a hand-off"
            target_queue = BANDS[minted]
            if target_queue
              assert_operator read_values(quest_id, minted, stop, config)[:values].value(target_queue), :>,
                             0, "#{label} step #{steps}: a hand-off never targets an empty band"
            end
          end
          assert_empty marker, "#{label} step #{steps}: the continuation is silent"
          current = minted
          phase_id = plant_complete_phase(quest_id, minted)
        end
      end
    end
    terminus
  end
  def test_every_band_every_shape_both_stops_every_theta_obeys_the_single_step_law
    termini = Hash.new { |h, k| h[k] = {} }
    BANDS.each_key do |from|
      # §S3.2's lattice, proven BEFORE the walk: the 16 atom shapes read as 16
      # DISTINCT guard vectors through the real GuardValues (the four band
      # queues; L is the only atom that lifts corroborate without settle, so
      # every subset is distinguishable — the I56 verdict measured 12 vectors
      # from a broken L plant, its duplicates all settling equal to corroborate).
      mints = SHAPES.map do |shape|
        user_id, quest_id, boundary, atoms = mint_walker_quest(from, shape)
        values = Kquest::Orchestrator::GuardValues.new(
          conn: conn, quest: conn[:quests].where(id: quest_id).first, phase: nil,
          config: @runner.send(:read_config, conn[:quests].where(id: quest_id).first),
          session_id: nil, watcher: nil
        )
        [shape, user_id, quest_id, boundary, atoms,
         BANDS.values.to_h { |g| [g, values.value(g)] }]
      end
      vectors = mints.map(&:last)
      assert_equal 16, vectors.uniq.size,
                   "band #{from}: the 16 atom shapes must read as 16 distinct guard vectors " \
                   "(got #{vectors.uniq.size}: #{vectors.uniq.inspect})"
      mints.each do |shape, user_id, quest_id, boundary, atoms, _vector|
        STOPS.each do |stop|
          THETAS.each do |theta|
            label = "#{from} [#{shape.join('+')}] #{stop} θ=#{theta}"
            t = walk(quest_id: quest_id, from: from, stop: stop, theta: theta,
                     boundary: boundary, atoms: atoms, label: label)
            termini[[from, shape, stop]][theta] = t
          end
        end
      end
    end

    # §S3.4: the terminus — (synthesis | paused), the exit label, the
    # marker's rule_id — is identical across the three θ values.
    termini.each do |(from, shape, stop), by_theta|
      values = by_theta.values.uniq
      assert_equal 1, values.size,
                   "the terminus differs by θ for #{from} [#{shape.join('+')}] #{stop}: #{by_theta.inspect}"
    end

    # §S3.6(b), over every cell this sweep matched: the shadowed block
    # (base file lines 35–38 → live ordinals 42–45) never fired.
    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block fired in the sweep: #{bad.inspect}"
    assert_operator @matched_ordinals.compact.size, :>=, 384,
                   "the sweep walked every cell (first steps only)"
  end

  # ── THE STAGED SLICE (AC1e + D1): staged rows block a terminus, never
  #    work — either stop, an empty owed set, and a staged chapter AND a
  #    staged question both count.

  def test_the_staged_slice_blocks_the_termini_and_never_the_promote
    [{"settle" => []}, {"explore" => %w[UU]}, {"survey" => []}, {"corroborate" => []}].each do |from_by_shape|
      from = from_by_shape.keys.first
      shape = from_by_shape[from]
      user_id, quest_id, boundary, atoms = mint_walker_quest(from, shape)
      user = conn[:users].where(id: user_id).first
      conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 2,
                             title: "a staged chapter", state: "proposed", source: "propose")
      staged_q = need(user_id, quest_id,
                      conn[:phases].where(quest_id: quest_id).order(:created_at).first[:id],
                      conn[:chapters].where(quest_id: quest_id, position: 1).get(:id),
                      filed: false)
      conn[:frontier_entries].where(id: staged_q[:entry]).update(state: "proposed")
      counts = Kquest::Queries::StagedProposals.new(conn: conn).counts(quest_id: quest_id)
      assert_equal({chapters: 1, questions: 1}, counts, "a staged chapter AND a staged question both count")

      STOPS.each do |stop|
        THETAS.each do |theta|
          label = "staged #{from} [#{shape.join('+')}] #{stop} θ=#{theta}"
          walk(quest_id: quest_id, from: from, stop: stop, theta: theta, boundary: boundary,
               atoms: atoms.merge("STAGED" => true), label: label, planted_counts: counts)
        end
      end
    end
  end

  # ── THE BUDGET ARM (§S3.5): the sweep fires the stop event itself ─────

  def test_the_budget_arm_routes_every_crossing_to_synthesis_for_churn_and_never_pauses
    BUDGET_FROMS.each do |from|
      user_id, quest_id, boundary, atoms = mint_walker_quest(from, %w[FU])
      anchor_claim(user_id, quest_id, atoms["FU"][:claim]) if atoms["FU"]
      STOPS.each do |stop|
        THETAS.each do |theta|
          BUDGET_BUDGETS.each do |budget|
            label = "budget #{from} #{budget} #{stop} θ=#{theta}"
            t = budget_cell(quest_id: quest_id, from: from, stop: stop, theta: theta,
                            boundary: boundary, budget: budget, label: label)
            if stop == "churn"
              assert_equal [:entered, "route-to-synthesis"], t[0, 2],
                           "#{label}: churn's crossing routes to synthesis, never pauses"
              assert_includes %w[SR-02 SR-03 SR-04 SR-01], t[2],
                              "#{label}: the SR id rides the marker"
              # (the "quest stays active" state read lives INSIDE the rolled-
              # back savepoint's aftermath — always the mint state; the
              # :entered verdict above already carries the no-pause property)
            elsif (from == "decompose" && budget != "phases") ||
                  (%w[explore survey].include?(from) && budget == "phases")
              assert_equal [:paused, "pause-and-present"], t[0, 2],
                           "#{label}: the scope-complete checkpoint pause is unchanged (BACKLOG V3-lead)"
            else
              assert_equal [:entered, "route-to-synthesis"], t[0, 2],
                           "#{label}: a scope-complete crossing with no checkpoint row routes to synthesis"
            end
          end
        end
      end
    end

    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block fired in the budget arm: #{bad.inspect}"
  end

  def budget_cell(quest_id:, from:, stop:, theta:, boundary:, budget:, label:)
    terminus = nil
    conn.transaction(savepoint: true) do
      conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
      case budget
      when "web"
        user_id = conn[:quests].where(id: quest_id).get(:user_id)
        session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                            phase_id: boundary, mode: "autonomous",
                                            driver: "orchestrator", model: "test-model")
        17.times do |i|
          conn[:tool_calls].insert(user_id: user_id, quest_id: quest_id, session_id: session_id,
                                   seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                                   result: Sequel.lit("'{}'::jsonb"), ok: true)
        end
      when "tokens"
        usage_row(quest_id, boundary, tokens: 1_000_001)
      when "spend"
        usage_row(quest_id, boundary, cost: BigDecimal("1.01"))
      when "phases"
        conn[:quests].where(id: quest_id)
                     .update(process_config: Sequel.lit("?::jsonb",
                                                        JSON.generate("quest.max_phases" => 1)))
      end

      config = @runner.send(:read_config, conn[:quests].where(id: quest_id).first)
      dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
      ordinal = dry.dig(:transition, :ordinal)
      verdict = @runner.evaluate_boundary(
        quest: conn[:quests].where(id: quest_id).first,
        phase: conn[:phases].where(id: boundary).first,
        config: config,
        event: "phase_complete"
      )
      @cells += 1
      @matched_ordinals << ordinal

      flunk("#{label}: the boundary refused into remediate/stopped (#{verdict.inspect})") unless
        %i[entered paused].include?(verdict)

      marker = marker_of(boundary)
      if verdict == :entered
        minted = conn[:phases].where(quest_id: quest_id)
                    .order(Sequel.desc(:id)).first[:kind]
        assert_equal "synthesis", minted, "#{label}: a synthesis round is minted"
      else
        assert_equal "paused", conn[:quests].where(id: quest_id).get(:state), "#{label}: the pause"
      end
      terminus = [verdict, marker["route"], marker["rule_id"]]
      raise Sequel::Rollback
    end
    terminus
  end

  def usage_row(quest_id, phase_id, tokens: 0, cost: nil)
    user_id = conn[:quests].where(id: quest_id).get(:user_id)
    session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    conn[:usage_events].insert(user_id: user_id, quest_id: quest_id, phase_id: phase_id,
                               session_id: session_id, kind: "llm", model: "test-model",
                               input_tokens: tokens, output_tokens: 0, cache_read_tokens: 0,
                               cache_write_tokens: 0, cost_usd: cost)
  end

  # ── THE CONTROL: the same plants with no crossing are continuations ───

  def test_the_budget_controls_without_a_crossing_are_continuations
    BUDGET_FROMS.each do |from|
      user_id, quest_id, boundary, atoms = mint_walker_quest(from, %w[FU])
      anchor_claim(user_id, quest_id, atoms["FU"][:claim]) if atoms["FU"]
      theta = THETAS.first
      conn.transaction(savepoint: true) do
        conn[:quests].where(id: quest_id).update(theta: theta, stop: "churn")
        dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
        verdict = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: boundary).first,
          config: @runner.send(:read_config, conn[:quests].where(id: quest_id).first),
          event: "phase_complete"
        )
        @cells += 1
        assert_equal :entered, verdict, "control #{from}: no crossing is a continuation"
        minted = conn[:phases].where(quest_id: quest_id)
                    .order(Sequel.desc(:id)).first[:kind]
        if from == "decompose"
          # the filed need is itself a built signal, so the clean decompose
          # control hands off on θ; a crossing-free decompose with unbuilt
          # chapters would repeat — either continuation satisfies the control.
          assert_includes ["decompose", Kquest::Queries::Theta.new(conn: conn).band(theta).fetch(:kind)],
                          minted, "control decompose: the θ-free loop repeats or the θ hand-off fires"
        else
          assert_equal from, minted, "control #{from}: the repeat"
        end
        assert_empty marker_of(boundary), "control #{from}: the continuation is silent"
        raise Sequel::Rollback
      end
    end
  end

  # ── §S3.6(a) the LITERAL tripwire, over the seeded table ──────────────

  def test_no_terminus_row_names_theta_and_every_theta_row_targets_a_band
    rows = conn[:phase_transitions].order(:ordinal).to_a
    rows.each do |r|
      if %w[synthesis quest-done paused stopped].include?(r[:to_phase])
        refute_match(/quest_theta/, r[:guard],
                     "ordinal #{r[:ordinal]}: no terminus row names θ (the tripwire beside the proof)")
      end
      if r[:guard].include?("quest_theta")
        assert BANDS.key?(r[:to_phase]),
               "ordinal #{r[:ordinal]}: every row that names θ targets a band"
      end
    end
  end

  # ── §S3.6(b) the shadowed block is UNREACHABLE ────────────────────────

  def test_the_shadowed_block_and_the_retired_rows_never_fire
    # the decompose shapes the shadowed block encodes, per θ: work remaining
    # (the loop rows), the zeros holding clean (the hand-offs) — rows 42..45
    # (base file lines 35–38) never fire in ANY walked cell.
    user_id, quest_id, boundary, atoms = mint_walker_quest("decompose", %w[FU])
    anchor_claim(user_id, quest_id, atoms["FU"][:claim])
    # the chapter is BUILT (the filed need beside it is one of the four
    # coverage signals), so the zeros-holding clean shape reaches the θ
    # hand-offs; no L plant here — its unanchored root claim would turn the
    # zeros red at a decompose boundary (decompose is not zeros-exempt).
    THETAS.each do |theta|
      # shape 1: unmined source (remaining > 0) → the LIVE loop row fires
      conn.transaction(savepoint: true) do
        OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                         snapshot: "unmined bytes")
        conn[:quests].where(id: quest_id).update(theta: theta, stop: "churn")
        dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
        @matched_ordinals << dry.dig(:transition, :ordinal)
        assert_equal "counter-exit",
                     conn[:phase_transitions].where(ordinal: dry.dig(:transition, :ordinal))
                                             .get(:phase_kind_exit),
                     "θ=#{theta}: work remaining repeats the build through the LIVE loop row"
        refute SHADOWED_ORDINALS.cover?(dry.dig(:transition, :ordinal)),
               "θ=#{theta}: the shadowed block never fires"
        verdict = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: boundary).first,
          config: @runner.send(:read_config, conn[:quests].where(id: quest_id).first),
          event: "phase_complete")
        assert_equal :entered, verdict
        assert_equal "decompose", conn[:phases].where(quest_id: quest_id)
                                     .order(Sequel.desc(:id)).first[:kind]
        @cells += 1
        raise Sequel::Rollback
      end
      # shape 2: zeros holding, nothing owed → one of the THREE hand-offs
      conn.transaction(savepoint: true) do
        conn[:quests].where(id: quest_id).update(theta: theta, stop: "churn")
        dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
        ordinal = dry.dig(:transition, :ordinal)
        @matched_ordinals << ordinal
        row = conn[:phase_transitions].where(ordinal: ordinal).first
        assert_equal "autonomy-handoff", row[:phase_kind_exit],
                     "θ=#{theta}: the zeros-holding clean shape hands off on θ"
        assert_equal Kquest::Queries::Theta.new(conn: conn).band(theta).fetch(:kind),
                     row[:to_phase], "θ=#{theta}: the band θ selects"
        refute SHADOWED_ORDINALS.cover?(ordinal), "θ=#{theta}: the shadowed block never fires"
        @cells += 1
        raise Sequel::Rollback
      end
    end

    # this test's own matched ordinals: the shadowed block never fired here.
    assert_operator @matched_ordinals.compact.size, :>=, 6, "the probe matched real rows"
    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block (base 35–38) fired: #{bad.inspect}"
  end
end

Minitest.after_run { puts "STOP_DIAL_WALKER_OK" }
