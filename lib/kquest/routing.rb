# frozen_string_literal: true

require_relative "routing/identifiers"
require_relative "routing/state"
require_relative "routing/builder"
require_relative "routing/rules"
require_relative "routing/decision"
require_relative "routing/decider"
require_relative "routing/literals"
require_relative "routing/enumeration"
require_relative "routing/inventory"
require_relative "routing/table"
require_relative "routing/vocabulary"
require_relative "routing/actuator"

module Kquest
  # THE ROUTER IN CODE (I67 `quest-state`, arc 5 ENTRY 1 — the operator's design law: the
  # database stores data at rest; logic lives in Ruby). `Routing.decide(state)` is a pure
  # function over a `Routing::State`; `State.build` is the ONE reader that produces a State.
  # Since I68 `router-cutover` the boundary DECIDES through `decide` and applies the Decision
  # through `Routing::Actuator`; the routing tables, their seeds and the guard mini-language
  # are deleted — a routing change is a Ruby change with a unit test.
  module Routing
    VERSION = "I68-router-cutover".freeze

    # The exit labels the RULES carry (⊆ Vocabulary::EXIT_LABELS, the landed CHECK list).
    module ExitLabels
      ALL = RULES.map(&:exit).uniq.sort.freeze
    end

    class << self
      # THE pure decider (R5's landed order). `index:` is the test seam — a mutated copy of
      # Decider::INDEX inverts one rule while production's stays frozen.
      def decide(state, index: Decider::INDEX) = Decider.decide(state, index: index)
    end
  end
end
