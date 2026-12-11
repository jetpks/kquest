# frozen_string_literal: true

# STAGE 1 (lane `state`) — the requires name ONLY what exists in this tree.
# Lane `decide` replaces this file at stage 2 with the full version (Rules,
# Decision, Decider, Enumeration, Inventory, Table, ExitLabels, `Routing.decide`).
require_relative "routing/identifiers"
require_relative "routing/state"
require_relative "routing/builder"
require_relative "routing/literals"

module Kquest
  # THE ROUTER IN CODE (I67 `quest-state`, arc 5 ENTRY 1 — the operator's design law: the
  # database stores data at rest; logic lives in Ruby). THIS stage carries the routing
  # STATE (a frozen `Data` value), its ONE reader (`State.build` → `Routing::Builder`,
  # the only code here that sees a connection), the identifier inventory and the
  # literals. Nothing in production calls it — the runner still routes through the
  # landed table; the oracle (stage 2) proves this module EQUAL to it. Nothing is deleted.
  module Routing
    VERSION = "I67-quest-state".freeze
  end
end
