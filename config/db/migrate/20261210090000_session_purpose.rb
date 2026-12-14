# frozen_string_literal: true

# THE DOOR DECIDES WHAT A SESSION IS (I51 `briefing-pen`; plan-20261127-v3-arc-2
# ENTRY 2, note-20261207T0414Z §2.10 rulings 7.24/7.25).
#
# The reported defect (notes/finding-20261207T0618Z-repair-session-has-no-topic.md):
# `PhaseRunner#run_next` picked the CONTRACT from the quest's lifecycle state —
# an open operator session on an `active` quest became a BriefingContract, on a
# `paused`/`stopped` quest a RepairContract — and the session row carried no
# record of WHY it was opened. So a `paused` quest whose briefing door was
# clicked ran the repair prompt, which has no `TOPIC:` line at all: the agent
# was asked to steward a graph it could not name. A door added later inherits
# the same hole, because the row cannot contradict the inference.
#
# This migration gives the row the fact, and makes the pair unrepresentable
# otherwise:
#
#   BRIEF §6 L10 — the prompt is the codebook: a contract is chosen by the DOOR
#   that opened the session, never by the lifecycle's vocabulary.
#   note §2.10 — briefings are PLURAL and a door sets the purpose; the briefing
#   door opens on active/paused/stopped and refuses only complete/archived.
#   BRIEF §6 L3 & note §2.8 — a session that is not a conversation (the graph and
#   one-off steering doors) says so; the runner then HOLDS with a named verdict
#   instead of guessing a contract.
#   note §2.6 — the briefing has ONE terminus, Finalize: the fact lives on the
#   briefing session's own row (`finalized_at`), so `quests.state` is never
#   written (`ck_quests_state` keeps its five values, unchanged by this
#   iteration) and a repair session can never be finalized.
#
# THE LAWS, each beside the constraint that makes it unrepresentable:
#
#   THE CLOSED FOUR-VALUE VOCABULARY `{phase, briefing, repair, operator_write}`
#   (`ck_sessions_purpose`). The note names the two CONVERSATIONS; the tree has
#   two more session shapes that are not conversations — the autonomous loop's
#   sessions (driver `orchestrator`; the contract is the PhaseContract) and the
#   one-off steering writes (frontier_add / conflict_hypothesis /
#   conflicts_create / create_quest / the four report doors). A two-value enum
#   could not cover those rows and a nullable column would restore exactly the
#   "no record of why" hole this migration closes.
#
#   THE DRIVER PAIRING (`ck_sessions_purpose_driver`): `orchestrator ⇒ phase`,
#   `operator ⇒ briefing | repair | operator_write`. The pair is the law, not a
#   convention: a status-keyed inference cannot come back through a row that
#   says `driver='operator', purpose='phase'`, because no such row can exist.
#
#   THE TERMINUS (`ck_sessions_finalized`): `finalized_at IS NULL OR
#   (purpose='briefing' AND ended_at IS NOT NULL AND finalized_at <= ended_at)`.
#   A finalize both ENDS and ACCEPTS, so it can only stand on a briefing row
#   that has ended; a repair or `operator_write` session cannot be finalized by
#   the database. `ended_at` keeps its landed writer (Ruby's clock, through
#   `SessionSupervisor#bank_session!`) and `finalized_at` is the DATABASE's
#   `now()` — the transaction's start — so the inequality is the proof the two
#   stamps cannot invert.
#
#   THE DEFAULT IS HONEST ONLY FOR THE ORCHESTRATOR SIDE. `purpose` is
#   `NOT NULL DEFAULT 'phase'` because every orchestrator insert predates it and
#   `phase` is what those rows are. It is not a second truth for the operator
#   side: the pairing CHECK makes every operator insert DECLARE itself, so the
#   suite's ~20 operator-session fixtures had to name their purpose (the
#   intended review, not churn to minimise — a lane that invents a purpose to
#   silence a test has broken the law).
#
# THE BACKFILL IS LOUD ABOUT ITS OWN LIMIT. The orchestrator rows are a fact
# (`purpose='phase'` — the loop's contract). The operator rows are NOT: the door
# was never recorded, so this migration REFUSES while any operator session is
# OPEN (`ended_at IS NULL`) — an open pre-E2 repair session would otherwise be
# silently re-served as a briefing, which is the exact class §2.10 exists to
# kill — and, with none open, backfills every historical operator row to
# `briefing` and RECORDS THAT IT GUESSED, in the comment below and in the
# report (note §9's ruling on guessed provenance: name it, never hide it).
#
# THE SHAPE IS THE I19/I47/I48/I50 PRECEDENT'S: raw SQL up AND down, and an
# HONEST down. The `down` drops this migration's two columns and their three
# CHECKs (restoring the base `sessions` shape byte-for-byte) and REFUSES LOUDLY
# while any row still carries `finalized_at` — a rollback cannot decide which
# briefings were accepted, and history is never bent by a rollback.
#
# EVERY HISTORICAL OPERATOR SESSION CARRIES THE DEFAULT BACKFILL ('briefing') IN
# THIS DATABASE: the door that opened it was unrecorded, so the value names the
# shape those sessions were SERVED as (the state-keyed inference served every
# active-quest operator session as a briefing), never the door.
#
# PROVENANCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.10
# (the door determines the contract; briefings are plural), §2.6 (Finalize is
# the one terminus), §2.8 (a staged row is not scope — not this row's business,
# but the reason `finalized_at` is not `agenda_staged`);
# notes/finding-20261207T0618Z-repair-session-has-no-topic.md items A, B, D, E
# and F.
#
# `config/db/structure.sql` is the dump of `hanami db prepare` FROM AN EMPTY
# database and is a fixed point on a second prepare (proven in
# test/db/session_purpose_schema_test.rb).
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE sessions ADD COLUMN purpose text NOT NULL DEFAULT 'phase';
      ALTER TABLE sessions ADD CONSTRAINT ck_sessions_purpose
        CHECK ((purpose = ANY (ARRAY['phase'::text,'briefing'::text,'repair'::text,'operator_write'::text])));

      -- THE BACKFILL RUNS BEFORE THE PAIRING CHECK: the column's default is
      -- 'phase', so every pre-existing OPERATOR row reads 'phase' until this
      -- block names it, and a pairing constraint added first would refuse the
      -- migration on its own backfill. Order is the law here, not style.
      DO $session_purpose_backfill$
      DECLARE
        open_operator integer;
      BEGIN
        SELECT count(*) INTO open_operator
          FROM sessions WHERE driver = 'operator' AND ended_at IS NULL;
        IF open_operator > 0 THEN
          RAISE EXCEPTION
            'SESSION-PURPOSE-BACKFILL-REFUSED: % operator session(s) are OPEN (ended_at IS NULL) — a pre-E2 row cannot say which door opened it, and guessing would re-serve a repair as a briefing. Sign the open operator session off first, then re-run this migration.',
            open_operator;
        END IF;
      END
      $session_purpose_backfill$;

      UPDATE sessions SET purpose = 'phase' WHERE driver = 'orchestrator';
      UPDATE sessions SET purpose = 'briefing' WHERE driver = 'operator';

      ALTER TABLE sessions ADD CONSTRAINT ck_sessions_purpose_driver
        CHECK ((((driver = 'orchestrator'::text) AND (purpose = 'phase'::text)))
            OR (((driver = 'operator'::text) AND (purpose = ANY (ARRAY['briefing'::text,'repair'::text,'operator_write'::text])))));

      ALTER TABLE sessions ADD COLUMN finalized_at timestamp with time zone;
      ALTER TABLE sessions ADD CONSTRAINT ck_sessions_finalized
        CHECK (((finalized_at IS NULL)
            OR (((purpose = 'briefing'::text) AND (ended_at IS NOT NULL) AND (finalized_at <= ended_at)))));
    SQL
  end

  down do
    run <<~'SQL'
      DO $session_purpose_down$
      DECLARE
        accepted integer;
      BEGIN
        SELECT count(*) INTO accepted FROM sessions WHERE finalized_at IS NOT NULL;
        IF accepted > 0 THEN
          RAISE EXCEPTION
            'SESSION-PURPOSE-DOWN-REFUSED: % session(s) carry finalized_at — a rollback cannot decide which briefings were accepted, and it will not un-accept one. The acceptance is history; leave the column in place.',
            accepted;
        END IF;
      END
      $session_purpose_down$;

      ALTER TABLE sessions DROP CONSTRAINT ck_sessions_finalized;
      ALTER TABLE sessions DROP COLUMN finalized_at;
      ALTER TABLE sessions DROP CONSTRAINT ck_sessions_purpose_driver;
      ALTER TABLE sessions DROP CONSTRAINT ck_sessions_purpose;
      ALTER TABLE sessions DROP COLUMN purpose;
    SQL
  end
end
