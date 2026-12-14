# frozen_string_literal: true

require_relative "../../../lib/kquest/identity"
require_relative "../../../lib/kquest/identity/backfill"

# A REPORT'S NAME IS ITS ID (I52 `report-identity`; plan-20261127-v3-arc-2
# ENTRY 3, §S3; note-20261207T0414Z §2.9, ruled with the operator in full).
#
# THE DEFECT THIS CLOSES. A report version has two identities today and they
# disagree: a `uuid` PK that a reader can hold, and a
# `body_blob_key` shaped `reports/<uuid>/v<N>.md` that the store never uses
# (the store address comes from `BlobUploader.location_for`). §2.9: "two
# identities forever is the thing being killed". After this migration the
# version's `id` IS its `kq:` handle component — `report-<b58:10>`, `COLLATE
# "C"`, CHECKed — and the body key is derived from the parent's handle and the
# object's, so the address a reader sees and the object on disk are one name.
#
# THE THREE PHASES, and the boundaries are the contract because the replay test
# drives them one at a time (§S7.3):
#
#   DDL_BEFORE  drop what depends on the types, change the types IN PLACE, add
#               the quest handle nullable.
#   Backfill    the data rewrite in Ruby (`Kquest::Identity::Backfill`) —
#               `require_relative`d, never loaded from a booted app.
#   DDL_AFTER   the new law: the two CHECKs, the PK/unique/FK, the functional
#               case-law indexes, `quests.handle NOT NULL`, the recreated view.
#
# THE DEPENDENCY ORDER IS THE WORK, NOT THE SQL (trap 1). Postgres says
# `cannot alter type of a column used by a view` and
# `cannot alter type of a column used in a foreign key constraint`, so the view
# and the composite FK die FIRST; and `ALTER COLUMN … TYPE` is used in place
# rather than drop-and-rename because a rename moves `id` to the END of the
# column list, so every later dump of `report_versions` would change shape
# beyond the type (§G4 D2 — a diff nobody can read).
#
# TWO UNIQUENESS FACTS, deliberately separate (§S3's "law, not style"):
#   * `uq_report_versions_id_quest UNIQUE (id, quest_id)` stays an
#     EXACT-COLUMN constraint, because the composite FK
#     `fk_report_citations_report` needs it as a foreign-key target and a
#     functional index on `lower(id)` CANNOT be one;
#   * the CASE law is its own `UNIQUE (lower(id))`. §2.9 measured it: APFS and
#     Shrine's `FileSystem` are case-insensitive, so two case-different handles
#     are ONE path — a silent overwrite. The functional index makes that
#     unrepresentable at mint time and `Identity.report_version_for`'s `lower()`
#     makes a pasted lowercase handle resolve. Same pair on `quests.handle`.
#
# `quests.handle` IS ADDITIVE. The quest's `uuid` PK is NOT re-keyed (§AC6,
# §G4 D1): 20 constraints reference `quests (id, …)`, the blob layout only
# needs a printable parent name, and "while we are here" is exactly how a
# frozen ruling drifts. Nothing in this migration writes `UPDATE quests SET id`.
#
# THE OLD DEV BLOBS BECOME UNREACHABLE, AND THAT IS STATED, NOT HIDDEN (§G6
# hazard 1). The pre-E3 objects under `storage/store/reports/<uuid>/` keep
# their addresses; the rows now address `reports/quest-<b58>/v00N-report-<b58>.md`,
# so a pre-E3 version's download finds no object and the door's existing
# missing-blob class applies (`Shrine::FileNotFound` propagates — the bytes are
# the record). The operator's standing ruling is that dev quests are scratch and
# the exported reports are the record. A migration may not touch object storage,
# and moving the objects is a separate job outside this entry's fence.
#
# THE `down` IS HONEST, like `20261210090000_session_purpose.rb`'s: it REFUSES
# LOUDLY while any report version exists — a rollback cannot turn a name back
# into the uuid it replaced, and it will not fabricate one — and, with none, it
# restores the base BYTE-EXACTLY (both CHECK bodies, the base's own
# `^reports/[0-9a-f-]{36}/v[0-9]+\.md$`, `NULL::uuid` in the view's second arm).
# Both arms are proved inside a rolled-back transaction in
# test/db/report_identity_migration_test.rb.
#
# PROVENANCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.9 (the
# `kq:` grammar, the per-type lengths, `COLLATE "C"`, the case-insensitivity
# ruling, the zero-padded sequence prefix), §2.7 (the storage layout, and the
# baseline's `v000` left for ENTRY 4); notes/plan-20261127-v3-arc-2 ENTRY 3
# §S3/§S7.3; BRIEF §6 L17 (derived identity is rebuildable; a listing surface
# has principled ordering) and §6 L22 (the handle is a name over a row, never a
# second column mirroring it).
#
# WHY `||=` ON EVERY CONSTANT BELOW: Sequel `load`s a migration file twice per run
# (once to resolve the current version, once to apply it), so a plain assignment
# warns "already initialized constant" on stderr — and the fix of moving the SQL
# back inline would destroy the constants §S7.3 requires the replay to drive.
# `||=` assigns the bytes once per process and keeps them addressable.
module KquestReportIdentity
  # Drop the dependencies, change the types in place, add the nullable handle.
  # Nothing here mints: the handles come from the Ruby phase, because base58 has
  # no SQL encoder and a plpgsql one would be a SECOND implementation of the
  # alphabet (§G4 D1).
  DDL_BEFORE ||= <<~'SQL'
    DROP VIEW tw_fingerprint_drift;

    ALTER TABLE report_citations DROP CONSTRAINT fk_report_citations_report;
    ALTER TABLE report_citations DROP CONSTRAINT uq_report_citations_ordinal;
    ALTER TABLE report_citations DROP CONSTRAINT uq_report_citations_id_version;
    ALTER TABLE report_versions  DROP CONSTRAINT uq_report_versions_id_quest;
    ALTER TABLE report_versions  DROP CONSTRAINT report_versions_pkey;
    ALTER TABLE report_versions  DROP CONSTRAINT ck_report_versions_body_key;

    ALTER TABLE report_versions  ALTER COLUMN id DROP DEFAULT;
    ALTER TABLE report_versions  ALTER COLUMN id TYPE text COLLATE "C" USING id::text;
    ALTER TABLE report_citations ALTER COLUMN report_version_id TYPE text COLLATE "C" USING report_version_id::text;

    ALTER TABLE quests ADD COLUMN handle text COLLATE "C";
  SQL

  # The new law. The body key is recomputed in pure SQL — the parent's handle is
  # one join away — and the sequence field is zero-padded to AT LEAST three
  # (`lpad` widens past 999 rather than truncating; the CHECK's `{3,}` admits
  # `v1000`, §G4 D8, so a quest that passes a thousand versions is not an insert
  # error nobody scheduled).
  DDL_AFTER ||= <<~'SQL'
    UPDATE report_versions rv
       SET body_blob_key = 'reports/' || q.handle || '/v' || lpad(rv.version_seq::text, 3, '0')
                            || '-' || rv.id || '.md'
      FROM quests q
     WHERE q.id = rv.quest_id;

    ALTER TABLE report_versions ADD CONSTRAINT ck_report_versions_id
      CHECK (id ~ '^report-[1-9A-HJ-NP-Za-km-z]{10}$');
    ALTER TABLE report_versions ADD CONSTRAINT ck_report_versions_body_key
      CHECK (body_blob_key ~ '^reports/quest-[1-9A-HJ-NP-Za-km-z]{10}/v[0-9]{3,}-report-[1-9A-HJ-NP-Za-km-z]{10}\.md$');
    ALTER TABLE report_versions ADD CONSTRAINT report_versions_pkey PRIMARY KEY (id);
    ALTER TABLE report_versions ADD CONSTRAINT uq_report_versions_id_quest UNIQUE (id, quest_id);
    CREATE UNIQUE INDEX uq_report_versions_id_lower ON report_versions (lower(id));

    ALTER TABLE report_citations ADD CONSTRAINT uq_report_citations_ordinal UNIQUE (report_version_id, ordinal);
    ALTER TABLE report_citations ADD CONSTRAINT uq_report_citations_id_version UNIQUE (id, report_version_id);
    ALTER TABLE report_citations ADD CONSTRAINT fk_report_citations_report
      FOREIGN KEY (report_version_id, quest_id) REFERENCES report_versions (id, quest_id);

    ALTER TABLE quests ALTER COLUMN handle SET NOT NULL;
    ALTER TABLE quests ADD CONSTRAINT ck_quests_handle CHECK (handle ~ '^quest-[1-9A-HJ-NP-Za-km-z]{10}$');
    CREATE UNIQUE INDEX uq_quests_handle_lower ON quests (lower(handle));

    -- tw_fingerprint_drift, the base's body byte-for-byte with ONE change: both
    -- arms are `text` now (`rv.id` follows its column, and the second arm's
    -- `NULL::uuid` becomes `NULL::text` — a UNION whose arms disagree on type is
    -- not a view Postgres will keep).
    CREATE VIEW tw_fingerprint_drift AS
     SELECT rv.quest_id,
        rv.user_id,
        'report_pin'::text AS pin_kind,
        rv.version_seq,
        rv.id AS report_version_id,
        rv.quest_fingerprint AS pinned_fingerprint,
        fp.graph_fingerprint AS live_fingerprint
       FROM (report_versions rv
         JOIN v_quest_graph_fingerprint fp ON ((fp.quest_id = rv.quest_id)))
      WHERE ((rv.quest_fingerprint)::text <> fp.graph_fingerprint)
    UNION ALL
     SELECT e.quest_id,
        e.user_id,
        'archive_pin'::text AS pin_kind,
        NULL::integer AS version_seq,
        NULL::text AS report_version_id,
        e.graph_fingerprint AS pinned_fingerprint,
        fp.graph_fingerprint AS live_fingerprint
       FROM (quest_lifecycle_events e
         JOIN v_quest_graph_fingerprint fp ON ((fp.quest_id = e.quest_id)))
      WHERE ((e.to_state = 'archived'::text) AND ((e.graph_fingerprint)::text <> fp.graph_fingerprint));
  SQL

  # The refusal arm — its own constant so the replay can fire it on a database
  # that HAS rows without touching the restore.
  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $report_identity_down$
    DECLARE
      minted integer;
    BEGIN
      SELECT count(*) INTO minted FROM report_versions;
      IF minted > 0 THEN
        RAISE EXCEPTION
          'REPORT-IDENTITY-DOWN-REFUSED: % report version(s) carry a minted handle — a rollback cannot turn a name back into the uuid it replaced, and it will not fabricate one. A handle is a name a reader may already hold (a citation, a download, an exported report); leave the column in place.',
          minted;
      END IF;
    END
    $report_identity_down$;
  SQL

  # The restore arm: the base's types, defaults, CHECK bodies, constraints and
  # view, byte-exactly. Only legal with no report version in the database.
  DDL_DOWN ||= <<~'SQL'
    DROP VIEW tw_fingerprint_drift;

    ALTER TABLE report_citations DROP CONSTRAINT fk_report_citations_report;
    ALTER TABLE report_citations DROP CONSTRAINT uq_report_citations_ordinal;
    ALTER TABLE report_citations DROP CONSTRAINT uq_report_citations_id_version;
    ALTER TABLE report_versions  DROP CONSTRAINT uq_report_versions_id_quest;
    ALTER TABLE report_versions  DROP CONSTRAINT report_versions_pkey;
    ALTER TABLE report_versions  DROP CONSTRAINT ck_report_versions_id;
    ALTER TABLE report_versions  DROP CONSTRAINT ck_report_versions_body_key;
    DROP INDEX uq_report_versions_id_lower;

    ALTER TABLE report_versions  ALTER COLUMN id TYPE uuid USING id::uuid;
    ALTER TABLE report_versions  ALTER COLUMN id SET DEFAULT gen_random_uuid();
    ALTER TABLE report_citations ALTER COLUMN report_version_id TYPE uuid USING report_version_id::uuid;

    ALTER TABLE report_versions ADD CONSTRAINT report_versions_pkey PRIMARY KEY (id);
    ALTER TABLE report_versions ADD CONSTRAINT uq_report_versions_id_quest UNIQUE (id, quest_id);
    ALTER TABLE report_versions ADD CONSTRAINT ck_report_versions_body_key
      CHECK (body_blob_key ~ '^reports/[0-9a-f-]{36}/v[0-9]+\.md$');

    ALTER TABLE report_citations ADD CONSTRAINT uq_report_citations_ordinal UNIQUE (report_version_id, ordinal);
    ALTER TABLE report_citations ADD CONSTRAINT uq_report_citations_id_version UNIQUE (id, report_version_id);
    ALTER TABLE report_citations ADD CONSTRAINT fk_report_citations_report
      FOREIGN KEY (report_version_id, quest_id) REFERENCES report_versions (id, quest_id);

    ALTER TABLE quests DROP CONSTRAINT ck_quests_handle;
    DROP INDEX uq_quests_handle_lower;
    ALTER TABLE quests DROP COLUMN handle;

    CREATE VIEW tw_fingerprint_drift AS
     SELECT rv.quest_id,
        rv.user_id,
        'report_pin'::text AS pin_kind,
        rv.version_seq,
        rv.id AS report_version_id,
        rv.quest_fingerprint AS pinned_fingerprint,
        fp.graph_fingerprint AS live_fingerprint
       FROM (report_versions rv
         JOIN v_quest_graph_fingerprint fp ON ((fp.quest_id = rv.quest_id)))
      WHERE ((rv.quest_fingerprint)::text <> fp.graph_fingerprint)
    UNION ALL
     SELECT e.quest_id,
        e.user_id,
        'archive_pin'::text AS pin_kind,
        NULL::integer AS version_seq,
        NULL::uuid AS report_version_id,
        e.graph_fingerprint AS pinned_fingerprint,
        fp.graph_fingerprint AS live_fingerprint
       FROM (quest_lifecycle_events e
         JOIN v_quest_graph_fingerprint fp ON ((fp.quest_id = e.quest_id)))
      WHERE ((e.to_state = 'archived'::text) AND ((e.graph_fingerprint)::text <> fp.graph_fingerprint));
  SQL
end

Sequel.migration do
  up do
    run KquestReportIdentity::DDL_BEFORE
    Kquest::Identity::Backfill.run!(self)
    run KquestReportIdentity::DDL_AFTER
  end

  down do
    run KquestReportIdentity::DDL_DOWN_REFUSAL
    run KquestReportIdentity::DDL_DOWN
  end
end
