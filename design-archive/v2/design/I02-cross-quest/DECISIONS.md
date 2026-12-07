# I02 — cross-quest: DECISIONS (second edition)

Nineteen records were archived on 2026-12-06, byte-identical, at
`design-archive/v1/I02-cross-quest/DECISIONS.md`. The numbering continues: each record below is a
two-line stub — the archived header, the v2 section that now states it, one pointer line back to
the archive — and new records append from DR-20 on, in the house form. Every I02 title is one
physical line, so each stub header is the archived header line with the section appended; the
full record is in the archive. The structure is machine-checked by `artifacts/check-coverage.sh`.

## DR-01 — Canonical hub ownership: per-user rows, global URN identity → v2 §2.1, §5
**Decision:** stated at v2 §2.1, §5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-02 — Cross-quest canonicalization scope: exact canonical-text, same-user, near-dup as slot → v2 §2.1, §6
**Decision:** stated at v2 §2.1, §6. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-03 — Canonical claim URN: unsalted content hash (cashing I01 DR-06's re-addressing promise) → v2 §2.1, §5
**Decision:** stated at v2 §2.1, §5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-04 — Merge event model: one row per lifecycle, propose-only audit in the row → v2 §5
**Decision:** stated at v2 §5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-05 — Merge-reversibility mechanics: state flip on the row; re-merge is a new row; zero graph mutation → v2 §5
**Decision:** stated at v2 §5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-06 — Terminal reconciliation at approval: adopt-first-member; refuse on type divergence → v2 §2.1, §5
**Decision:** stated at v2 §2.1, §5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-07 — Evidence reconciliation: no copies; canonical evidence is a view over members → v2 §2.1
**Decision:** stated at v2 §2.1. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-08 — Quest lifecycle: audited transition ledger; stopped is resumable, complete is terminal → v2 §2.3, §5
**Decision:** stated at v2 §2.3, §5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-09 — Archive gates: once-only + completed-verification FK pin + frozen counts → v2 §2.3, §3.2
**Decision:** stated at v2 §2.3, §3.2. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-10 — Report versioning: rows about views; standing as a partial-unique flag; bodies content-hashed blobs → v2 §2.5, §3.3
**Decision:** stated at v2 §2.5, §3.3. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-11 — Stale-artifact hygiene: synthesis contexts are constructed, never inherited → v2 §2.5, §3.3
**Decision:** stated at v2 §2.5, §3.3. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-12 — Citation binding pass: deterministic index + import manifest + footnote format → v2 §2.6, §3.3
**Decision:** stated at v2 §2.6, §3.3. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-13 — Import citations: two reference columns, citable-only both, same-user origin → v2 §2.6, §5
**Decision:** stated at v2 §2.6, §5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-14 — Visibility: workspaces + one grant mechanism with exactly-one shapes → v2 §2.7, §3.2
**Decision:** stated at v2 §2.7, §3.2. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-15 — The additive unique keys on frozen I01 tables (amended: three) → v2 §3.2, §4.3
**Decision:** stated at v2 §3.2, §4.3. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-16 — The hub is a derived view: identity includes terminal_type; divergence is a tripwire, never a refusal → v2 §2.1, §2.7
**Decision:** stated at v2 §2.1, §2.7. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-17 — Fingerprints replace archive-immutability: drift is detected, not prevented → v2 §2.4, §2.5
**Decision:** stated at v2 §2.4, §2.5. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-18 — complete → active is a logged law amendment: the re-open door (operator ruling 2026-12-02; amends DR-08) → v2 §2.3, §3.1
**Decision:** stated at v2 §2.3, §3.1. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-19 — The citation index reads every staged source, and the finisher's refusals name the class, the cause and the place (the two fresh quests' unbindable reports — the R-003 amendment's residue in the binding pass) → v2 §2.6, §4.1
**Decision:** stated at v2 §2.6, §4.1. **Rationale:** archived with the record (design-archive/v1/I02-cross-quest/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-20 — Re-baselined under BRIEF v2: the lifecycle and the report chain stated as the machine runs them, version carry-forward recorded open

**Status:** DECIDED
**Decision:** I02 cross-quest is re-baselined under BRIEF v2 (ratified 2026-12-05). The first edition's
`DESIGN.md` and its nineteen decision records are archived byte-identical at
`design-archive/v1/I02-cross-quest/` and are not required reading; each archived record is a two-line
stub above, naming the v2 section that now states it, and decision records append to this file from
DR-20 on. The second edition states the design as the machine runs it, and three statements are the
ones this record exists to pin:
1. **The lifecycle is ten legal pairs**, `ck_quest_lifecycle_transition` as `config/db/structure.sql`
   declares it: `active ↔ paused`, `active`/`paused → complete`, `active`/`paused → stopped`,
   `stopped → active`, **`complete → active`** and `complete`/`stopped → archived`. The single door out
   of `complete` is the ledgered re-open, `POST /quests/:quest_id/reopen` →
   `Kquest::Ui::OperatorWrite.reopen!`, one transaction: the phase minted for the kind the operator
   names, `quests.state`, and the ledger row. `archived` never re-opens, and re-opening touches no
   report — the standing version stays standing and its pins stay pinned (v2 §2.3).
2. **Report versions are scoped by `created_session_id`.** `ReportDraft#draft_version` reads the
   quest's unbound version created by *this* session and otherwise inserts a new version with an empty
   body, so a fresh synthesis session inherits nothing (v2 §2.5). That is the law as it stands, and the
   defect it produced — the crypto quest `b43fa9be`, one chapter of six in the standing bound report —
   is recorded in v2 §6 in BRIEF §10's words, with **the carry-forward question named and not ruled**.
   No new law is drafted for it here.
3. **The citation index reads every staged source.** `ReportBinding#citation_index` has no role
   predicate at all (DR-19), and `[^n]` is the staging ordinal `C<n>` that `source_list` renders — one
   order law, `(added_at, source_id)` (v2 §2.6).
The retired readings are named in v2 §5 with their authority. The `artifacts/` are untouched: no DDL
is reconciled in this edition, and this component's share of the fidelity residue — ten
`report_citations` lines, the pre-amendment discriminator columns and their keys — remains BACKLOG
D28's (v2 §4.1). **The checker needs no amendment:** `artifacts/check-coverage.sh` never required a
per-record **Status:** line (measured: only I04's, I05's and I07's do), so the stub shape above passes
it as it stands, and the touch set is the prose pair, the archive and the two index pages.
**Rationale:** the BRIEF is the authority, and the machine is the last word where prose and machine
disagree (BRIEF §11). A second edition that kept a first-edition reading — the `complete → active` pair
refused by omission, the archive standing as an immutability lock, the citation index filtered by a
source's role — would assert what neither the BRIEF nor the schema says. The lifecycle and the report
chain are the two places the machine moved furthest after ratification, and both moved by operator
ruling (2026-11-22 for the hub and the fingerprint; 2026-12-02 for the re-open), which is why the prose
must follow them rather than the reverse. The version-scoping defect is a real, measured gap with a
real cost on a real quest, and it is exactly the kind of question the arc's own rules reserve to the
operator: recording it open keeps this edition honest without smuggling a new law in under a
documentation lane.
**Alternatives considered:** (a) keep the first-edition prose and rely on the stubs — REJECTED: the
stubs point at sections, and a section that states a superseded law misleads a cold reader who has the
BRIEF and this one file; (b) reconcile `artifacts/schema-i02.sql` with the migrated schema while the
file is in hand — REJECTED: a DDL reconciliation is a distinct skill with its own traps and is the named
post-arc item (BACKLOG D28, BRIEF §10), and this edition touches no artifact; (c) draft the report
carry-forward rule here (a session-inherits-the-prior-draft law) — REJECTED: the plan records it as
OPEN, never drafted, and the answer is the operator's; a design document that invented it would assert
law the BRIEF does not carry, and a promulgated rule is a failed lane even with every gate green; (d)
amend `check-coverage.sh` to demand a per-record **Status:** line like I05's — REJECTED: measured
unnecessary (this checker never carried that law), and it would change a checker's law under a
documentation lane for no reader's benefit.
