# frozen_string_literal: true

# THE LADDER'S ONE MIGRATION (I65 `ladder-assembly`, ENTRY 3 arc 4; θ note
# §2.7 — the accept ladder's chapter and report levels; §G4 R2 — "ONE
# migration that widens ONLY the exit-label CHECK; no column moves").
#
# THE ROUTE this migration serves: SEVEN new honest exit labels (the seven
# rows of `config/db/seeds/transitions.tsv` rows 79–85 — §S3): the chapter
# and report ASSEMBLY rounds, the re-open loop's return rows, the cap pause
# and the stale-standing re-bind. The labels are TABLE VOCABULARY —
# `ck_phase_transitions_phase_kind_exit` must admit them before the seeded
# table can load (`hanami db prepare` runs migrations in timestamp order;
# the seeds land after) — exactly the I64 D18/I56 precedent: "a CHECK is
# widened, never narrowed under live history". The base's 37 labels stay in
# their landed order (the I64 labels keep their landed order — I64's proofs
# read them as `last(7)`, so the ladder labels APPEND AFTER them), the
# seven are APPENDED. 37 → 44.
#
# NOTHING ELSE MOVES (R2): no column, no table, no NOT NULL — the landed
# `section_defects.section_draft_id` stays NOT NULL (ruling R1: an un-named
# level defect lives on the LEVEL's phase row, never in the table).
#
# THE `down` IS HONEST (the I64 shape): it REFUSES LOUDLY while any
# transition row carries a ladder label — a rollback would narrow a CHECK
# under live rows — and, with none, restores the 37-label CHECK
# byte-exactly.
#
# WHY `||=` ON EVERY CONSTANT: Sequel `load`s a migration file twice per
# run; the schema replay drives these constants.
module KquestLadderAssembly
  # The accept ladder's exit labels, in the table's order (§S3).
  LADDER_EXIT_LABELS ||= %w[
    chapter-assemble report-assemble chapter-next level-reopen
    level-escalate level-redraft report-bind
  ].freeze

  # The base's 37 exit labels in their landed order (the I64 widening's own
  # list — the CHECK this migration drops: the 30 pre-loop labels, then the
  # seven loop labels), then the seven ladder labels. INLINED (never a
  # reference into another migration file's module — Sequel `load`s each
  # migration into its own scope and the replay must not depend on load
  # order beyond the timestamps).
  PRE_LADDER_EXIT_LABELS ||= %w[
    autonomy-handoff counter-exit mass-floor-gate mass-decay-armed
    mass-decay-primary plateau-cut-backstop drained-exit descent-repeat
    citation-coverage-exit verification-terminal rework-pause
    route-to-synthesis pause-and-present stop-loud drain-entry drain-repeat
    settle-repeat queue-drained-exit corroborate-repeat explore-repeat
    survey-repeat budget-done graph-remediate remediated-return survey-build
    explore-build theta-band-handoff map-promote map-empty-exit staged-wait
    section-review-rearm section-escalate section-revise section-review-return
    section-review-recheck section-revise-reenter section-review-enter
  ].freeze

  EXIT_CHECK_UP ||= <<~SQL
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY[#{
        (PRE_LADDER_EXIT_LABELS + LADDER_EXIT_LABELS).map { |l| "'#{l}'::text" }.join(', ')
      }])));
  SQL

  EXIT_CHECK_DOWN_REFUSAL ||= <<~'SQL'
    DO $ladder_assembly_exit_down$
    DECLARE
      labelled integer;
    BEGIN
      SELECT count(*) INTO labelled FROM phase_transitions
        WHERE phase_kind_exit IN ('chapter-assemble', 'report-assemble', 'chapter-next',
                                  'level-reopen', 'level-escalate', 'level-redraft',
                                  'report-bind');
      IF labelled > 0 THEN
        RAISE EXCEPTION
          'LADDER-ASSEMBLY-DOWN-REFUSED: % transition row(s) carry a ladder exit label — delete the ladder rows before rolling back',
          labelled;
      END IF;
    END
    $ladder_assembly_exit_down$;
  SQL

  EXIT_CHECK_DOWN ||= <<~SQL
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY[#{
        PRE_LADDER_EXIT_LABELS.map { |l| "'#{l}'::text" }.join(', ')
      }])));
  SQL
end

Sequel.migration do
  up do
    run KquestLadderAssembly::EXIT_CHECK_UP
  end

  down do
    run KquestLadderAssembly::EXIT_CHECK_DOWN_REFUSAL
    run KquestLadderAssembly::EXIT_CHECK_DOWN
  end
end
