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

module Kquest
  # THE ROUTER IN CODE (I67 `quest-state`, arc 5 ENTRY 1 — the operator's design law: the
  # database stores data at rest; logic lives in Ruby). `Routing.decide(state)` is a pure
  # function over a `Routing::State`; `State.build` is the ONE reader that produces a State.
  # In THIS entry production does not call either — the runner still routes through the landed
  # table and the oracle (test/routing/oracle_* + `rake routing:oracle`) proves this module
  # EQUAL to it. Nothing is deleted.
  module Routing
    VERSION = "I67-quest-state".freeze

    # The exit-label vocabulary AS LANDED (config/db/structure.sql's CHECK; a test pins it
    # ⊆ — and the armed state-value block proves frozen — AC2).
    module ExitLabels
      ALL = RULES.map(&:exit).uniq.sort.freeze
    end

    class << self
      # THE pure decider (R5's landed order; AC4/AC5). `index:` is the oracle's teeth seam —
      # a mutated copy of Decider::INDEX inverts one rule while production's stays frozen.
      def decide(state, index: Decider::INDEX) = Decider.decide(state, index: index)
    end
  end
end
