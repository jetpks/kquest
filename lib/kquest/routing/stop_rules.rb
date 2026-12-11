# frozen_string_literal: true

require "bigdecimal"

module Kquest
  module Routing
    # THE STOP RULES AS CODE (I68 `router-cutover`, arc 5 ENTRY 2 — the operator's design law;
    # plan ruling 4: `stop_rules` the SEEDED table becomes Ruby rules with CONSTANT defaults).
    # One row per landed stop rule of the RETIRED seed TSV, in rule_id order — the
    # eight columns the table carried, byte-for-byte as data (DERIVED by tmp/i68/gen_data.rb from
    # the TSV at f78f7b4; never hand-listed). The sweep reads these in rule order; the quest's
    # EFFECTIVE values come from its columns and process_config overrides through the ONE
    # builder's landed precedence (process override → the quest budget COLUMN, 0 = OFF → this
    # constant default → the engine/tool line). `default` is a BigDecimal — the numeric column's
    # type, so every operator-facing rendering is the landed one.
    StopRuleRow = Data.define(:rule_id, :scope, :metric, :default, :operator, :action, :provenance, :config_key)

    module StopRules
      RAW = [
          ["SR-01", "quest", "phases launched, ALL phase kinds (decompose counts toward the cap — the PoC lesson)", "200", ">=", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-quest2-arc-summary.md §3. Machinery defects found; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-quest2-arc-summary.md §1. The arc in one paragraph", "quest.max_phases"],
          ["SR-02", "quest", "web calls used (rollup over web tool_calls at every phase boundary)", "1400", ">", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Design (deltas from v2); /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-quest2-arc-summary.md §5. Standing state", "quest.web_call_budget"],
          ["SR-03", "quest", "tokens used (rollup over usage_events at every phase boundary)", "0", ">", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Design (deltas from v2); /Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §5. Economics", "quest.token_budget"],
          ["SR-04", "quest", "spend used, USD (rollup over usage_events cost at every phase boundary)", "0", ">", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Design (deltas from v2); /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-quest2-arc-summary.md §1. The arc in one paragraph", "quest.spend_budget_usd"],
          ["SR-05", "phase", "phase wall-clock elapsed seconds (per-phase session wall cap; 0 = off)", "2700", ">=", "adjust", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Phase-87 incident; /Users/eric/architect/spaces/20261110-knowledge-builder/repos/hermit-kb/quest/quest-driver §QUEST_PHASE_WALL_DEFAULT=2700", "phase.wall_timeout_s"],
          ["SR-06", "phase", "phase total elapsed seconds (hard cap on one phase attempt)", "7200", ">=", "adjust", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Phase-87 incident", "phase.timeout_s"],
          ["SR-07", "phase", "session transcript inactivity seconds (the activity reaper)", "1800", ">=", "adjust", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §2. Phase lifecycle", "phase.activity_timeout_s"],
          ["SR-08", "phase", "phase attempts (honestly failed attempts — the attempt_no one-writer ledger; session churn never counts)", "3", ">", "pause-and-present", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Phase-87 incident; /Users/eric/architect/spaces/20261110-knowledge-builder/repos/hermit-kb/quest/quest-driver §RETRY_CAP_DEFAULT=3; calibrated 2026-11-28 twice — first 3→12 (session churn counted as attempts: rollovers, banks, mid-turn cancels mint sessions), then the overnight run paused a HEALTHY quest at 14 mints / 0 honest failures and the metric was fixed to count attempt_no only (the one-writer ledger: the driver's transport escalation + the runner's Engine::Error rescue each increment exactly once); cap returned to 3 with the honest metric — a transport-dead session still counts once, and pause-and-present stays loud", "phase.retry_cap"],
          ["SR-09", "phase", "frontier_mass vs running peak over completed descent rounds (mass_decay_sustained)", "0.25", "<=", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-quest2-arc-summary.md §2. The measurement; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/muse-20261120T-i20-definition-of-done.md §The stop law itself", "descent.mass_decay_cut_fraction"],
          ["SR-10", "phase", "consecutive completed descent boundaries at or below the mass cut", "10", ">=", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §5. Economics; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Ruling (a) executed", "descent.mass_decay_window"],
          ["SR-11", "phase", "plateau_range: max minus min frontier_open over descent.plateau_window completed descent phases", "2", "<=", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §5. Economics; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Ruling (a) executed; amended 2026-11-30 (endgame-drain): the first firing now routes to descent-drain (bounded ENDGAME DRAIN, I06 §4.3/R-064); a re-fire after descent.drain_rounds_max drain rounds routes to synthesis — the plateau backstop becomes the drain trigger (notes/plan-20261130T192112Z-endgame-drain.md)", "descent.plateau_range_max"],
          ["SR-12", "phase", "plateau window size W (completed descent phases swept; shape max(10, floor(n/2)))", "10", ">=", "route-to-synthesis", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/reference-claim-graph-mechanics.md §5. Economics; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Ruling (a) executed", "descent.plateau_window"],
          ["SR-13", "quest", "frontier mass at a build-gate boundary (v_frontier_mass; 0 = gate off)", "200", "<", "adjust", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/muse-20261122T-frontier-building-phase.md §Build landed + rollout ruling; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Operator rulings (verbatim, 2026-11-22)", "quest.frontier_floor_mass"],
          ["SR-14", "quest", "frontier-build rounds used (phases rows of kind frontier-build)", "3", "<", "adjust", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/muse-20261122T-frontier-building-phase.md §Build landed + rollout ruling; /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Design (deltas from v2)", "quest.frontier_build_max"],
          ["SR-15", "phase", "live session context tokens as a fraction of the usable window (warn: new ingestion is refused mid-flight; the session wraps up — warn is pressure, not a stop)", "0.9", ">=", "adjust", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Post-resume ground truth; design-law (FM-02)", "llm_providers.ceiling_warn_tokens"],
          ["SR-16", "phase", "live session context tokens as a fraction of the usable window (hard — the context wall: on a work phase the session ends at the turn boundary, the round completes and the boundary routes; on a finisher it ends the session and pauses for the operator — the DR-06 runtime menu)", "1.0", ">=", "pause-and-present", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §Post-resume ground truth; design-law (FM-02); design-law (DR-06); design-law (I04/DR-14)", "llm_providers.ceiling_hard_tokens"],
          ["SR-17", "phase", "live session transcript growth in bytes (the operator's authoritative stall signal — alert-only by itself)", "100", "<", "pause-and-present", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §SLOWSTALL rule added; design-law (FM-18)", "engine.slow_stall_bytes"],
          ["SR-18", "phase", "stall window seconds over which transcript growth is measured", "1200", ">=", "pause-and-present", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §SLOWSTALL rule added; design-law (FM-18)", "engine.slow_stall_window_s"],
          ["SR-19", "phase", "seconds operator-absent while stalled before the quest pauses (never auto-kill)", "3600", ">=", "pause-and-present", "/Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-llm-trading-v3-launch.md §SLOWSTALL rule added; design-law (FM-18)", "engine.unattended_pause_s"],
      ].freeze

      ROWS = RAW.map do |id, scope, metric, default, operator, action, provenance, key|
        StopRuleRow.new(rule_id: id, scope: scope, metric: metric, default: BigDecimal(default),
                        operator: operator, action: action, provenance: provenance, config_key: key)
      end.freeze

      IDS = ROWS.map(&:rule_id).freeze
      CONFIG_KEYS = ROWS.map(&:config_key).freeze

      # The landed stop-rules config shape (symbol-keyed row hashes, rule_id order) — the
      # ONE reader every consumer of the old table's rows now calls (the shape SURVIVES: D6).
      def self.rows = ROWS.map(&:to_h)

      def self.find(config_key:) = ROWS.find { |r| r.config_key == config_key }

      def self.default(config_key:) = (r = find(config_key: config_key)) && r.default
    end
  end
end
