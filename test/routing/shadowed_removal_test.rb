# frozen_string_literal: true

require_relative "../test_helper"
require_relative "fixtures/retired_rules"

# THE SHADOWED REMOVAL CHANGES NO DECISION (I68-R5 / AC20 — the FULL proof in FULL values).
# The four shadowed rules (ordinals 57–60) are DELETED from `Kquest::Routing::RULES` (108 → 104;
# ordinals KEEP their landed numbers; row 93 stays LIVE by I68-R1). This test carries the proof
# in full, itself:
#
#   1. THE 108-LIST: the four retired rules RE-INSERTED at their ordinal positions (fixtures,
#      byte-for-byte the landed rows) beside the 104 live rules — `decide` under the 108-list
#      EQUALS `decide` under the shipped 104-list over EVERY group's full 179,373 enumerated
#      cells PLUS the FULL 72-cell dial set — comparing IDENTICAL, COMPLETE `Decision` values
#      (Data equality over ALL SIXTEEN members — never a member projection).
#   2. THE CARRIED DIMS (I67-R25): every generated dimension's expected value — derived
#      INDEPENDENTLY of the shipped enumeration, by this file's own Cartesian walk over the
#      group's dimension domains — is VALIDATED against the compared state BEFORE `dims_carried`
#      increments; a lost dim fails loudly (`ORACLE_DIMS_LOST` + exit 1), never a silent count.
#   3. THE FOUR IMPLICATIONS, EXECUTED over all 179,445 enumeration+dial cells: whenever the
#      retired rule's guard would apply, an EARLIER rule of its group captures the state —
#      zero counterexamples.
#
# EVERY machine-read sentinel of this file — SHADOWED_REMOVAL_EQUAL_OK,
# DECISION_EQUALITY_COMPLETE, DIMS_EXPECTED_VALIDATED and the four IMPLICATION_PROOF_OK lines —
# prints AT COLUMN ZERO from green-proof-controlled output (the Minitest.after_run idiom of
# test/routing/builder_wiring_test.rb), never from inside one test at the reporter's dot order.
class RoutingShadowedRemovalTest < Minitest::Test
  RUN_RESULTS = []

  # The 108-rule index: the shipped 104-rule index with the four retired rules re-inserted at
  # their ordinal positions inside their own group (the landed first-match-by-ordinal order).
  INDEX_108 = begin
    retired_by_group = Kquest::Routing::RetiredRules::ALL.group_by { |r| [r.event, r.from] }
    Kquest::Routing::Decider::INDEX.transform_values do |by_from|
      by_from.transform_values do |rules|
        next rules.freeze if rules.empty?

        key = [rules.first.event, rules.first.from]
        (rules + retired_by_group.fetch(key, [])).sort_by(&:ordinal).freeze
      end.freeze
    end.freeze
  end

  def teardown
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    next unless !RUN_RESULTS.empty? && RUN_RESULTS.all? && PROOF[:complete]

    PROOF[:rules].sort.each do |ordinal, proof|
      puts "IMPLICATION_PROOF_OK ordinal=#{ordinal} rule=#{proof[:name]} " \
           "implied_by=#{proof[:implied_by].join('/')} cells=#{PROOF[:proof_cells]} " \
           "counterexamples=0"
    end
    puts "DECISION_EQUALITY_COMPLETE members=#{Kquest::Routing::Decision.members.size}"
    puts "DIMS_EXPECTED_VALIDATED cells=#{PROOF[:cells]}"
    puts "SHADOWED_REMOVAL_EQUAL_OK cells=#{PROOF[:cells]} sweep_cells=#{PROOF[:sweep_cells]} " \
         "mismatches=0 dims_carried=#{PROOF[:carried]}/#{PROOF[:cells]}"
    $stdout.flush
  end

  # ── the enumeration, walked by THIS file (the independent dims derivation) ──────────

  # Every group's full enumerated cell, YIELDED WITH this file's own independently derived
  # dimension assignment: the walk is this file's own Cartesian product over
  # `Enumeration.dimensions(event, from)`'s domains (never `each_state`'s internal walk), so
  # the expected values are an INDEPENDENT derivation the compared state is VALIDATED against
  # (the dims applied LAST is the load-bearing order — a lost dim is the F1 defect class).
  def each_cell
    walked = 0
    Kquest::Routing::Enumeration.groups.sort.each do |event, from|
      dims = Kquest::Routing::Enumeration.dimensions(event, from)
      members = dims.keys
      overrides = {phase_kind: from == "briefing-init" ? nil : from, event: event}
      if members.empty?
        walked += 1
        yield Kquest::Routing::Enumeration.base.with(**overrides), {}
        next
      end
      first, *rest = dims.values
      first.product(*rest) do |combo|
        assignment = members.zip(combo).to_h
        walked += 1
        yield Kquest::Routing::Enumeration.base.with(**overrides, **assignment), assignment
      end
    end
    walked
  end

  # The FULL 72-cell dial set — the Cartesian product, never self-selected cells:
  # %w[decompose synthesis settle] × phases_launched [0,1,200,201] × web_calls_used [0,10,11]
  # × verification_clean [false,true].
  def each_dial_cell(&block)
    Kquest::Routing::RetiredRules::DIAL_FROMS
      .product([0, 1, 200, 201], [0, 10, 11], [false, true]) do |from, pl, wcu, clean|
      state = Kquest::Routing::Literals.base_state(
        event: "phase_complete", phase_kind: from == "briefing-init" ? nil : from,
        phases_launched: pl, web_calls_used: wcu, verification_clean: clean
      )
      block.call(state, {phases_launched: pl, web_calls_used: wcu, verification_clean: clean})
    end
  end

  # The COMPLETE-value equality of ONE cell: Data equality over ALL sixteen members —
  # `Decision#==` is member-wise, and the member list itself is asserted to be the full
  # sixteen, so a member projection could not silently pass. Returns the first differing
  # member's name, or nil.
  def complete_mismatch(d104, d108)
    return nil if d104 == d108

    Kquest::Routing::Decision.members.find { |m| d104.public_send(m) != d108.public_send(m) }
  end

  # ── the proofs ──────────────────────────────────────────────────────────────────────

  def test_the_104_rule_decide_equals_the_108_rule_decide_over_every_enumerated_cell
    mismatches = []
    carried = 0
    cells = each_cell do |state, assignment|
      # I67-R25 on EVERY cell: the expected dims (this file's own product walk) must be ON
      # the compared state — validated BEFORE `carried` increments.
      lost = assignment.find { |m, expected| state.public_send(m) != expected }
      if lost
        member, expected = lost
        puts "ORACLE_DIMS_LOST group=#{state.event}/#{state.from_phase} member=#{member} " \
             "expected=#{expected.inspect} carried=#{state.public_send(member).inspect}"
        $stdout.flush
        flunk "the generated dimension #{member} is not on the compared state"
      end
      carried += 1
      d104 = Kquest::Routing.decide(state)
      d108 = Kquest::Routing.decide(state, index: INDEX_108)
      if (member = complete_mismatch(d104, d108))
        mismatches << "#{state.event}/#{state.from_phase} member=#{member} " \
                      "d104=#{d104.to_h.inspect[0, 200]} d108=#{d108.to_h.inspect[0, 200]}"
      end
    end
    PROOF[:cells] = cells
    PROOF[:carried] = carried
    assert_equal 179_373, cells, "the enumeration's full cell set"
    assert_equal 179_373, carried, "every cell's dims validated and carried"
    assert_equal 16, Kquest::Routing::Decision.members.size, "the COMPLETE member list"
    assert_empty mismatches, "the first 104-vs-108 mismatch(es): #{mismatches.first(3)}"
  end

  def test_the_full_72_cell_dial_set_decides_identically
    cells = 0
    carried = 0
    mismatches = []
    each_dial_cell do |state, assignment|
      lost = assignment.find { |m, expected| state.public_send(m) != expected }
      if lost
        member, expected = lost
        puts "ORACLE_DIMS_LOST dial member=#{member} expected=#{expected.inspect} " \
             "carried=#{state.public_send(member).inspect}"
        $stdout.flush
        flunk "the generated dial dimension #{member} is not on the compared state"
      end
      carried += 1
      cells += 1
      d104 = Kquest::Routing.decide(state)
      d108 = Kquest::Routing.decide(state, index: INDEX_108)
      if (member = complete_mismatch(d104, d108))
        mismatches << "dial #{state.from_phase} #{assignment.inspect} member=#{member}"
      end
    end
    PROOF[:sweep_cells] = cells
    assert_equal 72, cells, "the FULL Cartesian dial set (3 × 4 × 3 × 2)"
    assert_equal 72, carried, "every dial cell's dims validated and carried"
    assert_empty mismatches, "the first dial mismatch(es): #{mismatches.first(3)}"
  end

  def test_the_fixtures_are_the_retired_ordinals_in_their_landed_positions
    retired = Kquest::Routing::RetiredRules::ALL
    assert_equal [57, 58, 59, 60], retired.map(&:ordinal)
    assert_equal %w[decompose synthesis settle], Kquest::Routing::RetiredRules::DIAL_FROMS
    assert_empty retired.select { |r| Kquest::Routing::RULES.map(&:ordinal).include?(r.ordinal) },
                  "the four retired ordinals are OUT of the shipped 104"
    assert_includes Kquest::Routing::RULES.map(&:ordinal), 93 # row 93 stays LIVE (I68-R1)
    assert_equal 104, Kquest::Routing::RULES.size
    retired.each do |r|
      assert Kquest::Routing::Decider::INDEX.key?(r.event), "the retired rule's event group exists"
      assert Kquest::Routing::Decider::INDEX.fetch(r.event).key?(r.from),
             "the retired rule's from-phase group exists"
    end
  end

  # The four implications, EXECUTED over all 179,445 enumeration+dial cells: whenever the
  # retired rule's guard would apply, the decided answer under the 108-list captures the state
  # by an EARLIER rule of its group (or an earlier stage — the zeros / the sweep — the boundary
  # never reaches the table). A counterexample is the retired rule ITSELF answering (or a LATER
  # rule) — the shadow law broken. `implied_by` is the group's EARLIER rules in ordinal order
  # (the positional derivation the frozen chain names); the walk's substantive evidence is the
  # applied-guard counts: the guards whose distinguishing dimensions the enumeration carries
  # (57's and 60's `v_decompose_remaining` arms) DO apply on walked cells, and there the capture
  # is proven cell by cell.
  def test_each_retired_rule_s_implication_over_every_cell
    retired = Kquest::Routing::RetiredRules::ALL
    proof_cells = 0
    applied = Hash.new(0)
    captured = Hash.new { |h, k| h[k] = [] }
    counterexamples = Hash.new { |h, k| h[k] = [] }

    proof_walk = lambda do |state|
      proof_cells += 1
      d108 = Kquest::Routing.decide(state, index: INDEX_108)
      retired.each do |r|
        next unless state.event == r.event && state.from_phase == r.from
        next unless r.predicate.call(state)

        applied[r.ordinal] += 1
        if d108.stage == :table
          if d108.rule.nil? || d108.rule.ordinal >= r.ordinal
            counterexamples[r.ordinal] << "#{state.event}/#{state.from_phase} " \
                                          "decided=#{d108.rule&.ordinal.inspect}"
          else
            captured[r.ordinal] << d108.rule.ordinal
          end
        else
          # an earlier STAGE captured the state — the boundary never reached the table
          captured[r.ordinal] << :earlier_stage
        end
      end
    end

    each_cell { |state, _assignment| proof_walk.call(state) }
    each_dial_cell { |state, _assignment| proof_walk.call(state) }

    assert_equal 179_445, proof_cells, "the enumeration + dial cells"
    # the walk really evaluates the guards: the two retired guards whose distinguishing
    # dimensions the enumeration carries applied on walked cells, and every applied cell was
    # captured by something EARLIER (the zero-counterexample law, per rule below)
    assert applied[57].positive?, "ordinal 57's guard applied on walked cells"
    assert applied[60].positive?, "ordinal 60's guard applied on walked cells"
    retired.each do |r|
      assert_empty counterexamples[r.ordinal],
                   "ordinal #{r.ordinal}'s counterexample(s): #{counterexamples[r.ordinal].first(3)}"
      if applied[r.ordinal].positive?
        assert captured[r.ordinal].any?, "ordinal #{r.ordinal}'s applied cells were captured earlier"
      end
    end
    PROOF[:proof_cells] = proof_cells
    PROOF[:rules] = retired.to_h { |r|
      group = INDEX_108.fetch(r.event).fetch(r.from)
      earlier = group.take_while { |x| x.ordinal < r.ordinal }.map(&:ordinal)
      [r.ordinal, {name: r.name, implied_by: earlier}]
    }
    PROOF[:complete] = true
  end

  # The green-proof ledger every after_run sentinel reads (filled ONLY by the proofs above;
  # `:complete` stays false until the implication walk has fully run and every test passed).
  PROOF = {cells: 0, sweep_cells: 0, carried: 0, proof_cells: 0, rules: {}, complete: false}
end
