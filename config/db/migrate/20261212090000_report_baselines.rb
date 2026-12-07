# frozen_string_literal: true

# THE PROMISE EXISTS EXACTLY ONCE (I55 `frozen-artifact`; plan
# `notes/plan-20261127-v3-arc-2-v2-the-question-tree.md` ENTRY 4, Spec §S3;
# note-20261207T0414Z §2.7/§2.9, ruled with the operator in full).
#
# THE DEFECT THIS CLOSES. The quest's accepted skeleton — the promise the work
# was derived from — exists nowhere durable: it is the `chapters` rows a later
# edit keeps changing, and `report_versions` holds only REPORT artifacts. §2.7
# makes the skeleton an ARTIFACT (`reports/quest-<b58>/v000-baseline-<b58>.md`,
# written at Finalize, empty of content) and forbids reconstructing one for a
# quest that predates it. This migration creates the row that names that
# artifact.
#
# WHY A SEPARATE RELATION AND NOT A `report_versions` ROW (§G3, measured — the
# four constraints a baseline row would have to lie about):
#
#   ck_report_versions_id       `^report-[1-9A-HJ-NP-Za-km-z]{10}$`  → the row's
#                               NAME would have to claim to be a report
#   ck_report_versions_body_key `… /v[0-9]{3,}-report-<b58>\.md$`    → `v000-baseline-…`
#                               is unrepresentable
#   ck_report_versions_seq      `version_seq >= 1`                   → `v000` has no
#                               sequence to carry
#   synthesis_phase_id NOT NULL + fk_report_versions_phase           → a baseline has
#                               no synthesis phase; a row would have to invent one
#
# A new table therefore moves NO landed CHECK list (`test/db/*`'s pinned arrays
# stay byte-identical — the F-52.2 class) and touches no `version_seq`
# allocation, so `v001` numbering and the reports list are unchanged.
#
# THE FIVE LAWS, each beside the constraint that makes it unrepresentable:
#
#   THE NAME IS A MINTED HANDLE (`ck_report_baselines_id`): `baseline-<b58:10>`
#   from `Identity.with_minted_handle` — `TYPES` already declares
#   `baseline => 10` (I52), so this iteration invents no length.
#
#   THE ADDRESS IS `location_for`'s (`ck_report_baselines_blob_key`):
#   `reports/quest-<b58>/v000-baseline-<b58>.md`. The zero prefix is §2.9's
#   ordering-by-name (`ls` reads baseline → v001 → vN), and `v000` is also the
#   CHECK that a baseline can never be mistaken for a version.
#
#   THE PROMISE IS WRITTEN ONCE (`uq_report_baselines_quest UNIQUE (quest_id)`).
#   Briefings are plural (§2.10) so Finalize runs again; the second one writes
#   no second row and no second object — "first wins" is the schema, not a
#   convention. This is also the index name a duplicate insert reports and the
#   name F-55.1 adds to `Identity::NAME_INDEXES`' retry law.
#
#   THE CASE LAW (`uq_report_baselines_id_lower`): §2.9's ruling — APFS and
#   Shrine's `FileSystem` are case-insensitive, so two case-different handles are
#   ONE path and a silent overwrite. It is a UNIQUE INDEX and not a table
#   constraint because Postgres refuses an expression in a UNIQUE constraint
#   (`ERROR: syntax error at or near "("`, measured); the I52 precedent spells
#   it the same way (`uq_report_versions_id_lower`).
#
#   THE TENANCY (`fk_report_baselines_quest FOREIGN KEY (quest_id, user_id)`):
#   the house's quest-scoped FKs are composite (`fk_report_versions_quest`), so a
#   baseline cannot point at another tenant's quest. `user_id` rides beside
#   `quest_id` for that reason and no other.
#
# THE `down` IS HONEST, like `20261210090000_session_purpose.rb`'s and
# `20261211100000_report_identity_handles.rb`'s: it REFUSES LOUDLY while any
# baseline row exists — a rollback would delete the promise while the artifacts
# stay in storage, and it will not silently drop a row that names a file — and,
# with none, applies `DDL_DOWN`, which restores the base EXACTLY because the base
# has no such table. No data phase, no backfill: a baseline is never fabricated
# (§S6 D5), and a pre-entry quest reads a named absence instead.
#
# PROVENANCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.7 (the
# storage layout and "a baseline is never fabricated"), §2.9 (`kq:` names, the
# zero-padded sequence, `COLLATE "C"`, the case law); BRIEF §6 L17 (anything
# derivable is rebuildable; anything stored is not re-derived).
#
# WHY `||=` ON EVERY CONSTANT BELOW: Sequel `load`s a migration file twice per
# run (once to resolve the current version, once to apply it), so a plain
# assignment warns "already initialized constant" on stderr — and moving the SQL
# back inline would destroy the constants the schema replay drives
# (`test/db/report_baselines_migration_test.rb` requires them, never a copy).
module KquestReportBaselines
  DDL_UP ||= <<~'SQL'
    CREATE TABLE report_baselines (
      id                 text        COLLATE "C" NOT NULL,
      user_id            uuid        NOT NULL,
      quest_id           uuid        NOT NULL,
      blob_key           text        NOT NULL,
      sha256             character(64) NOT NULL,
      created_session_id uuid        NOT NULL,
      created_at         timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT report_baselines_pkey PRIMARY KEY (id),
      CONSTRAINT uq_report_baselines_quest UNIQUE (quest_id),
      CONSTRAINT ck_report_baselines_id
        CHECK (id ~ '^baseline-[1-9A-HJ-NP-Za-km-z]{10}$'),
      CONSTRAINT ck_report_baselines_blob_key
        CHECK (blob_key ~ '^reports/quest-[1-9A-HJ-NP-Za-km-z]{10}/v000-baseline-[1-9A-HJ-NP-Za-km-z]{10}\.md$'),
      CONSTRAINT ck_report_baselines_sha CHECK (sha256 ~ '^[0-9a-f]{64}$'),
      CONSTRAINT fk_report_baselines_quest FOREIGN KEY (quest_id, user_id) REFERENCES quests (id, user_id),
      CONSTRAINT fk_report_baselines_session FOREIGN KEY (created_session_id) REFERENCES sessions (id)
    );

    CREATE UNIQUE INDEX uq_report_baselines_id_lower ON report_baselines (lower(id));
  SQL

  # The refusal arm — its own constant so the replay can fire it on a database
  # that HAS a baseline without touching the restore.
  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $report_baselines_down$
    DECLARE
      minted integer;
    BEGIN
      SELECT count(*) INTO minted FROM report_baselines;
      IF minted > 0 THEN
        RAISE EXCEPTION
          'REPORT-BASELINES-DOWN-REFUSED: % baseline row(s) exist — a rollback would delete the promise while the artifacts stay in storage; drop the rows deliberately first',
          minted;
      END IF;
    END
    $report_baselines_down$;
  SQL

  # The restore arm. The base schema has no such table, so the drop IS exact:
  # the PK/UNIQUE/CHECK/FK constraints and the case-law index go with it.
  DDL_DOWN ||= <<~'SQL'
    DROP TABLE report_baselines;
  SQL
end

Sequel.migration do
  up do
    run KquestReportBaselines::DDL_UP
  end

  down do
    run KquestReportBaselines::DDL_DOWN_REFUSAL
    run KquestReportBaselines::DDL_DOWN
  end
end
