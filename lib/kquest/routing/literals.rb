# frozen_string_literal: true

require "bigdecimal"
require_relative "state"

module Kquest
  module Routing
    # F-REF-1 — THE LITERAL WORDS: every bare word the LANDED evaluator resolves
    # to ITSELF at a guard clause's right-hand side (GuardValues#resolve,
    # phase_runner.rb:2705–2709 — `quest_theta = balanced` asks value("balanced"),
    # a `resumes_kind = <kind>` clause asks value("decompose"), a loop row's
    # `section_review_verdict = accept` asks value("accept"), a ladder row's
    # `section_review_level = chapter` asks value("chapter")). The frozen list
    # cites each landed vocabulary it mirrors; `state_value_test` pins it EQUAL
    # to the union of the landed constants (Theta::THETAS/STOPS,
    # PhaseRunner::PHASE_KIND_LITERALS / SECTION_REVIEW_VERDICT_LITERALS /
    # LADDER_LEVEL_LITERALS) at runtime, so it cannot drift from them. A frozen
    # constant rather than a derivation because the ONE production require line
    # loads this module mid-`phase_runner.rb` (before its class-body constants
    # exist) and `script/routing_identifiers.rb` loads `kquest/routing` alone.
    LITERAL_WORDS = (
      %w[depth balanced breadth scope-complete churn] +
      %w[briefing-init decompose frontier-build descent descent-drain settle
         corroborate explore survey synthesis verification remediate] +
      %w[accept defects chapter report]
    ).freeze

    # LITERAL STATES (I67 `quest-state`): a State built from literals alone — the shape every
    # pure decision test starts from. STOP_RULE_ROWS is the seeded stop-rule table's SHAPE (id,
    # config key, operator, default) as a constant; a test asserts it equals `stop_rules` row for
    # row. Nothing here reads a database.
    module Literals
      STOP_RULE_ROWS = [
        ["SR-01", "quest.max_phases", ">=", "200"], ["SR-02", "quest.web_call_budget", ">", "1400"],
        ["SR-03", "quest.token_budget", ">", "0"], ["SR-04", "quest.spend_budget_usd", ">", "0"],
        ["SR-05", "phase.wall_timeout_s", ">=", "2700"], ["SR-06", "phase.timeout_s", ">=", "7200"],
        ["SR-07", "phase.activity_timeout_s", ">=", "1800"], ["SR-08", "phase.retry_cap", ">", "3"],
        ["SR-09", "descent.mass_decay_cut_fraction", "<=", "0.25"], ["SR-10", "descent.mass_decay_window", ">=", "10"],
        ["SR-11", "descent.plateau_range_max", "<=", "2"], ["SR-12", "descent.plateau_window", ">=", "10"],
        ["SR-13", "quest.frontier_floor_mass", "<", "200"], ["SR-14", "quest.frontier_build_max", "<", "3"],
        ["SR-15", "llm_providers.ceiling_warn_tokens", ">=", "0.9"], ["SR-16", "llm_providers.ceiling_hard_tokens", ">=", "1.0"],
        ["SR-17", "engine.slow_stall_bytes", "<", "100"], ["SR-18", "engine.slow_stall_window_s", ">=", "1200"],
        ["SR-19", "engine.unattended_pause_s", ">=", "3600"]
      ].freeze
      HARD_DEFAULT = %w[quest.web_call_budget quest.token_budget quest.spend_budget_usd].freeze

      # The stop rules over a set of literal FIELDS (identifier → value; the config keys' thresholds
      # are the fields' values when present, else the seeded default) — modes at the landed defaults.
      def self.stop_rules(fields)
        STOP_RULE_ROWS.map do |rule_id, key, operator, default|
          metric = Identifiers::STOP_RULE_METRICS.fetch(rule_id)
          threshold = fields[Identifiers::MEMBERS[key]] || BigDecimal(default)
          if HARD_DEFAULT.include?(key) && threshold.to_i.zero?
            threshold = nil # the landed "0 = OFF" for the three budget lines
          end
          StopRule.new(rule_id: rule_id, config_key: key, operator: operator,
                       value: fields[Identifiers::MEMBERS.fetch(metric)], threshold: threshold,
                       mode: HARD_DEFAULT.include?(key) ? "hard" : "advisory")
        end.freeze
      end

      # A whole State from literals: every field at its neutral value, `over` applied last.
      def self.base_state(**over)
        fields = Identifiers::INVENTORY.values.to_h do |f|
          [f.member, case f.kind
                     when :boolean then false
                     when :integer then 0
                     when :number then f.nilable ? nil : 0
                     when :string then f.nilable ? nil : ""
                     end]
        end
        fields.merge!(quest_theta: "balanced", quest_stop: "scope-complete", phase_kind: "decompose",
                      phase_id: nil, phase_round_no: 1, quest_id: "quest-literal", event: "phase_complete")
        stop = over.delete(:stop_rules) || stop_rules(fields.merge(over))
        carries = {section_review: SectionReviewCarrier.empty, section_loop: SectionLoopCarrier.empty,
                   resumes_scope_section: nil, draftable_first: nil, first_owed_review: nil,
                   first_owed_revise: nil, return_pick: :quest_level, return_pick_section: nil,
                   return_pick_level: nil, return_pick_chapter: nil, chapters_to_assemble: [].freeze}
        State.new(**fields, **carries, stop_rules: stop, **over)
      end
    end
  end
end
