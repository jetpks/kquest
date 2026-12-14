# frozen_string_literal: true

# THE SECTION DRAFTS TABLE (I61 `section-drafts`, ENTRY 1 arc 4; BRIEF §6
# L21/L22/L25; θ note §2.7, §7.7, §8.7; plan ENTRY 1 `:96–163`).
#
# THE LAW THIS TABLE SERVES: the section becomes the unit of writing. A
# draft is a section of the contracted outline with TWO REGIONS — the
# `deliverable` (the prose that binds) and the `working` (the container:
# notes and reasoning, kept as provenance, never bound, it cannot mint
# claims) — and the section's state is ONE reader's payload
# (`Kquest::Queries::SectionDrafts`). NO version is minted by a draft write
# (R4): versions are minted at the bind, so this table is the only place a
# draft persists.
#
# THE IDENTITY (R2): exactly ONE of
#
#   section_question_id  the SURVIVOR's `frontier_entries.id` — the
#                        section's stable identity; a draft written through
#                        a chain MEMBER is re-pointed here (R2b);
#   section_chapter_id   the chapter's `chapters.id` (a chapter IS a root
#                        question — L26 — so a chapter section is
#                        draftable, D2);
#   stage_key            an UNPLACED draft's key (R3) — the old shape's
#                        free-form `section` that names no outline row;
#                        never bound, consumed by a byte-identical placed
#                        write.
#
# is non-null (the CHECK below), and the quest-scoped COMPOSITE FKs are the
# house shape (`fk_report_baselines_quest`'s + `fk_report_citations_report`'s
# precedent): a draft cannot point at another tenant's row. The five UNIQUE
# targets the composite FKs need ALL exist at the base (measured:
# `uq_frontier_id_quest`, `uq_chapters_id_quest`, `uq_sessions_id_quest`,
# `uq_report_versions_id_quest`, `uq_quests_id_user`) — this migration adds
# the table and NOTHING else. The quest FK CASCADES (R7, the
# `search_results_quest_id_fkey` precedent): a quest delete removes its
# drafts by construction — none of the 18 quest-deleting fixture teardowns
# needs an edit. `created_session_id` and `bound_version_id` are NULLABLE
# with NO delete action (the schema has ZERO `ON DELETE SET NULL`): sessions
# and versions are never deleted under live drafts — the shared fixtures
# gain one `section_drafts` delete each (R7's census).
#
# THE FROZEN STATES: `accepted_at` is NULL by CHECK — acceptance and the
# defect list are ENTRY 2's (`section_review`); `bound_version_id` is set by
# the binder at the bind and cleared by the next draft write (D4: a section
# carried by a bound version is freely revisable — the new revision is
# unbound until a bind carries it).
#
# THE `down` IS HONEST (`20261214100000_search_results_ledger.rb`'s shape):
# it REFUSES LOUDLY while any draft row exists — a rollback would delete
# drafted prose — and, with none, drops the table (the base has no such
# table, so the drop IS exact).
#
# WHY `||=` ON EVERY CONSTANT: Sequel `load`s a migration file twice per
# run; the schema replay drives these constants.
module KquestSectionDrafts
  DDL_UP ||= <<~'SQL'
    CREATE TABLE section_drafts (
      id                  uuid        DEFAULT uuidv7() NOT NULL,
      user_id             uuid        NOT NULL,
      quest_id            uuid        NOT NULL,
      section_question_id uuid,
      section_chapter_id  uuid,
      stage_key           text,
      deliverable         text        NOT NULL DEFAULT '',
      working             text,
      revision            integer     NOT NULL,
      accepted_at         timestamptz,
      bound_version_id    text,
      created_session_id  uuid,
      created_at          timestamptz NOT NULL DEFAULT now(),
      updated_at          timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT section_drafts_pkey PRIMARY KEY (id),
      CONSTRAINT ck_section_drafts_one_identity CHECK (
        ((section_question_id IS NOT NULL)::int
         + (section_chapter_id IS NOT NULL)::int
         + (stage_key IS NOT NULL)::int) = 1
        AND (stage_key IS NULL OR stage_key ~ '\S')),
      CONSTRAINT ck_section_drafts_region CHECK (
        deliverable ~ '\S' OR COALESCE(working, '') ~ '\S'),
      CONSTRAINT ck_section_drafts_revision CHECK (revision >= 1),
      CONSTRAINT ck_section_drafts_unaccepted CHECK (accepted_at IS NULL),
      CONSTRAINT uq_section_drafts_quest_question UNIQUE (quest_id, section_question_id),
      CONSTRAINT uq_section_drafts_quest_chapter UNIQUE (quest_id, section_chapter_id),
      CONSTRAINT uq_section_drafts_quest_stage UNIQUE (quest_id, stage_key),
      CONSTRAINT fk_section_drafts_quest FOREIGN KEY (quest_id, user_id)
        REFERENCES quests (id, user_id) ON DELETE CASCADE,
      CONSTRAINT fk_section_drafts_question FOREIGN KEY (section_question_id, quest_id)
        REFERENCES frontier_entries (id, quest_id) ON DELETE CASCADE,
      CONSTRAINT fk_section_drafts_chapter FOREIGN KEY (section_chapter_id, quest_id)
        REFERENCES chapters (id, quest_id) ON DELETE CASCADE,
      CONSTRAINT fk_section_drafts_session FOREIGN KEY (created_session_id, quest_id)
        REFERENCES sessions (id, quest_id),
      CONSTRAINT fk_section_drafts_bound_version FOREIGN KEY (bound_version_id, quest_id)
        REFERENCES report_versions (id, quest_id)
    );
  SQL

  # The refusal arm — its own constant so the replay can fire it on a
  # database that HAS draft rows without touching the restore.
  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $section_drafts_down$
    DECLARE
      drafted integer;
    BEGIN
      SELECT count(*) INTO drafted FROM section_drafts;
      IF drafted > 0 THEN
        RAISE EXCEPTION
          'SECTION-DRAFTS-DOWN-REFUSED: % draft row(s) exist — a rollback would delete drafted prose; drop the rows deliberately first',
          drafted;
      END IF;
    END
    $section_drafts_down$;
  SQL

  # The restore arm. The base schema has no such table, so the drop IS
  # exact: the PK/CHECK/UNIQUE/FK constraints go with the table.
  DDL_DOWN ||= <<~'SQL'
    DROP TABLE section_drafts;
  SQL
end

Sequel.migration do
  up do
    run KquestSectionDrafts::DDL_UP
  end

  down do
    run KquestSectionDrafts::DDL_DOWN_REFUSAL
    run KquestSectionDrafts::DDL_DOWN
  end
end
