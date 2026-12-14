# frozen_string_literal: true

require "bigdecimal"
require_relative "identifiers"
require_relative "literals"

module Kquest
  module Routing
    # THE ROUTING STATE (I67 `quest-state`, arc 5 ENTRY 1) — a frozen VALUE: every input a
    # routing decision depends on, as named typed fields. Constructible from literals, no
    # connection, no logger, no clock: the ONE builder (`State.build`) reads the database; the
    # decider (`Kquest::Routing.decide`) is pure over this value. Field names are the landed
    # guards' identifiers (dots → underscores); the carriers are TYPED values, never jsonb.
    #
    # Modern Ruby: a `Data.define` value (frozen, compared by value, `#with`, pattern-matched);
    # every nested collection frozen; no `Struct`.
    SectionPick = Data.define(:address, :row_id, :revision) do
      def self.empty = new(address: nil, row_id: nil, revision: nil)
      def none? = address.nil?
    end

    SectionReviewCarrier = Data.define(:section, :draft_row_id, :draft_revision, :verdict,
                                       :verdict_section, :level, :chapter, :return_to,
                                       :entered_from_phase_id) do
      def self.empty = new(section: nil, draft_row_id: nil, draft_revision: nil, verdict: nil,
                           verdict_section: nil, level: nil, chapter: nil, return_to: nil,
                           entered_from_phase_id: nil)
      def scoped? = !section.to_s.empty?
      def level? = !level.to_s.empty?
    end

    SectionLoopCarrier = Data.define(:detour, :resume_phase_id, :resume_kind, :return_to,
                                     :rule_id, :returned_from_phase_id) do
      def self.empty = new(detour: false, resume_phase_id: nil, resume_kind: nil, return_to: nil,
                           rule_id: nil, returned_from_phase_id: nil)
    end

    # One stop rule AS READ: the rule's landed row (id, config key, operator) with the state's
    # metric VALUE, the effective THRESHOLD and the effective MODE. The sweep reads these in
    # rule order — nothing else.
    StopRule = Data.define(:rule_id, :config_key, :operator, :value, :threshold, :mode, :metric)

    STATE_MEMBERS = (Identifiers::MEMBERS.values + Identifiers::CONTEXT_MEMBERS +
                     Identifiers::CARRIER_MEMBERS + Identifiers::PICK_MEMBERS).freeze

    State = Data.define(*STATE_MEMBERS) do
      # The adapter the oracle drives the OLD evaluator with: `value(name)` answers the
      # State's field for any identifier or config key the landed guards name. F-REF-1:
      # the literal words the landed evaluator resolves to THEMSELVES answer themselves
      # too (`GuardValues#resolve`, phase_runner.rb:2705–2709 — θ/stop words, phase
      # kinds, review verdicts, ladder levels), so the old evaluator never raises
      # inside the adapter. The lookup order is the landed one: a named field first,
      # then a literal, then a stop rule's own threshold key, then the loud raise
      # (row 93's `false` — R3, the landed raise, never a gap).
      def value(name)
        member = Identifiers::MEMBERS[name]
        return public_send(member) if member
        return name if LITERAL_WORDS.include?(name)

        threshold = stop_rules.find { |r| r.config_key == name }
        return threshold&.threshold if threshold

        raise Kquest::Engine::Error, "unresolvable guard identifier #{name.inspect} in the routing state"
      end

      # The landed `GuardValues#config_value(key)` over the state (the stop rules' thresholds).
      def config_value(key) = value(key)

      # The boundary's from-phase as the table names it (a phase-less boundary is briefing-init).
      def from_phase = phase_kind || "briefing-init"

      def zeros = [bare_claims, unreferenced, dual_arm_claims, under_parented]

      # ZEROS_EXEMPT_KINDS (phase_runner.rb:511) — the kinds whose boundary the zeros never refuse.
      def zeros_exempt? = %w[settle corroborate explore survey].include?(phase_kind)
      def zeros_ok? = zeros.all?(&:zero?) || zeros_exempt?

      # `wall_pauses?` (phase_runner.rb:2351): a finisher — and every phase-less boundary.
      def wall_pauses? = phase_kind.nil? || %w[synthesis verification].include?(phase_kind)

      # The type sweep (test/routing/state_value_test.rb): every field's class is its declared kind.
      def type_errors
        Identifiers::INVENTORY.filter_map do |name, f|
          v = public_send(f.member)
          next if Identifiers::KINDS.fetch(f.kind).any? { |k| v.is_a?(k) }
          next if v.nil? && f.nilable

          "#{name}=#{v.inspect} is not #{f.kind}#{f.nilable ? ' or nil' : ''}"
        end
      end

      # The ONE reader's entry point (the Specification): `State.build` produces a State
      # from the database through `Routing::Builder` — the only code in `Kquest::Routing`
      # that sees a connection. Sequential on ONE connection; the injected `yielder:`
      # defaults to the reactor-brokered yield under an Async task, a no-op outside one
      # (R2 — Ruby quest K18/K35/K19).
      def self.build(conn:, quest:, phase: nil, event: "phase_complete", session_id: nil,
                     watcher: nil, yielder: nil)
        Builder.new(conn: conn, yielder: yielder)
               .call(quest: quest, phase: phase, event: event,
                     session_id: session_id, watcher: watcher)
      end
    end
  end
end
