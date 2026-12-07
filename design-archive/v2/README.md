# The v2 design archive — `design-archive/v2/`

**Status: Superseded by v3's design — preserved for the record; not required reading.**

## What this is

kquest's design corpus as it stood at tag **`v0.2.0`** (`1d8e420`, 2026-12-07): eight
components, each with its second-edition `DESIGN.md`, its live `DECISIONS.md` (records
`DR-nn`, each archived v1 record indexed by a two-line stub that points into
[`../v1/`](../v1/)), and its `artifacts/` — the DDL, the queries, the I06-era seed
tables, **four TSVs**, and **nineteen `check-*.sh`** gates. Every file under
`design-archive/v2/` is byte-identical to its `v0.2.0` blob, copied from the
repository's history (`git show v0.2.0:<path>`) and never retyped; the layout table
below carries each prose file's sha256 and size, and the archive was proven file by
file against `v0.2.0` when it was written.

It is kept so that what was decided, and why, is never lost — and so that a v3 design
section can say exactly what it replaced. Nothing in the running system reads these
files. One class of file did **not** archive — the 28 tool fixtures, which are the
product's runtime byte source — and there is therefore no second copy of them here
(§ *What moved out*): a byte source duplicated is a drift waiting to happen.

## What supersedes it

**v3's design, authored from the machine.** The chapter cut (`v0.2.0`) ended the second
edition and opened v3: θ on the quest and on each question, `stop` as its own boolean,
one question tree whose roots are the chapters, and the report outline as that tree
contracted along unary chains (the model note `note-20261207T0018Z`, in the design
workspace, §1.5 and §2). Under v3 a design section **describes what the machine does
once the machine does it**, carries its own *what is checked / what is asserted* line,
and is written from the shipped behaviour — so these documents are the record a section
cites when it retires a clause, never the authority it is built to. The project brief
(`BRIEF.md`, in the design workspace) holds v2's law set until v3's sections replace it
section by section.

**The verification doctrine inverted with the chapter.** The v2 apparatus ran *design
document → TSV → shell checker → the checker gates the machine*: correct while the
document was stable, exactly backwards while it is being replaced, because every RED it
emits means "you meant to change this". v3 **suspends** the doc↔machine fidelity checks
— the nine `test/design` censuses and the corpus's own checkers — and keeps the
behavioural gates (byte-exact citation binding, refusals that teach, fused writes,
dedup, suite isolation, budget enforcement, the turn cap, the graph laws). A gate for a
section is **re-earned** from the machine's behaviour after that section settles, never
resurrected from this archive. The suspended instruments are here, frozen, and are
runnable **only against a `v0.2.0` checkout** (`git worktree add /tmp/v2 v0.2.0`),
because they census the machine as it was and several of them compare against
`git diff HEAD` or against the live seeds.

## The DR numbering continues

The decision records were not restarted at either edition. Each component's
`DECISIONS.md` here carries a two-line stub per v1 record — the archived `## DR-nn`
header with the v2 section that now stated it appended, then one pointer line back to
[`../v1/`](../v1/) — and the v2 records themselves (`DR-33` in I01, `DR-20` in I02,
`DR-17` in I03, `DR-15` in I04, `DR-18` in I05, `DR-16` in I06, `DR-11` in I07,
`DR-09` in I08) are full records in these files. A citation such as `I01 DR-12`
therefore resolves here: the stub names the v2 section, and the full record is in
[`../v1/I01-core-model/DECISIONS.md`](../v1/I01-core-model/DECISIONS.md).

**v3 does not continue the numbering.** A v3 design section's records are its own,
authored from the machine as the section settles; a v3 record that revisits a v2
decision cites it in full — `design-archive/v2/I01-core-model/DECISIONS.md`, `DR-nn` —
rather than by number alone.

## Layout

One directory per component, at the path it had in `v0.2.0` under `design/`, plus the
apparatus under the paths *it* had in `test/` and `script/`. `sha256` is the first eight
hex digits; the full digest is recoverable with `git show v0.2.0:<path> | sha256sum`.

