# frozen_string_literal: true

# The two map-building exit labels (I01 DR-34): `survey-build` and
# `explore-build` join `ck_phase_transitions_phase_kind_exit` — the ONLY
# schema change this iteration carries (one CHECK enum, no column, no table,
# no data movement).
#
#   The routing itself is DATA: the four transition rows live in
#   config/db/seeds/transitions.tsv (the seeds loader re-heals them on every
#   `hanami db prepare`), never in this migration — the transition table is
#   first-match DATA and the runner never encodes a transition.
#
#   down: honest, the I21/I30 shape. It REFUSES to prune a quest's history and
#   it never deletes an operator-authored row: the four seeded rows that carry
#   the new labels (every one of them cites `design-law (I01/DR-34)` in its
#   evidence) are removed so the narrowed CHECK can be re-added on a SEEDED
#   database, and any OTHER row carrying either new label raises LOUDLY
#   (atomic) — a rollback never deletes a row the operator wrote. The
#   constraint is then restored byte-identically to its pre-migration list.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text, 'survey-build'::text, 'explore-build'::text])));
    SQL
  end

  down do
    run <<~'SQL'
      DO $$
      BEGIN
        DELETE FROM phase_transitions
          WHERE from_phase IN ('survey', 'explore')
            AND event IN ('phase_complete', 'phase_cap')
            AND evidence LIKE '%design-law (I01/DR-34)%';
        IF EXISTS (SELECT 1 FROM phase_transitions
                   WHERE phase_kind_exit IN ('survey-build', 'explore-build')) THEN
          RAISE EXCEPTION 'survey-build/explore-build down: transition rows carrying a map-building exit remain that are not the seeded I01 DR-34 rows — a rollback never deletes an operator-authored transition row';
        END IF;
      END $$;
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text])));
    SQL
  end
end
