# frozen_string_literal: true

# The R-003 amendment (the operator's 2026-11-28 ruling): agenda sources
# are citable corpus members like any fetched source, and the anchorable
# column DIES ENTIRELY (young project — no always-true debt columns).
#
# The original law (I06 §8 / R-003) modeled citability as a property of
# the DOCUMENT (`anchorable` GENERATED from `role = 'citable'`). The
# ruling: citability is a property of the QUEST'S RELATIONSHIP to a
# document, and the encouragement-to-frontier-build intent is owned by the
# frontier-build PHASE existing — not by a citation-permission rule. The
# law's side effects were worse than its intent: a document staged as
# agenda was un-anchorable FOREVER (role never updates — web_fetch rides
# ON CONFLICT DO NOTHING), across EVERY quest of the user ((user_id, urn)
# dedup is user-scoped), while web_fetch's answer text ("anchorable now")
# actively lied for re-fetched agenda rows.
#
# `role` SURVIVES as pure provenance (how the document entered the corpus
# — briefing agenda staging vs a quest-phase fetch; the agenda_staged
# gate metric and the list display keep reading it).
#
# The drop is FK-ordered: anchorable was FK-COPIED into evidence,
# conflict_sources, chunks, and report_citations (twice) as composite-FK
# match columns — those FKs and their target UNIQUEs die first, replaced
# by anchorable-free shapes, then the columns themselves.
#
# House shape per `20261125000001_add_briefing_turns.rb`: raw-SQL blocks.
Sequel.migration do
  up do
    run <<~'SQL'
      -- the composite FKs that carried anchorable die first
      ALTER TABLE evidence DROP CONSTRAINT fk_evidence_source;
      ALTER TABLE chunks DROP CONSTRAINT fk_chunks_source;
      ALTER TABLE conflict_sources DROP CONSTRAINT fk_conflict_sources_source;
      ALTER TABLE report_citations DROP CONSTRAINT fk_report_citations_imported_source;
      ALTER TABLE report_citations DROP CONSTRAINT fk_report_citations_source;

      -- replacement FK target (anchorable-free; uq_sources_id_user (id, user_id)
      -- already exists from I01 — never re-created)
      ALTER TABLE sources ADD CONSTRAINT uq_sources_id_user_chars
        UNIQUE (id, user_id, snapshot_char_count);

      -- the anchorable-born target UNIQUEs die
      ALTER TABLE sources DROP CONSTRAINT uq_sources_id_anchorable;
      ALTER TABLE sources DROP CONSTRAINT uq_sources_id_user_anchorable;
      ALTER TABLE sources DROP CONSTRAINT uq_sources_id_user_anchorable_chars;

      -- the columns die (their single-column CHECKs go with them)
      ALTER TABLE evidence DROP COLUMN source_anchorable;
      ALTER TABLE chunks DROP COLUMN source_anchorable;
      ALTER TABLE conflict_sources DROP COLUMN source_anchorable;
      ALTER TABLE report_citations
        DROP COLUMN source_anchorable,
        DROP COLUMN imported_source_anchorable;
      ALTER TABLE sources DROP COLUMN anchorable;

      -- the replacement FKs (same shapes minus the dead match columns)
      ALTER TABLE evidence ADD CONSTRAINT fk_evidence_source
        FOREIGN KEY (source_id, user_id, snapshot_char_count)
        REFERENCES sources (id, user_id, snapshot_char_count);
      ALTER TABLE chunks ADD CONSTRAINT fk_chunks_source
        FOREIGN KEY (source_id, user_id, snapshot_char_count)
        REFERENCES sources (id, user_id, snapshot_char_count);
      ALTER TABLE conflict_sources ADD CONSTRAINT fk_conflict_sources_source
        FOREIGN KEY (source_id, user_id) REFERENCES sources (id, user_id);
      ALTER TABLE report_citations ADD CONSTRAINT fk_report_citations_imported_source
        FOREIGN KEY (imported_source_id) REFERENCES sources (id);
      ALTER TABLE report_citations ADD CONSTRAINT fk_report_citations_source
        FOREIGN KEY (source_id, user_id) REFERENCES sources (id, user_id);
    SQL
  end

  down do
    # The inverse, best-effort (the generated column cannot be re-attached
    # in PG; anchorable returns as a plain boolean, data-restored).
    run <<~'SQL'
      ALTER TABLE sources ADD COLUMN anchorable boolean DEFAULT false;
      UPDATE sources SET anchorable = (role = 'citable');
      ALTER TABLE sources ADD CONSTRAINT uq_sources_id_anchorable UNIQUE (id, anchorable);
      ALTER TABLE sources ADD CONSTRAINT uq_sources_id_user_anchorable UNIQUE (id, user_id, anchorable);
      ALTER TABLE sources ADD CONSTRAINT uq_sources_id_user_anchorable_chars
        UNIQUE (id, user_id, anchorable, snapshot_char_count);
      ALTER TABLE sources DROP CONSTRAINT uq_sources_id_user_chars;
      ALTER TABLE evidence ADD COLUMN source_anchorable boolean DEFAULT false;
      UPDATE evidence e SET source_anchorable = s.anchorable FROM sources s WHERE s.id = e.source_id;
      ALTER TABLE evidence ADD CONSTRAINT ck_evidence_citable CHECK (source_anchorable);
      ALTER TABLE evidence DROP CONSTRAINT fk_evidence_source;
      ALTER TABLE evidence ADD CONSTRAINT fk_evidence_source
        FOREIGN KEY (source_id, user_id, source_anchorable, snapshot_char_count)
        REFERENCES sources (id, user_id, anchorable, snapshot_char_count);
      ALTER TABLE chunks ADD COLUMN source_anchorable boolean DEFAULT false;
      UPDATE chunks c SET source_anchorable = s.anchorable FROM sources s WHERE s.id = c.source_id;
      ALTER TABLE chunks DROP CONSTRAINT fk_chunks_source;
      ALTER TABLE chunks ADD CONSTRAINT fk_chunks_source
        FOREIGN KEY (source_id, user_id, source_anchorable, snapshot_char_count)
        REFERENCES sources (id, user_id, anchorable, snapshot_char_count);
      ALTER TABLE conflict_sources ADD COLUMN source_anchorable boolean DEFAULT false;
      UPDATE conflict_sources cs SET source_anchorable = s.anchorable FROM sources s WHERE s.id = cs.source_id;
      ALTER TABLE conflict_sources ADD CONSTRAINT ck_conflict_sources_citable CHECK (source_anchorable);
      ALTER TABLE conflict_sources DROP CONSTRAINT fk_conflict_sources_source;
      ALTER TABLE conflict_sources ADD CONSTRAINT fk_conflict_sources_source
        FOREIGN KEY (source_id, user_id, source_anchorable)
        REFERENCES sources (id, user_id, anchorable);
      ALTER TABLE report_citations ADD COLUMN source_anchorable boolean DEFAULT true,
        ADD COLUMN imported_source_anchorable boolean DEFAULT true;
      ALTER TABLE report_citations ADD CONSTRAINT ck_report_citations_citable CHECK (source_anchorable),
        ADD CONSTRAINT ck_report_citations_import_citable CHECK (imported_source_anchorable);
      ALTER TABLE report_citations DROP CONSTRAINT fk_report_citations_imported_source;
      ALTER TABLE report_citations DROP CONSTRAINT fk_report_citations_source;
      ALTER TABLE report_citations ADD CONSTRAINT fk_report_citations_imported_source
        FOREIGN KEY (imported_source_id, imported_source_anchorable)
        REFERENCES sources (id, anchorable);
      ALTER TABLE report_citations ADD CONSTRAINT fk_report_citations_source
        FOREIGN KEY (source_id, user_id, source_anchorable)
        REFERENCES sources (id, user_id, anchorable);
    SQL
  end
end
