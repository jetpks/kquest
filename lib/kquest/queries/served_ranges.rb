# frozen_string_literal: true

module Kquest
  module Queries
    # The read-receipt containment guard (ENTRY 2 byte-citations): a citation
    # is legal iff its byte range is covered by the UNION of the byte ranges
    # actually SERVED to this quest for that source (the plan's "read
    # receipts as the anti-hallucination guard" law). Two reads may jointly
    # cover one citation (merged-interval containment); ANY session's
    # receipts count (a quest's knowledge, not a session's); another quest's
    # receipts never do. Receipts are byte ranges of the immutable snapshot —
    # never chunk ids — so chunk regeneration cannot invalidate coverage.
    #
    # The ONE implementation: `covered?` answers the guard; `nearest_served`
    # locates the closest legal range for the refusal's teaching (the
    # merged interval with the greatest overlap with the cited range; zero
    # overlap → the closest by byte distance; ties → the earliest
    # byte_start; no receipts → nil). ServeReceipts is the one writer; this
    # object only reads.
    class ServedRanges
      def initialize(conn:)
        @conn = conn
      end

      # The merged [start, end) intervals this quest's serve receipts hold
      # for the source, ascending — the containment universe.
      def merged_ranges(quest_id:, source_id:)
        rows = @conn[:serve_receipts]
               .where(quest_id: quest_id, source_id: source_id)
               .order(:byte_start, :byte_end)
               .select(:byte_start, :byte_end).to_a
        rows.each_with_object([]) do |row, merged|
          start_off = row.fetch(:byte_start)
          end_off = row.fetch(:byte_end)
          last = merged.last
          # touching intervals ([0,10) + [10,20)) are contiguous coverage —
          # merge them exactly like overlapping ones
          if last && start_off <= last[1]
            last[1] = end_off if end_off > last[1]
          else
            merged << [start_off, end_off]
          end
        end
      end

      # The guard: the cited [byte_start, byte_end) range lies inside ONE
      # merged interval (equivalently the union of the raw receipts).
      def covered?(quest_id:, source_id:, byte_start:, byte_end:)
        merged_ranges(quest_id: quest_id, source_id: source_id)
          .any? { |s, e| s <= byte_start && byte_end <= e }
      end

      # The refusal's locate (T-LOCATE): the merged interval with the
      # GREATEST overlap with the cited range; zero overlap → the closest
      # by byte distance (the gap between the two ranges); ties → the
      # earliest byte_start. No receipts → nil (the refusal renders
      # "nothing yet").
      def nearest_served(quest_id:, source_id:, byte_start:, byte_end:)
        ranges = merged_ranges(quest_id: quest_id, source_id: source_id)
        return nil if ranges.empty?

        ranges.max_by { |s, e| [overlap(s, e, byte_start, byte_end), -s] }
      end

      private

      # Overlapping bytes, then the byte distance (0 when they touch — a
      # zero-overlap tie between touching and abutting ranges resolves to
      # the earliest by the -s ordering above).
      def overlap(s, e, cited_start, cited_end)
        [e, cited_end].min - [s, cited_start].max
      end
    end
  end
end
