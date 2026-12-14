# frozen_string_literal: true

# θ REPLACES THE QUEST MODE (I47 `theta-replaces-mode`; plan-20261207T0112Z-v3
# ENTRY 2). The v2 `quests.mode` column and its `ck_quests_mode` CHECK leave
# the schema; `theta` (the trimodal dial: depth / balanced / breadth) and
# `stop` (its own two-value terminus axis: scope-complete / churn) arrive in
# their place — on the QUEST as the default and on every CHAPTER as an
# override. The laws this encodes, each cited where it stands:
#
#   BRIEF §6 L5 — θ is the shape of attention, trimodal, read at EVERY
#   boundary, and "every value carries who set it and why": hence
#   `theta_set_by` and `theta_reason` beside both values, with the chapter's
#   pair held consistent by one CHECK (`ck_chapters_theta_provenance`).
#   BRIEF §6 L6 + §4 "What ends a quest" — `stop` decides whether an empty
#   owed set ends the quest (scope-complete) or keeps promoting from the map
#   (churn), so it is a second axis on the quest row, never a fourth θ value.
#   BRIEF §3 — the owed set is the skeleton's; BRIEF §4.2 — the band is the
#   round's SHAPE (fan-out / effort / traversal order), never a new phase
#   kind, which is why `ck_phases_kind` does not move here.
#   Provenance: notes/note-20261207T0018Z-theta-question-tree-and-the-accept-
#   ladder.md §2.1 (the four things θ controls), §2.2 (the two-step ruling:
#   the READER is re-pointed, the kinds stay), §2.9 (the stop axis).
#
# TWO SHAPES COPIED FROM THE I19 PRECEDENT
# (`20261203080000_add_settle_phase_kind_and_quest_mode.rb`): raw-SQL up AND
# down, and an HONEST down — it restores `mode` + `ck_quests_mode` exactly as
# that migration had them, so a rollback returns every quest to the v2
# default. It PRUNES NOTHING: history is never pruned by a rollback, so a
# database still carrying θ-band rows fails LOUDLY when the narrowed exit
# CHECK is re-added, and the operator sees that a data decision (re-seed the
# table) is owed before the rollback can complete.
#
# The exit CHECK is WIDENED ONLY. `theta-band-handoff` (the band re-route:
# the drained band hands to the band the CURRENT θ names) and `map-promote`
# (`stop = churn` promotes from the map) are appended to the base's 26
# labels; none is removed. A CHECK cannot be narrowed while rows still carry
# a retired label — `budget-done` / `explore-build` / `survey-build` are
# still on the 62 rows this migration runs against, and their retirement is
# the Retire entry's (BRIEF §4 "Retired"), not a schema change's.
#
# `config/db/structure.sql` is the regenerated dump (`hanami db prepare`
# writes it — a second prepare leaves the tree clean: the dump is a fixed
# point).
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE quests DROP CONSTRAINT ck_quests_mode;
      ALTER TABLE quests DROP COLUMN mode;
      ALTER TABLE quests ADD COLUMN theta text NOT NULL DEFAULT 'balanced';
      ALTER TABLE quests ADD COLUMN stop text NOT NULL DEFAULT 'scope-complete';
      ALTER TABLE quests ADD COLUMN theta_set_by text NOT NULL DEFAULT 'operator';
      ALTER TABLE quests ADD COLUMN theta_reason text;
      ALTER TABLE quests
        ADD CONSTRAINT ck_quests_theta CHECK ((theta = ANY (ARRAY['depth'::text, 'balanced'::text, 'breadth'::text])));
      ALTER TABLE quests
        ADD CONSTRAINT ck_quests_stop CHECK ((stop = ANY (ARRAY['scope-complete'::text, 'churn'::text])));
      ALTER TABLE quests
        ADD CONSTRAINT ck_quests_theta_set_by CHECK ((theta_set_by = ANY (ARRAY['model'::text, 'operator'::text])));
      ALTER TABLE chapters ADD COLUMN theta text;
      ALTER TABLE chapters ADD COLUMN theta_set_by text;
      ALTER TABLE chapters ADD COLUMN theta_reason text;
      ALTER TABLE chapters
        ADD CONSTRAINT ck_chapters_theta CHECK ((theta IS NULL) OR (theta = ANY (ARRAY['depth'::text, 'balanced'::text, 'breadth'::text])));
      ALTER TABLE chapters
        ADD CONSTRAINT ck_chapters_theta_set_by CHECK ((theta_set_by IS NULL) OR (theta_set_by = ANY (ARRAY['model'::text, 'operator'::text])));
      ALTER TABLE chapters
        ADD CONSTRAINT ck_chapters_theta_provenance CHECK (((theta IS NULL) AND (theta_set_by IS NULL) AND (theta_reason IS NULL))
            OR ((theta IS NOT NULL) AND (theta_set_by IS NOT NULL) AND (theta_reason IS NOT NULL) AND (theta_reason ~ '\S'::text)));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text, 'survey-build'::text, 'explore-build'::text, 'theta-band-handoff'::text, 'map-promote'::text])));
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text, 'survey-build'::text, 'explore-build'::text])));
      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_theta_provenance;
      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_theta_set_by;
      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_theta;
      ALTER TABLE chapters DROP COLUMN theta_reason;
      ALTER TABLE chapters DROP COLUMN theta_set_by;
      ALTER TABLE chapters DROP COLUMN theta;
      ALTER TABLE quests DROP CONSTRAINT ck_quests_theta_set_by;
      ALTER TABLE quests DROP CONSTRAINT ck_quests_stop;
      ALTER TABLE quests DROP CONSTRAINT ck_quests_theta;
      ALTER TABLE quests DROP COLUMN theta_reason;
      ALTER TABLE quests DROP COLUMN theta_set_by;
      ALTER TABLE quests DROP COLUMN stop;
      ALTER TABLE quests DROP COLUMN theta;
      ALTER TABLE quests ADD COLUMN mode text NOT NULL DEFAULT 'report';
      ALTER TABLE quests
        ADD CONSTRAINT ck_quests_mode CHECK ((mode = ANY (ARRAY['report'::text, 'depth'::text, 'breadth'::text, 'library'::text])));
    SQL
  end
end
