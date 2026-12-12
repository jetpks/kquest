# frozen_string_literal: true

require_relative "../test_helper"
require "kquest/routing"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"

# THE VOCABULARIES AS CODE (I68 `router-cutover`, plan ruling 1 / superseded ruling 5) —
# the four lists the database's CHECK constraints used to encode are frozen Ruby constants
# now, and the constraints are replaced by THIS test: the stored `phases.kind` law (one row
# per kind plants successfully, inside a rollback — the CHECK is gone, the test holds the
# law), the stop-marker route labels the actuator/runner write (each a Vocabulary label),
# every RULES event/exit/from/target inside its list, the 19 frozen stop-rule ids — and the
# row-93 unit: the adopted `rework-pause@verification` route fires exactly when the
# verification is not clean (I68-R1), from the literals path, through `decide` directly.
class RoutingVocabularyTest < Minitest::Test
  RUN_RESULTS = []
  COUNTS = {}

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && COUNTS[:kinds]
      puts "VOCABULARY_OK kinds=#{COUNTS[:kinds]} exits=#{COUNTS[:exits]} " \
           "rules=#{COUNTS[:rules]} stop_rules=#{COUNTS[:stop_rule_count]}"
      $stdout.flush
    end
  end

  # the retired `ck_phases_kind`'s list, byte-for-byte in the landed order
  LANDED_KINDS = %w[decompose frontier-build descent synthesis verification descent-drain
                    settle corroborate explore survey remediate].freeze

  def test_the_phase_kind_vocabulary_is_the_landed_list_and_stores_every_kind
    kinds = Kquest::Routing::Vocabulary::PHASE_KINDS
    assert_equal LANDED_KINDS, kinds, "11 kinds, in the landed order (the retired CHECK's list)"
    assert_equal 11, kinds.size
    assert kinds.frozen?

    # the stored law, planted inside a rollback: ONE phases row per kind — every insert MUST
    # succeed (the CHECK is retired; the vocabulary test holds the law from here on)
    planted = []
    conn.transaction do
      t = SectionLoopFixtures.quest(conn)
      kinds.each do |kind|
        row = SectionLoopFixtures.phase(conn, t, kind)
        planted << row.fetch(:kind)
      end
      raise Sequel::Rollback
    end
    assert_equal kinds, planted, "every stored phases.kind plants (one row per kind, no refusal)"
    COUNTS[:kinds] = planted.size
  end

  # THE STOP MARKERS (the runner's loud row-shape arms, phase_runner.rb fire_transition):
  # a marker fires keyed on ROW SHAPE — the drain-entry arm, the descent-drain→synthesis
  # arm, map-empty-exit, staged-wait, section-escalate, level-escalate. Every route label a
  # planted marker carries is the rule's OWN exit label, so every marker label must be a
  # Vocabulary label — derived here from the RULES the marker arms key on, never hand-listed.
  def test_every_stop_marker_route_label_is_a_vocabulary_exit_label
    marker_exits = Kquest::Routing::RULES.select do |r|
      r.event == "phase_complete" &&
        (r.exit == "drain-entry" ||
         (r.from == "descent-drain" && r.to == "synthesis") ||
         %w[map-empty-exit staged-wait section-escalate level-escalate].include?(r.exit))
    end.map(&:exit).uniq
    labels = Kquest::Routing::Vocabulary::EXIT_LABELS
    assert_operator marker_exits.size, :>=, 5, "the marker arms name at least five labels"
    assert_empty marker_exits - labels,
                 "every stop-marker route label ⊆ Vocabulary::EXIT_LABELS (#{(marker_exits - labels).inspect})"
    COUNTS[:marker_exits] = marker_exits
  end

  def test_the_rules_vocabulary_is_inside_the_lists
    v = Kquest::Routing::Vocabulary
    events = Kquest::Routing::RULES.map(&:event).uniq
    exits = Kquest::Routing::ExitLabels::ALL
    targets = Kquest::Routing::RULES.map(&:to).uniq
    froms = Kquest::Routing::RULES.map(&:from).uniq
    assert_empty events - Kquest::Routing::Vocabulary::EVENTS,
                 "every RULES event ⊆ Vocabulary::EVENTS (#{(events - Kquest::Routing::Vocabulary::EVENTS).inspect})"
    assert_empty exits - Kquest::Routing::Vocabulary::EXIT_LABELS,
                 "every RULES exit ⊆ Vocabulary::EXIT_LABELS"
    assert_empty targets - Kquest::Routing::Vocabulary::TARGETS,
                 "every RULES target ⊆ Vocabulary::TARGETS"
    assert_empty froms - Kquest::Routing::Vocabulary::FROM_PHASES,
                 "every RULES from ⊆ Vocabulary::FROM_PHASES (wildcards included)"
    # the sentinels' own counts
    COUNTS[:exits] = Kquest::Routing::Vocabulary::EXIT_LABELS.size
    COUNTS[:rules] = Kquest::Routing::RULES.size
    COUNTS[:stop_rule_count] = Kquest::Routing::StopRules::IDS.size
    assert_equal [45, 104, 19], [COUNTS[:exits], COUNTS[:rules], COUNTS[:stop_rule_count]],
                 "45 exit labels, 104 rules, 19 stop rules (the DECIDE law's own counts)"
  end

  def test_the_stop_rule_ids_are_the_frozen_nineteen
    expected = (1..19).map { |n| format("SR-%02d", n) }
    assert_equal expected, Kquest::Routing::StopRules::IDS, "the frozen SR-01..SR-19, in rule order"
    assert_equal Kquest::Routing::StopRules::IDS, Kquest::Routing::Vocabulary::STOP_RULE_IDS,
                 "Vocabulary::STOP_RULE_IDS is the ONE list (no second copy)"
  end

  # THE ROW-93 UNIT (I68-R1 — the gate's name, exact): at a verification boundary whose
  # verification FAILED, the adopted rework-pause route fires through the table stage; the
  # LITERALS path (base_state → decide, no connection) answers the same Decision.
  def test_rework_pause_fires_when_verification_is_not_clean
    state = Kquest::Routing::Literals.base_state(event: "verification_failed",
                                                 phase_kind: "verification",
                                                 verification_clean: false)
    d = Kquest::Routing.decide(state)
    assert_equal :table, d.stage, "row 93 fires at the TABLE stage (the boundary's own match)"
    assert_equal :pause, d.act, "the rework pause is a ledgered pause"
    assert_equal "paused", d.target
    assert_equal "rework-pause", d.exit
    assert_equal "rework-pause@verification", d.rule.name, "the rule object's .name"
    assert_equal 93, d.ordinal, "row 93's landed ordinal"
    assert_equal "verification_failed", d.event
    # the SAME answer through the literals path directly — the gate's own call shape
    direct = Kquest::Routing.decide(
      Kquest::Routing::Literals.base_state(event: "verification_failed",
                                           phase_kind: "verification",
                                           verification_clean: false)
    )
    assert_equal d, direct, "the literals path answers the same Decision (Data equality)"

    # the clean arm: the boundary's OWN event finds no row with a clean verification (row 93's
    # predicate is the not-clean clause alone — the loud fallback pauses); the LANDED
    # verification-terminal row completes the quest at the phase_complete boundary
    clean_failed_event = Kquest::Routing.decide(
      Kquest::Routing::Literals.base_state(event: "verification_failed",
                                           phase_kind: "verification",
                                           verification_clean: true)
    )
    assert_equal :unmatched_pause, clean_failed_event.act,
                 "verification_clean = true does NOT fire row 93 (its predicate is the not-clean clause)"
    terminal = Kquest::Routing.decide(
      Kquest::Routing::Literals.base_state(event: "phase_complete",
                                           phase_kind: "verification",
                                           verification_clean: true)
    )
    assert_equal :table, terminal.stage
    assert_equal :complete, terminal.act, "verification-terminal's row, as landed"
    assert_equal "quest-done", terminal.target
    assert_equal "verification-terminal", terminal.exit
    assert_equal 92, terminal.ordinal, "verification-terminal's landed ordinal"
  end
end
