# frozen_string_literal: true

module Kquest
  module Queries
    # THE STALENESS MEASURE (I65 R6b) — ONE definition, two callers: the
    # binder's STALE arm (`Tools::ReportBind#stale_standing_version?`) and
    # the runner's `v_stale_standing` guard (`Orchestrator::PhaseRunner`)
    # both delegate here; never two independent copies that can drift (the
    # house's F2 lesson, in the `Queries::SectionDrafts` shape).
    #
    # A standing version is STALE iff
    # (a) a row it marked (`bound_version_id` = the standing version's id)
    #     has `accepted_at IS NULL` — it guards any other writer (the
    #     re-open's own write clears both fields per R6, so it cannot fire
    #     from the re-open itself); OR
    # (b) ANY accepted placed section of the quest (`accepted_at` NOT NULL,
    #     `stage_key` NULL) is not bound in it — `bound_version_id IS
    #     DISTINCT FROM` the standing version's id, NULL included —
    #     regardless of timestamps: a section re-opened, revised and
    #     re-accepted AFTER the bind still supersedes the standing version
    #     (no temporal clause — the standing version's bound_at reads
    #     nothing here).
    class StaleStanding
      def initialize(conn:)
        @conn = conn
      end

      def call(quest_id:, standing:)
        return false unless standing

        marked_reopened = @conn[:section_drafts]
                          .where(bound_version_id: standing.fetch(:id), accepted_at: nil)
                          .count.positive?
        unbound_accepted = @conn[:section_drafts]
                           .where(quest_id: quest_id)
                           .exclude(accepted_at: nil)
                           .where(stage_key: nil)
                           .where(Sequel.lit("bound_version_id IS DISTINCT FROM ?",
                                             standing.fetch(:id)))
                           .count.positive?
        marked_reopened || unbound_accepted
      end
    end
  end
end
