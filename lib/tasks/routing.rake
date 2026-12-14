# frozen_string_literal: true

# `rake routing:table` — print the routing rules (I67 `quest-state`): one line per named rule
# from the SAME descriptors the decider runs, then the inventory's reported rows. A view, never
# a gate: the oracle's tests are the proof.
desc "Print Kquest::Routing's rules and the inventory's reported rows (one source with the decider)"
task "routing:table" do
  $LOAD_PATH.unshift(File.expand_path("../../lib", __dir__)) # the reference's "../lib" resolved lib/lib (named deviation)
  require "kquest/routing"
  $stdout.write Kquest::Routing::Table.render
end

# I69 `routing-tests` (ledger R4 / D7 / AC8): the rules-fired census — pure, test-side,
# CPU-bound OUTSIDE any reactor (E5): its own rake gate, never a default-suite class.
desc "The rules-fired census: decide over the full Enumeration + the hand-built cells; every live rule fires on >= 1 cell or prints UNFIRED <rule> BECAUSE <reason>"
task "routing:census" do
  $LOAD_PATH.unshift(File.expand_path("../../lib", __dir__))
  require "kquest/routing"
  require_relative "../../test/routing/rules_fired_census"
  Kquest::Routing::RulesFiredCensus.run
end
