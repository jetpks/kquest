# The design corpus — how to read `design/`

This directory holds kquest's design: eight components, each a `DESIGN.md`
(the design), a `DECISIONS.md` (numbered decision records, `DR-nn`), and
`artifacts/` (machine-checkable files and the `check-*.sh` gates that bite
on them).

**Read this page first.** The corpus was ratified on 2026-11-22/23 and has
been amended by 159 decision records since; the system changed shape under
it — most radically on 2026-12-01, when the frontier became a map instead
of a queue, the mode became the question, and the skeleton became the
scope. A second edition that folds the amendments into the prose is in
progress (§5). Until it lands, this page is the map.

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
| [I02 cross-quest](I02-cross-quest/) | What spans quests: the canonical-claims view, lineage, fingerprints, report versioning, citation binding, visibility, the quest lifecycle | DR-16 (the hub is a view), DR-17 (fingerprints), **DR-18** (`complete → active`), **DR-19** (every staged source is citable) | `schema-i02.sql`, `queries-i02.sql` |
| [I03 retrieval](I03-retrieval/) | The embedding-model registry, per-model vector tables, the fetch → chunk → embed pipeline, hybrid retrieval with RRF, dedup | DR-13 (dedup by construction), DR-16 | `schema-i03.sql`, `queries-i03.sql` |
| [I04 agent-loop](I04-agent-loop/) | The native Ruby loop: provider dialects, session lifecycle, subagents, context budgets, seed policy | **DR-14** — the context window is the bound (128-turn cap; the wall ends and routes a work round) | `failure-modes.tsv` |
| [I05 tool-surface](I05-tool-surface/) | The tools, their canonical calls and frozen refusal texts; status = gate parity | **DR-11 → DR-17** — `frontier_file`, the typed arguments, `frontier_list`, the skeleton in every prompt, `chapter_build` | `fixtures/*.md` — one file per tool |
| [I06 quest-process](I06-quest-process/) | The phase set, the transition law, the stop rules, exit disciplines, model routing | DR-14 (none), DR-15 (the citation-coverage guard reads every staged source). **The inversion itself is recorded in I01 DR-24 → DR-32**, not here — see §3 | `transitions.tsv`, `stop-rules.tsv` (the November ratification's copy) |
| [I07 assurance](I07-assurance/) | The guarantee map, verification machinery, conflict adjudication, tripwires, metrics, blind spots, the model qualification ladder | unchanged since ratification | `tripwires-i07.sql` |
| [I08 app-architecture](I08-app-architecture/) | Hanami slices, job topology, SSE events, UI surfaces, the steering console, deployment, the implementation arc | unchanged since ratification | `consumption-map.tsv` |

## 3. Two places the corpus lags the system — known, and being closed

- **I06 describes the November machine.** Its `DESIGN.md` is organized
  around the PoC's control chain (`decompose → frontier-build → descent →
  descent-drain`) and its "machine-readable twin that is law,"
  `artifacts/transitions.tsv`, has 27 rows. The live law is
  `config/db/seeds/transitions.tsv` — 57 rows — and the inversion's
  decisions were recorded where their schema lives, in **I01 DR-24 →
  DR-32**. The three PoC phase kinds are retired; their rows leave the
  seeds in a census-verified deletion. Read I06 for the stop-rule
  *vocabulary* and the pause/present *shape*; read I01's later DRs and the
  seeds for the process as it runs.
- **I05 counts tools by fixture.** Its census ("28 tools") is the count of
  fixture headers — 27 tool fixtures plus the harness contract. The
  registry (`lib/kquest/tools.rb`) carries 29 registered tools: the two
  briefing tools, `agenda_stage` and `topic_questions`, have no fixture.
  A known gap for the second edition.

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

## 5. The second edition

The identity-reconciliation arc (December 2026) re-baselines this corpus:
a new `DESIGN.md` and artifacts per component that fold their decision
records in, with a fresh `DECISIONS.md`; the November corpus is archived
under `design-archive/v1/` — preserved, never required reading. The clause-by-clause
ledger from the founding contracts to the second edition lives in the
project brief (`BRIEF.md` §9, in the design workspace).

Until the second edition lands: this page, then the DRs named in §2, then
the seeds.
