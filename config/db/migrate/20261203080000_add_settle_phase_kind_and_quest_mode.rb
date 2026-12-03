# frozen_string_literal: true

# The first WORK KIND (quest restructure stage 2, I19 `settle`; I01 DR-24):
# the report-mode phase kind `settle` and the quest-level question it answers
# (`quests.mode`) land in ONE migration — the I12 kind-migration shape
# (`20261130190000_add_descent_drain_phase_kind.rb`: raw-SQL up AND down,
# four CHECK enums) plus the `quests.mode` column its entry row's guard reads
# (ruling (b): `quest_mode = report`). `ck_phases_kind` gains `settle`;
# `ck_phase_transitions_from_phase` / `ck_phase_transitions_to_phase` gain
# the three settle rows' legs; `ck_phase_transitions_phase_kind_exit` gains
# `settle-repeat` / `queue-drained-exit`. The design side moves in the same
# change: `design/I01-core-model/artifacts/schema.sql` carries the identical
# `ck_phases_kind` list and the identical `quests.mode` column + CHECK (the
# fidelity digest deparses both sides; the three phase_transitions enums have
# no design-side DDL — DR-23's clause — so they produce no fidelity line).
# `config/db/structure.sql` is the regenerated dump. DOWN is honest: it drops
# `ck_quests_mode` and the `mode` column (every quest returns to the default
# on the next up) and restores the I12-era enums byte-exactly; on a database
# that already carries `settle` phases or settle transition rows the CHECK
# re-adds FAIL loudly — history is never pruned by a rollback.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text])));
      ALTER TABLE quests ADD COLUMN mode text NOT NULL DEFAULT 'report';
      ALTER TABLE quests
        ADD CONSTRAINT ck_quests_mode CHECK ((mode = ANY (ARRAY['report'::text, 'depth'::text, 'breadth'::text, 'library'::text])));
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE quests DROP CONSTRAINT ck_quests_mode;
      ALTER TABLE quests DROP COLUMN mode;
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text])));
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text])));
    SQL
  end
end
