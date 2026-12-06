# The v1 design archive — `design-archive/v1/`

**Status: Superseded by `design/` — preserved for the record; not required reading.**

## What this is

The kquest design corpus as ratified on 2026-11-22/23 and amended through 2026-12-05 by its own decision records: for each component, the first-edition `DESIGN.md` and `DECISIONS.md`, byte-identical to the last state they had before the component was re-baselined. It is kept so that what was decided, and why, is never lost. Nothing in the running system reads it.

## What supersedes it

[The design corpus](../../design/README.md) — its second edition (December 2026). A second-edition `DESIGN.md` is the design as it now stands under BRIEF v2, with the component's decision records folded in and every section naming its sources. Where the v1 text and the machine disagree, the machine wins; where v1 and the BRIEF disagree, the BRIEF wins, and the superseded clause is recorded under the second edition's "Retired / superseded" section. The clause-by-clause ledger from these documents to the second edition is the project brief's §9 (`BRIEF.md` §9, in the design workspace).

## The DR numbering continues

The decision records were not restarted. Each component's live `design/I0N-<name>/DECISIONS.md` carries a two-line stub per archived record — the archived `## DR-nn` header with the v2 section that now states it appended, then one pointer line back to this archive — and new records append there, in the house form. A citation such as `I01 DR-12` therefore resolves in the live file: the stub names the v2 section, and the full record is here.

## Layout

One directory per component. Each is produced by its second-edition lane as that lane lands, by copying the live files from the repository's history (`git show <base>:… > …` — copied, never retyped) and by proving byte-identity with sha256, which the lane's re-baseline record then carries.

| Directory | Component | State |
|---|---|---|
| [I01-core-model/](I01-core-model/) | I01 core-model | archived 2026-12-05 (the `archivist` lane of `design-v2-core-model`): [DESIGN.md](I01-core-model/DESIGN.md) sha256 `8d3308d6…` (44,542 bytes); [DECISIONS.md](I01-core-model/DECISIONS.md) sha256 `360a9fe0…` (101,778 bytes) |
| [I02-cross-quest/](I02-cross-quest/) | I02 cross-quest | archived 2026-12-06 (the `archivist` lane of `design-v2-cross-quest`): [DESIGN.md](I02-cross-quest/DESIGN.md) sha256 `2f3d4e28…` (41,096 bytes); [DECISIONS.md](I02-cross-quest/DECISIONS.md) sha256 `b2e8c5be…` (45,859 bytes) |
| [I03-retrieval/](I03-retrieval/) | I03 retrieval | archived 2026-12-06 (the `archivist` lane of `design-v2-retrieval`): [DESIGN.md](I03-retrieval/DESIGN.md) sha256 `8f5b4fa2…` (41,445 bytes); [DECISIONS.md](I03-retrieval/DECISIONS.md) sha256 `3377cffc…` (36,049 bytes) |
| [I04-agent-loop/](I04-agent-loop/) | I04 agent-loop | archived 2026-12-06 (the `archivist` lane of `design-v2-agent-loop`): [DESIGN.md](I04-agent-loop/DESIGN.md) sha256 `4dff7313…` (47,059 bytes); [DECISIONS.md](I04-agent-loop/DECISIONS.md) sha256 `94e29c2c…` (40,242 bytes) |
| [I05-tool-surface/](I05-tool-surface/) | I05 tool-surface | archived 2026-12-06 (the `archivist` lane of `design-v2-tool-surface`): [DESIGN.md](I05-tool-surface/DESIGN.md) sha256 `cee47daf…` (37,545 bytes); [DECISIONS.md](I05-tool-surface/DECISIONS.md) sha256 `91bcfb29…` (55,445 bytes) |
| [I06-quest-process/](I06-quest-process/) | I06 quest-process | archived 2026-12-05 (the `archivist` lane of `design-v2-quest-process`): [DESIGN.md](I06-quest-process/DESIGN.md) sha256 `bab2171e…` (50,345 bytes); [DECISIONS.md](I06-quest-process/DECISIONS.md) sha256 `1e0a0cd1…` (28,274 bytes) |
| [I07-assurance/](I07-assurance/) | I07 assurance | archived 2026-12-06 (the `archivist` lane of `design-v2-assurance`): [DESIGN.md](I07-assurance/DESIGN.md) sha256 `ad85c9c1…` (33,551 bytes); [DECISIONS.md](I07-assurance/DECISIONS.md) sha256 `c41228fc…` (17,779 bytes) |
| [I08-app-architecture/](I08-app-architecture/) | I08 app-architecture | archived 2026-12-06 (the `archivist` lane of `design-v2-app-architecture`): [DESIGN.md](I08-app-architecture/DESIGN.md) sha256 `1477ce96…` (62,986 bytes); [DECISIONS.md](I08-app-architecture/DECISIONS.md) sha256 `f1fb1fb4…` (18,565 bytes) |

## What is not here

The `artifacts/` — the DDL, the queries, the seeds and the checkers — stay live under `design/I0N-<name>/artifacts/`: the checkers, the migration fidelity harness, CI and the I08 consumption map all resolve them there. A component's archive holds exactly its two prose files. The requirements catalog (R-001…R-081) is not copied here either; its verdict is the project brief's §9.

A file in this archive never changes after its lane writes it: an archive that drifts proves nothing.
