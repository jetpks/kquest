# frozen_string_literal: true

# Stage 1 step (2) of the quest restructure (space note
# `notes/plan-20261202T021930Z-quest-restructure.md` §12): the SKELETON.
#
# The frontier is the map (stored, nothing owed). The work queue is DERIVED:
# the skeleton's claims whose derivation paths do not close (over
# `v_path_status`, step 1). The skeleton is three things, all new here:
#
#   chapters       — one row per question the quest is asking, in order.
#                    `intent` is the claim the chapter means to establish
#                    (prose — the question text when seeded from the
#                    briefing's `topic_questions`). `state` is active /
#                    further_work / retired. Seeded one-per-topic_question by
#                    `Kquest::Queries::ChapterSeed`; the operator edits from
#                    stage 3.
#   chapter_claims — the chapter↔claim mapping: many-to-many with a ROLE
#                    (intended = the chapter's target; supporting = cited
#                    under it), because a claim's role is question-relative —
#                    the truth report cites the same K under two chapters.
#   frontier_entries.chapter_id — an open question's ADJACENCY: the one
#                    chapter it sits beside (on-path); NULL = filed. This is
#                    the map/queue split made concrete.
#
# House tenancy and quest-scoping throughout: composite FKs (x, quest_id) →
# (id, quest_id) make a cross-quest reference unrepresentable; (quest_id,
# user_id) → quests(id, user_id) pins tenancy. No cascades — a chapter is
# retired, never deleted, and one with claims linked cannot be.
#
# Data-model change only: nothing in the orchestrator, tools or console reads
# these yet — zero behaviour change. House shape: raw-SQL blocks, honest up
# AND down.
Sequel.migration do
  up do
    run <<~'SQL'
      CREATE TABLE chapters (
        id          uuid DEFAULT gen_random_uuid() NOT NULL,
        user_id     uuid NOT NULL,
        quest_id    uuid NOT NULL,
        position    integer NOT NULL,
        title       text NOT NULL,
        intent      text,
        state       text DEFAULT 'active' NOT NULL,
        source      text,
        created_at  timestamp with time zone DEFAULT now() NOT NULL,
        updated_at  timestamp with time zone DEFAULT now() NOT NULL,
        CONSTRAINT chapters_pkey PRIMARY KEY (id),
        CONSTRAINT uq_chapters_id_quest UNIQUE (id, quest_id),
        CONSTRAINT uq_chapters_id_user UNIQUE (id, user_id),
        CONSTRAINT uq_chapters_quest_position UNIQUE (quest_id, position),
        CONSTRAINT ck_chapters_position CHECK ((position >= 1)),
        CONSTRAINT ck_chapters_title CHECK ((char_length(btrim(title)) > 0)),
        CONSTRAINT ck_chapters_state CHECK ((state = ANY (ARRAY['active'::text, 'further_work'::text, 'retired'::text]))),
        CONSTRAINT fk_chapters_quest FOREIGN KEY (quest_id, user_id) REFERENCES quests (id, user_id)
      );

      CREATE TABLE chapter_claims (
        id          uuid DEFAULT gen_random_uuid() NOT NULL,
        user_id     uuid NOT NULL,
        quest_id    uuid NOT NULL,
        chapter_id  uuid NOT NULL,
        claim_id    uuid NOT NULL,
        role        text DEFAULT 'supporting' NOT NULL,
        position    integer DEFAULT 1 NOT NULL,
        created_at  timestamp with time zone DEFAULT now() NOT NULL,
        CONSTRAINT chapter_claims_pkey PRIMARY KEY (id),
        CONSTRAINT uq_chapter_claims_pair UNIQUE (chapter_id, claim_id),
        CONSTRAINT ck_chapter_claims_role CHECK ((role = ANY (ARRAY['intended'::text, 'supporting'::text]))),
        CONSTRAINT ck_chapter_claims_position CHECK ((position >= 1)),
        CONSTRAINT fk_chapter_claims_chapter FOREIGN KEY (chapter_id, quest_id) REFERENCES chapters (id, quest_id),
        CONSTRAINT fk_chapter_claims_claim FOREIGN KEY (claim_id, quest_id) REFERENCES claims (id, quest_id),
        CONSTRAINT fk_chapter_claims_quest FOREIGN KEY (quest_id, user_id) REFERENCES quests (id, user_id)
      );

      ALTER TABLE frontier_entries
        ADD COLUMN chapter_id uuid,
        ADD CONSTRAINT fk_frontier_entries_chapter
          FOREIGN KEY (chapter_id, quest_id) REFERENCES chapters (id, quest_id);
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE frontier_entries
        DROP CONSTRAINT fk_frontier_entries_chapter,
        DROP COLUMN chapter_id;
      DROP TABLE chapter_claims;
      DROP TABLE chapters;
    SQL
  end
end
