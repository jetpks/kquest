# frozen_string_literal: true

# A PROPOSAL IS A ROW (I50 `proposal-unit`; plan-20261207T0554Z-v3-arc-2 ENTRY 1).
#
# The briefing's agent used to write ONE array of questions with ONE tool
# (`topic_questions`) and `Kquest::Queries::ChapterSeed` turned each entry into
# an ACTIVE chapter whose title was the question's first sentence taken by a
# regex. So the operator never wrote a chapter title, the count was whatever
# the run emitted, and nothing disposed of anything. This migration makes the
# staged row a real row in BOTH tables a proposal can become, and nothing else:
#
#   BRIEF §3 — the skeleton is the question tree and a chapter is a ROOT.
#   BRIEF §6 L20 — one tree, the pen is shared: the agent may descend inside an
#   accepted question (that is the work) and may NOT add a root, nor a question
#   beside an accepted chapter (owed the moment it is open, so scope), without
#   a proposal the operator disposes of.
#   BRIEF §6 L3 — what is owed is derived from the ACTIVE chapters at every
#   instant: a staged row is not scope, so `proposed` must be a STATE the
#   readers can exclude rather than a flag they must remember.
#
# The laws encoded, each beside the constraint that makes it unrepresentable:
#
#   A PROPOSAL MATERIALIZES IMMEDIATELY AS THE ROW IT WILL BECOME (note §2.1).
#   For a ROOT that row is a `chapters` row, so `ck_chapters_state` widens by
#   exactly one value, `proposed`; for a question it is a `frontier_entries`
#   row, so `ck_frontier_state` widens to `proposed / open / closed`. A CHECK
#   only ever WIDENS here: every existing row keeps its value and
#   `uq_frontier_open_per_claim` (partial, `WHERE state = 'open'`) keeps its
#   meaning — a staged question cannot collide with an open one.
#
#   STAGED ≠ OWED IS A DATABASE FACT, not a convention (note §2.8). Every
#   queue, listing and view of the open frontier already filters
#   `state = 'open'` (`v_frontier_open`, `SurveyQueue`/`ExploreQueue`,
#   `SettleQueue`, `CorroborateQueue`, `ChapterAdjacencyProposer`), so a staged
#   question is invisible to the probes BY CONSTRUCTION. The alternative — an
#   `open` row plus a flag — was rejected because an open question beside an
#   active chapter IS owed under L3, so the flag would be a second truth able
#   to disagree with the first.
#
#   THE ROOT-EDGE STANCE TRIPLE (note §2.3) is the question edge's own three
#   names (`frontier_entries.expansion_*`), not a structural parent: a chapter
#   stays a ROOT (§S9; I48's §7.2 ruling), and the stance records HOW the
#   proposal decomposes its mover — `aspect` / `refinement` / `rival` — with
#   who set it and the one-line why. `ck_chapters_expansion_provenance` is
#   `ck_chapters_theta_provenance`'s shape deliberately: all-null OR all-set
#   with a non-blank reason. NULL is legal and means "no stance recorded" —
#   which is every pre-arc-2 chapter, and stays legal for ever.
#
#   NO BACK-FILL, NO DEFAULT, NO DOOR THAT FINALIZES ANYTHING (note §2.6 is
#   ENTRY 2's). The three new columns are nullable with no default; no row
#   moves; a quest mid-briefing stays mid-briefing. This migration contains no
#   `UPDATE`.
#
# PROVENANCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.1 (a
# proposal is a chapter row in `proposed`), §2.3 (the root-edge stance triple,
# not a structural parent), §2.5 (post-briefing additions are proposals — the
# same dispose loop with `parent_id` set, hence the second table), §2.8 (a
# staged row is not scope).
#
# THE SHAPE IS THE I19/I47/I48 PRECEDENT'S: raw SQL up AND down, and an HONEST
# down. The `down` restores the base's three re-created CHECK definitions
# byte-for-byte and drops this migration's three columns (their three CHECKs go
# with them) — and it REFUSES LOUDLY while ANY row still carries
# `state = 'proposed'`, in either table, because a rollback cannot decide
# whether a staged row was accepted and must not silently mint one. The
# operator owes that decision first (`dispose` accepts or rejects); history is
# never bent by a rollback.
#
# `config/db/structure.sql` is the dump of `hanami db prepare` FROM AN EMPTY
# database and is a fixed point on a second prepare (proven in
# test/db/proposal_schema_test.rb).
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_state;
      ALTER TABLE chapters ADD CONSTRAINT ck_chapters_state
        CHECK ((state = ANY (ARRAY['proposed'::text,'active'::text,'further_work'::text,'retired'::text])));

      ALTER TABLE chapters ADD COLUMN expansion_kind text;
      ALTER TABLE chapters ADD COLUMN expansion_set_by text;
      ALTER TABLE chapters ADD COLUMN expansion_reason text;

      ALTER TABLE chapters ADD CONSTRAINT ck_chapters_expansion_kind
        CHECK ((expansion_kind IS NULL) OR (expansion_kind = ANY (ARRAY['aspect'::text,'refinement'::text,'rival'::text])));
      ALTER TABLE chapters ADD CONSTRAINT ck_chapters_expansion_set_by
        CHECK ((expansion_set_by IS NULL) OR (expansion_set_by = ANY (ARRAY['model'::text,'operator'::text])));
      ALTER TABLE chapters ADD CONSTRAINT ck_chapters_expansion_provenance
        CHECK (((expansion_kind IS NULL) AND (expansion_set_by IS NULL) AND (expansion_reason IS NULL))
            OR ((expansion_kind IS NOT NULL) AND (expansion_set_by IS NOT NULL)
                AND (expansion_reason IS NOT NULL) AND (expansion_reason ~ '\S'::text)));

      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_state;
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_state
        CHECK ((state = ANY (ARRAY['proposed'::text,'open'::text,'closed'::text])));
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_closure_pair;
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_closure_pair
        CHECK ((((state = 'proposed'::text) AND (closed_at IS NULL) AND (closure_type IS NULL))
             OR ((state = 'open'::text) AND (closed_at IS NULL) AND (closure_type IS NULL))
             OR ((state = 'closed'::text) AND (closed_at IS NOT NULL) AND (closure_type IS NOT NULL))));
    SQL
  end

  down do
    run <<~'SQL'
      DO $proposal_down$
      DECLARE
        staged_chapters integer;
        staged_questions integer;
      BEGIN
        SELECT count(*) INTO staged_chapters FROM chapters WHERE state = 'proposed';
        SELECT count(*) INTO staged_questions FROM frontier_entries WHERE state = 'proposed';
        IF staged_chapters > 0 OR staged_questions > 0 THEN
          RAISE EXCEPTION
            'PROPOSAL-DOWN-REFUSED: % staged chapter(s) and % staged question(s) carry state=''proposed'' — a rollback cannot decide whether a staged row was accepted, so it will not mint one. Dispose of every staged row first (accept flips it to active/open; reject deletes it), then re-run this down.',
            staged_chapters, staged_questions;
        END IF;
      END
      $proposal_down$;

      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_closure_pair;
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_closure_pair
        CHECK ((((state = 'open'::text) AND (closed_at IS NULL) AND (closure_type IS NULL))
             OR ((state = 'closed'::text) AND (closed_at IS NOT NULL) AND (closure_type IS NOT NULL))));
      ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_state;
      ALTER TABLE frontier_entries ADD CONSTRAINT ck_frontier_state
        CHECK ((state = ANY (ARRAY['open'::text,'closed'::text])));

      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_expansion_provenance;
      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_expansion_set_by;
      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_expansion_kind;
      ALTER TABLE chapters DROP COLUMN expansion_reason;
      ALTER TABLE chapters DROP COLUMN expansion_set_by;
      ALTER TABLE chapters DROP COLUMN expansion_kind;

      ALTER TABLE chapters DROP CONSTRAINT ck_chapters_state;
      ALTER TABLE chapters ADD CONSTRAINT ck_chapters_state
        CHECK ((state = ANY (ARRAY['active'::text,'further_work'::text,'retired'::text])));
    SQL
  end
end
