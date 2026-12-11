# frozen_string_literal: true

require_relative "literals"
require_relative "decider"

module Kquest
  module Routing
    # THE ENUMERATION (I67 `quest-state`) — per (from-phase, event) GROUP, the EXHAUSTIVE
    # enumeration of the dimensions that group's guards reference, abstracted AS THE GUARDS READ
    # THEM (F-REF-2's measured fix): integer BASE domains are TWO-valued [0, 1] — the reference's
    # [0, 1, 2] base on every integer dimension exploded the groups past the frozen bound — while
    # every literal threshold contributes its boundary ±1 (every literal threshold in the landed
    # table is 0 or 1, so a threshold-0 clause distinguishes {0, 1} and a threshold-1 clause
    # {0, 1, 2}); identifier-RHS thresholds keep the reference's representative ±1 (CONFIG_REP).
    # A STRING field contributes, PER GROUP, exactly the words that group's clauses NAME (a
    # clause fails on the group's other named words, so no extra arm is owed), plus the blank
    # word where a BARE clause needs its falsifying arm, plus one guard-unnamed LITERAL_WORDS
    # word when a field's group names only one — R6 keeps Literals::LITERAL_WORDS the one home
    # of the words (decide_test pins the derived θ/stop vocabularies EQUAL to the landed
    # Queries::Theta constants). The sweep's budget-nil arm (R7) is NOT a domain value — it is
    # the rotation the oracle's sweep set crosses. Used by the oracle (set a), the inventory
    # and ENTRY 2's pure decision tests.
    module Enumeration
      LITERALS = LITERAL_WORDS # Routing::LITERAL_WORDS — the one vocabulary home (R6)

      # member → its Field (the inverse of Identifiers::MEMBERS, one lookup).
      FIELDS = Identifiers::INVENTORY.values.to_h { |f| [f.member, f] }.freeze

      module_function

      # Yields each clause of a guard as [lhs, rhs, bare?] — the landed evaluate_guard's own
      # split (AND binds tighter than OR; the one `over <window>` strip, evaluate_clause).
      def each_clause(guard)
        guard.split(/\s+AND\s+/).each do |conj|
          conj.split(/\s+OR\s+/).each do |raw|
            clause = raw.strip.sub(/\s+over\s+\S+\z/, "")
            if (m = clause.match(/\A([a-zA-Z_][a-zA-Z0-9_.]*)\s*(>=|<=|>|<|=)\s*(\S+)\z/))
              yield m[1], m[3], false
            elsif clause.match?(/\A[a-zA-Z_][a-zA-Z0-9_.]*\z/) && clause != "none"
              yield clause, nil, true
            end
          end
        end
      end

      # The string words the guards NAME, by identifier — derived from the seeded guards AS CODE
      # (one pass over RULES' guard text; nothing here hand-lists a word). Used for set (c)'s
      # random states and the vocabulary pins.
      NAMED_WORDS = begin
        named = Hash.new { |h, k| h[k] = [] }
        RULES.each do |rule|
          each_clause(rule.guard) do |lhs, rhs, bare|
            field = FIELDS[Identifiers::MEMBERS[lhs]]
            next unless field

            if bare
              named[field.member] |= [""] if field.kind == :string
            elsif field.kind == :string && !rhs.include?(".")
              named[field.member] |= [rhs] # a guard-named word (θ, stop, verdict, level, kind)
            end
          end
        end
        named.transform_values(&:sort).freeze
      end

      # The enumeration's per-field string vocabularies: the guard-named words, plus ONE word
      # the guards do NOT name wherever a field's clauses name only one (a single named word
      # alone cannot show the clause failing). The extra word comes from LITERAL_WORDS — the
      # one vocabulary home (R6) — never a new list.
      VOCAB = NAMED_WORDS.transform_values do |words|
        extra = words.size == 1 ? [LITERALS.find { |w| !words.include?(w) }].compact : []
        (words + extra).freeze
      end.transform_values(&:freeze).freeze

      # A representative value per config threshold key (the field is a dimension of the SWEEP
      # set, not of every group's Cartesian).
      CONFIG_REP = {
        quest_max_phases: 200, quest_web_call_budget: 10, quest_token_budget: 10,
        quest_spend_budget_usd: BigDecimal("1"), quest_remediate_max_rounds: 4,
        descent_drain_rounds_max: 3, phase_retry_cap: 3, engine_slow_stall_bytes: 100,
        engine_unattended_pause_s: 3600, quest_section_review_max_rounds: 3
      }.freeze

      module_function

      # THE ENUMERATION'S BASE (hold §4 S3 / R23): `Literals.base_state` composed with each
      # identifier-RHS config field at ITS `CONFIG_REP` value. `dimensions` varies a clause's
      # LEFT-hand field (at the representative ± 1) and never the config field on its RIGHT,
      # so over the bare `Literals.base_state` every identifier-RHS guard compares against
      # nil or 0 and can never hold — 17 live rows classed unreachable / shadowed (the list
      # the cutover deletes from). The values come from CONFIG_REP — the one home, no second
      # list, no DB read; lane `state`'s `Literals.base_state` is composed, never edited.
      # NO new dimension: a clause is satisfiable at LHS = rep + 1 against RHS = rep, so the
      # cell count stays 253,101 (R16 — no cut, no growth). Every `each_state(…, base)`
      # caller in the fence uses this (Inventory#scan_group, the oracle's set (a) and its
      # teeth); decide_test rides the Inventory's ONE observed pass.
      def base
        @base ||= Literals.base_state(**CONFIG_REP)
      end

      def groups
        Decider::INDEX.flat_map { |event, by_from| by_from.map { |from, _rules| [event, from] } }
      end

      # member (Symbol) → the values the group's guards distinguish.
      def dimensions(event, from)
        dims = Hash.new { |h, k| h[k] = [] }
        named = Hash.new { |h, k| h[k] = [] }
        bare_string = []
        Decider::INDEX.fetch(event).fetch(from).each do |rule|
          each_clause(rule.guard) do |lhs, rhs, bare|
            field = FIELDS[Identifiers::MEMBERS[lhs]]
            next unless field # a name outside the inventory cannot decide (the map is total)

            if bare
              if field.kind == :string
                bare_string << field.member # the blank word falsifies a bare string clause
              else
                dims[field.member] |= base_domain(field)
              end
            elsif rhs.match?(/\A\d+(\.\d+)?\z/)
              n = rhs.include?(".") ? rhs.to_f.round : rhs.to_i
              dims[field.member] |= base_domain(field) + [n - 1, n, n + 1].select { |v| v >= 0 }
            elsif (rep = CONFIG_REP[Identifiers::MEMBERS[rhs]])
              dims[field.member] |= base_domain(field) + [rep - 1, rep, rep + 1].select { |v| v >= 0 }
            elsif field.kind == :string
              named[field.member] |= [rhs] # a guard-named word (θ, stop, verdict, level, kind)
            else
              dims[field.member] |= base_domain(field) # a non-numeric RHS on a numeric field
            end
          end
        end
        named.each do |member, words|
          values = words.dup
          values << "" if bare_string.include?(member)
          values |= [LITERALS.find { |w| !words.include?(w) }] if words.size == 1
          field = FIELDS.fetch(member)
          values << nil if field.nilable
          dims[member] |= values
        end
        dims.transform_values { |v| v.uniq.sort_by { |x| [x.nil? ? 0 : 1, x.to_s] }.freeze }.freeze
      end

      # F-REF-2: the BASE domain a field contributes absent a threshold — booleans both arms;
      # integers and integer-valued numbers TWO values (0, 1 — zero and non-zero, what "AS THE
      # GUARDS READ THEM" means); strings the guard-named vocabulary; nilable numeric fields
      # add nil (the guards compare nil false — an arm of every numeric clause).
      def base_domain(field)
        case field.kind
        when :boolean then [false, true]
        when :integer then [0, 1]
        when :number then [0, 1] + (field.nilable ? [nil] : [])
        when :string then VOCAB.fetch(field.member, [LITERALS.first])
        end
      end

      # Yields every State of the group's exhaustive enumeration (stop rules at rest).
      def each_state(event, from, base, &block)
        dims = dimensions(event, from)
        members = dims.keys
        overrides = {phase_kind: from == "briefing-init" ? nil : from, event: event}
        return block.call(base.with(**overrides)) if dims.empty?

        first, *rest = dims.values
        first.product(*rest) do |combo|
          block.call(base.with(**overrides, **members.zip(combo).to_h))
        end
      end

      def count(event, from)
        dimensions(event, from).values.map(&:size).inject(1, :*)
      end
    end
  end
end
