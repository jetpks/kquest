# frozen_string_literal: true

# THE SECTION DEFECTS TABLE (I64 `section-review`, ENTRY 2 arc 4; BRIEF §6
# L8, L12, L15; θ note §2.7 — the accept ladder's typed defect list, §7.7 —
# keyed to the SECTION'S DRAFT, never to a question; plan ENTRY 2 `:303–347`).
#
# THE LAW THIS TABLE SERVES: a section's accept loop is the fixpoint (draft,
# typed defect list, verdict). A defect is typed over the six kinds
# (citation / warrant / rival / intent / prose / consistency — the CHECK
# below) and is raised by the MACHINE (`raised_by = machine`: the mechanical
# arm's citation and warrant rows — `ck_section_defects_machine_kinds` makes
# "the graph-side checks are the machine's" a schema law: a model-raised row
# is never citation or warrant) or by the MODEL (the four judgment kinds).
#
# THE KEY (§G4 R1): `section_draft_id` → the DRAFT ROW (one open list per
# draft whichever identity column it stands under — question | chapter |
# stage_key), with `draft_revision`, the revision the defect was raised
# against. THE OPEN LIST of a draft = its rows with `resolved_at IS NULL`.
# A defect resolves ONLY by SUPERSESSION (§G4 R8): when the arm is armed for
# a NEWER draft revision, every still-open older defect gets
# `resolution = 'superseded'` (never 'revised' — whether a defect is FIXED is
# the next review's judgment, never inferred from a word). The second value
# this entry considered ('accepted') cannot occur — an accept is refused over
# open mechanical defects and a model list in the same round is a defects
# verdict (one verdict per round) — so it is not a value (prefer deletions).
#
# SECTION_DRAFTS NEEDS TWO THINGS SO AN ACCEPT CAN BE RECORDED: the landed
# `ck_section_drafts_unaccepted CHECK (accepted_at IS NULL)` (I61 — "ENTRY 2
# writes it") is DROPPED, and the composite target the defect FK needs
# (`uq_section_drafts_id_quest UNIQUE (id, quest_id)`) is ADDED — the house
# shape (`uq_frontier_id_quest`'s precedent, I61 R2/R7): quest-scoped
# composite FKs, CASCADE on delete, NO `ON DELETE SET NULL` anywhere. A quest
# delete removes its defects by construction; a draft row delete cascades its
# defects (the three shared fixture teardowns and the two test-local ones
# that delete `section_drafts` carry them); a phase delete cascades the rows
# it raised.
#
# ORDER IS THE LAW IN `up`: the composite FK target (`uq_section_drafts_id_quest`) is
# ADDED BEFORE the table that references it — measured by the synthetic tip (the reverse
# order answers `PG::InvalidForeignKey: there is no unique constraint matching given keys`).
#
# THE EXIT-LABEL CHECK IS WIDENED (the I56 `stop_dial_exits` precedent —
# "a CHECK is widened, never narrowed under live history"): the accept loop's
# SEVEN rows carry SEVEN new exit labels (`section-rearm` … see
# LOOP_EXIT_LABELS, in the table's order), and the labels are TABLE
# VOCABULARY — `ck_phase_transitions_phase_kind_exit` must admit them before
# the seeded table can load (`hanami db prepare` runs migrations in timestamp
# order; the seeds land after). The base's 30 labels stay in their landed
# order, the seven are APPENDED. Measured at the synthetic tip: without this
# the seed load answers `PG::CheckViolation: … violates check constraint
# "ck_phase_transitions_phase_kind_exit"`.
#
# THE `down` IS HONEST (the I61 migration's shape): it REFUSES LOUDLY while
# any defect row, any accepted draft or any transition row carrying a loop
# label exists — a rollback would delete a typed list, un-freeze accepted
# prose, or narrow a CHECK under live rows — and, with none, drops the
# table, restores the 30-label CHECK byte-exactly and the two `section_drafts`
# changes exactly.
#
# WHY `||=` ON EVERY CONSTANT: Sequel `load`s a migration file twice per
# run; the schema replay drives these constants.
module KquestSectionDefects
  # The accept loop's exit labels, in the table's order (plan ENTRY 2 §S3).
  LOOP_EXIT_LABELS ||= %w[
    section-review-rearm section-escalate section-revise section-review-return
    section-review-recheck section-revise-reenter section-review-enter
  ].freeze

  # The base's 30 exit labels in their landed order (the I56 widening's own
  # list — the CHECK this migration drops), then the seven loop labels.
  BASE_EXIT_LABELS ||= %w[
    autonomy-handoff counter-exit mass-floor-gate mass-decay-armed
    mass-decay-primary plateau-cut-backstop drained-exit descent-repeat
    citation-coverage-exit verification-terminal rework-pause
    route-to-synthesis pause-and-present stop-loud drain-entry drain-repeat
    settle-repeat queue-drained-exit corroborate-repeat explore-repeat
    survey-repeat budget-done graph-remediate remediated-return survey-build
    explore-build theta-band-handoff map-promote map-empty-exit staged-wait
  ].freeze

  EXIT_CHECK_UP ||= <<~SQL
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY[#{
        (BASE_EXIT_LABELS + LOOP_EXIT_LABELS).map { |l| "'#{l}'::text" }.join(', ')
      }])));
  SQL

  EXIT_CHECK_DOWN_REFUSAL ||= <<~'SQL'
    DO $section_defects_exit_down$
    DECLARE
      labelled integer;
    BEGIN
      SELECT count(*) INTO labelled FROM phase_transitions
        WHERE phase_kind_exit IN ('section-review-rearm', 'section-escalate', 'section-revise',
                                  'section-review-return', 'section-review-recheck',
                                  'section-revise-reenter', 'section-review-enter');
      IF labelled > 0 THEN
        RAISE EXCEPTION
          'SECTION-DEFECTS-DOWN-REFUSED: % transition row(s) carry a loop exit label — delete the loop rows before rolling back',
          labelled;
      END IF;
    END
    $section_defects_exit_down$;
  SQL

  EXIT_CHECK_DOWN ||= <<~SQL
    ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
    ALTER TABLE phase_transitions
      ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY[#{
        BASE_EXIT_LABELS.map { |l| "'#{l}'::text" }.join(', ')
      }])));
  SQL

  DDL_UP ||= <<~'SQL'
    ALTER TABLE section_drafts ADD CONSTRAINT uq_section_drafts_id_quest UNIQUE (id, quest_id);
    CREATE TABLE section_defects (
      id                  uuid        DEFAULT uuidv7() NOT NULL,
      user_id             uuid        NOT NULL,
      quest_id            uuid        NOT NULL,
      section_draft_id    uuid        NOT NULL,
      draft_revision      integer     NOT NULL,
      kind                text        NOT NULL,
      text                text        NOT NULL,
      raised_by_phase_id  uuid        NOT NULL,
      raised_by           text        NOT NULL,
      resolved_at         timestamptz,
      resolution          text,
      created_at          timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT section_defects_pkey PRIMARY KEY (id),
      CONSTRAINT ck_section_defects_kind CHECK (
        kind IN ('citation', 'warrant', 'rival', 'intent', 'prose', 'consistency')),
      CONSTRAINT ck_section_defects_text CHECK (char_length(btrim(text)) > 0),
      CONSTRAINT ck_section_defects_raised_by CHECK (raised_by IN ('machine', 'model')),
      CONSTRAINT ck_section_defects_machine_kinds CHECK (
        raised_by = 'machine' OR kind NOT IN ('citation', 'warrant')),
      CONSTRAINT ck_section_defects_revision CHECK (draft_revision >= 1),
      CONSTRAINT ck_section_defects_resolution CHECK (
        (resolved_at IS NULL) = (resolution IS NULL)
        AND (resolution IS NULL OR resolution = 'superseded')),
      CONSTRAINT fk_section_defects_draft FOREIGN KEY (section_draft_id, quest_id)
        REFERENCES section_drafts (id, quest_id) ON DELETE CASCADE,
      CONSTRAINT fk_section_defects_quest FOREIGN KEY (quest_id, user_id)
        REFERENCES quests (id, user_id) ON DELETE CASCADE,
      CONSTRAINT fk_section_defects_phase FOREIGN KEY (raised_by_phase_id, quest_id)
        REFERENCES phases (id, quest_id) ON DELETE CASCADE
    );
    CREATE INDEX idx_section_defects_draft_open ON section_defects (section_draft_id)
      WHERE resolved_at IS NULL;
    ALTER TABLE section_drafts DROP CONSTRAINT ck_section_drafts_unaccepted;
  SQL

  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $section_defects_down$
    DECLARE
      defects integer;
      accepted integer;
    BEGIN
      SELECT count(*) INTO defects FROM section_defects;
      SELECT count(*) INTO accepted FROM section_drafts WHERE accepted_at IS NOT NULL;
      IF defects > 0 OR accepted > 0 THEN
        RAISE EXCEPTION
          'SECTION-DEFECTS-DOWN-REFUSED: % defect row(s) and % accepted draft(s) exist — a rollback would delete a typed list and un-freeze accepted prose; drop them deliberately first',
          defects, accepted;
      END IF;
    END
    $section_defects_down$;
  SQL

  DDL_DOWN ||= <<~'SQL'
    DROP TABLE section_defects;
    ALTER TABLE section_drafts DROP CONSTRAINT uq_section_drafts_id_quest;
    ALTER TABLE section_drafts ADD CONSTRAINT ck_section_drafts_unaccepted CHECK ((accepted_at IS NULL));
  SQL
end

Sequel.migration do
  up do
    run KquestSectionDefects::DDL_UP
    run KquestSectionDefects::EXIT_CHECK_UP
  end

  down do
    run KquestSectionDefects::DDL_DOWN_REFUSAL
    run KquestSectionDefects::EXIT_CHECK_DOWN_REFUSAL
    run KquestSectionDefects::DDL_DOWN
    run KquestSectionDefects::EXIT_CHECK_DOWN
  end
end
