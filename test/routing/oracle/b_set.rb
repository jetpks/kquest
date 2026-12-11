# frozen_string_literal: true

require_relative "../oracle_support"
require_relative "../../db/stop_dial_walker_test"
require_relative "../../support/section_loop_fixtures"

module RoutingOracle
  # SET (b) — the walker's lattice through the REAL builder AND the real GuardValues on the
  # same plants (`mint_walker_quest`'s plants via an instance of StopDialWalkerTest's helpers —
  # the walker is NOT edited; R16d), every band × every shape × both stops × every θ plus the
  # decompose sweep, minted ONCE per (band, shape, build state) (R16d/R19).
  #
  # R19(i) — BUILD ONCE PER PLANT, DERIVE THE DIAL BY `with`: the lattice's and the sweep's
  # per-cell dial (two columns of ONE quest row) is derived `base.with(quest_theta:, quest_stop:)`
  # off ONE full build per plant; the derivation is PROVEN INSIDE THE ORACLE, never assumed:
  # at least one plant of EVERY family (the four bands, the decompose sweep's two build states,
  # the budget crossing, the trace, the section-loop cell) re-runs the FULL `State.build` on
  # EVERY dial cell and asserts `Data` equality (`==`, by value) with the derived State, plus
  # the full 55 + 19 identifier/threshold comparison against the re-read `GuardValues` —
  # `ORACLE[b] with_proof plants=<n> cells=<n>`. A derivation failure is a FINDING (the report
  # names the member), never a lever. R22 (the bound's last lever, granted on R19's terms):
  # the FULL 64 + 19 identifier/threshold comparison runs ONCE PER PLANT against the plant's
  # base; the proof plants keep it on EVERY dial cell; the other derived dial cells compare
  # the dial SAMPLE (the identifiers whose derivation reads a dial column — builder.rb:80–81,
  # named in SAMPLE_IDENTIFIERS). Every cell — derived or built — still runs the R5 tuple vs
  # the landed `boundary_read(values:)` over the REAL rows and the REAL `loop_detour_for`,
  # the real `evaluate_boundary` verdict vs the Decision's act, and the minted phase's kind
  # vs `target` and the minted round's `section_review.section` vs the Decision's scope (the
  # full-build cells — the budgets, the traces, the section loop — keep the full comparison
  # per cell: 17 cells, the lever's cost lives in the 576 derived dial cells). Every cell
  # runs inside a savepoint (the walker's own §S3 discipline) and rolls back.
  module SetB
    BANDS = StopDialWalkerTest::BANDS.keys.freeze
    SHAPES = StopDialWalkerTest::SHAPES.freeze
    THETAS = Kquest::Queries::Theta::THETAS.freeze
    STOPS = Kquest::Queries::Theta::STOPS.freeze
    BUILDS = StopDialWalkerTest::BUILDS.freeze
    BUDGETS = %w[web phases].freeze
    TRACE_STOPS = %w[scope-complete churn].freeze
    THRESHOLD_KEYS = Kquest::Routing::Literals::STOP_RULE_ROWS.map { |_id, key, _op, _d| key }.freeze
    # R22 — the DIAL-CELL SAMPLE: every identifier whose derivation reads a dial column,
    # named from lib/kquest/routing/builder.rb:80–81 — `quest_theta` ← quests.theta and
    # `quest_stop` ← quests.stop are the ONLY dial-column reads in the builder (read, never
    # guessed). The FULL 64 + 19 comparison runs ONCE PER PLANT; the proof plants keep it on
    # EVERY dial cell; the other derived dial cells compare this sample.
    SAMPLE_IDENTIFIERS = %w[quest_theta quest_stop].freeze
    ALL_NAMES = Kquest::Routing::Identifiers::INVENTORY.keys.freeze
    EXPECTED_VERDICTS = {
      mint: %i[entered paused], refire: %i[entered paused quest_done stopped],
      pause: %i[paused], stop: %i[stopped], complete: %i[quest_done],
      await: %i[awaiting_briefing], unmatched_pause: %i[paused]
    }.freeze

    module_function

    # → [cells, identifier_comparisons, config_comparisons, mismatches, seconds]
    # `index:` — the decider's index for THIS run (the teeth pass a mutated copy; nothing
    # here is ever memoized under it — the index rides the call, never a cache).
    def run(print: true, index: Kquest::Routing::Decider::INDEX)
      walker = StopDialWalkerTest.new("oracle-b")
      walker.setup
      stats = {cells: 0, ids: 0, cfgs: 0, mm_count: 0, mismatches: [], proof_plants: 0, proof_cells: 0}
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      runner = SectionLoopFixtures.runner(walker.conn)
      rows = RoutingOracle.seeded_rows(walker.conn) # the REAL rows, read ONCE (STEER b)
      begin
        # the LATTICE: 4 bands × 16 shapes, minted once per pair; the dial derived per cell
        BANDS.each do |band|
          SHAPES.each do |shape|
            lattice_plant(stats, walker, runner, rows, band, shape,
                          proof: shape == SHAPES.first, # one proof plant per band family
                          index: index,
                          label_pfx: "#{band}[#{shape.join('+')}]")
          end
        end
        # the DECOMPOSE SWEEP: 16 shapes × both build states (I57 §S3.2's dimension)
        BUILDS.each do |build|
          SHAPES.each do |shape|
            lattice_plant(stats, walker, runner, rows, "decompose", shape, build: build,
                          proof: shape == SHAPES.first, # one proof plant per build family
                          index: index,
                          label_pfx: "decompose[#{shape.join('+')}/#{build}]")
          end
        end
        budget_cells(stats, walker, runner, rows, index: index)
        decompose_trace(stats, walker, runner, rows, index: index)
        section_loop_cell(stats, walker, runner, rows, index: index)
      ensure
        walker.teardown
      end
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
      if print
        $stdout.puts format("ORACLE[b] cells=%d identifier_comparisons=%d config_comparisons=%d " \
                            "mismatches=%d seconds=%.2f",
                            stats[:cells], stats[:ids], stats[:cfgs], stats[:mm_count], seconds)
        $stdout.puts "ORACLE[b] identifiers=per_plant sample=#{SAMPLE_IDENTIFIERS.size} " \
                     "proof_plants=#{stats[:proof_plants]} cells=#{stats[:cells]} " \
                     "with_proof cells=#{stats[:proof_cells]}"
        $stdout.flush
      end
      [stats[:cells], stats[:ids], stats[:cfgs], {count: stats[:mm_count], samples: stats[:mismatches]}, seconds]
    end

    # ONE lattice/sweep plant: ONE full build (the base), the FULL 64 + 19 comparison ONCE
    # against the base (R22 — the plant-level proof), then the dial derived per cell by
    # `with` (R19(i)) — the proof plants re-BUILD on every dial cell, assert the equality
    # AND keep the full comparison there; the other derived cells compare the dial sample.
    def lattice_plant(stats, walker, runner, rows, band, shape, build: :none, proof: false,
                      index:, label_pfx:)
      walker.mint_walker_quest(band, shape, build: build).then do |(user_id, quest_id, boundary, _)|
        conn = walker.conn
        quest_row = conn[:quests].where(id: quest_id).first
        phase = conn[:phases].where(id: boundary).first
        config = runner.send(:read_config, quest_row)
        base = Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: phase,
                                            event: "phase_complete")
        stats[:proof_plants] += 1 if proof
        unless proof # the full comparison ONCE PER PLANT (the proof plants run it per cell)
          gv = Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row, phase: phase,
                                                     config: config, session_id: nil, watcher: nil)
          plant_bad = compare_identifiers(stats, base, gv, ALL_NAMES, THRESHOLD_KEYS)
          unless plant_bad.empty?
            stats[:mm_count] += 1
            stats[:mismatches] << "#{label_pfx} PLANT IDENTIFIERS\n      #{plant_bad.first(6).join("\n      ")}" if stats[:mismatches].size < 25
          end
        end
        STOPS.product(THETAS) do |stop, theta|
          conn.transaction(savepoint: true) do
            conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
            row = conn[:quests].where(id: quest_id).first
            state = base.with(quest_theta: row.fetch(:theta), quest_stop: row.fetch(:stop))
            cell(stats, runner, conn, config, rows, row, phase, state: state, base: base,
                 proof: proof, index: index, label: "#{label_pfx} #{stop} θ=#{theta}")
            raise Sequel::Rollback
          end
        end
      end
    end

    # ONE cell: identifier equality (the sample; the proof cells keep the FULL comparison)
    # → the R5 tuple → the real verdict; a proof cell re-BUILDS the state and asserts `==`
    # with the derived one first (R19(i)).
    def cell(stats, runner, conn, config, rows, quest_row, phase, state: nil, base: nil,
             proof: false, index:, label:)
      stats[:cells] += 1
      if proof
        stats[:proof_cells] += 1
      end
      if proof && base # a DERIVED proof cell: re-build and assert the `with` derivation (R19(i))
        full = Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: phase,
                                            event: "phase_complete")
        if full != state
          member = full.class.members.find { |m| full.public_send(m) != state.public_send(m) }
          (stats[:mm_count] += 1; stats[:mismatches] << "#{label} DERIVATION #{member}: full=#{full.public_send(member).inspect} " \
                                 "derived=#{state.public_send(member).inspect} (a finding, not a lever — R19(i))") if stats[:mismatches].size < 25
          state = full # never compare through a broken derivation
        end
      end
      state ||= Kquest::Routing::State.build(conn: conn, quest: quest_row, phase: phase,
                                             event: "phase_complete") # the non-derived cells' own build
      gv = Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row, phase: phase,
                                                 config: config, session_id: nil, watcher: nil)
      bad_ids = compare_identifiers(stats, state, gv,
                                    proof ? ALL_NAMES : SAMPLE_IDENTIFIERS,
                                    proof ? THRESHOLD_KEYS : [])
      unless bad_ids.empty?
        stats[:mm_count] += 1
        stats[:mismatches] << "#{label} IDENTIFIERS\n      #{bad_ids.first(6).join("\n      ")}" if stats[:mismatches].size < 25
        return
      end

      decision = Kquest::Routing.decide(state, index: index)
      read_row = runner.send(:boundary_read, quest: quest_row, phase: phase, config: config,
                                             event: "phase_complete", values: RoutingOracle::Adapter.new(state))
      old = old_tuple(runner, conn, rows, quest_row, phase, read_row, state)
      new = RoutingOracle.new_signature(decision)
      if new != old
        stats[:mm_count] += 1
        stats[:mismatches] << "#{label} TUPLE\n      old=#{old.inspect}\n      new=#{new.inspect}" if stats[:mismatches].size < 25
        return
      end

      verdict = runner.evaluate_boundary(quest: quest_row, phase: phase, config: config,
                                         event: "phase_complete")
      expected = EXPECTED_VERDICTS.fetch(decision.act)
      unless expected.include?(verdict)
        stats[:mm_count] += 1
        stats[:mismatches] << "#{label} VERDICT decision.act=#{decision.act} verdict=#{verdict.inspect}" if stats[:mismatches].size < 25
        return
      end
      return unless verdict == :entered && decision.route?

      minted = conn[:phases].where(quest_id: quest_row.fetch(:id)).order(Sequel.desc(:id)).first
      unless minted && minted[:kind] == decision.target
        stats[:mm_count] += 1
        stats[:mismatches] << "#{label} MINT target=#{decision.target.inspect} minted=#{minted&.[](:kind).inspect}" if stats[:mismatches].size < 25
        return
      end
      return unless decision.scope.is_a?(Hash) && decision.scope[:section]

      section = minted_section(conn, minted)
      return if section == decision.scope[:section]

      stats[:mm_count] += 1
      stats[:mismatches] << "#{label} SCOPE decision=#{decision.scope[:section].inspect} minted=#{section.inspect}" if stats[:mismatches].size < 25
    end

    # The identifier/threshold comparison, shared: values over `names`, config over `keys`;
    # → the diverging descriptions (an empty array is an agreeing cell).
    def compare_identifiers(stats, state, gv, names, keys)
      bad = []
      names.each do |name|
        stats[:ids] += 1
        want = state.value(name)
        got = gv.value(name)
        bad << "#{name}: state=#{want.inspect} guard=#{got.inspect}" if want != got
      end
      keys.each do |key|
        stats[:cfgs] += 1
        want = state.config_value(key)
        got = gv.config_value(key)
        bad << "config #{key}: state=#{want.inspect} guard=#{got.inspect}" if want != got
      end
      bad
    end

    # The R5 tuple over the REAL rows (the real table read, the real loop_detour_for).
    def old_tuple(runner, conn, rows, quest_row, phase, read_row, state)
      preview = read_row.fetch(:preview)
      stage = :table
      stop_rule = nil
      event = "phase_complete"
      detour = nil
      if !preview.fetch(:zeros_ok) # the landed truthiness: nil at a phase-less boundary still refuses
        stage = :integrity
        stop_rule = "graph_invalid"
        event = "graph_invalid"
      elsif (firing = preview.fetch(:crossed_rules).find { |c| c.fetch(:routeable) })
        stage = :stop_rule
        stop_rule = firing.fetch(:rule_id)
        event = firing.fetch(:event)
        detour = runner.send(:loop_detour_for, quest_row, phase, read_row.fetch(:matched_row), firing)
      end
      row = stage == :table ? read_row.fetch(:matched_row) : nil
      if stage != :table
        from = phase ? phase.fetch(:kind) : "briefing-init"
        adapter = RoutingOracle::Adapter.new(state)
        rows.each do |r|
          next unless runner.send(:row_applies?, r, from, event)
          next unless runner.send(:evaluate_guard, r.fetch(:guard), adapter)

          row = r
          break
        end
      end
      act = RoutingOracle.old_act(row, state, stage)
      [stage, stop_rule,
       stage == :integrity ? [] : RoutingOracle.advisories_of(preview), detour,
       row && row.fetch(:ordinal), row && row.fetch(:to_phase), row && row.fetch(:phase_kind_exit),
       act, preview.fetch(:zeros).values]
    end

    def minted_section(conn, minted)
      text = conn[:phases].where(id: minted[:id]).get(Sequel.lit("result::text"))
      text && JSON.parse(text).dig("section_review", "section")
    rescue JSON::ParserError
      nil
    end

    # The budget crossings (R19(iii)): two budget kinds on a settle and a decompose plant,
    # both stops — the builder reads the budgets from the QUEST COLUMNS (SR-01's process
    # override excepted) and the sweep routes through the real boundary. FULL builds (the
    # budget lands inside each savepoint — the dial derivation does not apply).
    def budget_cells(stats, walker, runner, rows, index:)
      BUDGETS.each do |budget|
        %w[settle decompose].each do |from|
          user_id, quest_id, boundary, = walker.mint_walker_quest(from, %w[FU])
          STOPS.each do |stop|
            walker.conn.transaction(savepoint: true) do
              walker.conn[:quests].where(id: quest_id).update(theta: "balanced", stop: stop)
              # the web budget's tool_calls hang off a session (the walker's own budget_cell
              # shape, stop_dial_walker_test.rb:1230); the other budgets are column/usage rows
              session_id = nil
              if budget == "web"
                session_id = walker.conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                                           phase_id: boundary, mode: "autonomous",
                                                           driver: "orchestrator", model: "test-model")
              end
              walker.plant_budget(quest_id: quest_id, boundary: boundary, budget: budget,
                                  session_id: session_id)
              config = runner.send(:read_config, walker.conn[:quests].where(id: quest_id).first)
              cell(stats, runner, walker.conn, config, rows,
                   walker.conn[:quests].where(id: quest_id).first,
                   walker.conn[:phases].where(id: boundary).first,
                   proof: budget == BUDGETS.first && from == "settle" && stop == STOPS.first,
                   index: index, label: "budget #{budget} #{from} #{stop}")
              stats[:proof_plants] += 1 if budget == BUDGETS.first && from == "settle" && stop == STOPS.first
              raise Sequel::Rollback
            end
          end
        end
      end
    end

    # A short decompose trace (R19(iii)): two traces, the fired continuation planted (the
    # walker's §S3.4 abstraction) and each step compared, to the terminus or four steps.
    def decompose_trace(stats, walker, runner, rows, max_steps: 4, index:)
      TRACE_STOPS.product(%w[balanced]).each do |stop, theta|
        _user_id, quest_id, boundary, = walker.mint_walker_quest("decompose", %w[FU])
        walker.conn.transaction(savepoint: true) do
          walker.conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
          config = runner.send(:read_config, walker.conn[:quests].where(id: quest_id).first)
          phase_id = boundary
          steps = 0
          loop do
            break if steps >= max_steps

            before = walker.conn[:phases].where(quest_id: quest_id).order(Sequel.desc(:id)).first[:id]
            cell(stats, runner, walker.conn, config, rows,
                 walker.conn[:quests].where(id: quest_id).first,
                 walker.conn[:phases].where(id: phase_id).first,
                 proof: steps.zero?, # the trace family's proof cell
                 index: index, label: "trace #{stop} θ=#{theta} step #{steps + 1}")
            stats[:proof_plants] += 1 if steps.zero?
            steps += 1
            newest = walker.conn[:phases].where(quest_id: quest_id).order(Sequel.desc(:id)).first
            break if newest[:id] == before || newest[:state] != "pending"

            phase_id = walker.plant_complete_phase(quest_id, newest[:kind])
          end
          raise Sequel::Rollback
        end
      end
    end

    # The section loop's real round: a plant with a draftable section at a synthesis boundary —
    # the loop-entry row mints the scoped draft round through the real boundary; the Decision's
    # target and scope name the same section the mint writes. The section-loop family's proof.
    def section_loop_cell(stats, walker, runner, rows, index:)
      t = SectionLoopFixtures.quest(walker.conn, theta: "balanced", stop: "scope-complete")
      now = Time.now
      q1 = SectionLoopFixtures.question(walker.conn, t, at: now - 54)
      q2 = SectionLoopFixtures.question(walker.conn, t, at: now - 53)
      SectionLoopFixtures.draft(walker.conn, t, q1, deliverable: "drafted prose for 1.1")
      boundary = SectionLoopFixtures.phase(walker.conn, t, "synthesis", at: now - 50)
      walker.conn.transaction(savepoint: true) do
        config = runner.send(:read_config, walker.conn[:quests].where(id: t[:quest_id]).first)
        cell(stats, runner, walker.conn, config, rows,
             walker.conn[:quests].where(id: t[:quest_id]).first, boundary,
             proof: true, index: index, label: "section-loop@synthesis")
        stats[:proof_plants] += 1
        raise Sequel::Rollback
      end
    ensure
      OrchestratorFixtures.cleanup(walker.conn, user_id: t[:user_id]) if t
    end
  end
end
