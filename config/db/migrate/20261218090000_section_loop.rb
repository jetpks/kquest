# frozen_string_literal: true

# THE SECTION LOOP'S ONE MIGRATION (I66 `continuous-acceptance`, ENTRY 4 arc
# 4; θ note §2.7 — continuous acceptance; §G4 R2). ONE new honest exit label
# — `section-loop` (the six rows of `config/db/seeds/transitions.tsv` that
# share it: the five band-entry rows and the return row) — so
# `ck_phase_transitions_phase_kind_exit` must admit it before the seeded
# table can load. The 44 labels stay in their landed order, the one is
# APPENDED. 44 → 45. NOTHING ELSE MOVES: no column, no table.
#
# THE `down` IS HONEST (the I56/I64/I65 shape): it REFUSES LOUDLY while any
# transition row carries the label — a rollback would narrow a CHECK under
# live rows — and, with none, restores the 44-label CHECK byte-exactly.
#
# WHY `||=` ON EVERY CONSTANT: Sequel `load`s a migration file twice per
# run; the schema replay drives these constants.
module KquestContinuousAcceptance
  LOOP_EXIT_LABELS ||= %w[section-loop].freeze

  # The base's 44 exit labels in their landed order (the I65 widening's own
  # list — the 37 pre-ladder labels, then the seven ladder labels), then the
  # loop label. INLINED (never a reference into another migration file's
  # module — Sequel `load`s each migration into its own scope).
  PRE_LOOP_EXIT_LABELS ||= %w[
    autonomy-handoff counter-exit mass-floor-gate mass-decay-armed
    mass-decay-primary plateau-cut-backstop drained-exit descent-repeat
    citation-coverage-exit verification-terminal rework-pause
    route-to-synthesis pause-and-present stop-loud drain-entry drain-repeat
    settle-repeat queue-drained-exit corroborate-repeat explore-repeat
    survey-repeat budget-done graph-remediate remediated-return survey-build
    explore-build theta-band-handoff map-promote map-empty-exit staged-wait
    section-review-rearm section-escalate section-revise section-review-return
    section-review-recheck section-revise-reenter section-review-enter
    chapter-assemble report-assemble chapter-next level-reopen
    level-escalate level-redraft report-bind
  ].freeze

  EXIT_CHECK_UP ||= <<~SQL
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY[#{
        (PRE_LOOP_EXIT_LABELS + LOOP_EXIT_LABELS).map { |l| "'#{l}'::text" }.join(', ')
      }])));
  SQL

  EXIT_CHECK_DOWN_REFUSAL ||= <<~'SQL'
    DO $continuous_acceptance_exit_down$
    DECLARE
      labelled integer;
    BEGIN
      SELECT count(*) INTO labelled FROM phase_transitions
        WHERE phase_kind_exit IN ('section-loop');
      IF labelled > 0 THEN
        RAISE EXCEPTION
          'CONTINUOUS-ACCEPTANCE-DOWN-REFUSED: % transition row(s) carry the section-loop exit label — delete the loop rows before rolling back',
          labelled;
      END IF;
    END
    $continuous_acceptance_exit_down$;
  SQL

  EXIT_CHECK_DOWN ||= <<~SQL
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY[#{
        PRE_LOOP_EXIT_LABELS.map { |l| "'#{l}'::text" }.join(', ')
      }])));
  SQL
end

Sequel.migration do
  up do
    run KquestContinuousAcceptance::EXIT_CHECK_UP
  end

  down do
    run KquestContinuousAcceptance::EXIT_CHECK_DOWN_REFUSAL
    run KquestContinuousAcceptance::EXIT_CHECK_DOWN
  end
end
