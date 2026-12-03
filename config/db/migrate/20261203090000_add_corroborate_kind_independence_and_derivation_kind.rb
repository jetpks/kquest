# frozen_string_literal: true

# The DEPTH question's substrate (quest restructure stage 2, I20 `corroborate`;
# I01 DR-25): ONE migration carries the schema the truth-quest report says
# must precede the pipeline and the first kind that reads it.
#
#   sources.independence_kind / independence_of / independence_set_by — the
#     typed per-source independence field (K164: elicited as an explicit
#     typed field, enforced structurally; K80: independence is a claim about
#     how a witness could err, so the DEFAULT is `unknown`, never
#     `independent`). A referencing kind (`derives-from`, `same-sphere`)
#     MUST name what it references; the other two kinds MUST NOT. The
#     reference is a source of the same user (the composite tenant law,
#     DR-01) — never the source itself.
#   claim_derivations.kind / kind_set_by — the derivation-kind enum
#     (restatement | accumulation | synthesis). The column default is
#     `restatement` (the conservative grade); the legacy backfill below
#     grades by the ONE structural fact the existing rows carry — a
#     derivation with two or more parents is not a restatement (K130: a
#     restatement inherits its ONE parent's warrant and adds nothing) —
#     so every pre-existing row satisfies the parent-count law on day one.
#     `kind_set_by` stays `unknown` for backfilled rows: nobody declared
#     them. The parent-count law itself is TOOL-time (edge_add refuses
#     `lines-required` / `restatement-one-parent`): a row CHECK cannot see
#     a claim's sibling rows (the house precedent for cross-row law — DR-09).
#   evidence_edges.relation += undercuts, explains-away — the non-support
#     relations (truth-report §7.10: the schema must express refute and
#     explain-away; `contradicts` stays).
#   the phase kind `corroborate` — the I12/I19 kind-migration shape: the four
#     CHECK enums gain the kind and its one new exit label.
#
# The design side moves in the same change (`design/I01-core-model/artifacts/
# schema.sql` carries the identical objects); `config/db/structure.sql` is the
# regenerated dump. DOWN is honest: it refuses LOUDLY when a row carries a
# declaration the prior schema cannot hold (a set independence field, a
# declared derivation kind, a non-support edge, a corroborate phase or row) —
# a rollback never prunes what the model or the operator declared; otherwise
# it restores the I19-era law byte-exactly.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE sources
        ADD COLUMN independence_kind text NOT NULL DEFAULT 'unknown',
        ADD COLUMN independence_of uuid,
        ADD COLUMN independence_set_by text NOT NULL DEFAULT 'unknown',
        ADD CONSTRAINT ck_sources_independence_kind
          CHECK ((independence_kind = ANY (ARRAY['independent'::text, 'derives-from'::text, 'same-sphere'::text, 'unknown'::text]))),
        ADD CONSTRAINT ck_sources_independence_of
          CHECK (((independence_kind = ANY (ARRAY['derives-from'::text, 'same-sphere'::text])) = (independence_of IS NOT NULL))),
        ADD CONSTRAINT ck_sources_independence_not_self
          CHECK ((independence_of IS NULL) OR (independence_of <> id)),
        ADD CONSTRAINT ck_sources_independence_set_by
          CHECK ((independence_set_by = ANY (ARRAY['unknown'::text, 'model'::text, 'operator'::text]))),
        ADD CONSTRAINT fk_sources_independence_of
          FOREIGN KEY (independence_of, user_id) REFERENCES sources (id, user_id);
      ALTER TABLE claim_derivations
        ADD COLUMN kind text NOT NULL DEFAULT 'restatement',
        ADD COLUMN kind_set_by text NOT NULL DEFAULT 'unknown',
        ADD CONSTRAINT ck_claim_derivations_kind
          CHECK ((kind = ANY (ARRAY['restatement'::text, 'accumulation'::text, 'synthesis'::text]))),
        ADD CONSTRAINT ck_claim_derivations_kind_set_by
          CHECK ((kind_set_by = ANY (ARRAY['unknown'::text, 'model'::text, 'operator'::text])));
      UPDATE claim_derivations d
         SET kind = 'synthesis'
       WHERE (SELECT count(*) FROM claim_derivations d2 WHERE d2.claim_id = d.claim_id) >= 2;
      ALTER TABLE evidence_edges DROP CONSTRAINT ck_evidence_edges_relation;
      ALTER TABLE evidence_edges
        ADD CONSTRAINT ck_evidence_edges_relation
          CHECK ((relation = ANY (ARRAY['supports'::text, 'contradicts'::text, 'undercuts'::text, 'explains-away'::text])));
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text])));
    SQL
  end

  down do
    run <<~'SQL'
      DO $$
      BEGIN
        IF EXISTS (SELECT 1 FROM sources
                   WHERE independence_kind <> 'unknown' OR independence_of IS NOT NULL
                      OR independence_set_by <> 'unknown') THEN
          RAISE EXCEPTION 'corroborate down: sources carry independence declarations — a rollback never prunes them';
        END IF;
        IF EXISTS (SELECT 1 FROM claim_derivations WHERE kind_set_by <> 'unknown') THEN
          RAISE EXCEPTION 'corroborate down: derivations carry declared kinds — a rollback never prunes them';
        END IF;
      END $$;
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_phase_kind_exit;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_from_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text])));
      ALTER TABLE phase_transitions DROP CONSTRAINT ck_phase_transitions_to_phase;
      ALTER TABLE phase_transitions
        ADD CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text])));
      ALTER TABLE phases DROP CONSTRAINT ck_phases_kind;
      ALTER TABLE phases
        ADD CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text])));
      ALTER TABLE evidence_edges DROP CONSTRAINT ck_evidence_edges_relation;
      ALTER TABLE evidence_edges
        ADD CONSTRAINT ck_evidence_edges_relation CHECK ((relation = ANY (ARRAY['supports'::text, 'contradicts'::text])));
      ALTER TABLE claim_derivations
        DROP CONSTRAINT ck_claim_derivations_kind_set_by,
        DROP CONSTRAINT ck_claim_derivations_kind,
        DROP COLUMN kind_set_by,
        DROP COLUMN kind;
      ALTER TABLE sources
        DROP CONSTRAINT fk_sources_independence_of,
        DROP CONSTRAINT ck_sources_independence_set_by,
        DROP CONSTRAINT ck_sources_independence_not_self,
        DROP CONSTRAINT ck_sources_independence_of,
        DROP CONSTRAINT ck_sources_independence_kind,
        DROP COLUMN independence_set_by,
        DROP COLUMN independence_of,
        DROP COLUMN independence_kind;
    SQL
  end
end
