# frozen_string_literal: true

# THE MECHANISM CLOSURE MAY CARRY ITS NOTE (I60 `first-try-tools`, D7;
# operator ruling (a) 2026-12-08 — "i don't see why a mechanism closure
# couldn't carry an optional note").
#
# The finding (notes/finding-20261208T0630Z-failed-tool-calls-first-try.md
# §3.1) measured 96 CLOSURE-NOTE-FORBIDDEN failures with 3 % recovery — and
# the dominant recovery mislabelled answered questions `undetermined` to keep
# the note, corrupting the honest-results record (BRIEF §3). Nothing reads
# `closure_note` outside the tool itself (§G3, measured), so the landed
# biconditional protected no reader: the note law loosens to a THREE-ARM
# CHECK that keeps every unrepresentable shape unrepresentable —
#
#   an OPEN row     (`closure_type IS NULL`) carries NO non-blank note;
#   a MECHANISM row (`fetch` | `internal` | `refusal`) carries a note that is
#                   NULL or non-blank (a blank-but-non-null note is no note —
#                   the base's own `~ '\S'` law);
#   a VERDICT row   (`undetermined` | `not-checkable`) carries a NON-BLANK
#                   note (unchanged — a verdict closure IS its note).
#
# WHY `COALESCE(…, false)` ON THE MECHANISM AND VERDICT ARMS: the base
# CHECK's own device. The bare three-arm expression evaluates NULL —
# satisfied — for an OPEN row carrying a note (a NULL kind test ANDs to
# NULL), re-opening exactly the hole `test/db/explore_survey_schema_test.rb`
# pins; each kind arm is wrapped so the arm is FALSE, never NULL, wherever
# the row is not of that family. Measured at the synthetic tip before the
# freeze.
#
# THE `down` IS HONEST (`20261213100000_root_filing_stance.rb`'s shape): it
# REFUSES LOUDLY while any MECHANISM closure carries a note — a row the
# base's biconditional forbids, so a rollback would narrow the CHECK under
# live rows (history is never pruned) — and, with none, restores the base
# CHECK byte-exactly.
#
# WHY `||=` ON EVERY CONSTANT: Sequel `load`s a migration file twice per run;
# the schema replay drives these constants.
module KquestClosureNoteOptional
  DDL_UP ||= <<~'SQL'
    ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_closure_note;
    ALTER TABLE frontier_entries
      ADD CONSTRAINT ck_frontier_closure_note CHECK (
        (closure_type IS NULL
         AND ((closure_note IS NULL) OR (NOT (closure_note ~ '\S'::text))))
        OR (COALESCE((closure_type = ANY (ARRAY['fetch'::text, 'internal'::text, 'refusal'::text])), false)
            AND ((closure_note IS NULL) OR (closure_note ~ '\S'::text)))
        OR (COALESCE((closure_type = ANY (ARRAY['undetermined'::text, 'not-checkable'::text])), false)
            AND ((closure_note IS NOT NULL) AND (closure_note ~ '\S'::text))));
  SQL

  # The refusal arm — its own constant so the replay can fire it on a
  # database that HAS noted mechanism closures without touching the restore.
  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $closure_note_optional_down$
    DECLARE
      noted integer;
    BEGIN
      SELECT count(*) INTO noted FROM frontier_entries
        WHERE closure_type IN ('fetch', 'internal', 'refusal')
          AND closure_note IS NOT NULL;
      IF noted > 0 THEN
        RAISE EXCEPTION
          'CLOSURE-NOTE-OPTIONAL-DOWN-REFUSED: % mechanism closure(s) carry a closure_note — a row the base CHECK forbids; a rollback would narrow the CHECK under live rows (history is never pruned); clear the notes deliberately first',
          noted;
      END IF;
    END
    $closure_note_optional_down$;
  SQL

  # The restore arm: the base CHECK, byte-exact.
  DDL_DOWN ||= <<~'SQL'
    ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_closure_note;
    ALTER TABLE frontier_entries
      ADD CONSTRAINT ck_frontier_closure_note CHECK ((COALESCE((closure_type = ANY (ARRAY['undetermined'::text, 'not-checkable'::text])), false) = ((closure_note IS NOT NULL) AND (closure_note ~ '\S'::text))));
  SQL
end

Sequel.migration do
  up do
    run KquestClosureNoteOptional::DDL_UP
  end

  down do
    run KquestClosureNoteOptional::DDL_DOWN_REFUSAL
    run KquestClosureNoteOptional::DDL_DOWN
  end
end
