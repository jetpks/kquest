# frozen_string_literal: true

# `ruby script/routing_identifiers.rb` (from the repo root; `--json` for the machine form) —
# PROVES the identifier map TOTAL (I67 `quest-state`): every identifier the ROUTING RULES'
# guard texts name (`Kquest::Routing::RULES` — I68: the retired seed TSV's rows are CODE now)
# and every metric the 19 stop rules read (`Kquest::Routing::StopRules::RAW`) is exactly one
# named `Kquest::Routing::State` field (or a stop rule's own threshold key). Prints the
# inventory (identifier → field → type → reader) and exits non-zero on any gap.
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "kquest/routing"
require "bigdecimal"

# the flag is deleted BEFORE the positional reads, so `--json` alone reads the
# code law's rows and prints the machine form
json = ARGV.delete("--json")
inv = Kquest::Routing::Identifiers::INVENTORY
# The literal words (F-REF-1) — the state lane's frozen vocabulary; lane `decide`'s
# Enumeration::VOCAB is a stage-2 constant and is not referenced here. LITERAL_WORDS
# carries the θ/stop words, the twelve phase kinds, the review verdicts and the ladder
# levels — every bare RHS word the landed evaluator resolves to itself.
lits = Kquest::Routing::LITERAL_WORDS
used = Hash.new { |h, k| h[k] = [] }
unresolvable = []
Kquest::Routing::RULES.each do |rule|
  guard = rule.guard
  i = rule.ordinal - 1
  guard.split(/\s+AND\s+/).each do |conj|
    conj.split(/\s+OR\s+/).each do |raw|
      c = raw.strip.sub(/\s+over\s+\S+\z/, "")
      if (m = c.match(/\A([a-zA-Z_][a-zA-Z0-9_.]*)\s*(>=|<=|>|<|=)\s*(\S+)\z/))
        used[m[1]] << i + 1
        rhs = m[3]
        if rhs.match?(/\A\d+(\.\d+)?\z/) || lits.include?(rhs)
          nil
        elsif rhs.match?(/\A(quest|phase|descent|engine|tools|assurance)\.[a-z_]+\z/)
          used[rhs] << i + 1
        else
          unresolvable << [i + 1, c] # the landed evaluator RAISES here (ledger P9) — reported by row
        end
      elsif c == "none"
        next
      elsif c.match?(/\A[a-zA-Z_][a-zA-Z0-9_.]*\z/)
        used[c] << i + 1
      else
        unresolvable << [i + 1, c]
      end
    end
  end
end
stops = Kquest::Routing::StopRules::RAW
stop_keys = stops.map { |r| r[7] }
metrics = Kquest::Routing::Identifiers::STOP_RULE_METRICS
problems = []
problems << "stop-rule metric map covers #{metrics.size} rules, the code carries #{stops.size}" unless metrics.size == stops.size && (stops.map(&:first) - metrics.keys).empty?
problems.concat((used.keys - inv.keys).map { |n| "GUARD IDENTIFIER #{n.inspect} has no State field" })
problems.concat((metrics.values - inv.keys).map { |n| "STOP METRIC #{n.inspect} has no State field" })
problems.concat((stop_keys - inv.keys - Kquest::Routing::Literals::STOP_RULE_ROWS.map { |r| r[1] }).map { |k| "STOP THRESHOLD KEY #{k.inspect} is neither a field nor a stop rule's key" })
problems.concat((inv.keys - used.keys - metrics.values).map { |n| "FIELD #{n.inspect} is read by no guard and no stop rule" })
state_members = Kquest::Routing::State.members
problems.concat(inv.values.reject { |f| state_members.include?(f.member) }.map { |f| "member :#{f.member} missing from State" })
puts "identifier map: #{used.keys.size} guard identifiers · #{metrics.values.uniq.size} stop metrics · #{inv.size} fields · State members #{state_members.size} · unresolvable guard clauses #{unresolvable.inspect}"
if json
  require "json"
  puts JSON.pretty_generate(inv.map { |name, f| {identifier: name, field: f.member, type: f.kind.to_s + (f.nilable ? "|nil" : ""), reader: f.source, rows: used[name] } })
else
  inv.each { |name, f| puts format("  %-30s %-30s %-12s %s", name, f.member, f.kind.to_s + (f.nilable ? "|nil" : ""), f.source) }
end
if problems.empty?
  puts "IDENTIFIER_MAP_TOTAL"
else
  warn problems.join("\n")
  exit 1
end
