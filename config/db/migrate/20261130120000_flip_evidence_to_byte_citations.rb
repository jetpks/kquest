# frozen_string_literal: true

# The ENTRY-2 citation flip (byte-citations): the evidence anchor moves from
# the verbatim span to the BYTE RANGE of the immutable snapshot —
# `span_start/span_end/span_text/snapshot_char_count` die,
# `byte_start/byte_end/snapshot_byte_count` land with the same constraint
# names range-denominated, and the citation law's unique key becomes
# `uq_evidence_quest_range` (exact (quest, source, byte_start, byte_end)).
# `sources.snapshot_char_count` + `uq_sources_id_user_chars` die with it —
# nothing pins the char leg once the evidence FK re-pins onto the bytes
# triple (chunks already ride it from ENTRY 1). The graph fingerprint view
# drops FIRST (it pins the dying columns) and comes back byte-denominated
# (the evidence segment renders byte_start/byte_end/reading; span_text
# leaves the fingerprint — the record is the range + the reading).
#
# Two laws bind here:
#   - the I02 flip-migration law: the DB was wiped 2026-11-29, so the
#     migration RAISES LOUDLY if any evidence rows exist at run time —
#     pre-existing evidence rows are unexpected, and no existing-data
#     considerations exist (the rulings addendum deleted the backfill AC).
#   - snapshot immutability: the bytes a citation addresses are the
#     canonical scrubbed read of the stored blob (Kquest::Pipeline::
#     ReadSnapshot semantics) — the same bytes the serve receipts and the
#     chunk coordinates address.
#
# House shape per `20261128000002_agenda_sources_are_citable.rb` (and the
# ENTRY-1 `20261129150000` flip): raw-SQL blocks, FK-ordered drops, honest
# best-effort down.
Sequel.migration do
  up do
    # The wiped-DB guard: evidence rows at migration time would strand under
    # the receipt-containment guard (no receipts exist for rows minted before
    # it) — never silently dropped or re-keyed.
    run <<~'SQL'
      DO $$
      BEGIN
        IF EXISTS (SELECT 1 FROM evidence) THEN
          RAISE EXCEPTION 'migration 20261130120000: evidence rows exist — the DB was wiped 2026-11-29 ahead of the byte-citation flip; pre-existing span evidence has no place in the byte-range schema';
        END IF;
      END $$;
    SQL

    # The fingerprint view pins the dying columns — it dies first, and the
    # byte-denominated recreation closes the migration. Its ONE dependent,
    # the tw_fingerprint_drift tripwire, pins none of the dying columns (it
    # reads quest_id + graph_fingerprint only) — it drops ahead of its source
    # view and is recreated verbatim after.
    run <<~'SQL'
      DROP VIEW tw_fingerprint_drift;
      DROP VIEW v_quest_graph_fingerprint;
    SQL

    # ── evidence: the FK-ordered flip (the old composite FK, the span law's
    #    unique key and its CHECKs die with their columns; the new columns
    #    re-pin the range law). ck_evidence_reading_nonempty,
    #    fk_evidence_quest, fk_evidence_created_session, and
    #    uq_evidence_id_quest survive untouched.
    run <<~'SQL'
      ALTER TABLE evidence
        DROP CONSTRAINT fk_evidence_source,
        DROP CONSTRAINT uq_evidence_quest_span,
        DROP CONSTRAINT ck_evidence_span_start,
        DROP CONSTRAINT ck_evidence_span_order,
        DROP CONSTRAINT ck_evidence_span_bounded,
        DROP CONSTRAINT ck_evidence_span_len,
        DROP CONSTRAINT ck_evidence_span_nonempty,
        DROP CONSTRAINT ck_evidence_snapshot_chars,
        DROP COLUMN span_start,
        DROP COLUMN span_end,
        DROP COLUMN span_text,
        DROP COLUMN snapshot_char_count;
    SQL

    run <<~'SQL'
      ALTER TABLE evidence
        ADD COLUMN byte_start integer NOT NULL
          CONSTRAINT ck_evidence_range_start CHECK (byte_start >= 0),
        ADD COLUMN byte_end integer NOT NULL,
        ADD COLUMN snapshot_byte_count integer NOT NULL
          CONSTRAINT ck_evidence_snapshot_bytes CHECK (snapshot_byte_count > 0);

      ALTER TABLE evidence
        ADD CONSTRAINT ck_evidence_range_order CHECK (byte_end > byte_start),
        ADD CONSTRAINT ck_evidence_range_bounded CHECK (byte_end <= snapshot_byte_count),
        ADD CONSTRAINT uq_evidence_quest_range UNIQUE (quest_id, source_id, byte_start, byte_end);
    SQL

    # ── sources: the char leg dies (the evidence FK was its last pin; the
    #    column's own CHECK dies with the column).
    run <<~'SQL'
      ALTER TABLE sources
        DROP CONSTRAINT ck_sources_snapshot_chars,
        DROP CONSTRAINT uq_sources_id_user_chars,
        DROP COLUMN snapshot_char_count;
    SQL

    # The evidence FK re-pins onto the bytes triple (the chunks FK's shape).
    run <<~'SQL'
      ALTER TABLE evidence ADD CONSTRAINT fk_evidence_source
        FOREIGN KEY (source_id, user_id, snapshot_byte_count)
        REFERENCES sources (id, user_id, snapshot_byte_count);
    SQL

    # ── the fingerprint view, byte-denominated: the evidence segment renders
    #    byte_start/byte_end/reading; span_text leaves the fingerprint (the
    #    record is the range + the reading). The dead span_text CASE leaves
    #    with its two nesting levels (the string_agg run drops two opens).
    run <<~'SQL'
      CREATE VIEW v_quest_graph_fingerprint AS
       SELECT id AS quest_id,
          encode(sha256(convert_to((((((((((((((((((('kquest-graph-fingerprint/1'::text || chr(10)) || 'corpus:'::text) || COALESCE(( SELECT string_agg(((
                      CASE
                          WHEN (qs.source_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((qs.source_id)::text, 'UTF8'::name))) || ':'::text) || (qs.source_id)::text)
                      END || ';'::text) ||
                      CASE
                          WHEN (qs.added_at IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((EXTRACT(epoch FROM qs.added_at))::text, 'UTF8'::name))) || ':'::text) || (EXTRACT(epoch FROM qs.added_at))::text)
                      END), chr(10) ORDER BY qs.source_id) AS string_agg
                 FROM quest_sources qs
                WHERE (qs.quest_id = q.id)), ''::text)) || chr(10)) || 'claims:'::text) || COALESCE(( SELECT string_agg(((((((((((((('S'::text || octet_length(convert_to((c.quest_seq)::text, 'UTF8'::name))) || ':'::text) || (c.quest_seq)::text) || ';'::text) ||
                      CASE
                          WHEN (c.id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((c.id)::text, 'UTF8'::name))) || ':'::text) || (c.id)::text)
                      END) || ';'::text) ||
                      CASE
                          WHEN (c.canonical_text IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(c.canonical_text, 'UTF8'::name))) || ':'::text) || c.canonical_text)
                      END) || ';'::text) ||
                      CASE
                          WHEN (c.terminal_type IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(c.terminal_type, 'UTF8'::name))) || ':'::text) || c.terminal_type)
                      END) || ';'::text) ||
                      CASE
                          WHEN (c.terminal_basis IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(c.terminal_basis, 'UTF8'::name))) || ':'::text) || c.terminal_basis)
                      END) || ';'::text) ||
                      CASE
                          WHEN (c.origin_quest_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((c.origin_quest_id)::text, 'UTF8'::name))) || ':'::text) || (c.origin_quest_id)::text)
                      END), chr(10) ORDER BY c.quest_seq, c.id) AS string_agg
                 FROM claims c
                WHERE (c.quest_id = q.id)), ''::text)) || chr(10)) || 'evidence:'::text) || COALESCE(( SELECT string_agg(((((((((((((((
                      CASE
                          WHEN (e.id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((e.id)::text, 'UTF8'::name))) || ':'::text) || (e.id)::text)
                      END || ';'::text) ||
                      CASE
                          WHEN (e.source_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((e.source_id)::text, 'UTF8'::name))) || ':'::text) || (e.source_id)::text)
                      END) || ';'::text) || 'S'::text) || octet_length(convert_to((e.byte_start)::text, 'UTF8'::name))) || ':'::text) || (e.byte_start)::text) || ';'::text) || 'S'::text) || octet_length(convert_to((e.byte_end)::text, 'UTF8'::name))) || ':'::text) || (e.byte_end)::text) || ';'::text) ||
                                      CASE
                          WHEN (e.reading IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(e.reading, 'UTF8'::name))) || ':'::text) || e.reading)
                      END), chr(10) ORDER BY e.source_id, e.byte_start, e.byte_end, e.id) AS string_agg
                 FROM evidence e
                WHERE (e.quest_id = q.id)), ''::text)) || chr(10)) || 'edges:'::text) || COALESCE(( SELECT string_agg((((((((((
                      CASE
                          WHEN (ee.evidence_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((ee.evidence_id)::text, 'UTF8'::name))) || ':'::text) || (ee.evidence_id)::text)
                      END || ';'::text) ||
                      CASE
                          WHEN (ee.relation IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(ee.relation, 'UTF8'::name))) || ':'::text) || ee.relation)
                      END) || ';'::text) ||
                      CASE
                          WHEN (ee.claim_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((ee.claim_id)::text, 'UTF8'::name))) || ':'::text) || (ee.claim_id)::text)
                      END) || ';'::text) || 'S'::text) || octet_length(convert_to((ee."position")::text, 'UTF8'::name))) || ':'::text) || (ee."position")::text), chr(10) ORDER BY ee.evidence_id, ee.relation, ee."position") AS string_agg
                 FROM evidence_edges ee
                WHERE (ee.quest_id = q.id)), ''::text)) || chr(10)) || 'derivations:'::text) || COALESCE(( SELECT string_agg((((((((
                      CASE
                          WHEN (cd.claim_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((cd.claim_id)::text, 'UTF8'::name))) || ':'::text) || (cd.claim_id)::text)
                      END || ';'::text) ||
                      CASE
                          WHEN (cd.parent_claim_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((cd.parent_claim_id)::text, 'UTF8'::name))) || ':'::text) || (cd.parent_claim_id)::text)
                      END) || ';'::text) || 'S'::text) || octet_length(convert_to((cd."position")::text, 'UTF8'::name))) || ':'::text) || (cd."position")::text), chr(10) ORDER BY cd.claim_id, cd."position") AS string_agg
                 FROM claim_derivations cd
                WHERE (cd.quest_id = q.id)), ''::text)) || chr(10)) || 'frontier:'::text) || COALESCE(( SELECT string_agg(((((((((((((((((
                      CASE
                          WHEN (f.claim_id IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to((f.claim_id)::text, 'UTF8'::name))) || ':'::text) || (f.claim_id)::text)
                      END || ';'::text) ||
                      CASE
                          WHEN (f.need IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(f.need, 'UTF8'::name))) || ':'::text) || f.need)
                      END) || ';'::text) || 'S'::text) || octet_length(convert_to((f.uncertainty)::text, 'UTF8'::name))) || ':'::text) || (f.uncertainty)::text) || ';'::text) || 'S'::text) || octet_length(convert_to((f.relevance)::text, 'UTF8'::name))) || ':'::text) || (f.relevance)::text) || ';'::text) ||
                      CASE
                          WHEN (f.state IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(f.state, 'UTF8'::name))) || ':'::text) || f.state)
                      END) || ';'::text) ||
                      CASE
                          WHEN (f.closure_type IS NULL) THEN 'N'::text
                          ELSE ((('S'::text || octet_length(convert_to(f.closure_type, 'UTF8'::name))) || ':'::text) || f.closure_type)
                      END), chr(10) ORDER BY f.need) AS string_agg
                 FROM frontier_entries f
                WHERE (f.quest_id = q.id)), ''::text)), 'UTF8'::name)), 'hex'::text) AS graph_fingerprint
         FROM quests q;
    SQL

    # The tripwire rides back verbatim (it never pinned a dying column).
    run <<~'SQL'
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

  down do
    # Honest best-effort reversal: a byte range cannot be recomputed into a
    # verbatim span without re-reading the blob at migration time (the
    # span_text the old schema demanded is unrecoverable) — the span columns
    # return NULLABLE and the view comes back char-denominated. The sources
    # char count returns nullable for the same reason. CHECKs on nullable
    # columns are satisfied by NULL — the old law's names survive the round
    # trip for the audit trail.
    run <<~'SQL'
      DROP VIEW tw_fingerprint_drift;
      DROP VIEW v_quest_graph_fingerprint;

      ALTER TABLE evidence
        DROP CONSTRAINT fk_evidence_source,
        DROP CONSTRAINT uq_evidence_quest_range,
        DROP CONSTRAINT ck_evidence_range_start,
        DROP CONSTRAINT ck_evidence_range_order,
        DROP CONSTRAINT ck_evidence_range_bounded,
        DROP CONSTRAINT ck_evidence_snapshot_bytes,
        DROP COLUMN byte_start,
        DROP COLUMN byte_end,
        DROP COLUMN snapshot_byte_count;

      ALTER TABLE sources
        ADD COLUMN snapshot_char_count integer;

      ALTER TABLE evidence
        ADD COLUMN snapshot_char_count integer,
        ADD COLUMN span_start integer,
        ADD COLUMN span_end integer,
        ADD COLUMN span_text text;

      ALTER TABLE evidence
        ADD CONSTRAINT ck_evidence_span_start CHECK (span_start >= 0),
        ADD CONSTRAINT ck_evidence_span_order CHECK (span_end > span_start),
        ADD CONSTRAINT ck_evidence_span_bounded CHECK (span_end <= snapshot_char_count),
        ADD CONSTRAINT ck_evidence_span_len CHECK (char_length(span_text) = (span_end - span_start)),
        ADD CONSTRAINT ck_evidence_span_nonempty CHECK (char_length(span_text) > 0),
        ADD CONSTRAINT ck_evidence_snapshot_chars CHECK (snapshot_char_count > 0),
        ADD CONSTRAINT uq_evidence_quest_span UNIQUE (quest_id, source_id, span_start, span_end);

      ALTER TABLE sources
        ADD CONSTRAINT ck_sources_snapshot_chars CHECK (snapshot_char_count > 0),
        ADD CONSTRAINT uq_sources_id_user_chars UNIQUE (id, user_id, snapshot_char_count);

      ALTER TABLE evidence ADD CONSTRAINT fk_evidence_source
        FOREIGN KEY (source_id, user_id, snapshot_char_count)
        REFERENCES sources (id, user_id, snapshot_char_count);
    SQL


    run <<~'SQL'
        CREATE VIEW v_quest_graph_fingerprint AS
         SELECT id AS quest_id,
            encode(sha256(convert_to((((((((((((((((((('kquest-graph-fingerprint/1'::text || chr(10)) || 'corpus:'::text) || COALESCE(( SELECT string_agg(((
                        CASE
                            WHEN (qs.source_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((qs.source_id)::text, 'UTF8'::name))) || ':'::text) || (qs.source_id)::text)
                        END || ';'::text) ||
                        CASE
                            WHEN (qs.added_at IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((EXTRACT(epoch FROM qs.added_at))::text, 'UTF8'::name))) || ':'::text) || (EXTRACT(epoch FROM qs.added_at))::text)
                        END), chr(10) ORDER BY qs.source_id) AS string_agg
                   FROM quest_sources qs
                  WHERE (qs.quest_id = q.id)), ''::text)) || chr(10)) || 'claims:'::text) || COALESCE(( SELECT string_agg(((((((((((((('S'::text || octet_length(convert_to((c.quest_seq)::text, 'UTF8'::name))) || ':'::text) || (c.quest_seq)::text) || ';'::text) ||
                        CASE
                            WHEN (c.id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((c.id)::text, 'UTF8'::name))) || ':'::text) || (c.id)::text)
                        END) || ';'::text) ||
                        CASE
                            WHEN (c.canonical_text IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(c.canonical_text, 'UTF8'::name))) || ':'::text) || c.canonical_text)
                        END) || ';'::text) ||
                        CASE
                            WHEN (c.terminal_type IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(c.terminal_type, 'UTF8'::name))) || ':'::text) || c.terminal_type)
                        END) || ';'::text) ||
                        CASE
                            WHEN (c.terminal_basis IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(c.terminal_basis, 'UTF8'::name))) || ':'::text) || c.terminal_basis)
                        END) || ';'::text) ||
                        CASE
                            WHEN (c.origin_quest_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((c.origin_quest_id)::text, 'UTF8'::name))) || ':'::text) || (c.origin_quest_id)::text)
                        END), chr(10) ORDER BY c.quest_seq, c.id) AS string_agg
                   FROM claims c
                  WHERE (c.quest_id = q.id)), ''::text)) || chr(10)) || 'evidence:'::text) || COALESCE(( SELECT string_agg(((((((((((((((((
                        CASE
                            WHEN (e.id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((e.id)::text, 'UTF8'::name))) || ':'::text) || (e.id)::text)
                        END || ';'::text) ||
                        CASE
                            WHEN (e.source_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((e.source_id)::text, 'UTF8'::name))) || ':'::text) || (e.source_id)::text)
                        END) || ';'::text) || 'S'::text) || octet_length(convert_to((e.span_start)::text, 'UTF8'::name))) || ':'::text) || (e.span_start)::text) || ';'::text) || 'S'::text) || octet_length(convert_to((e.span_end)::text, 'UTF8'::name))) || ':'::text) || (e.span_end)::text) || ';'::text) ||
                        CASE
                            WHEN (e.span_text IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(e.span_text, 'UTF8'::name))) || ':'::text) || e.span_text)
                        END) || ';'::text) ||
                        CASE
                            WHEN (e.reading IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(e.reading, 'UTF8'::name))) || ':'::text) || e.reading)
                        END), chr(10) ORDER BY e.source_id, e.span_start, e.span_end, e.id) AS string_agg
                   FROM evidence e
                  WHERE (e.quest_id = q.id)), ''::text)) || chr(10)) || 'edges:'::text) || COALESCE(( SELECT string_agg((((((((((
                        CASE
                            WHEN (ee.evidence_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((ee.evidence_id)::text, 'UTF8'::name))) || ':'::text) || (ee.evidence_id)::text)
                        END || ';'::text) ||
                        CASE
                            WHEN (ee.relation IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(ee.relation, 'UTF8'::name))) || ':'::text) || ee.relation)
                        END) || ';'::text) ||
                        CASE
                            WHEN (ee.claim_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((ee.claim_id)::text, 'UTF8'::name))) || ':'::text) || (ee.claim_id)::text)
                        END) || ';'::text) || 'S'::text) || octet_length(convert_to((ee."position")::text, 'UTF8'::name))) || ':'::text) || (ee."position")::text), chr(10) ORDER BY ee.evidence_id, ee.relation, ee."position") AS string_agg
                   FROM evidence_edges ee
                  WHERE (ee.quest_id = q.id)), ''::text)) || chr(10)) || 'derivations:'::text) || COALESCE(( SELECT string_agg((((((((
                        CASE
                            WHEN (cd.claim_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((cd.claim_id)::text, 'UTF8'::name))) || ':'::text) || (cd.claim_id)::text)
                        END || ';'::text) ||
                        CASE
                            WHEN (cd.parent_claim_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((cd.parent_claim_id)::text, 'UTF8'::name))) || ':'::text) || (cd.parent_claim_id)::text)
                        END) || ';'::text) || 'S'::text) || octet_length(convert_to((cd."position")::text, 'UTF8'::name))) || ':'::text) || (cd."position")::text), chr(10) ORDER BY cd.claim_id, cd."position") AS string_agg
                   FROM claim_derivations cd
                  WHERE (cd.quest_id = q.id)), ''::text)) || chr(10)) || 'frontier:'::text) || COALESCE(( SELECT string_agg(((((((((((((((((
                        CASE
                            WHEN (f.claim_id IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to((f.claim_id)::text, 'UTF8'::name))) || ':'::text) || (f.claim_id)::text)
                        END || ';'::text) ||
                        CASE
                            WHEN (f.need IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(f.need, 'UTF8'::name))) || ':'::text) || f.need)
                        END) || ';'::text) || 'S'::text) || octet_length(convert_to((f.uncertainty)::text, 'UTF8'::name))) || ':'::text) || (f.uncertainty)::text) || ';'::text) || 'S'::text) || octet_length(convert_to((f.relevance)::text, 'UTF8'::name))) || ':'::text) || (f.relevance)::text) || ';'::text) ||
                        CASE
                            WHEN (f.state IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(f.state, 'UTF8'::name))) || ':'::text) || f.state)
                        END) || ';'::text) ||
                        CASE
                            WHEN (f.closure_type IS NULL) THEN 'N'::text
                            ELSE ((('S'::text || octet_length(convert_to(f.closure_type, 'UTF8'::name))) || ':'::text) || f.closure_type)
                        END), chr(10) ORDER BY f.need) AS string_agg
                   FROM frontier_entries f
                  WHERE (f.quest_id = q.id)), ''::text)), 'UTF8'::name)), 'hex'::text) AS graph_fingerprint
           FROM quests q;
    SQL

    # The tripwire rides back verbatim (its source view is restored above).
    run <<~'SQL'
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
end
