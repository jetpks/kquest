# frozen_string_literal: true

# THE ORACLE'S SUPPORT (I67 `quest-state`) — the OLD evaluator driven on INJECTED values.
# `Adapter` answers `value(name)` / `config_value(key)` from a State through the identifier map;
# `TableConn` hands the landed `PhaseRunner#boundary_read` the SEEDED rows READ ONCE (the
# stand-in dataset, STEER b — the landed loop never sees Postgres per evaluation) plus, for
# `loop_detour_for` only, the state's own section-review carrier rendered as the landed
# result JSON; nothing here writes. test-only — production never loads it.
#
# The COMPARED TUPLE (R5 / F-REF-3): [stage, stop_rule, the advisory rule ids IN ORDER,
# detour (nil / its carrier), ordinal, target, exit, act, the four zero counts] — never the
# route alone. The old side's stage is the landed reader's own (integrity / stop_rule / table);
# the new side's :fallback maps to :table (a no-match IS the table stage's loud fallback).
require "stringio"
require "json"
require "bigdecimal"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/routing"

module RoutingOracle
  Adapter = Data.define(:state) do
    def value(name) = state.value(name)
    def config_value(key) = state.config_value(key)
  end

  # The one phase dataset the detour needs: `loop_detour_for` reads the boundary phase's
  # result.section_review through the conn; the STAND-IN answers it from the State's typed
  # carrier (the landed JSON shape), never from a second table.
  class PhaseDataset
    def initialize(state) = @state = state

    def where(*) = self

    def get(_column)
      carrier = @state.section_review
      return nil unless carrier.scoped?

      JSON.generate("section_review" => {"section" => carrier.section, "draft_row_id" => carrier.draft_row_id,
                                         "draft_revision" => carrier.draft_revision,
                                         "return_to" => carrier.return_to})
    end
  end

  class TableDataset
    def initialize(rows) = @rows = rows
    def order(*) = self
    def each(&block) = @rows.each(&block)
  end

  class TableConn
    def initialize(rows, state: nil)
      @rows = rows
      @state = state
    end

    def [](name)
      return TableDataset.new(@rows) if name == :phase_transitions
      return PhaseDataset.new(@state) if name == :phases && @state

      raise "the old evaluator touched #{name.inspect} — only the table (and the detour's phases) is expected"
    end
  end

  CONFIG = {
    engine: {}, tools: {}, process: {},
    stop_rules: Kquest::Routing::Literals::STOP_RULE_ROWS.map do |rule_id, key, operator, default|
      {rule_id: rule_id, config_key: key, operator: operator, metric: "the seeded metric line", default: BigDecimal(default)}
    end.freeze
  }.freeze
  BUDGET_MEMBERS = {quest_web_call_budget: "SR-02", quest_token_budget: "SR-03",
                    quest_spend_budget_usd: "SR-04"}.freeze

  # The literal-space resolution of the four guard-named config fields whose keys ALSO seed a
  # stop rule: the builder's precedence answers the SEEDED DEFAULT when no process override
  # and no column exists (GuardValues#resolved_config_value), so a nil literal field must
  # resolve the same way — otherwise the tuple threshold (default-filled) and the adapter's
  # config_value (the nil field) disagree on exactly those sweep lines. The three budget keys
  # are NOT here: their nil literal IS the 0 = OFF arm (R7) — field nil, threshold nil.
  CONFIG_FIELD_DEFAULTS = {
    quest_max_phases: BigDecimal("200"), phase_retry_cap: BigDecimal("3"),
    engine_slow_stall_bytes: BigDecimal("100"), engine_unattended_pause_s: BigDecimal("3600")
  }.freeze

  module_function

  # The stop-rule tuples for a literal field set, with the budget 0 = OFF arm applied THE
  # LANDED WAY (R7 + the landed config_value, phase_runner.rb:2623): the threshold is nil iff
  # the resolved value is nil or EXACTLY zero — never `.to_i.zero?` (a fractional budget such
  # as a 0.99 USD spend cap is a REAL cap; Literals' own arm collapses it — named in the lane
  # report as a state-lane finding; the oracle's tuples stay builder-faithful here). The four
  # default-keyed config fields resolve first (the builder's precedence in literal space).
  def stop_rules_for(fields)
    fields = resolve_fields(fields)
    rules = Kquest::Routing::Literals.stop_rules(fields)
    rules.map do |r|
      member = BUDGET_MEMBERS.key(r.rule_id)
      next r unless member && fields.key?(member)

      v = fields[member]
      landed = v.nil? || v.zero? ? nil : v
      r.threshold == landed ? r : r.with(threshold: landed)
    end.freeze
  end

  # The builder's literal-space config resolution: the four default-keyed fields read the
  # seeded default when unset — the values the old evaluator's own config_value resolves.
  def resolve_fields(fields)
    resolved = fields.dup
    CONFIG_FIELD_DEFAULTS.each do |member, default|
      resolved[member] = default if resolved[member].nil?
    end
    resolved
  end

  def seeded_rows(conn)
    conn[:phase_transitions].order(:ordinal)
        .select(:ordinal, :from_phase, :event, :guard, :to_phase, :phase_kind_exit).to_a
  end

  def old_evaluator(rows)
    Kquest::Orchestrator::PhaseRunner.new(conn: TableConn.new(rows), supervisor: nil, publisher: nil,
                                                              stderr: StringIO.new)
  end

  # The detour's OWN runner: `loop_detour_for` reads the boundary phase's result through the
  # conn, so it runs on a throwaway TableConn carrying THE STATE's phases stand-in (never a
  # second table; the rows are the same read-once seeded rows).
  def detour_of(rows, state, matched, firing)
    return nil unless state.phase_kind
    return nil unless %w[budget_exhausted phase_cap].include?(firing.fetch(:event))

    runner = Kquest::Orchestrator::PhaseRunner.new(conn: TableConn.new(rows, state: state),
                                                   supervisor: nil, publisher: nil, stderr: StringIO.new)
    phase = {kind: state.phase_kind, id: state.phase_id, round_no: 1,
             attempt_no: state.phase_attempts, result: {}}
    runner.send(:loop_detour_for, {id: state.quest_id, user_id: nil}, phase, matched, firing)
  end

  # The sweep's MODE input is part of the STATE (the tuples carry the landed modes), so the
  # old side reads it through the config the same way the landed rule_mode does: a mode that
  # differs from the CONFIG default is published as a process override (never a silent arm).
  def config_for(state)
    modes = state.stop_rules.each_with_object({}) do |r, h|
      default = Kquest::Orchestrator::GuardValues::QUEST_BUDGET_COLUMNS.key?(r.config_key) ? "hard" : "advisory"
      h[r.config_key] = r.mode if r.config_key.start_with?("quest.") && r.mode != default
    end
    process = modes.empty? ? CONFIG.fetch(:process) : CONFIG.fetch(:process).merge("modes" => modes)
    CONFIG.merge(process: process)
  end

  def read(runner, state, event)
    phase = state.phase_kind && {kind: state.phase_kind, id: state.phase_id, round_no: 1,
                                 attempt_no: state.phase_attempts, result: {}}
    runner.send(:boundary_read, quest: {id: state.quest_id, user_id: nil}, phase: phase,
                                    config: config_for(state), event: event, values: Adapter.new(state))
  end

  # The OLD evaluator's answer for one state: the WHOLE R5 tuple.
  def old_signature(rows, runner, state)
    read_row = read(runner, state, state.event)
    preview = read_row.fetch(:preview)
    stage = :table
    stop_rule = nil
    event = state.event
    detour = nil
    if !preview.fetch(:zeros_ok) # the landed truthiness: nil at a phase-less boundary still refuses
      stage = :integrity
      stop_rule = "graph_invalid"
      event = "graph_invalid"
      # the zeros return BEFORE the sweep loop (evaluate_boundary:405–414): no advisory signals
      # on the integrity path — the preview's crossed_rules are the doors' data, never signals
      advisories = []
    elsif (firing = preview.fetch(:crossed_rules).find { |c| c.fetch(:routeable) })
      stage = :stop_rule
      stop_rule = firing.fetch(:rule_id)
      event = firing.fetch(:event)
      detour = detour_of(rows, state, read_row.fetch(:matched_row), firing)
    end
    # the fired event's row comes from the LANDED fire_event's own scan (row_applies? +
    # evaluate_guard over the read-once rows) — the second full boundary_read would recompute
    # the zeros and the sweep for nothing
    row = stage == :table ? read_row.fetch(:matched_row) : match_row(runner, rows, state, event)
    act = old_act(row, state, stage)
    [stage, stop_rule,
     stage == :integrity ? [] : advisories_of(preview), detour,
     row && row.fetch(:ordinal), row && row.fetch(:to_phase), row && row.fetch(:phase_kind_exit),
     act, preview.fetch(:zeros).values]
  end

  # The landed fire_event's own row scan (phase_runner.rb:645–651) over the read-once rows:
  # row_applies? then evaluate_guard, first match by ordinal — no second sweep, no zeros.
  def match_row(runner, rows, state, event)
    from = state.from_phase
    adapter = Adapter.new(state)
    rows.each do |row|
      next unless runner.send(:row_applies?, row, from, event)
      next unless runner.send(:evaluate_guard, row.fetch(:guard), adapter)

      return row
    end
    nil
  end

  # The advisory sequence the landed boundary SIGNALS: every non-routeable crossing before the
  # firing one (the sweep's early-return ordering, evaluate_boundary:425–431).
  def advisories_of(preview)
    preview.fetch(:crossed_rules).take_while { |c| !c.fetch(:routeable) }.map { |c| c.fetch(:rule_id) }
  end

  # The act the landed fire_transition / fire_event performs for a matched row (its `case`
  # arms + the two return shapes keyed on the row and the carriers).
  def old_act(row, state, stage)
    return (stage == :table && state.phase_kind.nil? ? :await : :unmatched_pause) unless row

    case row.fetch(:to_phase)
    when "quest-done" then :complete
    when "paused" then :pause
    when "stopped" then :stop
    else
      if row.fetch(:phase_kind_exit) == "section-loop" && row.fetch(:from_phase) == "synthesis" &&
         state.section_loop.detour
        return :refire
      end
      if row.fetch(:phase_kind_exit) == "section-review-return"
        return :refire if state.return_pick == :band
        return :pause if state.return_pick == :escalate
      end
      :mint
    end
  end

  # The NEW side's tuple: the :fallback stage maps to :table (a no-match is the table stage's
  # loud fallback); everything else is read straight off the Decision.
  def new_signature(decision)
    stage = decision.stage == :fallback ? :table : decision.stage
    [stage, decision.stop_rule, decision.advisories, decision.detour,
     decision.ordinal, decision.target, decision.exit, decision.act, decision.zeros]
  end

  # The unresolvable arm's shapes (R3/R17): a landed raise answers EITHER the loud unmatched
  # pause (the state reaches the fallback — its reason names the reported row) OR an earlier
  # stage's Decision (the zeros' graph_invalid or the sweep's route — the landed's raise is
  # its read's UNCONDITIONAL row-93 evaluation, never a route through the row). The one shape
  # it may never take: the reported row itself firing (ordinal 93 — the unresolvable guard).
  def unmatched_shape?(tuple)
    tuple[7] == :unmatched_pause && tuple[4].nil? && tuple[5].nil? && tuple[6].nil?
  end

  def raise_ok_tuple?(tuple)
    tuple[4] != 93 && (unmatched_shape?(tuple) || tuple[0] == :integrity || tuple[0] == :stop_rule)
  end

  # A mutated copy of the decider's index: ONE rule's predicate inverted (the teeth gate —
  # ROUTING_TEETH=<rule name>). Production's RULES and INDEX stay frozen.
  def mutated_index(name)
    raise "no rule named #{name.inspect}" unless Kquest::Routing::RULES.any? { |r| r.name == name }

    Kquest::Routing::Decider::INDEX.transform_values do |by_from|
      by_from.transform_values do |rules|
        rules.map do |r|
          r.name == name ? r.with(predicate: ->(s) { !r.predicate.call(s) }) : r
        end.freeze
      end.freeze
    end.freeze
  end

  # A cell's NAME — the state's own dimensions, readable.
  def cell_name(event, state, dims)
    "[#{event}/#{state.from_phase}] " + Array(dims).map { |k| "#{k}=#{state.public_send(k).inspect}" }.join(" ")
  end
end
