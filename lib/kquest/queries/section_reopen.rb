# frozen_string_literal: true

require "json"

module Kquest
  module Queries
    # THE RE-OPEN WRITE (I65 `ladder-assembly` §S2.3; supervisor ruling R6).
    # A chapter- or report-level defect that names a section re-opens that
    # section's accept loop. THE ORDER IS THE LAW: the defect rows are
    # STAGED FIRST, then ONE update clears BOTH `accepted_at` and
    # `bound_version_id` (the row leaves the bound set; the artifact is
    # immutable history — BRIEF §6 L11). Everything rides the caller's
    # transaction (the harness's ONE transaction — L9: fused atomic writes).
    #
    # `entries`: [{kind:, text:}] — the level's named defects for THIS
    # section, already validated by the tool (kinds consistency / intent).
    # `raised_by`: "model" | "machine" (the level's mechanical arm re-opens
    # through the same write). Returns the inserted defect ids.
    #
    # A section whose `accepted_at` is already NULL (already re-opened — a
    # second level defect on an open list) is staged and NOT re-cleared: the
    # update's WHERE carries `accepted_at IS NOT NULL`, and a 0-row update is
    # the honest no-op (the open list grows; nothing else moves).
    class SectionReopen
      def self.call(conn:, user_id:, quest_id:, phase_id:, row:, entries:, raised_by: "model")
        ids = []
        now = Time.now
        entries.each do |entry|
          id = conn[:section_defects].insert(
            user_id: user_id, quest_id: quest_id, section_draft_id: row.fetch(:id),
            draft_revision: row.fetch(:revision), kind: entry.fetch(:kind),
            text: entry.fetch(:text), raised_by_phase_id: phase_id, raised_by: raised_by
          )
          ids << id
        end
        # THE CLEAR — AFTER every defect row stands (never the reverse).
        conn[:section_drafts]
          .where(id: row.fetch(:id), quest_id: quest_id)
          .where(Sequel.~(accepted_at: nil))
          .update(accepted_at: nil, bound_version_id: nil, updated_at: now)
        ids
      end
    end
  end
end
