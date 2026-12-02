# frozen_string_literal: true

# Stage 1 step (5) of the quest restructure (space note
# `notes/plan-20261202T021930Z-quest-restructure.md` §12): EMBED THE
# SKELETON. Operator, 2026-12-02: "we could use embeddings and cosine distance
# to get a better concept of closest related than just asking a relatively
# weak model on low reasoning" — and "embed everything we can as part of
# step 5."
#
# The embedding substrate (I03) embedded 43,936 CHUNKS — the retrieval
# floor — and exactly 2 claims. Nothing above the chunk was ever embedded:
# not the claims (the graph's nodes), not the open needs (the map), not the
# chapters (the skeleton's questions). This migration gives the chapter a
# target column and a kind so `Kquest::Queries::SkeletonEmbedder` can embed
# all three; cosine over them is what ranks "closest related" before any
# model is asked to confirm.
#
#   emb_bge_m3_1024.chapter_id — a fourth target (FK (chapter_id, user_id) →
#   chapters(id, user_id), the house shape); the kind list, the
#   exactly-one-target and the kind-matches-target CHECKs, and
#   embed_jobs.target_kind's list all grow 'chapter'.
#
#   chapter_claims.set_by / reason / cosine — provenance for a claim↔chapter
#   link, mirroring frontier_entries.chapter_set_by / chapter_reason: 'model'
#   (the linker's proposal, with its reason and the cosine that ranked it) or
#   'operator' (the page's confirm/unlink). Existing rows: none.
#
# Data-model change only; nothing in the orchestrator reads these. House
# shape: raw-SQL blocks, honest up AND down.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE emb_bge_m3_1024
        ADD COLUMN chapter_id uuid,
        ADD CONSTRAINT fk_emb_bge_m3_1024_chapter
          FOREIGN KEY (chapter_id, user_id) REFERENCES chapters (id, user_id);

      -- The one-vector-per-target UNIQUE CONSTRAINT (NULLS NOT DISTINCT) must know the
      -- fourth target, or every chapter row collides on (chapter, null, null,
      -- null).
      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT uq_emb_bge_m3_1024_target;
      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT uq_emb_bge_m3_1024_target
          UNIQUE NULLS NOT DISTINCT (target_kind, chunk_id, claim_id, need_id, chapter_id);

      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT ck_emb_bge_m3_1024_kind;
      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT ck_emb_bge_m3_1024_kind
          CHECK ((target_kind = ANY (ARRAY['chunk'::text, 'claim'::text, 'frontier_need'::text, 'chapter'::text])));

      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT ck_emb_bge_m3_1024_target_exactly_one;
      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT ck_emb_bge_m3_1024_target_exactly_one
          CHECK ((chunk_id IS NOT NULL)::integer + (claim_id IS NOT NULL)::integer + (need_id IS NOT NULL)::integer + (chapter_id IS NOT NULL)::integer = 1);

      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT ck_emb_bge_m3_1024_target_matches_kind;
      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT ck_emb_bge_m3_1024_target_matches_kind
          CHECK ((target_kind =
            CASE
              WHEN (chunk_id IS NOT NULL) THEN 'chunk'::text
              WHEN (claim_id IS NOT NULL) THEN 'claim'::text
              WHEN (need_id IS NOT NULL) THEN 'frontier_need'::text
              ELSE 'chapter'::text
            END));

      ALTER TABLE embed_jobs DROP CONSTRAINT ck_embed_jobs_target_kind;
      ALTER TABLE embed_jobs
        ADD CONSTRAINT ck_embed_jobs_target_kind
          CHECK (((target_kind IS NULL) OR (target_kind = ANY (ARRAY['chunk'::text, 'claim'::text, 'frontier_need'::text, 'chapter'::text]))));

      ALTER TABLE chapter_claims
        ADD COLUMN set_by text DEFAULT 'operator' NOT NULL,
        ADD COLUMN reason text,
        ADD COLUMN cosine real,
        ADD CONSTRAINT ck_chapter_claims_set_by
          CHECK ((set_by = ANY (ARRAY['model'::text, 'operator'::text]))),
        ADD CONSTRAINT ck_chapter_claims_cosine
          CHECK ((cosine IS NULL) OR ((cosine >= 0) AND (cosine <= 2)));
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE chapter_claims
        DROP CONSTRAINT ck_chapter_claims_cosine,
        DROP CONSTRAINT ck_chapter_claims_set_by,
        DROP COLUMN cosine,
        DROP COLUMN reason,
        DROP COLUMN set_by;

      ALTER TABLE embed_jobs DROP CONSTRAINT ck_embed_jobs_target_kind;
      ALTER TABLE embed_jobs
        ADD CONSTRAINT ck_embed_jobs_target_kind
          CHECK (((target_kind IS NULL) OR (target_kind = ANY (ARRAY['chunk'::text, 'claim'::text, 'frontier_need'::text]))));

      DELETE FROM emb_bge_m3_1024 WHERE target_kind = 'chapter';
      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT uq_emb_bge_m3_1024_target;

      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT ck_emb_bge_m3_1024_target_matches_kind;
      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT ck_emb_bge_m3_1024_target_matches_kind
          CHECK ((target_kind =
            CASE
              WHEN (chunk_id IS NOT NULL) THEN 'chunk'::text
              WHEN (claim_id IS NOT NULL) THEN 'claim'::text
              ELSE 'frontier_need'::text
            END));

      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT ck_emb_bge_m3_1024_target_exactly_one;
      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT ck_emb_bge_m3_1024_target_exactly_one
          CHECK ((chunk_id IS NOT NULL)::integer + (claim_id IS NOT NULL)::integer + (need_id IS NOT NULL)::integer = 1);

      ALTER TABLE emb_bge_m3_1024 DROP CONSTRAINT ck_emb_bge_m3_1024_kind;
      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT ck_emb_bge_m3_1024_kind
          CHECK ((target_kind = ANY (ARRAY['chunk'::text, 'claim'::text, 'frontier_need'::text])));

      ALTER TABLE emb_bge_m3_1024
        DROP CONSTRAINT fk_emb_bge_m3_1024_chapter,
        DROP COLUMN chapter_id;

      ALTER TABLE emb_bge_m3_1024
        ADD CONSTRAINT uq_emb_bge_m3_1024_target
          UNIQUE NULLS NOT DISTINCT (target_kind, chunk_id, claim_id, need_id);
    SQL
  end
end
