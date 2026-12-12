# frozen_string_literal: true

require_relative "enumeration"
require_relative "literals"

module Kquest
  module Routing
    # THE RULE INVENTORY (I67 `quest-state`): every landed row → exactly one named rule, or
    # REPORTED by name with its class — the list the cutover deletes from. Classes, all derived
    # by enumeration over each group's exhaustive set (never prose):
    #   :copy            — a per-band / per-wildcard COPY (one R4 family — the same
    #                      (event, guard, to_phase, exit) — under several from-phases)
    #   :unresolvable    — a guard the landed evaluator cannot evaluate (it raises; R3)
    #   :shadowed        — an earlier applicable rule's guard is implied by this one's (never fires)
    #   :unreachable     — no state of the group's exhaustive enumeration reaches the row
    #   :order_dependent — a pair whose swap changes a decision on an enumerated state
    #   :live            — reached by at least one enumerated state
    RuleClass = Data.define(:rule, :klass, :detail)

    class Inventory
      attr_reader :cells, :pairs

      # ONE derivation per process (the classes are a pure function of RULES and the
      # enumeration) — the default suite's decide and table tests share it; `new` stays
      # eager for the rake task's own run. The FIRST caller may hand in the `observed:`
      # hook (decide_test rides this ONE enumeration pass — E5's cost steer).
      def self.cached(observed: nil)
        @cached ||= new(observed: observed)
      end

      # `observed:` — a hook (event, from, state) called for EVERY enumerated cell, so a
      # caller (decide_test) can ride this ONE derivation pass instead of enumerating a
      # second time.
      def initialize(observed: nil)
        @classes = {}
        @detail = {}
        @cells = 0
        @pairs = []
        @observed = observed
        RULES.each { |r| @classes[r.ordinal] = :unreachable }
        RULES.group_by(&:family).each do |_family, rows|
          rows.each { |r| @classes[r.ordinal] = :copy } if rows.size > 1
        end
        RULES.each { |r| @classes[r.ordinal] = :unresolvable if r.reported }
        Enumeration.groups.each { |event, from| scan_group(event, from) }
      end

      # → [RuleClass] in ordinal order.
      def rules
        RULES.map { |r| RuleClass.new(rule: r, klass: @classes.fetch(r.ordinal), detail: @detail[r.ordinal]) }
      end

      def by_class(klass) = rules.select { |rc| rc.klass == klass }

      private

      def scan_group(event, from)
        list = Decider::INDEX.fetch(event).fetch(from)
        holds_n = Hash.new(0)
        co = Hash.new { |h, k| h[k] = Hash.new(0) }
        first_n = Hash.new(0)
        Enumeration.each_state(event, from, Enumeration.base) do |state|
          @cells += 1
          @observed&.call(event, from, state)
          holds = list.map { |r| !r.reported && r.predicate.call(state) }
          if (first = holds.index(true))
            first_n[list[first].ordinal] += 1
          end
          list.each_with_index do |ri, i|
            next unless holds[i]

            holds_n[ri.ordinal] += 1
            list.each_with_index do |rj, j|
              next unless j > i && holds[j]

              co[rj.ordinal][ri.ordinal] += 1
              pairs_memo[[ri.ordinal, rj.ordinal]] = true if [ri.to, ri.exit] != [rj.to, rj.exit]
            end
          end
        end
        list.each do |r|
          next if @classes[r.ordinal] == :unresolvable

          if first_n[r.ordinal].positive?
            @classes[r.ordinal] = RULES.count { |x| x.family == r.family } > 1 ? :copy : :live
          elsif holds_n[r.ordinal].zero?
            @classes[r.ordinal] = :unreachable
          else
            @classes[r.ordinal] = :shadowed
            @detail[r.ordinal] = "shadowed by " + co[r.ordinal].select { |_i, n| n == holds_n[r.ordinal] }
                                                 .keys.map { |i| RULES.find { |r| r.ordinal == i }.name }.join(" / ")
          end
        end
        pairs_memo.each_key { |pair| @pairs << pair }
      end

      def pairs_memo
        @pairs_memo ||= {}
      end
    end
  end
end
