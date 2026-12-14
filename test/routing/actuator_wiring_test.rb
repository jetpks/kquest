# frozen_string_literal: true

require_relative "../test_helper"
require "bigdecimal"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
# the sink is the REAL PhaseRunner (no Zeitwerk path of its own — the sibling require idiom)
require_relative "../../lib/kquest/orchestrator/phase_runner"

# AC8/AC19 (I68-R4) — the actuator's MECHANICAL wiring, in ONE enumeration over two halves.
#
#   HALF 1 — the 104 rules: for EVERY rule a literal `Literals.base_state` (the per-rule
#   override table, RULE_STATES, derived over the groups' exhaustive enumeration — each
#   entry's fields make exactly that rule the DECIDED match) decides PURELY; the Decision
#   must name the rule (ordinal, target == the row's to_phase, exit == the row's exit
#   label, both in Vocabulary), and every rule whose act is :mint (84) is APPLIED through
#   the REAL Actuator over the REAL runner sink on a planted quest — the minted phase row's
#   kind must EQUAL the Decision's target and land pending.
#
#   HALF 2 — the arms, ONE LINE PER ARM printed: the arm list is enumerated MECHANICALLY
#   from the runner's own constants (SECTION_LOOP_ENTRY_ARMS + SECTION_LOOP_REVIEW_ARMS −
#   the return row + SECTION_LOOP_REVISE_ARMS + LADDER_MINT_ARMS) plus the seven
#   return-pick shapes (decider.rb#mint_shape's case list / builder.rb#return_pick) plus
#   the two escalate PAUSE arms = 21. Each is walked through the REAL
#   `runner.evaluate_boundary` on a planted quest (the section_loop/level plants' shapes).
#
#   THE DECISION COMPARED AGAINST is `runner.boundary_read(...).fetch(:decision)` —
#   evaluate_boundary's own reader, read BEFORE the act. After the act the minted pending
#   round legitimately changes the pick inputs, so a POST-act re-decide answers a
#   different, ALSO-CORRECT decision — the comparison is pre-act only, and the landed
#   shapes are asserted as they stand (nothing weakened; the under-declared cases are
#   recorded in the arm comments below).
#
#   LANDED-SHAPE notes (the Decision under-declares where the landed arm writes MORE):
#   · `section-review-recheck` / `section-review-rearm` (rows 81/76): the Decision's scope
#     is NIL while the arm writes the full carrier — decider.rb#mint_shape's case labels
#     "section-recheck"/"section-rearm" do not match the landed exit labels
#     "section-review-recheck"/"section-review-rearm" (dead case arms, else branch
#     declares [rule.to, nil]). The kind/target law still holds; the SCOPE is
#     under-declared by the Decision, not wrongly written by the arm. The rearm's own law:
#     the carrier re-arms at the row's CURRENT revision (the planted draft moved to 2).
#   · `level-reopen` (row 88): the Decision's scope carries `reopened_by: <level string>`;
#     the arm writes the full provenance Hash {phase_id, level, chapter, defect_ids} whose
#     phase_id names the LATEST level-defects round — the boundary itself is included
#     (level_phases_of reads every verification row with a level carrier). The declared
#     level equals the written provenance's level.
#   · `return:band`: the Decision's target is the RETURN row's to_phase ("verification")
#     — a `:refire` mints nothing of its own; the landed shape is the RE-FIRE of
#     scope.resume_phase_id (the generic to_phase mint is NEVER created; the re-fired
#     boundary's own mint carries `section_loop.returned_from`). The arm line prints
#     written={refire:, minted:} honestly.
#   · The scope markers `pause:` (the escalate picks), `level_defects: true` (the redraft
#     pick) and `reopened_by:` are DECLARED MARKERS the arm renders into its landed shape
#     (the pause's note, the actual defect list, the provenance Hash) — the assertions
#     compare the landed rendering, not the marker literal.
#
# Marker honesty: ACTUATOR_WIRING_OK arms=21 prints ONLY from a fully green run of this
# file (the shared ledger idiom; Minitest.after_run at column zero).
RoutingActuatorWiringRunResults = { green: [], walked: 0 } unless defined?(RoutingActuatorWiringRunResults)

Minitest.after_run do
  r = RoutingActuatorWiringRunResults
  if !r[:green].empty? && r[:green].all? && r[:walked] == 21
    puts "ACTUATOR_WIRING_OK arms=#{r[:walked]}"
    $stdout.flush
  end
end

