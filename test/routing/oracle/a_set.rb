# frozen_string_literal: true

require_relative "../oracle_support"

module RoutingOracle
  # SET (a) — every (from-phase, event) group, the EXHAUSTIVE enumeration of the dimensions
  # its guards reference (F-REF-2's measured domains, Enumeration.dimensions), the sweep's own
  # dimensions ROTATED through the cells (the reference's rotation, with the R7 budget 0 = OFF
  # arms encoded the BUILDER'S way: a nil budget field, a nil tuple threshold — never 0).
  #
  # SET (s) lives BESIDE (a) in this file: the fence names three set files for the SPEC's four
  # sets (the fold is a named deviation in the lane report) — the sweep's own dimensions
  # exhaustively crossed (zeros × cap × three budgets × attempts × context × stall × absent ×
  # streak) at decompose, synthesis, settle and briefing-init, both stops, both budget modes.
  module SetA
    L = Kquest::Routing::Literals
    STOPS = Kquest::Routing::Enumeration::VOCAB.fetch(:quest_stop).freeze

    # The base_state's OWN fields (the tuple must read the WHOLE literal field set — base ⊕
    # combo ⊕ the dims assignment — never the combo alone, or a budget left unset reads the
    # tuple default while the state's field reads OFF).
    BASE_FIELDS = L.base_state.members.zip(L.base_state.deconstruct).to_h.freeze

    # The sweep rotation: cap, the three budgets (crossing AND OFF), attempts, the context
    # wall, the composite's three arms, the streak, the churn stop, the zeros — plus the
    # crossing arms of the three consumed-caps' guards (the remediate/drain/level RHS keys).
    SWEEP_ROTATION = [
      {}, {bare_claims: 1}, {unreferenced: 1}, {dual_arm_claims: 1}, {under_parented: 1},
      {phases_launched: 199}, {phases_launched: 200}, {phases_launched: 201},
      {quest_web_call_budget: 10, web_calls_used: 9}, {quest_web_call_budget: 10, web_calls_used: 10},
      {quest_web_call_budget: 10, web_calls_used: 11}, {quest_web_call_budget: nil, web_calls_used: 500},
      {quest_token_budget: 1, tokens_used: 0}, {quest_token_budget: 1, tokens_used: 1},
      {quest_token_budget: nil, tokens_used: 9999},
      {quest_spend_budget_usd: BigDecimal("1"), spend_used_usd: BigDecimal("1")},
      {quest_spend_budget_usd: BigDecimal("1"), spend_used_usd: BigDecimal("1.01")},
      {quest_spend_budget_usd: nil, spend_used_usd: BigDecimal("99")},
      {phase_retry_cap: 3, phase_attempts: 3}, {phase_retry_cap: 3, phase_attempts: 4},
      {context_window_fraction: 0.99}, {context_window_fraction: 1.0}, {context_window_fraction: nil},
      {transcript_growth: 99, operator_absent: 3601}, {transcript_growth: 101, operator_absent: 3601},
      {transcript_growth: 99, operator_absent: 3599}, {transcript_growth: 101, operator_absent: 3599},
      {v_remediate_streak: 3, bare_claims: 2}, {v_remediate_streak: 4, bare_claims: 2},
      {quest_remediate_max_rounds: 4, v_remediate_streak: 3}, {quest_remediate_max_rounds: 4, v_remediate_streak: 4},
      {descent_drain_rounds_max: 3, drain_rounds_used: 2}, {descent_drain_rounds_max: 3, drain_rounds_used: 3},
      {quest_section_review_max_rounds: 3, v_level_defect_rounds: 2},
      {quest_section_review_max_rounds: 3, v_level_defect_rounds: 3},
      {phases_launched: 200, bare_claims: 1},
      {phases_launched: 200, web_calls_used: 11, quest_web_call_budget: 10},
      {web_calls_used: 11, quest_web_call_budget: 10, phase_attempts: 4, phase_retry_cap: 3},
      {context_window_fraction: 1.0, phases_launched: 200},
      {quest_stop: "churn"}, {quest_stop: "churn", phases_launched: 200}
    ].freeze

    # R25: the stop-rule tuple is computed over the CELL'S OWN merged field set (base ⊕ the
    # rotation point ⊕ the dims assignment), so SWEEP_ROTATION's per-entry precompute is
    # gone. The tuple is a pure function of the merged set's projection onto the members
    # the stop-rule machinery reads — derived here from the one homes, never a hand-typed
    # second list: Literals.stop_rules reads each STOP_RULE_ROWS config key (the threshold;
    # only those that are INVENTORY keys name a field) and each row's STOP_RULE_METRICS
    # member (the compared value); resolve_fields reads CONFIG_FIELD_DEFAULTS' four keys;
    # the landed 0 = OFF arm reads BUDGET_MEMBERS' three budget keys (their key-existence
    # is invariant here — BASE_FIELDS always carries every member). Memoised in STOP_TUPLES
    # by exactly that projection so the R22/R19 bound holds.
    STOP_RULE_KEY_MEMBERS = (
      L::STOP_RULE_ROWS.filter_map { |_id, key, *_| Kquest::Routing::Identifiers::MEMBERS[key] } +
      L::STOP_RULE_ROWS.filter_map { |id, *_| Kquest::Routing::Identifiers::MEMBERS[Kquest::Routing::Identifiers::STOP_RULE_METRICS.fetch(id)] } +
      BUDGET_MEMBERS.keys + RoutingOracle::CONFIG_FIELD_DEFAULTS.keys
    ).uniq.freeze

    STOP_TUPLES = {}

    module_function

    # The memoised tuple for a merged literal field set: the key is the projection onto
    # STOP_RULE_KEY_MEMBERS — the tuple cannot depend on anything else (stop_rules_for
    # resolves the four defaults, reads the rows' keys/metrics, applies the budget arm —
    # all inside the projection).
    def stop_tuple_for(fields)
      key = STOP_RULE_KEY_MEMBERS.map { |m| fields[m] }
      STOP_TUPLES[key] ||= RoutingOracle.stop_rules_for(fields)
    end

    def each_group_state(limit_groups = nil)
      n = 0
      Kquest::Routing::Enumeration.groups.each do |event, from|
        next if limit_groups && !limit_groups.include?([event, from])

        dims = Kquest::Routing::Enumeration.dimensions(event, from).keys
        # R23: the enumeration rides the fence's ONE base (the config fields at their
        # CONFIG_REP values). R25: the compared CELL is Enumeration.base ⊕ the rotation
        # point ⊕ THE DIMS ASSIGNMENT — the dims applied LAST, they are the cell's identity
        # (finding F1: the rotation layer alone re-resolved every member over BASE_FIELDS,
        # so the dims' VALUES never reached the compared states — their count did). The
        # assignment is read back off the state each_state yields (base.with(**overrides,
        # **assignment)), so each_state's arity stays compatible with every caller
        # (Inventory#scan_group, the teeth); the cell count stays 253,101 (R16).
        Kquest::Routing::Enumeration.each_state(event, from, Kquest::Routing::Enumeration.base) do |state|
          combo = SWEEP_ROTATION[n % SWEEP_ROTATION.size]
          n += 1
          assignment = dims.to_h { |m| [m, state.public_send(m)] }
          fields = BASE_FIELDS.merge(combo).merge(assignment)
          # event / phase_kind stay the enumeration's (overrides); every other field of the
          # STATE and the stop-rule tuple read the SAME merged field set — the four
          # default-keyed config fields resolve in both (the adapter's config_value and the
          # tuple's threshold must read the same number) — and the tuple is memoised
          # (STOP_TUPLES, keyed by the stop-rule-relevant projection) so the bound holds.
          yield state.with(**RoutingOracle.resolve_fields(fields).except(:event, :phase_kind),
                           stop_rules: stop_tuple_for(fields)), dims, assignment
        end
      end
    end

    # The comparison harness: → [cells, mismatches, raises, wrong_raises, seconds] and prints
    # the ORACLE[label] line. A landed raise (row 93's `= false`, R3) counts APART — it is a
    # mismatch only if the new side fails to answer the loud unmatched pause.
    def run(label:, rows:, runner:, index: Kquest::Routing::Decider::INDEX, limit_groups: nil,
            print: true, prefix: "ORACLE[#{label}]")
      stats = {cells: 0, mm_count: 0, samples: [], raises: 0, wrong_raises: 0, dims_ok: 0}
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      check = lambda do |state, dims, assignment = nil|
        stats[:cells] += 1
        # R25's regression guard on EVERY cell: the dims' values must be ON the compared
        # state (base ⊕ rotation ⊕ dims, dims last). A lost dim is the F1 defect again —
        # name the group and member, print, and let the rake exit 1 (this prints BEFORE
        # any ORACLE_OK).
        if assignment
          lost = assignment.find { |m, expected| state.public_send(m) != expected }
          if lost
            member, expected = lost
            $stdout.puts "ORACLE_DIMS_LOST group=#{state.event}/#{state.from_phase} " \
                         "member=#{member} expected=#{expected.inspect} carried=#{state.public_send(member).inspect}"
            $stdout.flush
            exit 1
          end
          stats[:dims_ok] += 1
        end
        decision = Kquest::Routing.decide(state, index: index)
        old = begin
          RoutingOracle.old_signature(rows, runner, state)
        rescue Kquest::Engine::Error => e
          raise unless e.message.include?("unresolvable")

          stats[:raises] += 1
          new = RoutingOracle.new_signature(decision)
          stats[:wrong_raises] += 1 unless RoutingOracle.raise_ok_tuple?(new)
          :raises
        end
        next if old == :raises

        new = RoutingOracle.new_signature(decision)
        next if new == old

        stats[:mm_count] += 1
        if stats[:samples].size < 25
          stats[:samples] << "#{prefix} cell ##{stats[:cells]} " \
                             "#{RoutingOracle.cell_name(state.event, state, Array(dims))}\n" \
                             "      old=#{old.inspect}\n      new=#{new.inspect}"
        end
      end
      yield check, limit_groups
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
      if print
        $stdout.puts format("%s groups=%d cells=%d mismatches=%d landed_raises=%d wrong_unresolvable=%d dims_carried=%d/%d seconds=%.2f",
                            prefix, limit_groups ? limit_groups.size : Kquest::Routing::Enumeration.groups.size,
                            stats[:cells], stats[:mm_count], stats[:raises], stats[:wrong_raises],
                            stats[:dims_ok], stats[:cells], seconds)
        $stdout.flush
      end
      [stats[:cells], {count: stats[:mm_count], samples: stats[:samples]}, stats[:raises],
       stats[:wrong_raises], seconds, stats[:dims_ok]]
    end
  end

  # SET (s) — the sweep's own dimensions exhaustively crossed.
  module SetS
    L = Kquest::Routing::Literals
    BUDGETS = %w[SR-02 SR-03 SR-04].freeze

    module_function

    def run(rows:, runner:, print: true)
      cells = 0
      mm_count = 0
      samples = []
      wrong = 0
      dims_ok = 0
      seconds = 0.0
      %w[decompose synthesis settle].product(["briefing-init"], SetA::STOPS).each do |from, _nil_from, stop|
        froms = from == "settle" ? [from, "briefing-init"] : [from]
        froms.each do |f|
          _c, mm, _r, wr, secs, carried = SetA.run(label: "s", rows: rows, runner: runner, print: false,
                                                   prefix: "ORACLE[s:#{f}/#{stop}]") do |check, _lg|
            [0, 1].repeated_permutation(10) do |bits|
              over = {phases_launched: bits[0].zero? ? 199 : 200, web_calls_used: 9 + bits[1] * 2,
                      tokens_used: bits[2], spend_used_usd: BigDecimal(bits[3].zero? ? "1" : "1.01"),
                      phase_attempts: 3 + bits[4], context_window_fraction: [nil, 0.99, 1.0][bits[5] + bits[6]],
                      transcript_growth: bits[7].zero? ? 99 : 101, operator_absent: bits[8].zero? ? 3599 : 3601,
                      v_remediate_streak: 3 + bits[9], bare_claims: bits[9], quest_stop: stop,
                      quest_web_call_budget: 10, quest_token_budget: 1, quest_spend_budget_usd: BigDecimal("1"),
                      phase_retry_cap: 3}
              # the same literal-space resolution as set (a) — the SAME memoised tuple
              # (SetA.stop_tuple_for, keyed by the stop-rule-relevant projection): the four
              # default-keyed config fields and the budget-OFF arm agree between the state
              # and its tuples
              fields = RoutingOracle.resolve_fields(over)
              base = L.base_state(**fields, stop_rules: SetA.stop_tuple_for(fields))
              [base,
               base.with(stop_rules: base.stop_rules.map { |r| BUDGETS.include?(r.rule_id) ? r.with(mode: "advisory") : r })]
                  .each do |state|
                # R25: the sweep's own fields are the cell's identity — the carried-dims
                # check reads the cell's assignment (over) off every compared state
                check.call(state.with(phase_kind: f == "briefing-init" ? nil : f), nil, over)
              end
            end
          end
          cells += _c
          mm_count += mm[:count]
          samples += mm[:samples]
          wrong += wr
          dims_ok += carried
          seconds += secs
        end
      end
      if print
        $stdout.puts format("ORACLE[s] cells=%d mismatches=%d landed_raises_apart=yes wrong_unresolvable=%d dims_carried=%d/%d seconds=%.2f",
                            cells, mm_count, wrong, dims_ok, cells, seconds)
        $stdout.flush
      end
      [cells, {count: mm_count, samples: samples}, wrong, seconds]
    end
  end
end
