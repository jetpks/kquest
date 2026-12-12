# frozen_string_literal: true

# THE QUESTION TREE (I48 `question-tree`; plan-20261207T0112Z-v3 ENTRY 3).
#
# Until this migration a question could not be the CHILD of a question: the
# column below -- `frontier_entries.claim_id` -- was NOT NULL, so every posed
# question had to hang off a CLAIM, and `chapters` had no way to be what the
# v3 model says it is: the ROOTS of one question tree. This migration makes
# the tree real, and nothing else:
#
#   BRIEF §3 — one tree; a chapter is a ROOT, a question may be the child of
#   a question, and the claim / question / section vocabulary is fixed.
#   BRIEF §5 — the agent's own promotion: a sub-question the chapter's path
#   requires IS the work, not new scope.
#   BRIEF §6 L20 — one tree, one pen: chapters are roots, never a second
#   parent pointer (so `chapters` is byte-identical to the base).
#   BRIEF §6 L17 — principled ordering and a cap (the trees the readers walk
#   are ordered by depth, opened_at, id; the alias is a derived rank).
#
# THE LAWS ENCODED, each beside the constraint that makes it unrepresentable:
#
#   ONE PARENT, EXACTLY (`ck_frontier_parent_exclusive`) — a question stands
#   under its parent QUESTION (`parent_id`) or beside its ROOT CHAPTER
#   (`chapter_id`), never both. That is what makes "exactly one tree
#   position" a database fact: a branch is filed by its ROOT, so a descent
#   inherits its chapter by the walk and never stores a copy.
#   The composite FK `(parent_id, quest_id) -> (id, quest_id)` keeps the
#   parent in the SAME QUEST (the house tenancy law; `uq_frontier_id_quest`
#   exists only to give that FK its unique target).
#
#   THE STANCE IS REQUIRED WITH THE PARENT, FORBIDDEN WITHOUT IT
#   (`ck_frontier_expansion_provenance`) — a child records the expansion's
#   kind ({aspect, refinement, rival}) AND who posed it AND the one-line why,
#   all-or-nothing on `parent_id`. This is the shape
#   `ck_chapters_theta_provenance` set in I47 and
#   `ck_frontier_entries_chapter_provenance` set for filing: the why travels
#   with the value (BRIEF §6 L5's own discipline).
#
#   THE TRIVIAL CYCLE IS UNREPRESENTABLE (`ck_frontier_parent_not_self`).
#   No door re-parents an existing row (BRIEF §5/L20 — the operator's
#   skeleton editor is arc 2's), so a longer cycle is unreachable from the
#   tool surface; `v_question`'s recursive walk is path-guarded anyway, so a
#   hand-made cycle cannot hang a reader.
#
#   A CLAIM IS OPTIONAL (`claim_id DROP NOT NULL`) — a descent is about its
#   parent question, and a root-level sub-question may be about nothing but
#   its chapter. Every claim-relative law is PRESERVED where a claim exists:
#   `uq_frontier_open_per_claim` (NULLs are distinct in a unique index, so
#   claim-less questions do not collide), `fk_frontier_claim`, the closure
#   contract and the claim-side queues. Where a claim does not exist the
#   dedup law that remains is `uq_frontier_need` (`quest_id, need`) — the
#   landed `duplicate-need` refusal, untouched.
#
#   `v_frontier_open` keeps its exact column list and gains the claim-less
#   questions it used to drop (INNER JOIN -> LEFT JOIN): a question with no
#   subject claim is on the open frontier exactly like one with a claim.
#
#   `v_question` is the ONE derived tree read: the `Q<n>` alias (a rank,
#   never a stored column), the parent, the stance, the DEPTH (the chapter is
#   depth 0, a question beside it depth 1) and the INHERITED root chapter.
#   Nothing else reads `parent_id`.
#
# PROVENANCE: notes/note-20261207T0018Z-theta-question-tree-and-the-accept-
# ladder.md §2.4 (one tree), §2.5 (the expansion edge and its stance;
# `∀θ: rival is legal` — the enum lands here, no generation), §2.9 (the
# first cut named `chapters.parent_id`; rejected, a chapter is a root), and
# this iteration's §7.2 ruling: EXTEND `frontier_entries`; do not add a
# `questions` table and do not rename.
#
# THE SHAPE IS THE I19/I47 PRECEDENT'S: raw SQL up AND down, and an HONEST
# down. The `down` restores the base's views byte-for-byte and drops this
# migration's columns, constraints and index — then runs
# `claim_id SET NOT NULL`, which REFUSES LOUDLY while any question hangs off
# no claim. A rollback cannot invent the claim the data never had; the
# operator owes that data decision first. History is never bent by a
# rollback.
#
# `config/db/structure.sql` is the dump of `hanami db migrate` FROM AN EMPTY
# database (the I47 seam): a `db prepare` of an existing database re-dumps a
# `pg_dump`-normalised line of an unrelated CHECK
# (`ck_quest_lifecycle_transition`), which would put an out-of-scope line in
# this iteration's delta.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE frontier_entries ALTER COLUMN claim_id DROP NOT NULL;
      ALTER TABLE frontier_entries ADD CONSTRAINT uq_frontier_id_quest UNIQUE (id, quest_id);
      ALTER TABLE frontier_entries ADD COLUMN parent_id uuid;
      ALTER TABLE frontier_entries ADD COLUMN expansion_kind text;
      ALTER TABLE frontier_entries ADD COLUMN expansion_set_by text;
      ALTER TABLE frontier_entries ADD COLUMN expansion_reason text;
      ALTER TABLE frontier_entries ADD CONSTRAINT fk_frontier_parent
        FOREIGN KEY (parent_id, quest_id) REFERENCES frontier_entries(id, quest_id);
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_parent_not_self
        CHECK ((parent_id IS NULL) OR (parent_id <> id));
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_parent_exclusive
        CHECK ((parent_id IS NULL) OR (chapter_id IS NULL));
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_expansion_kind
        CHECK ((expansion_kind IS NULL) OR (expansion_kind = ANY (ARRAY['aspect'::text,'refinement'::text,'rival'::text])));
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_expansion_set_by
        CHECK ((expansion_set_by IS NULL) OR (expansion_set_by = ANY (ARRAY['model'::text,'operator'::text])));
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_expansion_provenance
        CHECK (((parent_id IS NULL) AND (expansion_kind IS NULL) AND (expansion_set_by IS NULL) AND (expansion_reason IS NULL))
            OR ((parent_id IS NOT NULL) AND (expansion_kind IS NOT NULL) AND (expansion_set_by IS NOT NULL)
                AND (expansion_reason IS NOT NULL) AND (expansion_reason ~ '\S'::text)));
      CREATE OR REPLACE VIEW public.v_frontier_open AS
       SELECT f.quest_id,
          f.id AS entry_id,
          f.claim_id,
          c.quest_seq AS claim_seq,
          f.need,
          f.uncertainty,
          f.relevance,
          (f.uncertainty * f.relevance) AS mass,
          f.spawned_by_phase_id,
          f.opened_at
         FROM (public.frontier_entries f
           LEFT JOIN public.claims c ON (((c.id = f.claim_id) AND (c.quest_id = f.quest_id))))
        WHERE (f.state = 'open'::text)
        ORDER BY f.quest_id, (f.uncertainty * f.relevance) DESC, c.quest_seq, f.id;
      CREATE VIEW public.v_question AS
      WITH RECURSIVE ranked AS (
        SELECT f.id, f.quest_id, f.claim_id, f.parent_id, f.chapter_id, f.chapter_set_by, f.chapter_reason,
               f.expansion_kind, f.expansion_set_by, f.expansion_reason, f.need, f.uncertainty, f.relevance,
               (f.uncertainty * f.relevance) AS mass, f.state, f.opened_at, f.closed_at, f.closure_type,
               f.spawned_by_phase_id,
               row_number() OVER (PARTITION BY f.quest_id ORDER BY f.opened_at, f.id) AS question_seq
          FROM public.frontier_entries f
      ), tree (id, quest_id, parent_id, root_question_id, root_chapter_id, depth, path) AS (
        SELECT r.id, r.quest_id, r.parent_id, r.id, r.chapter_id,
               (CASE WHEN r.chapter_id IS NULL THEN 0 ELSE 1 END), ARRAY[r.id]
          FROM ranked r WHERE r.parent_id IS NULL
        UNION ALL
        SELECT r.id, r.quest_id, r.parent_id, t.root_question_id, t.root_chapter_id, t.depth + 1, t.path || r.id
          FROM ranked r JOIN tree t ON r.parent_id = t.id
         WHERE NOT (r.id = ANY (t.path))
      )
      SELECT r.id, r.quest_id, r.claim_id, c.quest_seq AS claim_seq, r.need, r.uncertainty, r.relevance, r.mass,
             r.state, r.opened_at, r.closed_at, r.closure_type, r.spawned_by_phase_id,
             r.chapter_id, r.chapter_set_by, r.chapter_reason,
             r.parent_id, p.question_seq AS parent_seq, r.expansion_kind, r.expansion_set_by, r.expansion_reason,
             r.question_seq, t.root_question_id, rq.question_seq AS root_seq,
             t.root_chapter_id, ch.position AS root_chapter_position, ch.title AS root_chapter_title, t.depth
        FROM ranked r
        JOIN tree t ON t.id = r.id
        LEFT JOIN public.claims c ON ((c.id = r.claim_id) AND (c.quest_id = r.quest_id))
        LEFT JOIN ranked p ON p.id = r.parent_id
        LEFT JOIN ranked rq ON rq.id = t.root_question_id
        LEFT JOIN public.chapters ch ON ((ch.id = t.root_chapter_id) AND (ch.quest_id = r.quest_id))
       ORDER BY r.quest_id, t.depth, r.opened_at, r.id;
    SQL
  end

  down do
    run <<~'SQL'
      DROP VIEW public.v_question;
      CREATE OR REPLACE VIEW public.v_frontier_open AS
       SELECT f.quest_id,
          f.id AS entry_id,
          f.claim_id,
          c.quest_seq AS claim_seq,
          f.need,
          f.uncertainty,
          f.relevance,
          (f.uncertainty * f.relevance) AS mass,
          f.spawned_by_phase_id,
          f.opened_at
         FROM (public.frontier_entries f
           JOIN public.claims c ON (((c.id = f.claim_id) AND (c.quest_id = f.quest_id))))
        WHERE (f.state = 'open'::text)
        ORDER BY f.quest_id, (f.uncertainty * f.relevance) DESC, c.quest_seq, f.id;
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_expansion_provenance;
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_expansion_set_by;
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_expansion_kind;
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_parent_exclusive;
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_parent_not_self;
      ALTER TABLE frontier_entries DROP CONSTRAINT fk_frontier_parent;
      ALTER TABLE frontier_entries DROP CONSTRAINT uq_frontier_id_quest;
      ALTER TABLE frontier_entries DROP COLUMN expansion_reason;
      ALTER TABLE frontier_entries DROP COLUMN expansion_set_by;
      ALTER TABLE frontier_entries DROP COLUMN expansion_kind;
      ALTER TABLE frontier_entries DROP COLUMN parent_id;
      ALTER TABLE frontier_entries ALTER COLUMN claim_id SET NOT NULL;
    SQL
  end
end