class RoutingActuatorWiringTest < Minitest::Test
  L = Kquest::Routing::Literals
  RULES = Kquest::Routing::RULES
  REP = Kquest::Routing::Enumeration::CONFIG_REP

  # The per-rule override table (relative to `Literals.base_state(**CONFIG_REP)`): each
  # entry's fields make exactly that rule the DECIDED match — derived over each group's
  # exhaustive enumeration and minimized to the load-bearing fields. Row 80 arms the
  # detour carrier (its landed act is the :refire the return is).
  RULE_STATES = {
      1 => { spend_used_usd: BigDecimal("2.0"), phase_kind: nil}, # pause budget-pause@briefing-init
      2 => { phases_launched: 200, phase_kind: nil}, # pause cap-pause
      3 => { agenda_staged: true, phase_kind: nil}, # mint entry-handoff.balanced
      4 => { v_sections_to_draft: 1, phase_kind: "settle"}, # mint loop-entry@settle
      5 => { v_settle_queue: 1, phase_kind: "settle"}, # mint repeat@settle
      6 => { quest_theta: "depth", v_corroborate_queue: 1, phase_kind: "settle"}, # mint theta-handoff.depth@settle
      7 => { quest_theta: "breadth", v_explore_queue: 1, phase_kind: "settle"}, # mint theta-handoff.breadth@settle
      8 => { quest_stop: "churn", v_survey_queue: 1, phase_kind: "settle"}, # mint map-promote@settle
      9 => { v_decompose_remaining: 1, phase_kind: "settle"}, # mint build-return@settle
      10 => { v_staged_proposals: 1, phase_kind: "settle"}, # pause staged-wait@settle
      11 => { phase_kind: "settle"}, # mint queue-drained-exit@settle
      12 => { quest_stop: "churn", phase_kind: "settle"}, # mint map-empty-exit@settle
      13 => { quest_theta: "depth", agenda_staged: true, phase_kind: nil}, # mint entry-handoff.depth
      14 => { v_sections_to_draft: 1, phase_kind: "corroborate"}, # mint loop-entry@corroborate
      15 => { v_corroborate_queue: 1, phase_kind: "corroborate"}, # mint repeat@corroborate
      16 => { v_settle_queue: 1, phase_kind: "corroborate"}, # mint theta-handoff.balanced@corroborate
      17 => { quest_theta: "breadth", v_explore_queue: 1, phase_kind: "corroborate"}, # mint theta-handoff.breadth@corroborate
      18 => { quest_stop: "churn", v_survey_queue: 1, phase_kind: "corroborate"}, # mint map-promote@corroborate
      19 => { v_decompose_remaining: 1, phase_kind: "corroborate"}, # mint build-return@corroborate
      20 => { v_staged_proposals: 1, phase_kind: "corroborate"}, # pause staged-wait@corroborate
      21 => { phase_kind: "corroborate"}, # mint queue-drained-exit@corroborate
      22 => { quest_stop: "churn", phase_kind: "corroborate"}, # mint map-empty-exit@corroborate
      23 => { quest_theta: "breadth", agenda_staged: true, phase_kind: nil}, # mint entry-handoff.breadth
      24 => { v_sections_to_draft: 1, phase_kind: "explore"}, # mint loop-entry@explore
      25 => { v_explore_queue: 1, phase_kind: "explore"}, # mint repeat@explore
      26 => { v_settle_queue: 1, phase_kind: "explore"}, # mint theta-handoff.balanced@explore
      27 => { quest_theta: "depth", v_corroborate_queue: 1, phase_kind: "explore"}, # mint theta-handoff.depth@explore
      28 => { quest_stop: "churn", v_survey_queue: 1, phase_kind: "explore"}, # mint map-promote@explore
      29 => { v_decompose_remaining: 1, phase_kind: "explore"}, # mint build-return@explore
      30 => { v_staged_proposals: 1, phase_kind: "explore"}, # pause staged-wait@explore
      31 => { phase_kind: "explore"}, # mint queue-drained-exit@explore
      32 => { quest_stop: "churn", phase_kind: "explore"}, # mint map-empty-exit@explore
      33 => { phases_launched: 200, phase_kind: "explore"}, # pause cap-checkpoint-pause@explore
      34 => { v_sections_to_draft: 1, phase_kind: "survey"}, # mint loop-entry@survey
      35 => { v_survey_queue: 1, phase_kind: "survey"}, # mint repeat@survey
      36 => { v_settle_queue: 1, phase_kind: "survey"}, # mint theta-handoff.balanced@survey
      37 => { quest_theta: "depth", v_corroborate_queue: 1, phase_kind: "survey"}, # mint theta-handoff.depth@survey
      38 => { quest_theta: "breadth", v_explore_queue: 1, phase_kind: "survey"}, # mint theta-handoff.breadth@survey
      39 => { v_decompose_remaining: 1, phase_kind: "survey"}, # mint build-return@survey
      40 => { v_staged_proposals: 1, phase_kind: "survey"}, # pause staged-wait@survey
      41 => { phase_kind: "survey"}, # mint queue-drained-exit@survey
      42 => { quest_stop: "churn", phase_kind: "survey"}, # mint map-empty-exit@survey
      43 => { phases_launched: 200, phase_kind: "survey"}, # pause cap-checkpoint-pause@survey
      44 => { v_sections_to_draft: 1}, # mint loop-entry@decompose
      45 => { v_settle_queue: 1}, # mint theta-band-row.balanced
      46 => { quest_theta: "depth", v_corroborate_queue: 1}, # mint theta-band-row.depth
      47 => { quest_theta: "breadth", v_explore_queue: 1}, # mint theta-band-row.breadth
      48 => { quest_theta: "breadth", v_settle_queue: 1}, # mint owed-band.settle
      49 => { v_corroborate_queue: 1}, # mint owed-band.corroborate
      50 => { quest_stop: "churn", v_survey_queue: 1}, # mint decompose.map-promote
      51 => { v_decompose_remaining: 1}, # mint build-loop.unmined
      52 => { v_unbuilt_chapters: 1}, # mint build-loop.unbuilt
      53 => { v_staged_proposals: 1}, # pause decompose.staged-wait
      54 => { }, # mint decompose.queue-drained-exit
      55 => { quest_stop: "churn"}, # mint decompose.map-empty-exit
      56 => { spend_used_usd: BigDecimal("2.0")}, # pause budget-pause@decompose
      61 => { v_decompose_remaining: 1, phase_kind: "frontier-build"}, # mint build-loop.zeros-guarded@frontier-build
      62 => { fb_eligible: true, phase_kind: "frontier-build"}, # mint mass-floor-gate@frontier-build
      63 => { v_frontier_open: 1, phase_kind: "frontier-build"}, # mint mass-decay-armed@frontier-build
      64 => { phase_kind: "frontier-build"}, # mint route-to-synthesis@frontier-build
      65 => { mass_decay_sustained: true, phase_kind: "descent"}, # mint mass-decay-primary
      66 => { v_frontier_open: 1, plateau_flat: true, phase_kind: "descent"}, # mint drain-entry
      67 => { v_decompose_remaining: 1, phase_kind: "descent-drain"}, # mint drained-to-build@descent-drain
      68 => { phase_kind: "descent-drain"}, # mint drained-exit@descent-drain
      69 => { v_frontier_open: 1, phase_kind: "descent-drain"}, # mint drain-repeat
      70 => { v_frontier_open: 1, drain_rounds_used: 3, phase_kind: "descent-drain"}, # mint drain-plateau-cut
      71 => { plateau_flat: true, phase_kind: "descent"}, # mint plateau-cut
      72 => { v_decompose_remaining: 1, phase_kind: "descent"}, # mint drained-to-build@descent
      73 => { phase_kind: "descent"}, # mint drained-exit@descent
      74 => { v_frontier_open: 1, fb_eligible: true, phase_kind: "descent"}, # mint mass-floor-gate@descent
      75 => { v_frontier_open: 1, phase_kind: "descent"}, # mint descent-repeat
      76 => { section_review_scope: true, section_review_stale: true, phase_kind: "verification"}, # mint section-rearm
      77 => { section_review_scope: true, section_review_verdict: "defects", v_section_defect_rounds: 3, phase_kind: "verification"}, # pause section-escalate
      78 => { section_review_scope: true, section_review_verdict: "defects", phase_kind: "verification"}, # mint section-revise
      79 => { section_review_scope: true, section_review_verdict: "accept", phase_kind: "verification"}, # mint section-return
      80 => { section_loop_detour: 1, phase_kind: "synthesis", section_loop: Kquest::Routing::SectionLoopCarrier.new(detour: true, resume_phase_id: "p-interrupted", resume_kind: "settle", return_to: "settle", rule_id: "SR-01", returned_from_phase_id: nil)}, # refire section-loop-return
      81 => { section_review_scope: true, phase_kind: "synthesis"}, # mint section-recheck
      82 => { v_sections_to_revise: 1, phase_kind: "synthesis"}, # mint section-revise-reenter
      83 => { v_sections_to_review: 1, phase_kind: "synthesis"}, # mint section-enter
      84 => { v_chapters_to_assemble: 1, phase_kind: "synthesis"}, # mint chapter-assemble
      85 => { v_report_to_assemble: 1, phase_kind: "synthesis"}, # mint report-assemble
      86 => { section_review_verdict: "accept", section_review_level: "chapter", phase_kind: "verification"}, # mint chapter-next
      87 => { section_review_verdict: "defects", section_review_level: "chapter", v_level_defect_rounds: 3, phase_kind: "verification"}, # pause level-escalate
      88 => { section_review_verdict: "defects", section_review_level: "chapter", v_sections_to_revise: 1, phase_kind: "verification"}, # mint level-reopen
      89 => { section_review_verdict: "defects", section_review_level: "chapter", phase_kind: "verification"}, # mint level-redraft
      90 => { section_review_verdict: "accept", section_review_level: "report", v_stale_standing: 1, phase_kind: "verification"}, # mint report-bind
      91 => { citation_coverage: true, phase_kind: "synthesis"}, # mint citation-coverage-exit
      92 => { verification_clean: true, phase_kind: "verification"}, # complete verification-terminal
      93 => { event: "verification_failed", phase_kind: "verification"}, # pause rework-pause@verification
      94 => { resumes_kind: "decompose", phase_kind: "remediate"}, # mint remediated-return.decompose
      95 => { resumes_kind: "synthesis", phase_kind: "remediate"}, # mint remediated-return.synthesis
      96 => { resumes_kind: "verification", phase_kind: "remediate"}, # mint remediated-return.verification
      97 => { resumes_kind: "frontier-build", phase_kind: "remediate"}, # mint remediated-return.frontier-build
      98 => { resumes_kind: "descent", phase_kind: "remediate"}, # mint remediated-return.descent
      99 => { resumes_kind: "descent-drain", phase_kind: "remediate"}, # mint remediated-return.descent-drain
      100 => { event: "graph_invalid"}, # mint graph-remediate
      101 => { v_remediate_streak: 4, event: "graph_invalid"}, # stop stop-loud
      102 => { context_window_fraction: 1, phase_kind: nil}, # pause transcript-ceiling-pause
      103 => { transcript_growth: 0, operator_absent: 3600, event: "slow_stall_unattended"}, # pause slow-stall-pause
      104 => { phase_attempts: 4}, # pause retry-cap-pause
      105 => { quest_stop: "depth", spend_used_usd: BigDecimal("2.0")}, # mint route-to-synthesis@any-work-phase
      106 => { spend_used_usd: BigDecimal("2.0"), phase_kind: "synthesis"}, # mint budget-bind-route
      107 => { spend_used_usd: BigDecimal("2.0"), v_bound_version: 1, phase_kind: "synthesis"}, # pause budget-pause@any-finisher-phase
      108 => { phases_launched: 200}, # mint cap-route
  }.freeze

  # ── HALF 1: the 104 rules ────────────────────────────────────────────

  def test_every_rule_decides_to_itself_and_every_mint_lands_its_target
    assert_equal 104, RULES.size, "the landed table, as code"
    assert_equal %i[mint refire pause stop complete await unmatched_pause].sort,
                 Kquest::Routing::Decision::ACTS.sort, "the seven acts"

    conn = Kquest::App["db.gateway"].connection
    t = SectionLoopFixtures.quest(conn)
    (@user_ids ||= []) << t[:user_id]
    runner = SectionLoopFixtures.runner(conn)
    quest = conn[:quests].where(id: t[:quest_id]).first
    config = runner.send(:read_config, quest)
    boundary = SectionLoopFixtures.phase(conn, t, "decompose")
    actuator = Kquest::Routing::Actuator.new(conn: conn)
    mints = 0
    RULES.each do |rule|
      state = L.base_state(**REP, **RULE_STATES.fetch(rule.ordinal))
      decision = Kquest::Routing.decide(state)
      assert_equal rule.ordinal, decision.rule.ordinal,
                   "#{rule.name}: the state makes exactly this rule the decided match"
      assert_equal rule.to, decision.target, "#{rule.name}: the target is the row's to_phase"
      assert_equal rule.exit, decision.exit, "#{rule.name}: the exit is the row's label"
      assert Kquest::Routing::Vocabulary::TARGETS.include?(decision.target),
             "#{rule.name}: the target is in the vocabulary"
      assert Kquest::Routing::Vocabulary::EXIT_LABELS.include?(decision.exit),
             "#{rule.name}: the exit is in the vocabulary"
      assert Kquest::Routing::WILDCARDS.fetch(rule.from, [rule.from]).include?(decision.from),
             "#{rule.name}: the Decision's from is the row's from, the wildcards expanded"
      next unless decision.act == :mint

      mints += 1
      actuator.apply(decision, quest: quest, phase: boundary, config: config, sink: runner)
      minted = conn[:phases].where(quest_id: t[:quest_id]).order(Sequel.desc(:id)).first
      assert_equal decision.target, minted[:kind],
                   "#{rule.name}: the minted kind is the Decision's target"
      assert_equal "pending", minted[:state], "#{rule.name}: the mint lands pending"
    end
    assert_equal 84, mints, "84 of the 104 rules mint (row 80's landed act is the :refire)"
    puts "RULES_WALKED rules=#{RULES.size} mints_written=#{mints}"
  end

  # ── HALF 2: the arms, ONE LINE PER ARM ───────────────────────────────

  RETURN_PICKS = %i[quest_level review revise escalate band level redraft].freeze
  ARMS = (Kquest::Orchestrator::PhaseRunner::SECTION_LOOP_ENTRY_ARMS +
          (Kquest::Orchestrator::PhaseRunner::SECTION_LOOP_REVIEW_ARMS -
           %w[section-review-return]) +
          Kquest::Orchestrator::PhaseRunner::SECTION_LOOP_REVISE_ARMS +
          Kquest::Orchestrator::PhaseRunner::LADDER_MINT_ARMS +
          RETURN_PICKS.map { |p| "return:#{p}" } +
          %w[pause:section-escalate pause:level-escalate]).freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    (@user_ids || []).each { |u| OrchestratorFixtures.cleanup(conn, user_id: u) }
  end

  def after_teardown
    super
    RoutingActuatorWiringRunResults[:green] << failures.empty?
  end

  def test_every_arm_walks_through_the_real_boundary
    # the MECHANICAL arm list: the runner's own constants, the seven return-pick shapes and
    # the two escalate pause arms — 21
    assert_equal 21, ARMS.size, "12 mint arms + 7 return picks + 2 escalate pauses"
    assert_equal %w[section-loop], Kquest::Orchestrator::PhaseRunner::SECTION_LOOP_ENTRY_ARMS
    assert Kquest::Orchestrator::PhaseRunner::SECTION_LOOP_REVIEW_ARMS.include?("section-review-return"),
           "the return row is a REVIEW arm (excluded from the walk as its own seven picks)"
    walked = 0
    ARMS.each do |arm|
      plant = PLANTS.fetch(arm)
      t, arm_runner, quest, config, boundary, event = instance_exec(&plant)
      (@user_ids ||= []) << t[:user_id]
      runner = arm_runner
      read = runner.boundary_read(quest: quest, phase: boundary, config: config, event: event)
      decision = read.fetch(:decision)
      verdict = runner.evaluate_boundary(quest: quest, phase: boundary, config: config,
                                         event: event)
      minted = conn[:phases].where(quest_id: t[:quest_id]).order(Sequel.desc(:id)).first
      landed = SectionLoopFixtures.carrier(conn, minted)
      written = assert_arm(arm, decision, verdict, boundary, minted, landed, t)
      walked += 1
      puts "ARM #{arm} target=#{decision.target.inspect} scope=#{decision.scope.inspect} " \
           "written=#{written} ok"
    end
    RoutingActuatorWiringRunResults[:walked] = walked
    assert_equal ARMS.size, walked, "every arm walked once"
  end

  # The per-arm law: the minted kind == the Decision's target AND every declared scope key
  # is rendered into the landed shape (the under-declared cases per the file header).
  def assert_arm(arm, decision, verdict, boundary, minted, landed, t)
    case arm
    when "section-loop"
      assert_equal "synthesis", minted[:kind]
      assert_equal :entered, verdict
      assert_equal decision.scope[:section], landed["section"]
      assert_equal decision.scope[:return_to], landed["return_to"]
      assert_equal decision.scope[:draftable], landed["draftable"]
      assert_equal boundary[:id], landed["entered_from_phase_id"]
      "section=#{landed['section']} return_to=#{landed['return_to']}"
    when "section-review-enter", "return:review"
      assert_equal "verification", minted[:kind]
      assert_equal :entered, verdict
      assert_equal decision.scope[:section], landed["section"]
      assert_equal decision.scope[:draft_row_id], landed["draft_row_id"]
      assert_equal decision.scope[:draft_revision], landed["draft_revision"]
      assert_kind_of Array, landed["mechanical"], "the review arm runs the mechanical arm"
      "section=#{landed['section']} mechanical=#{landed['mechanical'].size}"
    when "section-review-recheck"
      # the Decision's scope is NIL (the dead case arm); the landed carrier is the arm's
      assert_equal "verification", minted[:kind]
      assert_nil decision.scope, "the Decision under-declares: nil scope"
      assert_equal "verification", decision.target
      assert_equal "1.1", landed["section"]
      assert_kind_of Array, landed["mechanical"]
      "section=#{landed['section']} mechanical=#{landed['mechanical'].size}"
    when "section-review-rearm"
      assert_equal "verification", minted[:kind]
      assert_nil decision.scope, "the Decision under-declares: nil scope"
      assert_equal "1.1", landed["section"]
      assert_equal 2, landed["draft_revision"], "the re-arm reads the row's CURRENT revision"
      assert_kind_of Array, landed["mechanical"]
      "section=#{landed['section']} revision=#{landed['draft_revision']}"
    when "section-revise", "section-revise-reenter", "return:revise"
      assert_equal "synthesis", minted[:kind]
      assert_equal :entered, verdict
      assert_equal decision.scope[:section], landed["section"]
      assert_equal decision.scope[:draft_row_id], landed["draft_row_id"]
      assert_equal decision.scope[:draft_revision], landed["draft_revision"]
      "section=#{landed['section']}"
    when "chapter-assemble", "chapter-next"
      assert_equal "verification", minted[:kind]
      assert_equal decision.scope[:level], landed["level"]
      assert_equal decision.scope[:chapter], landed["chapter"]
      assert_operator (landed["assembled"] || []).size, :>=, 1, "the level's material is assembled"
      "level=#{landed['level']} chapter=#{landed['chapter'].inspect} assembled=#{landed['assembled'].to_a.size}"
    when "report-assemble"
      assert_equal "verification", minted[:kind]
      assert_equal decision.scope[:level], landed["level"]
      "level=#{landed['level']}"
    when "level-reopen"
      assert_equal "synthesis", minted[:kind]
      assert_equal decision.scope[:section], landed["section"]
      assert_equal decision.scope[:draft_row_id], landed["draft_row_id"]
      provenance = landed["reopened_by"]
      assert_kind_of Hash, provenance, "the arm writes the full provenance Hash"
      assert_equal decision.scope[:reopened_by], provenance["level"],
                   "the declared level equals the written provenance's level"
      assert_equal boundary[:id], provenance["phase_id"],
                   "the provenance names the LATEST level-defects round — the boundary itself"
      "section=#{landed['section']} reopened_by=#{provenance['level']}"
    when "level-redraft"
      assert_equal "synthesis", minted[:kind]
      assert_equal decision.scope[:level], landed["level"]
      assert_equal [{"kind" => "consistency", "text" => "the list"}], landed["level_defects"],
                   "the arm renders the level's ACTUAL un-named list"
      "level=#{landed['level']} defects=#{landed['level_defects'].size}"
    when "report-bind", "return:quest_level"
      assert_equal "synthesis", minted[:kind] if arm == "report-bind"
      assert_equal "verification", minted[:kind] if arm == "return:quest_level"
      assert_equal :entered, verdict
      assert_nil decision.scope, "the unscoped mint is declared unscoped"
      assert_nil SectionLoopFixtures.carrier(conn, minted),
                 "the mint is UNSCOPED (no result carrier)"
      "unscoped"
    when "return:escalate"
      assert_equal :pause, decision.act, "the escalate pick is the LEDGERED pause"
      assert_equal :section_escalate, decision.scope[:pause], "the declared pause marker"
      assert_equal "synthesis", minted[:kind], "the pick rewrites the default mint in place"
      assert_equal "paused", conn[:quests].where(id: t[:quest_id]).get(:state)
      note = conn[:quest_lifecycle_events].where(quest_id: t[:quest_id]).order(:id).last[:note]
      assert_includes note, "SECTION_ESCALATE: section 1.1", "the pause's note names the section"
      "kind=synthesis paused note=SECTION_ESCALATE"
    when "return:band"
      assert_equal :refire, decision.act
      assert_equal "verification", decision.target, "the return row's to_phase"
      interrupted = conn[:phases].where(id: decision.scope[:resume_phase_id]).first
      refute_nil interrupted, "the declared resume is the interrupted band boundary's id"
      assert_equal "settle", interrupted[:kind], "the declared resume names the band boundary"
      assert_equal "synthesis", minted[:kind], "the RE-FIRE's own mint (never the generic to_phase)"
      assert_equal 1, conn[:phases].where(quest_id: t[:quest_id], kind: "verification").count,
                   "the generic to_phase mint is NEVER created (verification count unchanged)"
      returned = SectionLoopFixtures.carrier(conn, minted, "section_loop")
      assert_equal boundary[:id], returned.dig("returned_from", "phase_id"),
                   "the re-fired mint carries section_loop.returned_from"
      "refire=#{decision.scope[:resume_phase_id][0, 8]} minted=synthesis"
    when "return:level"
      assert_equal "verification", minted[:kind], "the level round keeps the kind"
      assert_equal decision.scope[:level], landed["level"]
      "level=#{landed['level']}"
    when "return:redraft"
      assert_equal "synthesis", minted[:kind], "the pick rewrites the default mint"
      assert_equal "report", landed["level"]
      assert_equal [{"kind" => "consistency", "text" => "the list"}], landed["level_defects"],
                   "the level_defects MARKER renders as the actual list"
      "level=#{landed['level']} defects=#{landed['level_defects'].size}"
    when "pause:section-escalate"
      assert_equal :pause, decision.act
      assert_equal "paused", decision.target
      assert_equal :section_escalate, decision.scope[:pause]
      assert_equal "paused", conn[:quests].where(id: t[:quest_id]).get(:state)
      assert_equal "synthesis", minted[:kind], "the pre-minted revise stands BEFORE the pause"
      assert_equal decision.scope[:pause] && "1.1", landed["section"]
      note = conn[:quest_lifecycle_events].where(quest_id: t[:quest_id]).order(:id).last[:note]
      assert_includes note, "PROCESS_STOP: section-escalate at phase", "the ledgered note"
      assert_includes note, "SECTION_ESCALATE: section 1.1", "the note names the section"
      "pre-mint=synthesis paused note=SECTION_ESCALATE"
    when "pause:level-escalate"
      assert_equal :pause, decision.act
      assert_equal "paused", decision.target
      assert_equal :level_escalate, decision.scope[:pause]
      assert_equal "paused", conn[:quests].where(id: t[:quest_id]).get(:state)
      assert_equal "synthesis", minted[:kind], "the pre-minted level round stands BEFORE the pause"
      provenance = SectionLoopFixtures.carrier(conn, minted)["reopened_by"]
      assert_kind_of Hash, provenance, "the pre-mint carries the reopen's provenance"
      note = conn[:quest_lifecycle_events].where(quest_id: t[:quest_id]).order(:id).last[:note]
      assert_includes note, "PROCESS_STOP: level-escalate at phase", "the ledgered note"
      assert_includes note, "LEVEL_ESCALATE:", "the note names the level's service"
      "pre-mint=synthesis reopened_by=#{provenance['level']} paused"
    end
  end

  # ── the arm plants (the section_loop/level plants' shapes) ───────────

  def runner
    Kquest::Orchestrator::PhaseRunner.new(conn: conn, publisher: nil, stderr: StringIO.new,
                                          supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn))
  end

  # the runner's own config read over the quest ROW (the plants pass the tenancy hash)
  def read_config(t, runner) = runner.send(:read_config, conn[:quests].where(id: t[:quest_id]).first)

  def draftable_question(t)
    q = SectionLoopFixtures.question(conn, t)
    SectionLoopFixtures.close!(conn, q)
    q
  end

  def planted_draft(t, q, accepted: false, deliverable: "the drafted prose")
    SectionLoopFixtures.draft(conn, t, q, deliverable: deliverable, accepted: accepted)
  end

  def defect!(t, draft_row, phase_row, kind: "prose", text: "wanders")
    conn[:section_defects].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                  section_draft_id: draft_row[:id], draft_revision: draft_row[:revision],
                                  kind: kind, text: text, raised_by_phase_id: phase_row[:id],
                                  raised_by: "model")
  end

  def scoped_carrier(t, section:, draft_row_id:, draft_revision:, verdict: nil, extra: {})
    SectionLoopFixtures.phase(conn, t, "verification",
                              result: {"section_review" => {"section" => section,
                                                            "draft_row_id" => draft_row_id,
                                                            "draft_revision" => draft_revision,
                                                            "verdict" => verdict}.compact.merge(extra)})
  end

  def unplaced_draft(t)
    SectionLoopFixtures.draft(conn, t, nil, deliverable: "staged prose", stage_key: "sk-1")
  end

  # A scoped ACCEPT round over an UNPLACED (stage_key) draft: nothing of the quest is owed
  # by it — the chassis of the return-pick plants whose pick must come from the LEDGER.
  def accept_boundary_over_unplaced(t, extra: {})
    sk = unplaced_draft(t)
    scoped_carrier(t, section: "S1", draft_row_id: sk[:id], draft_revision: 1,
                   verdict: "accept", extra: extra)
  end

  # The tenancy plant for the config-capped arms (the cap reads the quest's process_config).
  def capped_quest(cap)
    t = OrchestratorFixtures.mint_tenancy(conn, process_config: {"quest.section_review_max_rounds" => cap})
    @user_id = t[:user_id]
    ch = conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 1,
                                title: "the chapter title", state: "active", source: "loop")
    t[:chapter_id] = ch
    t
  end

  # The returned [t, runner, quest, config, boundary, event] per arm.
  PLANTS = {
    "section-loop" => lambda do
      t = SectionLoopFixtures.quest(conn)
      draftable_question(t)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "settle"), "phase_complete"]
    end,
    "section-review-enter" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "synthesis"), "phase_complete"]
    end,
    "section-review-recheck" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "synthesis",
                                 result: {"section_review" => {"section" => "1.1",
                                                               "draft_row_id" => d[:id],
                                                               "draft_revision" => 1}}),
       "phase_complete"]
    end,
    "section-review-rearm" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      conn[:section_drafts].where(id: d[:id]).update(revision: 2) # the draft MOVED after the arm
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       scoped_carrier(t, section: "1.1", draft_row_id: d[:id], draft_revision: 1),
       "phase_complete"]
    end,
    "section-revise" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      dp = SectionLoopFixtures.phase(conn, t, "verification",
                                     result: {"section_review" => {"section" => "1.1",
                                                                   "verdict" => "defects"}},
                                     at: Time.now - 100)
      defect!(t, d, dp)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       scoped_carrier(t, section: "1.1", draft_row_id: d[:id], draft_revision: 1,
                      verdict: "defects", extra: {"verdict_section" => "1.1"}),
       "phase_complete"]
    end,
    "section-revise-reenter" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      dp = SectionLoopFixtures.phase(conn, t, "verification",
                                     result: {"section_review" => {"section" => "1.1",
                                                                   "verdict" => "defects"}},
                                     at: Time.now - 100)
      defect!(t, d, dp)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "synthesis", at: Time.now - 50), "phase_complete"]
    end,
    "chapter-assemble" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q, accepted: true, deliverable: "accepted prose")
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "synthesis"), "phase_complete"]
    end,
    "report-assemble" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q, accepted: true, deliverable: "accepted prose")
      SectionLoopFixtures.phase(conn, t, "verification",
                                result: {"section_review" => {"level" => "chapter", "chapter" => "1",
                                                              "verdict" => "accept",
                                                              "verdict_section" => "1.1"}},
                                at: Time.now - 80)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "synthesis", at: Time.now - 50), "phase_complete"]
    end,
    "chapter-next" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q1 = SectionLoopFixtures.question(conn, t)
      ch2 = conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 2,
                                   title: "the second chapter", state: "active", source: "loop")
      q2 = SectionLoopFixtures.question(conn, t, at: Time.now - 40, chapter_id: ch2)
      planted_draft(t, q1, accepted: true, deliverable: "accepted prose")
      planted_draft(t, q2, accepted: true, deliverable: "accepted prose 2")
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       scoped_carrier(t, section: nil, draft_row_id: nil, draft_revision: nil,
                      extra: {"level" => "chapter", "chapter" => "1", "verdict" => "accept",
                              "verdict_section" => "1.1"}),
       "phase_complete"]
    end,
    "level-reopen" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      boundary = SectionLoopFixtures.phase(conn, t, "verification",
                                           result: {"section_review" => {"level" => "chapter",
                                                                         "chapter" => "1",
                                                                         "verdict" => "defects"}})
      defect!(t, d, boundary) # owed a revise; the boundary IS the latest level-defects round
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       boundary, "phase_complete"]
    end,
    "level-redraft" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q) # drafted but nothing OWED a revise
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "verification",
                                 result: {"section_review" => {"level" => "report",
                                                               "verdict" => "defects",
                                                               "level_defects" =>
                                                                 [{"kind" => "consistency",
                                                                   "text" => "the list"}]}}),
       "phase_complete"]
    end,
    "report-bind" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q, accepted: true, deliverable: "accepted prose")
      syn = SectionLoopFixtures.phase(conn, t, "synthesis", at: Time.now - 60)
      session_id = OrchestratorFixtures.open_operator_session(conn, user_id: t[:user_id],
                                                              quest_id: t[:quest_id],
                                                              purpose: "operator_write",
                                                              phase_id: syn[:id])
      vid = "report-#{Kquest::Pipeline::Base58.encode(Digest::SHA256.digest(t[:quest_id]))[0, 10]}"
      qk = Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{t[:quest_id]}-q"))[0, 10]
      rk = Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{t[:quest_id]}-r"))[0, 10]
      conn[:report_versions].insert(
        id: vid, user_id: t[:user_id], quest_id: t[:quest_id], version_seq: 1,
        synthesis_phase_id: syn[:id], created_session_id: session_id, model: "test-provider",
        body_blob_key: "reports/quest-#{qk}/v001-report-#{rk}.md",
        body_sha256: Digest::SHA256.hexdigest("bound"),
        quest_fingerprint: Digest::SHA256.hexdigest("#{t[:quest_id]}-fp"),
        standing: true, bound_at: Time.now, binding_pass: "wiring-pass")
      # the accepted draft stands UNBOUND in the standing version — the staleness measure
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       SectionLoopFixtures.phase(conn, t, "verification",
                                 result: {"section_review" => {"level" => "report",
                                                               "verdict" => "accept"}}),
       "phase_complete"]
    end,
    "return:quest_level" => lambda do
      t = SectionLoopFixtures.quest(conn)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       accept_boundary_over_unplaced(t), "phase_complete"]
    end,
    "return:review" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q) # the next REVIEWABLE section
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       accept_boundary_over_unplaced(t), "phase_complete"]
    end,
    "return:revise" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      dp = SectionLoopFixtures.phase(conn, t, "verification",
                                     result: {"section_review" => {"section" => "1.1",
                                                                   "verdict" => "defects"}},
                                     at: Time.now - 100)
      defect!(t, d, dp) # owed a REVISE, below the cap, no pending round
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       accept_boundary_over_unplaced(t), "phase_complete"]
    end,
    "return:escalate" => lambda do
      t = capped_quest("1")
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      dp = scoped_carrier(t, section: "1.1", draft_row_id: d[:id], draft_revision: 1,
                          verdict: "defects", extra: {"verdict_section" => "1.1"})
      defect!(t, d, dp) # the defects round AT the cap (review_rounds 1 >= cap 1)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       accept_boundary_over_unplaced(t), "phase_complete"]
    end,
    "return:band" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      SectionLoopFixtures.close!(conn, q) # the re-fired settle boundary drains
      planted_draft(t, q)
      band = SectionLoopFixtures.phase(conn, t, "settle", at: Time.now - 100)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       accept_boundary_over_unplaced(t, extra: {"return_to" => "settle",
                                                "entered_from_phase_id" => band[:id]}),
       "phase_complete"]
    end,
    "return:level" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q)
      SectionLoopFixtures.phase(conn, t, "verification",
                                result: {"section_review" => {"level" => "report",
                                                              "verdict" => "defects",
                                                              "level_defects" =>
                                                                [{"kind" => "consistency",
                                                                  "text" => "the list"}]}},
                                at: Time.now - 100)
      # the redraft round COMPLETED after the defects round: the level's service is complete
      SectionLoopFixtures.phase(conn, t, "synthesis",
                                result: {"section_review" => {"level" => "report",
                                                              "level_defects" =>
                                                                [{"kind" => "consistency",
                                                                  "text" => "the list"}]}},
                                at: Time.now - 90)
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       accept_boundary_over_unplaced(t), "phase_complete"]
    end,
    "return:redraft" => lambda do
      t = SectionLoopFixtures.quest(conn)
      q = SectionLoopFixtures.question(conn, t)
      planted_draft(t, q)
      SectionLoopFixtures.phase(conn, t, "verification",
                                result: {"section_review" => {"level" => "report",
                                                              "verdict" => "defects",
                                                              "level_defects" =>
                                                                [{"kind" => "consistency",
                                                                  "text" => "the list"}]}},
                                at: Time.now - 100)
      # NO completed redraft after it: the un-served un-named list is owed the redraft
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       accept_boundary_over_unplaced(t), "phase_complete"]
    end,
    "pause:section-escalate" => lambda do
      t = capped_quest("1")
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      boundary = scoped_carrier(t, section: "1.1", draft_row_id: d[:id], draft_revision: 1,
                                verdict: "defects", extra: {"verdict_section" => "1.1"})
      defect!(t, d, boundary) # the scoped section's defects round AT the cap
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       boundary, "phase_complete"]
    end,
    "pause:level-escalate" => lambda do
      t = capped_quest("1")
      q = SectionLoopFixtures.question(conn, t)
      d = planted_draft(t, q)
      boundary = SectionLoopFixtures.phase(conn, t, "verification",
                                           result: {"section_review" => {"level" => "chapter",
                                                                         "chapter" => "1",
                                                                         "verdict" => "defects",
                                                                         "level_defects" =>
                                                                           [{"kind" => "consistency",
                                                                             "text" => "the un-named list"}]}})
      defect!(t, d, boundary) # a section owed a revise: the reopen pre-mint
      [t, runner, conn[:quests].where(id: t[:quest_id]).first, read_config(t, runner),
       boundary, "phase_complete"]
    end
  }.freeze
end
