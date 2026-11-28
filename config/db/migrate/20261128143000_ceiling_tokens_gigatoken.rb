# frozen_string_literal: true

# The 2026-11-28 operator rulings on FM-02 (the transcript ceiling):
#
#   1. WARN IS NOT A STOP. The warn band's boundary behavior was identical
#      to the hard band's (bank + pause) — two stops, one wall. The warn
#      band is GRADUATED PRESSURE: new ingestion is refused mid-flight, and
#      at the turn boundary the session CONTINUES — the model wraps up with
#      what it has. Only the hard band ends the session and pauses the
#      quest (the churn fix stands: pause-and-present FOR REAL).
#
#   2. TOKENS, NOT BYTES. The byte ceiling was an estimate with no semantic
#      anchor — and a badly wrong one: the flash-next provider's real
#      window is 262,144 tokens, while the 496,000-byte hard line is ~124k
#      tokens: the quest was being walled at HALF its context. The engine
#      now tokenizes the assembled context each turn with gigatoken
#      (jetpks/gigatoken-rb, GB/s BPE; the provider row carries its
#      tokenizer encoding — qwen38 is packaged in the gem, offline) and
#      the bands derive from provider facts: hard = context_window −
#      max_tokens (the answer needs room), warn = 90% of hard. No
#      thresholds to configure, nothing to guess. Every operator-facing
#      message speaks tokens and context window; "transcript bytes" is
#      retired from the ceiling's vocabulary (the audit ledger's byte
#      census — growth-rate detection, SR-17 — keeps bytes: rate
#      semantics, not window fit).
#
# This migration carries the DB half: the provider's byte columns die
# (bands are derived, never stored), sessions gain the observed peak
# context token count (the driver records it per turn — the tripwire view
# and the stop-rule guard read it), SR-15/SR-16 become window-fraction
# rules (0.9 / 1.0 of the usable window), the byte config lines are
# removed, and tw_size_ceiling reads tokens.
#
# House shape per 20261128000002: raw-SQL blocks.
Sequel.migration do
  up do
    run <<~SQL
      -- llm_providers: the byte columns die; the tokenizer is declared.
      ALTER TABLE llm_providers DROP CONSTRAINT ck_llm_providers_ceilings_positive;
      ALTER TABLE llm_providers DROP COLUMN transcript_ceiling_warn_bytes;
      ALTER TABLE llm_providers DROP COLUMN transcript_ceiling_hard_bytes;
      ALTER TABLE llm_providers
        ADD COLUMN tokenizer_encoding text NOT NULL DEFAULT 'qwen38';

      -- the ceilings CHECK survives minus the dead columns (cache_wall stays)
      ALTER TABLE llm_providers ADD CONSTRAINT ck_llm_providers_ceilings_positive
        CHECK (cache_wall_tokens IS NULL OR cache_wall_tokens > 0);

      -- sessions: the observed peak context (the honest measure). The
      -- driver tokenizes the assembled context each turn (milliseconds at
      -- GB/s) and records the running peak; the tripwire view and the
      -- SR-15/SR-16 guard read it — token-accurate, never an estimate.
      ALTER TABLE sessions ADD COLUMN context_tokens_peak integer;

      -- SR-15/SR-16: window fractions, not byte literals
      UPDATE stop_rules SET
        metric = 'live session context tokens as a fraction of the usable window ' ||
                 '(warn: new ingestion is refused mid-flight; the session wraps up — ' ||
                 'warn is pressure, not a stop)',
        "default" = 0.9,
        config_key = 'llm_providers.ceiling_warn_tokens'
      WHERE rule_id = 'SR-15';

      UPDATE stop_rules SET
        metric = 'live session context tokens as a fraction of the usable window ' ||
                 '(hard: end the session at the boundary and pause for the operator — ' ||
                 'the DR-06 runtime menu)',
        "default" = 1.0,
        config_key = 'llm_providers.ceiling_hard_tokens'
      WHERE rule_id = 'SR-16';

      -- the legal transition's guard speaks the fraction too
      UPDATE phase_transitions SET guard = 'context_window_fraction >= 1.0'
      WHERE event = 'transcript_ceiling';

      -- the byte config lines are retired (bands derive from the row)
      DELETE FROM engine_config
      WHERE key IN ('engine.transcript_ceiling_warn_bytes',
                    'engine.transcript_ceiling_hard_bytes');

      -- tw_size_ceiling: token-accurate detection. The old view fired on
      -- audit BYTES vs the config literals (its own doc: "a LOWER BOUND —
      -- firing is reliable, quiet is not proof"). The driver now records
      -- the real peak; the view compares it to the provider's derived
      -- band (hard = context_window − max_tokens; the join is on
      -- sessions.model = llm_providers.model_id). Sessions without a
      -- recorded peak are silent (no guessing a ratio back from bytes).
      DROP VIEW tw_size_ceiling;
      CREATE VIEW tw_size_ceiling AS
      SELECT s.id AS session_id, s.user_id, s.quest_id, s.phase_id, s.model,
             s.context_tokens_peak,
             p.window_tokens,
             CASE WHEN s.context_tokens_peak >= p.window_tokens
                  THEN 'hard'::text ELSE 'warn'::text END AS band
      FROM sessions s
      JOIN LATERAL (
        SELECT (pp.context_window
                - CASE WHEN pp.max_tokens IS NOT NULL AND pp.max_tokens < pp.context_window
                       THEN pp.max_tokens ELSE 0 END) AS window_tokens
        FROM llm_providers pp WHERE pp.model_id = s.model LIMIT 1
      ) p ON true
      WHERE s.context_tokens_peak IS NOT NULL
        AND s.context_tokens_peak >= 0.9 * p.window_tokens;
    SQL
  end

  down do
    run <<~SQL
      DROP VIEW tw_size_ceiling;
      CREATE VIEW tw_size_ceiling AS
      SELECT s.id AS session_id, s.user_id, s.quest_id, s.phase_id, s.model,
             b.audit_bytes,
             CASE WHEN (b.audit_bytes >= 496000) THEN 'hard'::text ELSE 'warn'::text END AS band
      FROM sessions s
      JOIN LATERAL (SELECT COALESCE(sum(octet_length(tc.args::text) + octet_length(tc.result::text)), 0) AS audit_bytes
                    FROM tool_calls tc WHERE tc.session_id = s.id) b ON true
      WHERE b.audit_bytes >= 450000;

      INSERT INTO engine_config (key, value, mode)
      VALUES ('engine.transcript_ceiling_warn_bytes', 450000, 'hard'),
             ('engine.transcript_ceiling_hard_bytes', 496000, 'hard');

      UPDATE phase_transitions SET guard = 'transcript_bytes >= engine.transcript_ceiling_hard_bytes'
      WHERE event = 'transcript_ceiling';

      UPDATE stop_rules SET
        metric = 'live session transcript bytes (early-warning threshold: refuse new corpus ingestion, bank at the next turn boundary)',
        "default" = 450000,
        config_key = 'engine.transcript_ceiling_warn_bytes'
      WHERE rule_id = 'SR-15';

      UPDATE stop_rules SET
        metric = 'live session transcript bytes (hard ceiling: end the session at the boundary, then the runtime operator menu per I04 DR-06)',
        "default" = 496000,
        config_key = 'engine.transcript_ceiling_hard_bytes'
      WHERE rule_id = 'SR-16';

      ALTER TABLE sessions DROP COLUMN context_tokens_peak;

      ALTER TABLE llm_providers DROP CONSTRAINT ck_llm_providers_ceilings_positive;
      ALTER TABLE llm_providers DROP COLUMN tokenizer_encoding;
      ALTER TABLE llm_providers ADD COLUMN transcript_ceiling_warn_bytes integer NOT NULL DEFAULT 450000;
      ALTER TABLE llm_providers ADD COLUMN transcript_ceiling_hard_bytes integer NOT NULL DEFAULT 496000;
      ALTER TABLE llm_providers ADD CONSTRAINT ck_llm_providers_ceilings_positive
        CHECK (transcript_ceiling_warn_bytes > 0 AND transcript_ceiling_hard_bytes > 0
               AND (cache_wall_tokens IS NULL OR cache_wall_tokens > 0));
    SQL
  end
end
