# frozen_string_literal: true

# The two budget-terminated kinds and the filed note (quest restructure
# stage 2, I21 `explore-survey`; I01 DR-26): ONE migration carries the
# breadth question's kind `explore`, the library question's kind `survey`,
# and the three-valued filed note breadth writes when a light pass grades a
# question undiagnostic.
#
#   the phase kinds `explore` and `survey` — the I12/I19/I20 kind-migration
#     shape: the four CHECK enums gain the two kinds (`explore`, `survey`
#     last on the from/to legs and in ck_phases_kind) and their exit labels
#     (`explore-repeat`, `survey-repeat`, and `budget-done` — the label of
#     the rows that let a kind-specific budget exit beat the wildcard: the
#     transition table evaluates in ordinal order and the FIRST applicable
#     row fires, so the seeds move every any-* row below every specific
#     row — data, never a runner change).
#
#   frontier_entries.closure_type += undetermined, not-checkable — the two
#     VERDICT closures (the three mechanism closures fetch | internal |
#     refusal stay byte-identical): the filed note's type. `undetermined`
#     is a question the light pass graded likely or possible — recorded
#     with its grade, not settled; `not-checkable` failed the entry gate
#     (K75: checkability = an assertion verifiable with readily available
#     evidence). The output is a grade, never a verdict (K148: non-
#     satisfaction says nothing for or against; the battery terminates in
#     an asymmetric three-valued decision rule, not in proof).
#
#   frontier_entries.closure_note — the note itself (what was found and
#     what was not — the K235 discipline), REQUIRED for exactly the two
#     verdict closures and FORBIDDEN for the three mechanism closures
#     (ck_frontier_closure_note: the biconditional). Two refinements of the
#     plan's literal expression, each proven from the defect's side by the
#     schema rig: `closure_note ~ '\S'` (a note carries a non-whitespace
#     character — btrim() trims SPACES only, so a tab/newline-only note would
#     pass a char_length test) and COALESCE(…, false) on the closure side
#     (an OPEN row's NULL closure_type would else make the biconditional
#     evaluate to NULL, which a CHECK treats as satisfied — an open entry
#     could carry a stray note).
#
#   down: honest — it REFUSES to prune. A rollback that would delete an
#     explore/survey phase row or a filed note raises LOUDLY (atomic); a
#     transition row on the new legs that is NOT one of the eight seeded
#     rows (every seed row carries `design-law (I01/DR-26)` in its evidence)
#     raises too — a rollback never deletes an operator-authored row. The
#     eight seeded rows are config data and are removed (db prepare re-seeds
#     them) so the narrowed CHECKs can be re-added on a SEEDED database —
#     the I19/I20 downs cannot run there without first emptying the table.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE frontier_entries
        ADD COLUMN closure_note text;
      ALTER TABLE frontier_entries
        ADD CONSTRAINT ck_frontier_closure_note CHECK (
          (COALESCE(closure_type = ANY (ARRAY['undetermined'::text, 'not-checkable'::text]), false))
          = (closure_note IS NOT NULL AND closure_note ~ '\S'::text));
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_closure_type;
      ALTER TABLE frontier_entries
        ADD CONSTRAINT ck_frontier_closure_type CHECK ((closure_type = ANY (ARRAY['fetch'::text, 'internal'::text, 'refusal'::text, 'undetermined'::text, 'not-checkable'::text])));
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text])));
    SQL
  end

  down do
    run <<~'SQL'
      DO $$
      DECLARE
        kinds integer;
        notes integer;
      BEGIN
        SELECT count(*) INTO kinds FROM phases WHERE kind IN ('explore', 'survey');
        IF kinds > 0 THEN
          RAISE EXCEPTION 'explore-survey down: % phase row(s) of kind explore/survey exist — a rollback never deletes a quest''s phase history', kinds;
        END IF;
        SELECT count(*) INTO notes FROM frontier_entries
          WHERE closure_note IS NOT NULL OR closure_type IN ('undetermined', 'not-checkable');
        IF notes > 0 THEN
          RAISE EXCEPTION 'explore-survey down: % filed note(s) exist (closure_type undetermined/not-checkable or a closure_note) — a rollback never prunes what a light pass recorded', notes;
        END IF;
        DELETE FROM phase_transitions
          WHERE (from_phase IN ('explore', 'survey')
                 OR (from_phase IN ('briefing-init', 'decompose') AND to_phase IN ('explore', 'survey')))
            AND evidence LIKE '%design-law (I01/DR-26)%';
        IF EXISTS (SELECT 1 FROM phase_transitions
                   WHERE from_phase IN ('explore', 'survey') OR to_phase IN ('explore', 'survey')
                      OR phase_kind_exit IN ('explore-repeat', 'survey-repeat', 'budget-done')) THEN
          RAISE EXCEPTION 'explore-survey down: transition rows on the explore/survey legs remain that are not the seeded I21 rows — a rollback never deletes an operator-authored transition row';
        END IF;
      END $$;
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text])));
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text])));
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_closure_type;
      ALTER TABLE frontier_entries
        ADD CONSTRAINT ck_frontier_closure_type CHECK ((closure_type = ANY (ARRAY['fetch'::text, 'internal'::text, 'refusal'::text])));
      ALTER TABLE frontier_entries
        DROP CONSTRAINT ck_frontier_closure_note,
        DROP COLUMN closure_note;
    SQL
  end
end
