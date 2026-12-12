# frozen_string_literal: true

require_relative "../test_helper"
require "bigdecimal"

# AC2 (the State half — lane `state`; the decide-lane half auto-arms below when
# lane `decide`'s constants land — the dispatch notes: this file is COMPLETE for
# both stages NOW, its lane-`decide` blocks guarded, each deferral printed as
# exactly one STATE_VALUE_DEFERRED line, never a silent skip).
#
#   two builds from the same literals are ==; #with changes one member and
#   leaves the original; `case state in {phase_kind: "synthesis"}`; every
#   nested collection frozen; no Struct under Kquest::Routing (constants
#   checked); F-REF-1 — value answers the literal words; STOP_RULE_ROWS ==
#   the stop rules AS CODE row for row; LITERAL_WORDS == the code law's
#   vocabularies' union; Decision is a value; decide runs with every
#   Sequel::Database#synchronize raising; WILDCARDS are the ONE home
#   (the runner's copy is retired); ExitLabels::ALL ⊆ Vocabulary::EXIT_LABELS
#   (the CHECK vocabulary is retired — the code law holds it now).
#
# The DATA_VALUE_OK marker prints (in Minitest.after_run) ONLY when every
# assertion that ran passed and the run had 0 failures and 0 errors.
class RoutingStateValueTest < Minitest::Test
  RUN_RESULTS = []

  # paths resolve from the REPO ROOT — the sibling idiom of identifier_map_test.rb
  ROOT = File.expand_path("../..", __dir__)

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all?
      puts "DATA_VALUE_OK"
      $stdout.flush
    end
  end

  def test_two_builds_from_the_same_literals_are_equal_frozen_and_pattern_matched
    a = Kquest::Routing::Literals.base_state
    b = Kquest::Routing::Literals.base_state
    assert_equal a, b, "two builds from the same literals are == (a value)"
    refute_equal a.object_id, b.object_id, "two builds, two objects"
    assert a.frozen?, "the State is frozen"
    assert a.stop_rules.frozen?, "the stop-rule tuple is frozen"
    assert a.stop_rules.all?(&:frozen?), "every StopRule is frozen"
    assert a.chapters_to_assemble.frozen?, "the nested collection is frozen"
    assert_kind_of Data, a, "State is a Data.define value"

    changed = a.with(phase_kind: "synthesis")
    assert_equal "synthesis", changed.phase_kind, "#with changes the one member"
    assert_equal "decompose", a.phase_kind, "#with leaves the original"
    matched = false
    case changed
    in { phase_kind: "synthesis" }
      matched = true
    end
    assert matched, "the State pattern-matches: case state in {phase_kind: \"synthesis\"}"
  end

  def test_no_struct_under_kquest_routing
    names = Kquest::Routing.constants
    bad = names.filter_map do |name|
      v = Kquest::Routing.const_get(name)
      next unless v.is_a?(Class)

      name if v < Struct
    end
    assert_empty bad, "no Struct under Kquest::Routing (Routing.constants checked)"
    nested = names.filter_map do |name|
      v = Kquest::Routing.const_get(name)
      next unless v.is_a?(Module) && v.respond_to?(:constants)

      v.constants.filter_map do |inner|
        w = v.const_get(inner)
        next unless w.is_a?(Class)

        "#{name}::#{inner}" if w < Struct
      end
    end.flatten
    assert_empty nested, "no Struct under Kquest::Routing's nested modules"
    assert Kquest::Routing::StopRule < Data, "StopRule is a Data.define value"
  end

  def test_value_answers_the_literal_words_the_landed_evaluator_resolves_to_themselves
    state = Kquest::Routing::Literals.base_state
    words = %w[depth balanced breadth scope-complete churn
               briefing-init decompose frontier-build descent descent-drain settle
               corroborate explore survey synthesis verification remediate
               accept defects chapter report]
    words.each do |word|
      assert_equal word, state.value(word),
                   "F-REF-1: the literal word #{word.inspect} answers itself"
    end
  end

  def test_literal_words_equal_the_landed_vocabularies_union
    # I68: the runner's literal constants are retired with the tables — the code law holds
    # the vocabularies now (Vocabulary::PHASE_KINDS, Theta::THETAS/STOPS); the verdict and
    # ladder-level words stay the landed evaluator's own frozen list
    assert_equal(
      (Kquest::Queries::Theta::THETAS + Kquest::Queries::Theta::STOPS +
       %w[briefing-init] + Kquest::Routing::Vocabulary::PHASE_KINDS +
       %w[accept defects chapter report]).sort,
      Kquest::Routing::LITERAL_WORDS.sort,
      "LITERAL_WORDS == Theta::THETAS+STOPS + briefing-init + Vocabulary::PHASE_KINDS " \
      "+ the review verdicts + the ladder levels (no drift)"
    )
    assert Kquest::Routing::LITERAL_WORDS.frozen?
    assert_empty Kquest::Routing::LITERAL_WORDS & Kquest::Routing::Vocabulary::FROM_PHASES.grep(/\Aany/),
                 "no wildcard word is a literal word (wildcards never compare as values)"
  end

  def test_adapter_answers_fields_thresholds_and_the_loud_raise
    state = Kquest::Routing::Literals.base_state(quest_theta: "depth",
                                                 quest_max_phases: BigDecimal("500"))
    assert_equal "depth", state.value("quest_theta"), "value answers a built field"
    assert_equal 0, state.value("bare_claims"), "value answers the zeros"
    assert_equal BigDecimal("500"), state.value("quest.max_phases"),
                 "an inventory config key answers its field"
    assert_equal BigDecimal("2700"), state.config_value("phase.wall_timeout_s"),
                 "config_value answers a stop rule's own threshold key"
    assert_equal BigDecimal("2700"), state.value("phase.wall_timeout_s"),
                 "value resolves a non-inventory threshold through the stop-rule tuple"
    assert_nil state.config_value("quest.web_call_budget"),
               "the neutral literal leaves the budget key nil (the 0 = OFF shape)"
    raise = assert_raises(Kquest::Engine::Error) { state.value("no_such_identifier") }
    assert_includes raise.message, "unresolvable guard identifier",
                    "the loud raise on an unknown identifier"
    raise93 = assert_raises(Kquest::Engine::Error) { state.value("false") }
    assert_includes raise93.message, "unresolvable guard identifier",
                    "row 93's RHS is the landed raise (R3), never a silent answer"
  end

  # I68: the seeded stop_rules TABLE is retired — the rows are the code law now. The law the
  # deleted table-read carried survives as the ONE-home equality: Literals::STOP_RULE_ROWS
  # (the shape every consumer reads) is StopRules::RAW row for row, defaults as BigDecimal.
  def test_stop_rule_rows_equal_the_stop_rules_code_law_row_for_row
    assert_equal(
      Kquest::Routing::StopRules::RAW.map { |r| [r[0], r[7], r[4], BigDecimal(r[3])] },
      Kquest::Routing::Literals::STOP_RULE_ROWS.map { |rid, key, op, d| [rid, key, op, BigDecimal(d)] },
      "Literals::STOP_RULE_ROWS == the code law's rows (id, config key, operator, default)"
    )
    assert_equal 19, Kquest::Routing::StopRules::ROWS.size, "19 rules, as landed"
    assert Kquest::Routing::StopRules::ROWS.all? { |r| r.default.is_a?(BigDecimal) },
           "every default is a BigDecimal (the numeric column's type)"
    assert_equal %w[SR-01] + (2..19).map { |n| format("SR-%02d", n) }, Kquest::Routing::StopRules::IDS,
                 "the rule ids are the frozen SR-01..SR-19 in rule order"
  end

  def test_stop_rule_tuples_read_in_rule_order_with_the_landed_modes
    fields = { phases_launched: 250, web_calls_used: 1500, tokens_used: 5, spend_used_usd: BigDecimal("2") }
    rules = Kquest::Routing::Literals.stop_rules(fields)
    assert_equal 19, rules.size, "19 tuples, in rule order"
    assert_equal %w[SR-01 SR-02 SR-03 SR-04 SR-05], rules.first(5).map(&:rule_id)
    assert_equal "SR-19", rules.last.rule_id
    assert_equal 250, rules.first.value, "SR-01's value is the state's metric"
    assert_equal BigDecimal("200"), rules.first.threshold, "SR-01's threshold is the seeded default"
    assert_equal "hard", rules[1].mode, "SR-02 (a budget line) is hard at the landed default"
    assert_equal "advisory", rules[4].mode, "SR-05 is advisory at the landed default"
    assert_equal BigDecimal("1400"), rules[1].threshold
  end

  # ── lane `decide`'s half: auto-arms when the constants land ──────────

  def test_lane_decide_constants
    if defined?(Kquest::Routing::Decision) && Kquest::Routing.respond_to?(:decide)
      d = Kquest::Routing.decide(Kquest::Routing::Literals.base_state)
      assert_operator Kquest::Routing::Decision, :<, Data, "Decision is a Data.define value (AC2)"
      assert_kind_of Kquest::Routing::Decision, d, "decide answers a Decision"
      assert d.frozen?, "the Decision is frozen"
      assert_equal d, Kquest::Routing.decide(Kquest::Routing::Literals.base_state),
                   "the Decision is a value (== by value)"
      stage = nil
      case d
      in { stage: Symbol => s }
        stage = s
      end
      assert_includes %i[integrity stop_rule table fallback], stage,
                      "the Decision pattern-matches on its stage"
    else
      puts "STATE_VALUE_DEFERRED Decision is a Data.define value (frozen, == by value, " \
           "pattern-matched through decide) — lane decide's constant is absent at this stage"
    end
  end

  def test_decide_completes_with_every_database_synchronize_raising
    if Kquest::Routing.respond_to?(:decide)
      db = conn
      original = db.method(:synchronize)
      db.define_singleton_method(:synchronize) { |*| raise "no query is possible" }
      d = nil
      begin
        d = Kquest::Routing.decide(Kquest::Routing::Literals.base_state)
      ensure
        db.define_singleton_method(:synchronize, original)
      end
      assert_kind_of Kquest::Routing::Decision, d,
                     "decide completes while every Sequel::Database#synchronize raises — no query is possible"
    else
      puts "STATE_VALUE_DEFERRED decide runs with every Sequel::Database#synchronize raising " \
           "(no query is possible) — lane decide's constant is absent at this stage"
    end
  end

  def test_wildcards_are_the_one_home
    # I68: the runner's WILDCARDS copy is retired — Kquest::Routing::WILDCARDS is the ONE
    # home, and the vocabulary derives FROM it: the from-phases are the wildcard expansion
    # plus the phase-less boundary and the wildcard words themselves
    wildcards = Kquest::Routing::WILDCARDS
    assert_equal %w[any-phase any-work-phase any-finisher-phase], wildcards.keys,
                 "the three landed wildcards, as landed"
    assert_equal Kquest::Routing::FROM_PHASES, wildcards.fetch("any-phase"),
                 "any-phase expands to the whole from-phase vocabulary"
    assert_equal((["briefing-init"] + Kquest::Routing::Vocabulary::PHASE_KINDS).sort,
                 wildcards.fetch("any-phase").sort,
                 "any-phase = the phase-less boundary + every stored kind (as a set)")
    assert_equal(%w[synthesis verification], wildcards.fetch("any-finisher-phase"),
                 "the finisher wildcard names exactly the two finisher kinds")
    assert_empty(wildcards.values.flatten.uniq - Kquest::Routing::Vocabulary::PHASE_KINDS - %w[briefing-init],
                 "every expansion is kinds (no word outside the vocabulary)")
    stray = Kquest::Routing::RULES.reject do |r|
      Kquest::Routing::FROM_PHASES.include?(r.from) || wildcards.key?(r.from)
    end.map(&:name)
    assert_empty stray, "every rule names a from-phase (a kind, the phase-less boundary, or a wildcard)"
  end

  def test_exit_labels_subset_of_the_vocabulary
    # I68: the CHECK vocabulary is retired with the table — the exit labels live in the code
    # law now (Vocabulary::EXIT_LABELS, the landed CHECK's list), and the rules' labels are a
    # subset of it (a superset: three landed labels no row ever used stay in the vocabulary)
    assert Kquest::Routing::ExitLabels::ALL.frozen?
    assert_empty(
      Kquest::Routing::ExitLabels::ALL - Kquest::Routing::Vocabulary::EXIT_LABELS,
      "ExitLabels::ALL ⊆ Vocabulary::EXIT_LABELS (the retired CHECK's list, as code)"
    )
    assert_equal 45, Kquest::Routing::Vocabulary::EXIT_LABELS.size,
                 "the vocabulary keeps the landed CHECK's 45 labels"
    assert_equal 42, Kquest::Routing::ExitLabels::ALL.size,
                 "the rules carry 42 of them (the printed table's own count)"
  end
end
