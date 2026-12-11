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
