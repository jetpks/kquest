# frozen_string_literal: true

module Kquest
  module Tools
    # The gate dashboard (I05 §5 — T-GATE): EXACTLY the parity fields, over
    # the SAME law views any phase gate sweeps. No decorative fields, no
    # invisible rules. The answer is the frozen shape with this quest's
    # values in the field slots (status=gate, 1:1 both directions).
    #
    # I60 D6/D3 (amended 2026-12-08 — a logged instrument change): each
    # NONZERO zero is followed by the offending claims — ` [<first 8
    # K-names in quest_seq order>[ +N more]]` — from the SAME reader the
    # gates sweep (StatusSnapshot#zero_violations; the finding §8: a repair
    # session read thirteen claims one at a time because the counts named no
    # claim). One render, no new tool (census 31).
    class Status < Base
      tool_name "status"

      parameters { {"type" => "object", "properties" => {}} }

      def execute(**_args)
        snapshot = Kquest::Queries::StatusSnapshot.new(conn: conn)
        fields = snapshot.status_fields(user_id: user_id, quest_id: quest_id)
        violations = snapshot.zero_violations(quest_id: quest_id, cap: STATUS_ID_CAP)
        "status: claims=#{fields[:claims]} evidence=#{fields[:evidence]} " \
          "decompose_remaining=#{fields[:decompose_remaining]} " \
          "frontier_open=#{fields[:frontier_open]} frontier_mass=#{fields[:frontier_mass]} " \
          "#{zero_cell(violations, :bare_claims)} #{zero_cell(violations, :unreferenced)} " \
          "#{zero_cell(violations, :dual_arm_claims)} #{zero_cell(violations, :under_parented)}"
      end

      private

      # The first 8 seqs per nonzero zero, then the honest +N more (§S1.11).
      STATUS_ID_CAP = 8

      def zero_cell(violations, zero)
        set = violations.fetch(zero)
        return "#{zero}=#{set.fetch(:count)}" if set.fetch(:count).zero?

        names = set.fetch(:seqs).map { |seq| "K#{seq}" }
        names << "+#{set.fetch(:count) - names.size} more" if set.fetch(:count) > names.size
        "#{zero}=#{set.fetch(:count)} [#{names.join(', ')}]"
      end
    end
  end
end