| Directory | Component | State |
|---|---|---|
| [design/I01-core-model/](design/I01-core-model/) | I01 core-model | superseded 2026-12-07 (the chapter cut): [DESIGN.md](design/I01-core-model/DESIGN.md) sha256 `210c7088…` (68,952 bytes); [DECISIONS.md](design/I01-core-model/DECISIONS.md) sha256 `ae413d49…` (20,704 bytes) |
| [design/I02-cross-quest/](design/I02-cross-quest/) | I02 cross-quest | superseded 2026-12-07: [DESIGN.md](design/I02-cross-quest/DESIGN.md) sha256 `fd048213…` (69,246 bytes); [DECISIONS.md](design/I02-cross-quest/DECISIONS.md) sha256 `0eb5da88…` (11,132 bytes) |
| [design/I03-retrieval/](design/I03-retrieval/) | I03 retrieval | superseded 2026-12-07: [DESIGN.md](design/I03-retrieval/DESIGN.md) sha256 `df520ae9…` (67,128 bytes); [DECISIONS.md](design/I03-retrieval/DECISIONS.md) sha256 `b12fd2aa…` (12,379 bytes) |
| [design/I04-agent-loop/](design/I04-agent-loop/) | I04 agent-loop | superseded 2026-12-07: [DESIGN.md](design/I04-agent-loop/DESIGN.md) sha256 `395e1401…` (73,336 bytes); [DECISIONS.md](design/I04-agent-loop/DECISIONS.md) sha256 `ac779c19…` (14,544 bytes) |
| [design/I05-tool-surface/](design/I05-tool-surface/) | I05 tool-surface | superseded 2026-12-07: [DESIGN.md](design/I05-tool-surface/DESIGN.md) sha256 `1e635242…` (71,213 bytes); [DECISIONS.md](design/I05-tool-surface/DECISIONS.md) sha256 `c820192d…` (10,430 bytes); the 28 `artifacts/fixtures/` moved to the product and are **not** archived in a second copy — see *What moved out* |
| [design/I06-quest-process/](design/I06-quest-process/) | I06 quest-process | superseded 2026-12-07: [DESIGN.md](design/I06-quest-process/DESIGN.md) sha256 `c58bf58f…` (74,252 bytes); [DECISIONS.md](design/I06-quest-process/DECISIONS.md) sha256 `a3ac7321…` (8,070 bytes) |
| [design/I07-assurance/](design/I07-assurance/) | I07 assurance | superseded 2026-12-07: [DESIGN.md](design/I07-assurance/DESIGN.md) sha256 `67921306…` (64,602 bytes); [DECISIONS.md](design/I07-assurance/DECISIONS.md) sha256 `7657bd2b…` (14,772 bytes) |
| [design/I08-app-architecture/](design/I08-app-architecture/) | I08 app-architecture | superseded 2026-12-07: [DESIGN.md](design/I08-app-architecture/DESIGN.md) sha256 `8a3230b9…` (63,660 bytes); [DECISIONS.md](design/I08-app-architecture/DECISIONS.md) sha256 `b1cd491e…` (12,863 bytes) |

[design/README.md](design/README.md) is the corpus's own index at its `v0.2.0` bytes
(sha256 `25a28ca5…`, 9,800 bytes) — the map as it read on the last day of the second
edition, kept because it is what a reader of the corpus saw first. **This page is the
archive's index; that page is the corpus's.**

