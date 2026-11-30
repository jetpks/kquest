# frozen_string_literal: true

# The I12 endgame-drain kind (lane drain): the first-class `descent-drain`
# phase kind joins the four CHECK-constraint enums in ONE migration —
# `ck_phases_kind` (a phase ROW may carry the kind), `ck_phase_transitions_
# from_phase` / `ck_phase_transitions_to_phase` (the five drain transition
# rows' from/to legs), and `ck_phase_transitions_phase_kind_exit` (the two
# new exit labels `drain-entry` / `drain-repeat`; `drained-exit` and
# `plateau-cut-backstop` already carry). `config/db/structure.sql` is the
# regenerated dump (house round-trip: a created-and-DROPPED scratch DB
# cloned from the migrated `kquest_test` template, migrate, `db prepare`,
# byte-exact dump). Raw-SQL blocks, honest up AND down (the `20261130150000`
# house shape) — down restores the landed I06-era enums byte-exactly.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text])));
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text])));
    SQL
  end
end
