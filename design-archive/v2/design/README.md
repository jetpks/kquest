# The design corpus — how to read `design/`

This directory holds kquest's design: eight components, each a `DESIGN.md`
(the design), a `DECISIONS.md` (numbered decision records, `DR-nn`), and
`artifacts/` (machine-checkable files and the `check-*.sh` gates that bite
on them).

**Read this page first.** The corpus was ratified on 2026-11-22/23 and has
been amended by 159 decision records since; the system changed shape under
it — most radically on 2026-12-01, when the frontier became a map instead
of a queue, the mode became the question, and the skeleton became the
scope. A second edition that folds the amendments into the prose has landed
(§5). This page is the map.

## 1. What is law

In order:

1. **The migrations and the seeds** — `config/db/migrate/`,
   `config/db/seeds/` (the transition table, the stop rules, every task
   text). The machine runs these. The checkers under `artifacts/` and CI
   prove them.
2. **The decision records** — each component's `DECISIONS.md`. A `DR-nn`
   is a logged amendment with its rationale; it supersedes the `DESIGN.md`
   prose it names.
3. **`DESIGN.md`** — the design as ratified. Where it disagrees with a DR
   or with the machine, **the DR and the machine win, and the prose is a
   known defect** — not a rival reading.

Where prose and machine disagree, the machine wins.

**An amendment to law is logged, never silent:** the design DDL, the
migration that produces exactly the object, the iteration's checker and its
DR move together — one change, one DR. The fidelity harness
(`script/design_fidelity_check.sh`) proves continuously that the cataloged
design DDL loads byte-identically through the migrations; it is judged by
its *delta* (the mismatch-line set before vs after), never by a green word.

## 2. The components, in reading order

The order they were built in: the model first, then what crosses quests,
retrieval, the loop, the tools, the process, assurance, and finally the
application that hosts it all.

| Component | Covers | Amended most by | Key artifacts |
|---|---|---|---|
| [I01 core-model](I01-core-model/) | The domain model: sources, chunks, claims, evidence, edges, the map, the skeleton, the mode, sessions, the spend ledger; URN identity; tenancy | **v2 (second edition) — re-baselined** 2026-12-05 under BRIEF v2; **DR-33** is the record. The amendments DR-01 → DR-32 are folded into the v2 text (indexed by two-line stubs in `DECISIONS.md`); the November design and its decision records are archived under `design-archive/v1/I01-core-model/` | `schema.sql`, `canonical-queries.sql`, `check-constraints.sh` |
| [I02 cross-quest](I02-cross-quest/) | What spans quests: the canonical-claims view, lineage, fingerprints, report versioning, citation binding, visibility, the quest lifecycle | **v2 (second edition) — re-baselined** 2026-12-06 under BRIEF v2; **DR-20** is the record. The amendments DR-16 → DR-19 are folded into the v2 text (indexed by two-line stubs in `DECISIONS.md`); the November design and its decision records are archived under `design-archive/v1/I02-cross-quest/` | `schema-i02.sql`, `queries-i02.sql` |
| [I03 retrieval](I03-retrieval/) | The embedding-model registry, per-model vector tables, the fetch → chunk → embed pipeline, hybrid retrieval with RRF, dedup | **v2 (second edition) — re-baselined** 2026-12-06 under BRIEF v2; **DR-17** is the record. The amendments DR-01 → DR-16 are folded into the v2 text (indexed by two-line stubs in `DECISIONS.md`); the November design and its decision records are archived under `design-archive/v1/I03-retrieval/` | `schema-i03.sql`, `queries-i03.sql` |
| [I04 agent-loop](I04-agent-loop/) | The native Ruby loop: provider dialects, session lifecycle, subagents, context budgets, seed policy | **v2 (second edition) — re-baselined** 2026-12-06 under BRIEF v2; **DR-15** is the record. The amendments DR-01 → DR-14 are folded into the v2 text (indexed by two-line stubs in `DECISIONS.md`); the November design and its decision records are archived under `design-archive/v1/I04-agent-loop/` | `failure-modes.tsv` |
| [I05 tool-surface](I05-tool-surface/) | The tools, their canonical calls and frozen refusal texts; status = gate parity | **v2 (second edition) — re-baselined** 2026-12-06 under BRIEF v2; **DR-18** is the record. The amendments DR-01 → DR-17 are folded into the v2 text (indexed by two-line stubs in `DECISIONS.md`); the November design and its decision records are archived under `design-archive/v1/I05-tool-surface/` | `fixtures/*.md` — 27 tool fixtures + the `harness` contract; `check-fixtures.sh`, `check-coverage.sh` |
| [I06 quest-process](I06-quest-process/) | The phase kinds, the transition law, the stop rules, the boundary's three zeros and `remediate`, the codebook, model routing | **v2 (second edition) — re-baselined** 2026-12-05 under BRIEF v2; **DR-16** is the record. The amendments — the inversion itself, recorded in I01 DR-24 → DR-32 — are folded into the v2 text; the November design and its decision records are archived under `design-archive/v1/I06-quest-process/` | `check-transitions.sh` (it checks the seeds); `transitions.tsv`, `stop-rules.tsv` (the November record, byte-pinned — not law) |
| [I07 assurance](I07-assurance/) | The guarantee map, verification machinery, conflict adjudication, tripwires, metrics, blind spots, the model qualification ladder | **v2 (second edition) — re-baselined** 2026-12-06 under BRIEF v2; **DR-11** is the record. The ten records DR-01 → DR-10 are folded into the v2 text (indexed by two-line stubs in `DECISIONS.md`); the November design and its decision records are archived under `design-archive/v1/I07-assurance/` | `tripwires-i07.sql`, `check-tripwires.sh`, `check-coverage.sh` |
| [I08 app-architecture](I08-app-architecture/) | Hanami slices, job topology, SSE events, UI surfaces, the steering console, deployment, the implementation arc | **v2 (second edition) — re-baselined** 2026-12-06 under BRIEF v2; **DR-09** is the record. The eight records DR-01 → DR-08 are folded into the v2 text (indexed by two-line stubs in `DECISIONS.md`); the two coverage instruments are re-pointed at the live records (the seeds' transition pairs; I07's own tables); the November design and its decision records are archived under `design-archive/v1/I08-app-architecture/` | `consumption-map.tsv`, `check-consumption.sh`, `check-coverage.sh` |