The eight components carry **33 more files** under their `artifacts/` directories: 10
`.sql` DDL/query files, 4 `.tsv` tables (`I04/failure-modes.tsv`,
`I06/transitions.tsv`, `I06/stop-rules.tsv`, `I08/consumption-map.tsv`) and the
nineteen checkers (`check-constraints.sh` ×3, `check-coverage.sh` ×8, `check-ddl.sh`
×3, `check-consumption.sh`, `check-failure-modes.sh`, `check-fixtures.sh`,
`check-transitions.sh`, `check-tripwires.sh`). The I06-era `transitions.tsv` and
`stop-rules.tsv` were a **record, not law**, at `v0.2.0` already — the live tables are
`config/db/seeds/`. With the sixteen prose files in the table above and this page, the
archive is **50 corpus files** (`design/`'s 78 minus the 28 fixtures), plus the ten
`test/design` files and the two `script/` harness files: **62 preserved bytes and this
page**.

## What moved out

- **The 28 tool fixtures** — `design/I05-tool-surface/artifacts/fixtures/*.md` at
  `v0.2.0` — live at **`lib/kquest/tools/fixtures/`** in the repository, byte-identical,
  beside their only runtime reader. They were never only design documents:
  `Kquest::Tools::Texts` parses them **at runtime** as the one source of every frozen
  refusal text and canonical call (the codebook — the prompt is the code), and every
  tool test's rig reads them, so archiving them would have taken the behavioural suite
  red at the chapter boundary. They belong with the product, not with the docs: the
  name is I05's, the bytes are `v0.2.0`'s, and the move changed no content.
- **The migration fidelity harness** — `script/design_fidelity_check.sh` and
  `script/design_fidelity_catalog.sql` — archived at
  [script/](script/) as the apparatus of this chapter.

## The apparatus: the censuses, and what each one checked

`test/design` at `v0.2.0` was nine census tests and one shared parser (`design_census.rb`),
archived verbatim at [test/design/](test/design/). They are records of *what was checked*;
each file's own header comment states the law it enforced. They are **not collected** by
v3's suite: `Rakefile`'s glob is `test/**/*_test.rb` and these files now live outside
`test/`. Runs in a `v0.2.0` checkout only.

| File | The law it checked | Disposition |
|---|---|---|
| [test/design/transitions_census_test.rb](test/design/transitions_census_test.rb) | the two transition TSVs' structure and first-match order, the enum vocabularies read from `check-transitions.sh`, and reachability in the live `phase_transitions` table | archived — the design-copy half is doc↔machine fidelity; the live half is v3's own business (ENTRY `theta-replaces-mode` rewrites the table, and `test/db/transition_reorder_census_test.rb` already asserts the ordering law the machine owes) |
| [test/design/consumption_census_test.rb](test/design/consumption_census_test.rb) | the I08 consumption map's exactly-once consumption law, with two repair tables (re-homed fixture names, map-derived required set) | archived — pure doc↔doc accounting |
| [test/design/coverage_census_test.rb](test/design/coverage_census_test.rb) | each component's R-range traceability read from its own `check-coverage.sh`, the status vocabulary, the DR record shape, the three ERD/DDL parities | archived — requirements-catalog fidelity |
| [test/design/ddl_census_test.rb](test/design/ddl_census_test.rb) | the I01→I02→I03 design DDL applying additively on its own scratch database, and the seed-contract minimums parsed from `check-ddl.sh` | archived — it builds the **design** chain, not the app's migrations, so it censuses this archive's bytes, not the machine |
| [test/design/fidelity_census_test.rb](test/design/fidelity_census_test.rb) | the design-DDL-vs-migrations catalog digest (130-line drift class) and `structure.sql` byte-identical across the harness run | archived with the harness it drives — the drift class is a fact about `v0.2.0`, and each RED it would emit in v3 means "you meant to change this" |
| [test/design/fixtures_census_test.rb](test/design/fixtures_census_test.rb) | the fixtures' strict format, the 28/85/2 inventory floors, and every `EVIDENCE:` cell resolving into the corpora | archived — the format law the machine needs is the loader's own (`test/tools/texts_test.rb` parses every file, byte-asserts every refusal text and raises loudly on a malformed file); the evidence-cell law pointed into the doc corpora, which this archive ends |
| [test/design/constraints_census_test.rb](test/design/constraints_census_test.rb) | the three `check-constraints.sh` batteries: each probe refused by the constraint it names, on a scratch chain built from the design DDL | archived — its probes are carried verbatim from the shell batteries and its expected probe count is parsed from `check-constraints.sh`. The refusals it probed are machine laws v3 keeps; if a later entry wants them as a gate it must **re-earn** it from the migrations, not resurrect this file (the probes would re-import the design chain) |
| [test/design/failure_modes_census_test.rb](test/design/failure_modes_census_test.rb) | `I04/artifacts/failure-modes.tsv`'s 7-column structure, sequential `FM-nn` ids, closed class vocabulary, and every evidence citation resolving (14 of them space-root-relative into the PoC) | archived — the FM catalog is this corpus's own instrument |
| [test/design/row_citations_test.rb](test/design/row_citations_test.rb) | every transition-row ordinal cited in `design/**` prose, pinned against the live table (I45's corpus-wide scanner) | archived — the prose it scanned is here now, so its subject is frozen; a row inserted in a v3 table has no citation to stale until v3's own design says so |
| [test/design/design_census.rb](test/design/design_census.rb) | the shared parser the nine censuses used (`KQUEST_DESIGN_ROOT` overrides the root) | archived — a helper of the apparatus, not a test |

Two assertions outside `test/design` were doc↔machine pins and died with the corpus
rather than moving:

| Site | What it pinned | Disposition |
|---|---|---|
| `test/tools/texts_test.rb#test_success_notes_byte_pinned_against_design_39` | the seven rendered §3.9 success notes compared byte-for-byte against `I05-tool-surface/DESIGN.md` §3.9 parsed at runtime | **deleted, with this reason recorded**: with the document archived the comparison has no counterpart, and comparing a constant against itself asserts nothing. The loader's byte-pins on `lib/kquest/tools/fixtures/` remain |
| `test/db/remediate_schema_test.rb` (`test_the_migration_is_recorded_and_the_committed_dump_carries_it`, one assertion) | that `I01/artifacts/schema.sql` names `remediate` beside the migration that adds it — "the design DDL moves WITH the migration" | **the one assertion deleted, with this reason recorded**: design-DDL↔migration parity is the fidelity class v3 suspends; the rest of the test (the committed dump carrying the migration and the labels) is untouched |

## What is not here

The requirements catalog (`R-001…R-081`) — its verdict is the project brief's §9, in the
design workspace, not in this repository. The live law — the migrations, the seeds, the
step tables — was never here: it is `config/db/`. The v1 archive is
[`../v1/`](../v1/).

A file in this archive never changes after this commit: an archive that drifts proves
nothing.
