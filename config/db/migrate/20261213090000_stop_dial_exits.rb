# frozen_string_literal: true

# TWO NEW EXIT LABELS FOR THE TERMINUS AXIS (I56 `stop-dial-conformance`;
# Spec §S1.5, AC2/AC5; migration 42 of the lane's two).
#
# BRIEF §4 "What ends a quest" and the operator's ruling of 2026-12-07
# (notes/finding-20261207T0605Z-churn-at-balanced-theta.md): θ orders work;
# `stop` alone terminates. The table's band rows gain the three-shape drain —
# `staged-wait` (an empty owed set with undisposed proposals pauses with a
# stated reason, never refuses) and `map-empty-exit` (churn's honest
# terminus at an empty map, carrying the blind-spot note) — and the
# checkpoint rows re-guard on `quest_stop = scope-complete`. Every changed
# row cites the law it serves in its `evidence` cell (Spec §S1.4); the two
# labels are TABLE VOCABULARY, so the exit CHECK must admit them before the
# seeded 77-row table can load: `hanami db prepare` runs migrations in
# timestamp order, so 42 widens the CHECK and the seeds land after it.
#
# A CHECK IS WIDENED, NEVER NARROWED under live history (I47's law — the
# `theta_replaces_mode` precedent): the base's 28 labels stay in their
# landed order and `map-empty-exit`, `staged-wait` are APPENDED. None is
# removed; the retired labels remain admitted until the Retire entry prunes
# their rows (BRIEF §4 "Retired").
#
# THE `down` IS HONEST (`20261212090000_report_baselines.rb`'s shape): it
# REFUSES LOUDLY while any `phase_transitions` row carries either new label
# — a rollback would narrow a CHECK under live rows, and history is never
# pruned by a rollback — and, with none, restores the base's 28-label CHECK
# byte-exactly. No data phase: the labels are seed data the re-seed owns.
#
# WHY `||=` ON EVERY CONSTANT BELOW: Sequel `load`s a migration file twice
# per run (once to resolve the current version, once to apply it), so a
# plain assignment warns "already initialized constant" on stderr — and the
# schema replay drives these constants (`test/db/stop_dial_schema_test.rb`
# requires them, never a copy).
module KquestStopDialExits
  # The base's 28 labels in their landed order (the I47 `theta_replaces_mode`
  # widening's own list — the CHECK this migration drops), then the two new.
  BASE_LABELS ||= %w[
    autonomy-handoff counter-exit mass-floor-gate mass-decay-armed
    mass-decay-primary plateau-cut-backstop drained-exit descent-repeat
    citation-coverage-exit verification-terminal rework-pause
    route-to-synthesis pause-and-present stop-loud drain-entry drain-repeat
    settle-repeat queue-drained-exit corroborate-repeat explore-repeat
    survey-repeat budget-done graph-remediate remediated-return survey-build
    explore-build theta-band-handoff map-promote
  ].freeze
  NEW_LABELS ||= %w[map-empty-exit staged-wait].freeze

  DDL_UP ||= <<~'SQL'
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text, 'survey-build'::text, 'explore-build'::text, 'theta-band-handoff'::text, 'map-promote'::text, 'map-empty-exit'::text, 'staged-wait'::text])));
  SQL

  # The refusal arm — its own constant so the replay can fire it on a
  # database that HAS labelled rows without touching the restore.
  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $stop_dial_exits_down$
    DECLARE
      labelled integer;
    BEGIN
      SELECT count(*) INTO labelled FROM phase_transitions
        WHERE phase_kind_exit IN ('map-empty-exit', 'staged-wait');
      IF labelled > 0 THEN
        RAISE EXCEPTION
          'STOP-DIAL-EXITS-DOWN-REFUSED: % transition row(s) carry map-empty-exit or staged-wait — a rollback would narrow a CHECK under live rows (history is never pruned); re-seed the table without the two labels first',
          labelled;
      END IF;
    END
    $stop_dial_exits_down$;
  SQL

  # The restore arm: the base's 28 labels, byte-exact (I47's landed order).
  DDL_DOWN ||= <<~'SQL'
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text, 'survey-build'::text, 'explore-build'::text, 'theta-band-handoff'::text, 'map-promote'::text])));
  SQL
end

Sequel.migration do
  up do
    run KquestStopDialExits::DDL_UP
  end

  down do
    run KquestStopDialExits::DDL_DOWN_REFUSAL
    run KquestStopDialExits::DDL_DOWN
  end
end
