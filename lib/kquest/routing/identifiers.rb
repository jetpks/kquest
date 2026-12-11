# frozen_string_literal: true

require "bigdecimal"
module Kquest
  module Routing
    # The inventory module — `Kquest::Routing::Identifiers`.
    module Identifiers
    # THE IDENTIFIER INVENTORY (I67 `quest-state`) — every value a routing decision
    # reads, by the name the landed guards and stop rules use. The map is PROVEN
    # TOTAL by `script/routing_identifiers.rb` (and `test/routing/identifier_map_test.rb`):
    # every identifier the ROUTING RULES' guard texts name (I68: the retired seed TSV's rows)
    # and every metric the 19 stop rules read is exactly one named State field — nothing else
    # decides. `kind` is the field's TYPE (the class the builder stores); `source`
    # names the reader the builder reads it through (the ONE existing reader).
    Field = Data.define(:member, :kind, :nilable, :source)

    INVENTORY = {
      # ── the three zeros (the integrity sweep) ──────────────────────────
      "bare_claims" => Field.new(member: :bare_claims, kind: :integer, nilable: false, source: "Queries::StatusSnapshot#status_fields"),
      "unreferenced" => Field.new(member: :unreferenced, kind: :integer, nilable: false, source: "Queries::StatusSnapshot#status_fields"),
      "dual_arm_claims" => Field.new(member: :dual_arm_claims, kind: :integer, nilable: false, source: "Queries::StatusSnapshot#status_fields"),
      "under_parented" => Field.new(member: :under_parented, kind: :integer, nilable: false, source: "Queries::StatusSnapshot#status_fields"),
      # ── the dials ──────────────────────────────────────────────────────
      "quest_theta" => Field.new(member: :quest_theta, kind: :string, nilable: false, source: "quests.theta"),
      "quest_stop" => Field.new(member: :quest_stop, kind: :string, nilable: false, source: "quests.stop"),
      "agenda_staged" => Field.new(member: :agenda_staged, kind: :boolean, nilable: false, source: "quest_sources ⋈ sources role=agenda"),
      "resumes_kind" => Field.new(member: :resumes_kind, kind: :string, nilable: true, source: "the boundary phase's kind, or a remediate row's result.resumes_kind"),
      "v_remediate_streak" => Field.new(member: :v_remediate_streak, kind: :integer, nilable: false, source: "phases — the trailing remediate rows"),
      # ── the band queues ────────────────────────────────────────────────
      "v_settle_queue" => Field.new(member: :v_settle_queue, kind: :integer, nilable: false, source: "Queries::SettleQueue#count"),
      "v_corroborate_queue" => Field.new(member: :v_corroborate_queue, kind: :integer, nilable: false, source: "Queries::CorroborateQueue#count"),
      "v_explore_queue" => Field.new(member: :v_explore_queue, kind: :integer, nilable: false, source: "Queries::ExploreQueue#count"),
      "v_survey_queue" => Field.new(member: :v_survey_queue, kind: :integer, nilable: false, source: "Queries::SurveyQueue#count"),
      "v_staged_proposals" => Field.new(member: :v_staged_proposals, kind: :integer, nilable: false, source: "Queries::StagedProposals#count"),
      # ── the build ──────────────────────────────────────────────────────
      "v_decompose_remaining" => Field.new(member: :v_decompose_remaining, kind: :integer, nilable: false, source: "Queries::StatusSnapshot#status_fields"),
      "v_unbuilt_chapters" => Field.new(member: :v_unbuilt_chapters, kind: :integer, nilable: false, source: "Queries::ChapterCoverage#count"),
      "v_frontier_open" => Field.new(member: :v_frontier_open, kind: :integer, nilable: true, source: "Queries::StatusSnapshot#status_fields"),
      "v_frontier_mass" => Field.new(member: :v_frontier_mass, kind: :number, nilable: true, source: "Queries::StatusSnapshot#status_fields"),
      "fb_eligible" => Field.new(member: :fb_eligible, kind: :boolean, nilable: false, source: "v_frontier_mass < quest.frontier_floor_mass ∧ rounds < quest.frontier_build_max"),
      "frontier_build_rounds_used" => Field.new(member: :frontier_build_rounds_used, kind: :integer, nilable: false, source: "phases kind=frontier-build"),
      "drain_rounds_used" => Field.new(member: :drain_rounds_used, kind: :integer, nilable: false, source: "phases kind=descent-drain"),
      "mass_decay_sustained" => Field.new(member: :mass_decay_sustained, kind: :boolean, nilable: false, source: "completed descent frontier_mass over descent.mass_decay_window"),
      "mass_decay_ratio" => Field.new(member: :mass_decay_ratio, kind: :number, nilable: true, source: "latest descent frontier_mass ÷ running peak"),
      "mass_decay_run" => Field.new(member: :mass_decay_run, kind: :integer, nilable: false, source: "trailing completed descent rounds at or below the cut"),
      "plateau_flat" => Field.new(member: :plateau_flat, kind: :boolean, nilable: false, source: "plateau_range ≤ descent.plateau_range_max"),
      "plateau_range" => Field.new(member: :plateau_range, kind: :integer, nilable: true, source: "max−min frontier_open over the plateau window"),
      "plateau_window_size" => Field.new(member: :plateau_window_size, kind: :integer, nilable: false, source: "max(10, ⌊completed descent rounds ÷ 2⌋)"),
      # ── the budget ─────────────────────────────────────────────────────
      "phases_launched" => Field.new(member: :phases_launched, kind: :integer, nilable: false, source: "phases count"),
      "phase_attempts" => Field.new(member: :phase_attempts, kind: :integer, nilable: false, source: "the boundary phase's attempt_no"),
      "web_calls_used" => Field.new(member: :web_calls_used, kind: :integer, nilable: false, source: "tool_calls ok ∧ tool ∈ {web_search web_fetch agenda_stage}"),
      "tokens_used" => Field.new(member: :tokens_used, kind: :integer, nilable: false, source: "usage_events — the four token columns summed"),
      "spend_used_usd" => Field.new(member: :spend_used_usd, kind: :number, nilable: false, source: "usage_events.cost_usd summed"),
      "phase_elapsed_s" => Field.new(member: :phase_elapsed_s, kind: :integer, nilable: false, source: "now − the boundary phase's started_at (0 without a phase)"),
      "session_inactivity_s" => Field.new(member: :session_inactivity_s, kind: :integer, nilable: false, source: "now − the session's last tool_call (else its started_at; 0 without a session)"),
      "context_window_fraction" => Field.new(member: :context_window_fraction, kind: :number, nilable: true, source: "sessions.context_tokens_peak ÷ the provider's usable window"),
      "transcript_growth" => Field.new(member: :transcript_growth, kind: :number, nilable: true, source: "the watcher's growth_for(session, stall_window_s)"),
      "stall_window_s" => Field.new(member: :stall_window_s, kind: :number, nilable: false, source: "engine.slow_stall_window_s, else 1200"),
      "operator_absent" => Field.new(member: :operator_absent, kind: :integer, nilable: false, source: "now − the last operator lifecycle event (else the quest's created_at)"),
      # ── the section loop ───────────────────────────────────────────────
      "v_sections_to_draft" => Field.new(member: :v_sections_to_draft, kind: :integer, nilable: false, source: "Queries::DraftableSections#call [:count]"),
      "section_loop_detour" => Field.new(member: :section_loop_detour, kind: :integer, nilable: false, source: "result.section_loop.detour == true ∧ resume is an object → 1"),
      "section_review_scope" => Field.new(member: :section_review_scope, kind: :boolean, nilable: false, source: "result.section_review.section present"),
      "section_review_verdict" => Field.new(member: :section_review_verdict, kind: :string, nilable: true, source: "result.section_review.verdict"),
      "section_review_stale" => Field.new(member: :section_review_stale, kind: :boolean, nilable: false, source: "the scoped draft's revision ≠ the arm's draft_revision"),
      "section_review_level" => Field.new(member: :section_review_level, kind: :string, nilable: true, source: "result.section_review.level"),
      "v_section_defect_rounds" => Field.new(member: :v_section_defect_rounds, kind: :integer, nilable: false, source: "Queries::SectionDrafts#review_rounds(quest, the scope)"),
      "v_sections_to_review" => Field.new(member: :v_sections_to_review, kind: :integer, nilable: false, source: "Queries::SectionDrafts#call [:totals][:to_review]"),
      "v_sections_to_revise" => Field.new(member: :v_sections_to_revise, kind: :integer, nilable: false, source: "Queries::SectionDrafts#call [:totals][:to_revise]"),
      "quest.section_review_max_rounds" => Field.new(member: :quest_section_review_max_rounds, kind: :integer, nilable: false, source: "the process override, else the seeded row, else SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT"),
      # ── the ladder and the terminus ────────────────────────────────────
      "v_chapters_to_assemble" => Field.new(member: :v_chapters_to_assemble, kind: :integer, nilable: false, source: "the ladder's chapters_to_assemble.size (I65 43a's nil-stamp arm carried)"),
      "v_report_to_assemble" => Field.new(member: :v_report_to_assemble, kind: :integer, nilable: false, source: "report_owed? → 1 : 0"),
      "v_level_defect_rounds" => Field.new(member: :v_level_defect_rounds, kind: :integer, nilable: false, source: "the level's consecutive defects verdicts"),
      "v_stale_standing" => Field.new(member: :v_stale_standing, kind: :integer, nilable: false, source: "Queries::StaleStanding#call → 1 : 0"),
      "v_bound_version" => Field.new(member: :v_bound_version, kind: :integer, nilable: false, source: "Queries::StandingVersion#bound? → 1 : 0"),
      "citation_coverage" => Field.new(member: :citation_coverage, kind: :boolean, nilable: false, source: "the standing version's citations over Queries::ReportBinding#citation_index"),
      "verification_clean" => Field.new(member: :verification_clean, kind: :boolean, nilable: false, source: "result.verification.clean == true"),
      # ── the config keys a guard names (the landed config_value precedence) ──
      "quest.max_phases" => Field.new(member: :quest_max_phases, kind: :number, nilable: true, source: "process_config → the stop-rule default → the engine/tool line"),
      "quest.web_call_budget" => Field.new(member: :quest_web_call_budget, kind: :number, nilable: true, source: "process_config → quests.web_call_budget (0 = OFF) → the stop-rule default"),
      "quest.token_budget" => Field.new(member: :quest_token_budget, kind: :number, nilable: true, source: "process_config → quests.token_budget (0 = OFF) → the stop-rule default"),
      "quest.spend_budget_usd" => Field.new(member: :quest_spend_budget_usd, kind: :number, nilable: true, source: "process_config → quests.spend_budget_usd (0 = OFF) → the stop-rule default"),
      "quest.remediate_max_rounds" => Field.new(member: :quest_remediate_max_rounds, kind: :number, nilable: false, source: "process_config → the seeded row, else 4"),
      "descent.drain_rounds_max" => Field.new(member: :descent_drain_rounds_max, kind: :number, nilable: false, source: "process_config → the seeded row, else 3"),
      "phase.retry_cap" => Field.new(member: :phase_retry_cap, kind: :number, nilable: true, source: "process_config → the stop-rule default → the engine/tool line"),
      "engine.slow_stall_bytes" => Field.new(member: :engine_slow_stall_bytes, kind: :number, nilable: true, source: "process_config → the stop-rule default → the engine/tool line"),
      "engine.unattended_pause_s" => Field.new(member: :engine_unattended_pause_s, kind: :number, nilable: true, source: "process_config → the stop-rule default → the engine/tool line")
    }.freeze

    # Every field name → the State member (the adapter's one lookup).
    MEMBERS = INVENTORY.transform_values(&:member).freeze

    # The stop-rule rows' THRESHOLD keys (read by the sweep through `config_value`):
    # each is an INVENTORY key (10) or carried per rule on the State's `stop_rules` tuple.
    STOP_RULE_METRICS = {
      "SR-01" => "phases_launched", "SR-02" => "web_calls_used", "SR-03" => "tokens_used",
      "SR-04" => "spend_used_usd", "SR-05" => "phase_elapsed_s", "SR-06" => "phase_elapsed_s",
      "SR-07" => "session_inactivity_s", "SR-08" => "phase_attempts", "SR-09" => "mass_decay_ratio",
      "SR-10" => "mass_decay_run", "SR-11" => "plateau_range", "SR-12" => "plateau_window_size",
      "SR-13" => "v_frontier_mass", "SR-14" => "frontier_build_rounds_used",
      "SR-15" => "context_window_fraction", "SR-16" => "context_window_fraction",
      "SR-17" => "transcript_growth", "SR-18" => "stall_window_s", "SR-19" => "operator_absent"
    }.freeze

    # The State's context, carrier and pick members — the inputs that are not
    # guard identifiers but that the ACT (fire_transition's mint) reads.
    CONTEXT_MEMBERS = %i[event phase_kind phase_id phase_round_no quest_id].freeze
    CARRIER_MEMBERS = %i[section_review section_loop resumes_scope_section].freeze
    PICK_MEMBERS = %i[draftable_first first_owed_review first_owed_revise return_pick
                      return_pick_section return_pick_level return_pick_chapter
                      chapters_to_assemble stop_rules].freeze

    KINDS = {
      boolean: [TrueClass, FalseClass].freeze, integer: [Integer].freeze,
      number: [Integer, Float, BigDecimal].freeze, string: [String].freeze
    }.freeze

    def self.check_types!
      errors = []
      INVENTORY.each do |name, f|
        errors << "#{name}: unknown kind #{f.kind.inspect}" unless KINDS.key?(f.kind)
        errors << "#{name}: member :#{f.member} is not a Ruby identifier" unless f.member.to_s.match?(/\A[a-z_][a-z0-9_]*\z/)
        errors << "#{name}: empty source" if f.source.to_s.empty?
      end
      raise ArgumentError, errors.join("\n") unless errors.empty?
      true
    end
    end
  end
end
