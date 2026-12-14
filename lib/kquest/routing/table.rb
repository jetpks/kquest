# frozen_string_literal: true

require_relative "rules"
require_relative "inventory"

module Kquest
  module Routing
    # THE PRINTED TABLE (I67 `quest-state`) — the human-readable rendering of the named rules
    # from the SAME descriptors the decider runs (documentation and behaviour share one
    # source): one line per rule (the act read from the row's target, the target, the exit
    # label, the from-phase, the event, the instance name — R4's naming), the sentence and the
    # row's evidence path beneath it, then the inventory's REPORTED rows (AC8: copy /
    # shadowed / unreachable / order-dependent pairs / unresolvable — row 93 prints with its
    # class word, R17). `rake routing:table`.
    module Table
      module_function

      def render(inventory: Inventory.new)
        out = +"# Kquest::Routing — the routing rules (#{RULES.size} rules, #{RULES.map(&:family).uniq.size} families, #{ExitLabels::ALL.size} exit labels)\n"
        out << "# ordinal  act        target            exit                    from                 event                   name\n"
        RULES.each do |r|
          act = case r.to
                when "quest-done" then "complete"
                when "paused" then "pause"
                when "stopped" then "stop"
                else "mint"
                end
          out << format("%-8d  %-9s  %-16s  %-22s  %-20s  %-22s  %s\n", r.ordinal, act, r.to, r.exit, r.from, r.event, r.name)
          out << "#          #{r.sentence}\n"
          out << "#          evidence: #{r.evidence}\n"
        end
        out << "\n# REPORTED (the cutover deletes from this list; derived by enumeration over #{inventory.cells} cells)\n"
        %i[copy shadowed unreachable order_dependent unresolvable].each do |klass|
          rows = inventory.by_class(klass)
          detail = rows.map(&:detail).compact.first
          out << "#   #{klass} (#{rows.size}): " + rows.map { |rc| rc.rule.name }.join(", ") +
                 (detail ? "  — #{detail}" : "") + "\n"
        end
        pairs = inventory.pairs.uniq
        by_ordinal = RULES.to_h { |r| [r.ordinal, r] } # I68: ordinals keep their landed numbers (gaps where rules were deleted)
      out << "#   order-dependent PAIRS (#{pairs.size}; swapping the pair changes a decision): " +
               pairs.map { |i, j| "#{by_ordinal[i].name} ↔ #{by_ordinal[j].name}" }.join(", ") + "\n"
        out
      end
    end
  end
end
