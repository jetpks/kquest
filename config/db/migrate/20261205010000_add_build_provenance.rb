# frozen_string_literal: true

# Ruling B′ (I01 DR-30; the operator's amendment of ruling B, 2026-12-04) —
# the builder's two PRODUCTION-TIME facts, so the skeleton has a shape during
# the build and the coverage gate has something structural to read:
#
#   claims.built_for_chapter_id (β) — WHICH QUESTION the builder was
#     answering when it minted the claim (`claim_add chapter_position=<N>`,
#     optional). Provenance, NEVER the analysis association: `chapter_claims`
#     stays synthesis's (ruling B keeps its subject). Nullable; a nullable
#     composite FK (built_for_chapter_id, quest_id) → chapters(id, quest_id)
#     makes a cross-quest reference unrepresentable (the
#     `fk_frontier_entries_chapter` shape).
#
#   chapter_builds (γ) — one row per DECLARATION `{quest, chapter, phase,
#     note}` (`chapter_build chapter_position=<N> note=<one sentence>` = "this
#     round worked question N"): the `frontier_entries.spawned_by_phase_id`
#     process-note shape, appended, never overwritten. One declaration per
#     chapter per PHASE (`uq_chapter_builds_chapter_phase`) — a round's
#     re-declaration is idempotent-legal and the history is per round. A
#     chapter with a declaration is BUILT for the gate even when the round
#     minted nothing.
#
# Both objects are new: `down` drops in FK order and backfills nothing. Raw
# SQL blocks, honest up AND down (the I11/I12 house shape); the TEST template
# law (I11) — this lands in the TEST DB first and `config/db/structure.sql`
# is the regenerated dump.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE claims
        ADD COLUMN built_for_chapter_id uuid,
        ADD CONSTRAINT fk_claims_built_for_chapter
          FOREIGN KEY (built_for_chapter_id, quest_id) REFERENCES chapters (id, quest_id);
      CREATE INDEX idx_claims_built_for_chapter ON claims (built_for_chapter_id)
        WHERE built_for_chapter_id IS NOT NULL;

      CREATE TABLE chapter_builds (
        id          uuid DEFAULT gen_random_uuid() NOT NULL,
        user_id     uuid NOT NULL,
        quest_id    uuid NOT NULL,
        chapter_id  uuid NOT NULL,
        phase_id    uuid NOT NULL,
        note        text NOT NULL,
        created_at  timestamp with time zone DEFAULT now() NOT NULL,
        CONSTRAINT chapter_builds_pkey PRIMARY KEY (id),
        CONSTRAINT uq_chapter_builds_chapter_phase UNIQUE (chapter_id, phase_id),
        CONSTRAINT ck_chapter_builds_note CHECK ((char_length(btrim(note)) > 0)),
        CONSTRAINT fk_chapter_builds_chapter FOREIGN KEY (chapter_id, quest_id) REFERENCES chapters (id, quest_id),
        CONSTRAINT fk_chapter_builds_phase FOREIGN KEY (phase_id, quest_id) REFERENCES phases (id, quest_id),
        CONSTRAINT fk_chapter_builds_quest FOREIGN KEY (quest_id, user_id) REFERENCES quests (id, user_id)
      );
    SQL
  end

  down do
    run <<~'SQL'
      DROP TABLE chapter_builds;
      DROP INDEX idx_claims_built_for_chapter;
      ALTER TABLE claims
        DROP CONSTRAINT fk_claims_built_for_chapter,
        DROP COLUMN built_for_chapter_id;
    SQL
  end
end
