# frozen_string_literal: true

# quests.token_budget: integer → bigint (operator ruling, 2026-12-03, verbatim:
# *"i used almost 500m tokens on the ruby quest alone. 2 billion is not
# nearly enough for a limit"*).
#
# The incident that surfaced it: `POST /quests → 500` at 19:02:54 on the dev
# box, `PG::NumericValueOutOfRange: integer out of range` at the INSERT —
# the operator typed a token budget past the 32-bit ceiling (2,147,483,647),
# `CreateQuest#budget` (Integer(), negativity-checked only) passed it
# through, and the column refused it as a 500. The same class as the I17
# Part 8 ruling ("a negative budget is the 422's teaching line, never a DB
# CHECK 500" — judge Finding 8), on the upper bound nobody had pinned: the
# Ruby quest's own ledger stands at ~500M tokens for ONE quest, so the
# int4 ceiling was a live wall, not a theoretical one.
#
# bigint (9,223,372,036,854,775,807) is the honest ceiling: the column's
# CHECK (`token_budget >= 0`) and every consumer — the SR-03 budget guard
# (`tokens_used > quest.token_budget`, a SUM out of usage_events, already
# bigint), the console's budget gauge, the only-raise resume law — compare
# and render; none stores the value in an int4. `web_call_budget` STAYS
# integer: the SR-02 default is 1,400 calls and the int4 ceiling is not a
# wall anyone has met — widening it would be symmetry, not need.
#
# The action-layer cap that turns the new ceiling into a teaching 422 (and
# the int4 ceiling for web calls into one too) rides the same change:
# `Kquest::Ui::BudgetCap`, consulted by the create door and the shared
# steering override-param law (`ConsoleOverrideParams#validate`).
#
# down: honest — it REFUSES to narrow while any quest's budget exceeds the
# int4 ceiling (a rollback never silently clamps an operator's number); the
# narrowing is otherwise a plain TYPE change, no data touched.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE quests
        ALTER COLUMN token_budget TYPE bigint;
    SQL
  end

  down do
    run <<~'SQL'
      DO $$
      DECLARE
        over integer;
      BEGIN
        SELECT count(*) INTO over FROM quests WHERE token_budget > 2147483647;
        IF over > 0 THEN
          RAISE EXCEPTION 'token_budget down: % quest row(s) carry a budget past the int4 ceiling — a rollback never clamps an operator''s number', over;
        END IF;
      END $$;
      ALTER TABLE quests
        ALTER COLUMN token_budget TYPE integer;
    SQL
  end
end
