# frozen_string_literal: true

# THE SEARCH-RESULTS LEDGER (I60 `first-try-tools`, D10/D11; operator ruling
# (d) 2026-12-08 — "offer aliases on the results like SR1, SR2, … so that the
# model just needs to say 'fetch SR1' instead of having to regenerate the
# entire URL").
#
# The finding (notes/finding-20261208T0630Z-failed-tool-calls-first-try.md
# §3.3, §9) measured 265 EMPTY-FETCH failures — Qwen-class URL hallucinations:
# the model re-emits a URL from logprobs and then spirals through invented
# variants the old refusal invited. Every hit `web_search` renders is MINTED
# as `SR<n>` — quest-global and monotonic (like `C<n>`, `K<n>`, `E<n>`) — with
# its url and title STORED here; `web_fetch` accepts `result:"SR<n>"` or the
# url verbatim, and the ledger IS the served-URL gate (`URL-NOT-SERVED` is a
# lookup against it, not a scan). L17: the ids are stable — old hits age out
# of the RENDER (capped by `max_results`), never out of the ledger.
#
#   result_seq         the SR ordinal — per-quest max+1 under the per-quest
#                      ALLOCATION funnel (the I08 law; the UNIQUE pair below
#                      is the backstop);
#   search_seq         WHICH search call minted the hit (per-quest max+1);
#   ord                the hit's position WITHIN its search call (wire order).
#
# THE FK IS `ON DELETE CASCADE` (the `briefing_turns` / `cap_records`
# precedent): a quest delete removes its ledger rows by construction — none
# of the 19 quest-deleting fixture teardowns (§S5) needs an edit, and the
# suite's fresh-prepare reset truncates from `pg_tables` at run time, so the
# new table is covered with no edit.
#
# THE `down` IS HONEST (`20261212090000_report_baselines.rb`'s shape): it
# REFUSES LOUDLY while any ledger row exists — a rollback would delete minted
# SR ids the transcripts cite — and, with none, drops the lookup index and
# the table (the base has no such table, so the drop IS exact).
#
# WHY `||=` ON EVERY CONSTANT: Sequel `load`s a migration file twice per run;
# the schema replay drives these constants.
module KquestSearchResultsLedger
  DDL_UP ||= <<~'SQL'
    CREATE TABLE search_results (
      id                 uuid        DEFAULT uuidv7() NOT NULL,
      user_id            uuid        NOT NULL,
      quest_id           uuid        NOT NULL REFERENCES quests (id) ON DELETE CASCADE,
      result_seq         integer     NOT NULL,
      search_seq         integer     NOT NULL,
      ord                integer     NOT NULL,
      url                text        NOT NULL,
      canonical_url      text        NOT NULL,
      title              text,
      created_session_id uuid,
      created_at         timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT search_results_pkey PRIMARY KEY (id),
      CONSTRAINT ck_search_results_result_seq CHECK ((result_seq >= 1)),
      CONSTRAINT ck_search_results_search_seq CHECK ((search_seq >= 1)),
      CONSTRAINT ck_search_results_ord CHECK ((ord >= 1)),
      CONSTRAINT ck_search_results_url CHECK ((url ~ '^https?://')),
      CONSTRAINT uq_search_results_quest_result UNIQUE (quest_id, result_seq),
      CONSTRAINT uq_search_results_quest_search_ord UNIQUE (quest_id, search_seq, ord)
    );

    -- the served-gate lookup (D11: `URL-NOT-SERVED` is a canonical-url hit
    -- read, BEFORE any network call)
    CREATE INDEX idx_search_results_quest_canonical_url
      ON search_results (quest_id, canonical_url);
  SQL

  # The refusal arm — its own constant so the replay can fire it on a
  # database that HAS ledger rows without touching the restore.
  DDL_DOWN_REFUSAL ||= <<~'SQL'
    DO $search_results_ledger_down$
    DECLARE
      minted integer;
    BEGIN
      SELECT count(*) INTO minted FROM search_results;
      IF minted > 0 THEN
        RAISE EXCEPTION
          'SEARCH-RESULTS-LEDGER-DOWN-REFUSED: % ledger row(s) exist — a rollback would delete minted SR ids the transcripts cite; drop the rows deliberately first',
          minted;
      END IF;
    END
    $search_results_ledger_down$;
  SQL

  # The restore arm. The base schema has no such table, so the drop IS exact:
  # the PK/CHECK/UNIQUE constraints go with the table, the lookup index with
  # the explicit DROP.
  DDL_DOWN ||= <<~'SQL'
    DROP INDEX idx_search_results_quest_canonical_url;
    DROP TABLE search_results;
  SQL
end

Sequel.migration do
  up do
    run KquestSearchResultsLedger::DDL_UP
  end

  down do
    run KquestSearchResultsLedger::DDL_DOWN_REFUSAL
    run KquestSearchResultsLedger::DDL_DOWN
  end
end
