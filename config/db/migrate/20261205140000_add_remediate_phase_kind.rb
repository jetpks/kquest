# frozen_string_literal: true

# The `remediate` phase kind (I30 `remediate`, ENTRY 2 of the suite-remediate-
# wall plan; I01 DR-32): ONE migration carries the eleventh kind into the four
# CHECK enums — the I19/I20/I21 kind-migration shape (`20261203100000_add_
# explore_survey_kinds_and_file_note_closures.rb` is the template):
#
#   the phase kind `remediate` — last in ck_phases_kind and in the
#     from_phase / to_phase legs of ck_phase_transitions_*; its two exit
#     labels (`graph-remediate` — the zeros-refused boundary's loud-but-
#     ROUTED exit; `remediated-return` — the remediate round's return to a
#     NEW round of the refused kind) join the exit enum.
#
#   The routing itself is DATA: the seven transition rows live in
#   config/db/seeds/transitions.tsv (the seeds loader re-heals them on every
#   `hanami db prepare`), never in this migration — the transition table is
#   first-match DATA and the runner never encodes a transition.
#
#   down: honest — it REFUSES to prune (the I21 law). A rollback that would
#   delete a `remediate` phase row raises LOUDLY (atomic): a quest that ran a
#   remediate round keeps its history, so the rollback stops before any DDL.
#   The seven seeded rows are config data and are removed (every seed row
#   carries `design-law (I01/DR-32)` in its evidence; `db prepare` re-seeds
#   them) so the narrowed CHECKs can be re-added on a SEEDED database; a row
#   on the remediate legs that is NOT one of the seeded rows (an operator-
#   authored row) raises too — a rollback never deletes an operator's row.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text, 'remediate'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text, 'remediate'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text, 'remediate'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text])));
    SQL
  end

  down do
    run <<~'SQL'
      DO $$
      DECLARE
        kinds integer;
      BEGIN
        SELECT count(*) INTO kinds FROM phases WHERE kind = 'remediate';
        IF kinds > 0 THEN
          RAISE EXCEPTION 'remediate down: % phase row(s) of kind remediate exist — a rollback never deletes a quest''s phase history', kinds;
        END IF;
        DELETE FROM phase_transitions
          WHERE (from_phase = 'remediate' OR (from_phase = 'any-phase' AND to_phase = 'remediate'))
            AND evidence LIKE '%design-law (I01/DR-32)%';
        IF EXISTS (SELECT 1 FROM phase_transitions
                   WHERE from_phase = 'remediate' OR to_phase = 'remediate'
                      OR phase_kind_exit IN ('graph-remediate', 'remediated-return')) THEN
          RAISE EXCEPTION 'remediate down: transition rows on the remediate legs remain that are not the seeded I30 rows — a rollback never deletes an operator-authored transition row';
        END IF;
      END $$;
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text])));
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text])));
    SQL
  end
end