## 3. No place the corpus lags the system — the three known lags are closed

- **I06's lag closed on 2026-12-05.** Its second edition states the
  process as it runs; the law of record is the seeds
  (`config/db/seeds/transitions.tsv`, 58 rows), and the November tables
  under `design/I06-quest-process/artifacts/` are a byte-pinned record,
  not law (I06 v2 §4.1).
- **I05's lag closed on 2026-12-06.** Its second edition states the census law
  honestly: the fixture census (28 — 27 tool fixtures plus the harness
  contract) counts fixture headers, not registered tools; the registry
  carries 29, and the two briefing tools carry the in-code shape by I05
  DR-17's rule (I05 v2 §2.1).
- **I07's checker-reading lag is stated, 2026-12-06.** Its second edition
  states SR-15/SR-16 as the machine has them — fractions of the usable
  context window — while I06's frozen design record, which I07's coverage
  gate compares against, still carries the retired byte defaults. The gate's
  own `AMEND` path, unreachable while the compared values agreed, is now
  consulted; the second edition's §4.3 says which record it reads and
  DECISIONS DR-11 carries the dated note (I07 v2 §4.3).

## 4. Running the checkers

You need `psql` on your `PATH` and a git clone, not a tarball — the
coverage checkers verify prior components' files against `HEAD`. The DDL
gates create a scratch database, apply the schema and seed fixtures, run
constraint probes (negative probes must be rejected), and drop the
database; nothing touches an existing database.

```sh
for s in design/*/artifacts/check-*.sh; do bash "$s" || echo "FAILED: $s"; done
```

Each checker was proven to *bite* before it was trusted: mutate the input,
watch it fail, restore it, watch it pass. CI runs the I01–I03 and I07
checkers and the fidelity harness on every push.

## 5. The second edition — landed

The identity-reconciliation arc (December 2026) re-baselined this corpus:
a new `DESIGN.md` and artifacts per component that fold their decision
records in, with a fresh `DECISIONS.md`; the November corpus is archived
under `design-archive/v1/` — preserved, never required reading. The clause-by-clause
ledger from the founding contracts to the second edition lives in the
project brief (`BRIEF.md` §9, in the design workspace).

All eight components are re-baselined. The eight second-edition files, and
the re-baseline record each `DECISIONS.md` carries:

| component | second edition | re-baseline record |
|---|---|---|
| [I01 core-model](I01-core-model/DESIGN.md) | re-baselined 2026-12-05 (corrected in place by its own touch-up entry) | DR-33 |
| [I02 cross-quest](I02-cross-quest/DESIGN.md) | re-baselined 2026-12-06 | DR-20 |
| [I03 retrieval](I03-retrieval/DESIGN.md) | re-baselined 2026-12-06 | DR-17 |
| [I04 agent-loop](I04-agent-loop/DESIGN.md) | re-baselined 2026-12-06 | DR-15 |
| [I05 tool-surface](I05-tool-surface/DESIGN.md) | re-baselined 2026-12-06 | DR-18 |
| [I06 quest-process](I06-quest-process/DESIGN.md) | re-baselined 2026-12-05 | DR-16 |
| [I07 assurance](I07-assurance/DESIGN.md) | re-baselined 2026-12-06 | DR-11 |
| [I08 app-architecture](I08-app-architecture/DESIGN.md) | re-baselined 2026-12-06 | DR-09 |

Read in this order: this page, then the component's `DESIGN.md` (the law as
it now stands), then the DRs named in §2, then the seeds.
