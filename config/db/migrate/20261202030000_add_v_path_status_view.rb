# frozen_string_literal: true

# Stage 1 step (1) of the quest restructure (space note
# `notes/plan-20261202T021930Z-quest-restructure.md` §12): `v_path_status`,
# the CLOSURE PREDICATE for the derived arm of the dual-arm law.
#
# A claim TERMINATES (terminal_type set, own evidence) or DERIVES (has
# `derives_from` parents) — never both; `claim_set` and `edge_add` refuse the
# mix at write time and every transition guard sweeps `dual_arm_claims = 0`.
# `v_claim_closure.has_terminal` sees only the first arm. The derived arm has
# had no closure notion, so the 56 truth-quest syntheses (and 115 Ruby ones)
# read as "unterminated" to any queue defined as `NOT has_terminal`.
#
# The view walks `claim_derivations` recursively from every deriving claim and
# tallies the LEAVES per root, each leaf classified one of three ways:
#   terminal — closes its path;
#   dangling — non-terminal, no further derivations, NO open frontier entry
#              (the I01 Q1V closure-contract violation;
#              `DerivationPaths#dangling_leaves` finds the same nodes);
#   pending  — non-terminal with an open frontier entry: a posed question on
#              the map awaiting an answer — not a violation, not closed.
# `path_closed` = deriving AND at least one leaf AND every leaf terminal.
# `cyclic` = deriving AND no leaf at all (the walk never bottomed out). The
# derived work queue is `NOT has_terminal AND NOT path_closed`; skeleton
# membership (stage 1 step 2) narrows it to what is owed.
#
# Cycle safety: `edge_add` refuses self-derivation but not longer cycles, so
# the walk carries NO depth column and uses UNION (not UNION ALL) — a cycle
# revisits (root, node) and the recursion terminates. Depth is a non-goal here
# (`DerivationPaths` owns the depth-capped per-claim walk).
#
# Dry run on the fixtures (2026-12-02, read-only, BEFORE this migration — the
# acceptance numbers the view must reproduce): truth quest 8d243ae4 287
# terminal + 56 path_closed = 343, 0 dangling, 0 bare; Ruby quest 99173bc4
# 813 + 115 = 928, 0 dangling, 0 bare.
#
# Read-only over tables that already exist; nothing reads it yet — zero
# behaviour change. House shape: raw-SQL blocks, honest up AND down;
# `config/db/structure.sql` is the re-dump `hanami db migrate` writes.
Sequel.migration do
  up do
    run <<~'SQL'
      CREATE VIEW v_path_status AS
      WITH RECURSIVE walk (root_id, node_id, terminal_type) AS (
        SELECT c.id, d.parent_claim_id, p.terminal_type
        FROM claims c
        JOIN claim_derivations d ON d.claim_id = c.id
        JOIN claims p ON p.id = d.parent_claim_id
        UNION
        SELECT w.root_id, d.parent_claim_id, p.terminal_type
        FROM walk w
        JOIN claim_derivations d ON d.claim_id = w.node_id
        JOIN claims p ON p.id = d.parent_claim_id
      ),
      leaves AS (
        SELECT w.root_id, w.node_id,
               CASE
                 WHEN w.terminal_type IS NOT NULL THEN 'terminal'::text
                 WHEN EXISTS (SELECT 1 FROM frontier_entries f
                              WHERE f.claim_id = w.node_id AND f.state = 'open') THEN 'pending'::text
                 ELSE 'dangling'::text
               END AS kind
        FROM walk w
        WHERE NOT EXISTS (SELECT 1 FROM claim_derivations d2 WHERE d2.claim_id = w.node_id)
      ),
      tallied AS (
        SELECT l.root_id,
               count(*) AS leaf_count,
               count(*) FILTER (WHERE l.kind = 'terminal') AS terminal_leaf_count,
               count(*) FILTER (WHERE l.kind = 'dangling') AS dangling_count,
               count(*) FILTER (WHERE l.kind = 'pending') AS pending_count
        FROM leaves l
        GROUP BY l.root_id
      ),
      roots AS (
        SELECT DISTINCT root_id FROM walk
      )
      SELECT c.quest_id,
             c.id AS claim_id,
             c.quest_seq,
             c.terminal_type IS NOT NULL AS has_terminal,
             (c.terminal_type IS NULL AND r.root_id IS NOT NULL) AS derived_arm,
             COALESCE(t.leaf_count, 0) AS leaf_count,
             COALESCE(t.terminal_leaf_count, 0) AS terminal_leaf_count,
             COALESCE(t.dangling_count, 0) AS dangling_count,
             COALESCE(t.pending_count, 0) AS pending_count,
             (c.terminal_type IS NULL AND r.root_id IS NOT NULL
              AND COALESCE(t.leaf_count, 0) = 0) AS cyclic,
             (c.terminal_type IS NULL AND r.root_id IS NOT NULL AND COALESCE(t.leaf_count, 0) > 0
              AND t.leaf_count = t.terminal_leaf_count) AS path_closed
      FROM claims c
      LEFT JOIN roots r ON r.root_id = c.id
      LEFT JOIN tallied t ON t.root_id = c.id;
    SQL
  end

  down do
    run <<~'SQL'
      DROP VIEW v_path_status;
    SQL
  end
end
