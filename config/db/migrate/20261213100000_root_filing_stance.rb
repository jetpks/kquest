# frozen_string_literal: true

# THE θ-RADIUS CHECK'S THIRD ARM (I56 `stop-dial-conformance`; Spec §S6,
# AC5; migration 43 of the lane's two).
#
# The θ-radius finding (notes/finding-20261207T0845Z-theta-radius-is-
# unauditable-at-root-filings.md) measured 2 descents against 25 root filings
# with NO stance — "every root filing carries none" — and §G5 measured that
# I50's root stance triple on `chapters` does not close it: the ROOT FILING —
# a `frontier_entries` row with `parent_id IS NULL AND chapter_id IS NOT NULL`
# — is still refused one by the base's two-arm CHECK, whose second arm reads
# `parent_id IS NOT NULL` ⇒ the triple all-or-nothing. A root filing could
# carry no stance at all, so `propose` dropped the one the mover chose.
#
# THE THIRD ARM makes the stance representable on exactly the filing that
# shapes the question set, with the same all-or-nothing-with-a-why form the
# `parent_id IS NOT NULL` arm reads — verbatim, plus the chapter's presence:
#
#   a MAP ROOT    (no parent, no chapter)   carries NO triple (arm 1);
#   a ROOT FILING (chapter, no parent)      carries all-null OR all-set with
#                                           a non-blank reason (arm 2);
#   a DESCENT     (parent)                  carries all-set (arm 3).
#
# With `ck_frontier_parent_exclusive` (parent and chapter are mutually
# exclusive) the three arms partition the row shapes; a partial triple or a
# blank reason stays unrepresentable on every shape. NO OTHER CONSTRAINT
# moves; the CHECK's name is unchanged.
#
# THE `down` IS HONEST (`20261212090000_report_baselines.rb`'s shape): it
# REFUSES LOUDLY while any root filing carries a non-NULL triple — a row the
# base's two-arm CHECK forbids, so a rollback would narrow the CHECK under
# live rows — and, with none, restores the base's two-arm CHECK byte-exactly.
# (Dev's 348 root filings are all triple-NULL and do not block it.)
#
# WHY `||=` ON EVERY CONSTANT: Sequel `load`s a migration file twice per run;
# the schema replay drives these constants (`test/db/stop_dial_schema_test.rb`
# requires them, never a copy).
module KquestRootFilingStance
  DDL_UP ||= <<~'SQL'
    ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_expansion_provenance;
    ALTER TABLE frontier_entries
      ADD CONSTRAINT ck_frontier_expansion_provenance CHECK (
        (parent_id IS NULL AND expansion_kind IS NULL AND expansion_set_by IS NULL AND expansion_reason IS NULL)
        OR (parent_id IS NULL AND chapter_id IS NOT NULL AND expansion_kind IS NOT NULL AND expansion_set_by IS NOT NULL AND expansion_reason IS NOT NULL AND expansion_reason ~ '\S')
        OR (parent_id IS NOT NULL AND expansion_kind IS NOT NULL AND expansion_set_by IS NOT NULL AND expansion_reason IS NOT NULL AND expansion_reason ~ '\S'));
  SQL

  # The refusal arm — its own constant so the replay can fire it on a
  # database that HAS stanced root filings without touching the restore.
  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $root_filing_stance_down$
    DECLARE
      stanced integer;
    BEGIN
      SELECT count(*) INTO stanced FROM frontier_entries
        WHERE parent_id IS NULL
          AND (expansion_kind IS NOT NULL OR expansion_set_by IS NOT NULL OR expansion_reason IS NOT NULL);
      IF stanced > 0 THEN
        RAISE EXCEPTION
          'ROOT-FILING-STANCE-DOWN-REFUSED: % root filing(s) carry an expansion stance — a row the base CHECK forbids; a rollback would narrow the CHECK under live rows (history is never pruned); drop the stances deliberately first',
          stanced;
      END IF;
    END
    $root_filing_stance_down$;
  SQL

  # The restore arm: the base's two-arm CHECK, byte-exact.
  DDL_DOWN ||= <<~'SQL'
    ALTER TABLE frontier_entries DROP CONSTRAINT ck_frontier_expansion_provenance;
    ALTER TABLE frontier_entries
      ADD CONSTRAINT ck_frontier_expansion_provenance CHECK (
        ((parent_id IS NULL) AND (expansion_kind IS NULL) AND (expansion_set_by IS NULL) AND (expansion_reason IS NULL))
        OR ((parent_id IS NOT NULL) AND (expansion_kind IS NOT NULL) AND (expansion_set_by IS NOT NULL) AND (expansion_reason IS NOT NULL) AND (expansion_reason ~ '\S'::text)));
  SQL
end

Sequel.migration do
  up do
    run KquestRootFilingStance::DDL_UP
  end

  down do
    run KquestRootFilingStance::DDL_DOWN_REFUSAL
    run KquestRootFilingStance::DDL_DOWN
  end
end
