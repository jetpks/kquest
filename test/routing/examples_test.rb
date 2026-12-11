# frozen_string_literal: true

require_relative "../test_helper"
require "kquest/routing"

# THE NAMED EXAMPLES (I67 `quest-state`, AC11; re-aimed by I68 `router-cutover`) — the 60
# named boundaries as literal states, each [name, overrides, expected rule NAME (nil = the
# loud fallback / the briefing await), reason]. Since the cutover the expectation is THE
# FROZEN RECORD (test/routing/examples_record.rb — the landed reader's own answers, extracted
# at the pre-cutover tip through the seeded table): every example is REPLAYED against
# `decide` and must answer the record's (rule, target, exit) triple byte-for-byte — the
# landed table and the code law agree, or the replay names the divergence.
# PLUS the MUTATION TOOTH (I68): inverting one rule's predicate in a COPY of the decider's
# index (production's RULES/INDEX stay frozen) must make ≥ 1 NAMED example disagree with the
# record — the record is a tooth, not a snapshot.
class RoutingExamplesTest < Minitest::Test
  # marker honesty (hold §4 S4 / R24): EXAMPLES_OK prints ONLY from a fully green run of
  # THIS file — failures AND errors — through the sibling idiom (builder_wiring_test.rb).
  RUN_RESULTS = []

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  TOOTH = {}

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && TOOTH[:bites]
      puts "EXAMPLES_OK n=#{TOOTH[:n]}"
      puts "MUTATION_TOOTH_OK rule=cap-route bites=#{TOOTH[:bites]} first=#{TOOTH[:first]}"
      $stdout.flush
    end
  end

  L = Kquest::Routing::Literals
  DECIDE = Kquest::Routing.method(:decide)
  PICK = Kquest::Routing::SectionPick.new(address: "1.1", row_id: "d-1", revision: 1)

  # THE FROZEN RECORD, read as the TEXT it is: exactly 60 literal `  EXAMPLE <name> <rule>
  # <target> <exit>` lines (the shape examples_record_test.rb pins); `-` = the landed reader
  # matched NO row (the loud fallback / the briefing await).
  RECORD = File.readlines(File.expand_path("examples_record.rb", __dir__), chomp: true)
               .select { |l| l.match?(/^\s{2}EXAMPLE /) }
               .map { |l| l.strip.sub(/\AEXAMPLE /, "").split(" ").map { |w| w == "-" ? nil : w } }
               .freeze

  # the four default-keyed config fields resolve THE BUILDER'S WAY in literal space (the
  # seeded default when unset — the oracle's resolve_fields reading); otherwise the cap rows'
  # guards read a nil RHS where the sweep's tuple reads 200 and the example lies
  CONFIG_FIELD_DEFAULTS = {
    quest_max_phases: BigDecimal("200"), phase_retry_cap: BigDecimal("3"),
    engine_slow_stall_bytes: BigDecimal("100"), engine_unattended_pause_s: BigDecimal("3600")
  }.freeze

  def state(**over)
    L.base_state(**CONFIG_FIELD_DEFAULTS.merge(over) { |_k, a, b| a.nil? ? b : a })
  end

  # [name, overrides, expected rule name (the reason's prose), reason]
  EXAMPLES = [
    # ── the finding's two real boundaries (SR-01 at the cap crossing) ──────────────
    ["the-cap-crossing-shadows-rule-0",
     {phase_kind: "decompose", v_sections_to_draft: 98, phases_launched: 201},
     "cap-route",
     "the finding §4.2: at the decompose boundary with a draftable section (rule 44's own arm) " \
     "and the phase cap crossed, SR-01 fires BEFORE ordinal 44 loop-entry@decompose — the sweep " \
     "routes phase_cap through row 108 and the loop row never evaluates"],
    ["the-cap-crossing-shadows-the-return-row",
     {phase_kind: "synthesis", section_loop_detour: 1, phases_launched: 201},
     nil,
     "the finding §4.2's synthesis boundary: SR-01 fires BEFORE ordinal 80 section-loop-return; " \
     "phase_cap has NO row from a finisher phase — the sweep's own loud pause (P-NOREPORT)"],
    ["the-cap-crossing-routes-with-the-detour-carrier",
     {phase_kind: "decompose", v_sections_to_draft: 98, phases_launched: 201, phase_id: "p-42"},
     "cap-route",
     "the same crossing with a boundary phase: the decision carries the detour carrier " \
     "the landed detour reader attaches (return_to decompose — the interrupted boundary is a point the " \
     "quest returns to); the original match is loop-entry@decompose, no terminus exit"],

    # ── the walker arms: repeat ────────────────────────────────────────────────────
    ["repeat@settle", {phase_kind: "settle", v_settle_queue: 5}, "repeat@settle",
     "§S3.3a: the band's own queue still owes work — another round of it"],
    ["repeat@corroborate", {phase_kind: "corroborate", v_corroborate_queue: 3}, "repeat@corroborate",
     "the depth band repeats while owed lines stand"],

    # ── the θ hand-offs (the dial is the shape of attention, read at every boundary) ──
    ["theta-handoff.depth@settle",
     {phase_kind: "settle", quest_theta: "depth", v_corroborate_queue: 4}, "theta-handoff.depth@settle",
     "the drained settle band hands to corroborate under θ=depth"],
    ["theta-handoff.breadth@settle",
     {phase_kind: "settle", quest_theta: "breadth", v_explore_queue: 2}, "theta-handoff.breadth@settle",
     "the drained settle band hands to explore under θ=breadth"],
    ["theta-handoff.balanced@corroborate",
     {phase_kind: "corroborate", quest_theta: "balanced", v_settle_queue: 6}, "theta-handoff.balanced@corroborate",
     "the drained corroborate band hands back to settle under θ=balanced"],

    # ── the churn cascade: the map promote and the build return ───────────────────
    ["map-promote@settle",
     {phase_kind: "settle", quest_stop: "churn", v_survey_queue: 3}, "map-promote@settle",
     "under churn a drained band promotes to the library while the map stands"],
    ["build-return@settle",
     {phase_kind: "settle", v_unbuilt_chapters: 2}, "build-return@settle",
     "a drained band returns to the build while chapters stand unbuilt"],

    # ── the staged wait ────────────────────────────────────────────────────────────
    ["staged-wait@settle",
     {phase_kind: "settle", v_staged_proposals: 3}, "staged-wait@settle",
     "a staged proposal pauses the band (a staged row blocks a terminus, never work — D1)"],
    ["decompose.staged-wait",
     {phase_kind: "decompose", v_staged_proposals: 1}, "decompose.staged-wait",
     "the build's owed set is empty and a proposal stands: the ledgered pause"],

    # ── both termini at band shapes ───────────────────────────────────────────────
    ["queue-drained-exit@settle",
     {phase_kind: "settle"}, "queue-drained-exit@settle",
     "scope-complete and the queue drained: the route into synthesis (a route, not a stop)"],
    ["map-empty-exit@settle",
     {phase_kind: "settle", quest_stop: "churn"}, "map-empty-exit@settle",
     "churn and the map empty: the terminus with the blind-spot note"],
    ["map-empty-exit@survey",
     {phase_kind: "survey", quest_stop: "churn"}, "map-empty-exit@survey",
     "the library band's churn terminus (the map is what was never worked)"],
    ["queue-drained-exit@decompose",
     {phase_kind: "decompose"}, "decompose.queue-drained-exit",
     "nothing owed, the build done, scope-complete: the report is owed"],

    # ── the decompose cascade ─────────────────────────────────────────────────────
    ["build-loop.unmined",
     {phase_kind: "decompose", v_decompose_remaining: 3}, "build-loop.unmined",
     "the build loops while sources stand unmined"],
    ["owed-band.settle",
     {phase_kind: "decompose", quest_theta: "depth", v_settle_queue: 2}, "owed-band.settle",
     "I57: under θ=depth with no corroborate owed, the build yields to the OWED settle band " \
     "(the θ-band rows 45/46 precede it; the owed row is the θ-free arm)"],
    ["the-promote-shadows-the-build-gate-under-churn",
     {phase_kind: "decompose", quest_stop: "churn", v_survey_queue: 1, fb_eligible: true},
     "decompose.map-promote",
     "under churn with a standing survey row 50 promotes before the build gate — the four " \
     "rows the landed table carried between them (57–60) are RETIRED (the shadowed removal, " \
     "I68-R5): the DECISION follows the first-match chain, never the prose"],

    # ── the ladder and the section loop ───────────────────────────────────────────
    ["synthesis-with-a-draftable-section-but-no-row",
     {phase_kind: "synthesis", v_sections_to_draft: 2}, nil,
     "the loop-entry rows are the BANDS' own (ordinals 4/14/24/34/44); from synthesis the loop " \
     "is row 80's detour return alone — a draftable section with no detour carrier matches no " \
     "row and the loud fallback pauses (P-NOREPORT)"],
    ["section-loop-return-refires",
     {phase_kind: "synthesis", section_loop_detour: 1}, "section-loop-return",
     "R9: the boundary phase carries the detour carrier — the interrupted boundary RE-FIRES " \
     "through the real table (act refire, never a generic mint)"],
    ["section-recheck-enters-verification",
     {phase_kind: "synthesis", section_review_scope: true}, "section-recheck",
     "a scoped synthesis round rechecks its section in verification"],
    ["section-revise-reenter",
     {phase_kind: "synthesis", v_sections_to_revise: 1}, "section-revise-reenter",
     "owed revisions re-enter the loop before new reviews"],
    ["section-enter",
     {phase_kind: "synthesis", v_sections_to_review: 2}, "section-enter",
     "owed reviews enter verification's accept loop"],
    ["chapter-assemble",
     {phase_kind: "synthesis", v_chapters_to_assemble: 1}, "chapter-assemble",
     "the ladder: an owed chapter assembles into verification"],
    ["report-assemble",
     {phase_kind: "synthesis", v_report_to_assemble: 1}, "report-assemble",
     "the ladder: the report assembles when the chapters are done"],
    ["section-rearm",
     {phase_kind: "verification", section_review_scope: true, section_review_stale: true}, "section-rearm",
     "the scoped draft's revision moved after the arm read it: re-arm"],
    ["section-escalate",
     {phase_kind: "verification", section_review_scope: true, section_review_verdict: "defects",
      v_section_defect_rounds: 3, quest_section_review_max_rounds: 3}, "section-escalate",
     "the accept loop's cap: the ledgered pause with the pending revise minted before it"],
    ["section-revise",
     {phase_kind: "verification", section_review_scope: true, section_review_verdict: "defects",
      v_section_defect_rounds: 1, quest_section_review_max_rounds: 3}, "section-revise",
     "defects below the cap: the section returns to synthesis for revision"],
    ["section-return",
     {phase_kind: "verification", section_review_scope: true, section_review_verdict: "accept"}, "section-return",
     "accept: the next owed section enters (the review-return row)"],
    ["chapter-next",
     {phase_kind: "verification", section_review_level: "chapter", section_review_verdict: "accept",
      chapters_to_assemble: ["1"]}, "chapter-next",
     "a chapter round accepted: the next owed chapter assembles"],
    ["level-escalate",
     {phase_kind: "verification", section_review_level: "chapter", section_review_verdict: "defects",
      v_level_defect_rounds: 3, quest_section_review_max_rounds: 3}, "level-escalate",
     "I65 §S3: the level cap's ledgered pause, the next level round PRE-MINTED before it"],
    ["level-redraft",
     {phase_kind: "verification", section_review_level: "report", section_review_verdict: "defects",
      v_level_defect_rounds: 0, quest_section_review_max_rounds: 3}, "level-redraft",
     "a report-level defects round with nothing to re-open: the redraft"],
    ["report-bind",
     {phase_kind: "verification", section_review_level: "report", section_review_verdict: "accept",
      v_stale_standing: 1}, "report-bind",
     "the standing version went stale under an accepted report round: bind again"],

    # ── the termini ────────────────────────────────────────────────────────────────
    ["citation-coverage-exit",
     {phase_kind: "synthesis", citation_coverage: true}, "citation-coverage-exit",
     "the bound standing version's citations all resolve: route to verification"],
    ["verification-terminal",
     {phase_kind: "verification", verification_clean: true}, "verification-terminal",
     "the three zeros hold and the verification is clean: the quest completes (quest-done)"],
    ["mass-decay-primary",
     {phase_kind: "descent", mass_decay_sustained: true}, "mass-decay-primary",
     "the mass-decay primary: sustained decay over the window routes to synthesis"],
    ["drain-entry",
     {phase_kind: "descent", plateau_flat: true, v_frontier_open: 50, drain_rounds_used: 1,
      descent_drain_rounds_max: 3}, "drain-entry",
     "I06/R-064: the plateau opens the bounded endgame drain"],
    ["drain-plateau-cut",
     {phase_kind: "descent-drain", v_frontier_open: 8, drain_rounds_used: 3}, "drain-plateau-cut",
     "the drain's rounds exhausted with the frontier standing: the plateau-cut backstop"],
    ["drained-exit@descent-drain",
     {phase_kind: "descent-drain", v_frontier_open: 0}, "drained-exit@descent-drain",
     "the drained frontier exits the drain to synthesis (the loud marker's row)"],

    # ── the budgets (the crossing under both stops) ──────────────────────────────
    ["budget-pause@briefing-init",
     {phase_kind: nil, event: "budget_exhausted", quest_web_call_budget: 10, web_calls_used: 11}, "budget-pause@briefing-init",
     "SR-02's budget_exhausted at the briefing boundary routes through row 1: pause and present"],
    ["budget-pause@decompose-under-scope-complete",
     {phase_kind: "decompose", event: "budget_exhausted", quest_web_call_budget: 10,
      web_calls_used: 11}, "budget-pause@decompose",
     "row 56: a crossed budget at a work boundary under scope-complete PAUSES (the checkpoint)"],
    ["budget-routes-to-synthesis-under-churn",
     {phase_kind: "decompose", event: "budget_exhausted", quest_stop: "churn", quest_web_call_budget: 10,
      web_calls_used: 11}, "route-to-synthesis@any-work-phase",
     "the same crossing under churn: row 56's scope-complete clause fails and row 105 routes " \
     "the quest to synthesis (the stop decides pause vs route)"],
    ["budget-bind-route",
     {phase_kind: "synthesis", event: "budget_exhausted", quest_spend_budget_usd: 1,
      spend_used_usd: 2, v_bound_version: 0}, "budget-bind-route",
     "row 106: a crossed spend at a finisher with NO standing bound version routes to the " \
     "synthesis that binds the accepted set"],
    ["budget-pause@any-finisher-phase",
     {phase_kind: "verification", event: "budget_exhausted", quest_spend_budget_usd: 1,
      spend_used_usd: 2, v_bound_version: 1}, "budget-pause@any-finisher-phase",
     "row 107: a crossed spend at a finisher WITH a bound version pauses (nothing left to bind)"],
    ["budget-off-never-fires",
     {event: "budget_exhausted", quest_token_budget: nil, tokens_used: 9_999},
     nil,
     "R7: a budget of 0 = OFF reads a NIL threshold — the sweep cannot cross and the guard's " \
     "RHS resolves nil, comparing false; from briefing-init the boundary awaits"],

    # ── the cap rows ──────────────────────────────────────────────────────────────
    ["cap-pause",
     {phase_kind: nil, event: "phase_cap", phases_launched: 250}, "cap-pause",
     "the phase cap at the briefing boundary pauses and presents"],
    ["cap-checkpoint-pause@explore-through-the-sweep",
     {phase_kind: "explore", event: "phase_complete", phases_launched: 201}, "cap-checkpoint-pause@explore",
     "SR-01 fires and routes phase_cap; from explore under scope-complete the CHECKPOINT row 33 " \
     "pauses (the sweep routes through the table's own row)"],
    ["cap-route",
     {phase_kind: "settle", event: "phase_cap", phases_launched: 250, quest_stop: "churn"}, "cap-route",
     "row 108: the cap at a work phase under churn routes to synthesis"],

    # ── the stop-routed events ────────────────────────────────────────────────────
    ["transcript-ceiling-pause",
     {event: "transcript_ceiling", context_window_fraction: 1.0}, "transcript-ceiling-pause",
     "SR-16 at the context wall: on a finisher the session ends and the quest pauses"],
    ["slow-stall-pause",
     {event: "slow_stall_unattended", transcript_growth: 99, engine_slow_stall_bytes: 100,
      stall_window_s: 1200, operator_absent: 3601, engine_unattended_pause_s: 3600}, "slow-stall-pause",
     "the composite: growth under the floor over the window while the operator is absent"],
    ["retry-cap-pause",
     {event: "retry_cap_exhausted", phase_attempts: 4, phase_retry_cap: 3}, "retry-cap-pause",
     "SR-08: honestly failed attempts exhausted the cap — pause and present"],

    # ── the integrity stage ───────────────────────────────────────────────────────
    ["graph-remediate",
     {event: "graph_invalid", phase_kind: "decompose", bare_claims: 2, v_remediate_streak: 2,
      quest_remediate_max_rounds: 4}, "graph-remediate",
     "the zeros refuse below the remediate cap: a remediate round is minted (resumes decompose)"],
    ["stop-loud",
     {event: "graph_invalid", phase_kind: "decompose", bare_claims: 2, v_remediate_streak: 4,
      quest_remediate_max_rounds: 4}, "stop-loud",
     "the zeros refuse at the FIFTH consecutive refusal: the loud stop (never a silent loop)"],

    # ── the remediated returns ────────────────────────────────────────────────────
    ["remediated-return.decompose",
     {phase_kind: "remediate", resumes_kind: "decompose"}, "remediated-return.decompose",
     "I01 DR-32: the remediate round returns to a new round of the refused kind"],
    ["remediate-falls-through-to-the-loud-pause",
     {phase_kind: "remediate", resumes_kind: "survey"}, nil,
     "a remediate row whose result names a kind no return row reads: every resumes_kind clause " \
     "compares false — the loud fallback pauses (the landed reading, DR-32)"],

    # ── the briefing entry edges and the awaiting state ──────────────────────────
    ["entry-handoff.balanced",
     {phase_kind: nil, agenda_staged: true}, "entry-handoff.balanced",
     "the agenda staged and θ balanced: enter the settle band"],
    ["briefing-init-awaits-without-a-row",
     {phase_kind: nil}, nil,
     "no row matches a phase-less briefing boundary: :awaiting_briefing — the ONE legal " \
     "no-match (the operator is present by definition)"],
    ["rework-pause-is-unresolvable-in-the-landed-evaluator",
     {event: "verification_failed", verification_clean: false}, nil,
     "row 93, ADOPTED at the cutover (I68-R1): its predicate answers the intended route from a " \
     "verification boundary (test/routing/vocabulary_test.rb pins it); THIS example stands at a " \
     "decompose boundary, where verification_failed matches no row — the loud fallback pauses " \
     "(P-NOREPORT), exactly as the landed reader answered"],
    ["unmatched-pause-at-a-work-phase",
     {phase_kind: "decompose", event: "verification_failed"}, nil,
     "verification_failed has exactly ONE row and it is keyed to verification (row 93) — from " \
     "decompose nothing applies and the loud fallback pauses (P-NOREPORT)"]
  ].freeze

  # the record's (rule, target, exit) triple for one example, as decide answers it
  def decided_triple(overrides, index: Kquest::Routing::Decider::INDEX)
    d = DECIDE.call(state(**overrides), index: index)
    [d.rule&.name, d.target, d.exit]
  end

  def test_the_named_examples
    # the record IS the expectation: 60 lines, one per named example, in the EXAMPLES order
    assert_equal 60, RECORD.size, "the frozen record carries exactly 60 named examples"
    TOOTH[:n] = RECORD.size unless TOOTH[:n]
    assert_equal EXAMPLES.map(&:first), RECORD.map(&:first),
                 "the record's names are the named examples', in order"
    mismatches = []
    EXAMPLES.zip(RECORD).each do |(name, overrides, _expected, _reason), record|
      actual = decided_triple(overrides)
      mismatches << "#{name}: the record says #{record[1..].inspect}, decide answers " \
                    "#{actual.inspect}" if actual != record[1..]
      d = DECIDE.call(state(**overrides))
      if name == "the-cap-crossing-shadows-rule-0" || name == "the-cap-crossing-shadows-the-return-row"
        mismatches << "#{name}: the firing stop rule must be SR-01, got #{d.stop_rule.inspect}" unless d.stop_rule == "SR-01"
      end
      if name == "the-cap-crossing-routes-with-the-detour-carrier"
        unless d.detour.is_a?(Hash) && d.detour[:return_to] == "decompose"
          mismatches << "#{name}: the detour carrier is absent (#{d.detour.inspect})"
        end
      end
      if record[1].nil?
        unless d.act == :unmatched_pause || (overrides[:phase_kind].nil? && d.act == :await)
          mismatches << "#{name}: expected the loud fallback (or briefing-init's await), got #{d.act.inspect}"
        end
      end
      puts format("EXAMPLE %s -> %s (%s)", name, actual[0].inspect, d.act)
    end
    assert_empty mismatches, mismatches.join("\n")
    # every named rule the record answers is a rule of the code law (the record cannot name a
    # rule the table no longer carries — the retired four stay out)
    unknown = RECORD.filter_map { |r| r[1] }.uniq - Kquest::Routing::RULES.map(&:name)
    assert_empty unknown, "the record names no rule outside Kquest::Routing::RULES (#{unknown.inspect})"
    # every recorded target is a legal route target of the vocabulary (the to-phase CHECK's list)
    illegal = RECORD.filter_map { |r| r[2] }.uniq - Kquest::Routing::Vocabulary::TARGETS
    assert_empty illegal, "the record answers only Vocabulary::TARGETS targets (#{illegal.inspect})"
  end

  # THE MUTATION TOOTH: inverting ONE rule's predicate in a COPY of the decider's index must
  # make ≥ 1 NAMED example disagree with the frozen record — the replay is a test of the law,
  # never a snapshot of it. cap-route (ordinal 108) is the measured pick: the phase-cap sweep
  # routes through it at every work phase, three named examples ride it.
  def test_the_mutation_tooth_bites_on_a_named_example
    original = Kquest::Routing::Decider::INDEX
    mutated = original.transform_values do |by_from|
      by_from.transform_values do |rules|
        rules.map do |r|
          next r unless r.name == "cap-route"

          r.with(predicate: ->(s) { !r.predicate.call(s) }) # Rule is a frozen Data value — `.with` copies
        end
      end
    end
    assert original.frozen?, "production's INDEX stays frozen — only the copy is transformed"
    assert Kquest::Routing::RULES.find { |r| r.name == "cap-route" }.predicate.call(
      state(phase_kind: "settle", event: "phase_cap", phases_launched: 250, quest_stop: "churn")
    ), "production's cap-route still matches (the mutation touched only the copy)"

    bites = []
    EXAMPLES.zip(RECORD).each do |(name, overrides, _expected, _reason), record|
      bites << name if decided_triple(overrides, index: mutated) != record[1..]
    end
    assert_operator bites.size, :>=, 1, "the inverted predicate bites at least one NAMED example"
    # the sentinel's values, stashed for Minitest.after_run (column zero, green-run only)
    TOOTH[:bites] = bites.size
    TOOTH[:first] = bites.first
    TOOTH[:n] = RECORD.size
  end

  def test_the_finding_examples_name_their_reasons
    cap = EXAMPLES.find { |e| e[0] == "the-cap-crossing-shadows-rule-0" }
    refute_nil cap, "the finding's decompose boundary is an example"
    assert cap[3].include?("SR-01"), "the reason names SR-01"
    assert cap[3].include?("44"), "the reason names the shadowed ordinal"
    return_row = EXAMPLES.find { |e| e[0] == "the-cap-crossing-shadows-the-return-row" }
    assert return_row[3].include?("80"), "the reason names the shadowed return row"
  end
end
