# I07 — assurance: DECISIONS (second edition)

The DR numbering CONTINUES. The records DR-01…DR-10 were decided under the first edition and are
archived byte-identical at `design-archive/v1/I07-assurance/DECISIONS.md`; below, each is a two-line
stub — the archived `## DR-nn` header line with the section of the second-edition
[DESIGN.md](DESIGN.md) that now states it appended, then one pointer line back to the archive. New
records append to this file from DR-11 on, in the house form (`**Status:**`, `**Decision:**`,
`**Rationale:**`, `**Alternatives considered:**`). A citation `I07 DR-nn` resolves here: the stub
says where the law lives now, and the archive holds the record's reasoning.

**One archived title wraps.** DR-08's header runs onto a second physical line in the archive
(`… (FM-17's enforcement` / `half; the I03 DR-06 revisit trigger)`). Its stub carries the record's
FIRST header line — the line the archive holds, byte-identical — and the full title and the full
record are in the archive. The alternative, a joined logical header, would fail the byte-identity leg
of `artifacts/check-coverage.sh` step 2 for a record it could no longer match to its archived line.
The structure is machine-checked by that gate.

## DR-01 — The three-failure-modes audit cadence → v2 §2.1, §2.3
**Decision:** stated at v2 §2.1, §2.3. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-02 — Spot-check sampling law (seed/size/stratification) → v2 §2.2, §2.3
**Decision:** stated at v2 §2.2, §2.3. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-03 — Conflict-ledger shape → v2 §2.4
**Decision:** stated at v2 §2.4. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-04 — Stall-signal thresholds: match I06, amend nothing → v2 §2.5, §4.3
**Decision:** stated at v2 §2.5, §4.3. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-05 — Blind-spot scope day one → v2 §2.7, §5
**Decision:** stated at v2 §2.7, §5. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-06 — Ladder gate criteria (probe → smoke → partial → full) → v2 §2.8
**Decision:** stated at v2 §2.8. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-07 — Byte-level tripwires as durable-ledger projections → v2 §2.5
**Decision:** stated at v2 §2.5. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-08 — Spend attribution stays reporting-only (FM-17's enforcement → v2 §2.6
**Decision:** stated at v2 §2.6. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-09 — Tripwire threshold inventory (non-SR values) → v2 §2.5, §2.7
**Decision:** stated at v2 §2.5, §2.7. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-10 — Signal action law: SIGNAL only, SSE slot named → v2 §2.5, §3.3
**Decision:** stated at v2 §2.5, §3.3. **Rationale:** archived with the record (design-archive/v1/I07-assurance/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-11 — The component is re-baselined under BRIEF v2: the second edition, the byte-identical archive, the record index, and the amendment of DR-04 for the two stop-rule rows the token ruling changed

**Status:** DECIDED (the re-baseline is the operator's ruling (c), 2026-12-05; this file's shape is
the driver's ruling R-2, 2026-12-05; the SR-15/SR-16 amendment is the 2026-11-28 token ruling as it
landed in the seeds and the migrations, dated here 2026-12-06)

**Decision:** I07 assurance is re-baselined under BRIEF v2 (ratified 2026-12-05, §5's judgment-call
bullet amended 2026-12-06 by R-19).

1. **The second edition.** [DESIGN.md](DESIGN.md) now states the assurance machinery as the machine
   runs it: the guarantee map and its enforcement points, verification as a continuous view and a
   finisher phase, the conflict adjudication workflow and its four relations, the thirteen
   signal-only predicates, the metrics and the `/metrics` exposition, the five blind spots with what
   measures each, and the model-qualification ladder with its durable carrier. The ten earlier
   records are folded into that text and indexed below, every leaf section naming its sources. Where
   v1 and the BRIEF disagree the BRIEF wins and the v1 clause is recorded under "Retired /
   superseded"; where prose and machine disagree the machine wins, and every machine claim was
   checked at the base against `lib/kquest/queries/`, `lib/kquest/orchestrator/`,
   `lib/kquest/ui/`, `lib/kquest/tools/`, `slices/`, `app/`, `config/db/seeds.rb`,
   `config/db/seeds/{stop-rules,transitions}.tsv` and `config/db/structure.sql`.
2. **The archive.** The first edition is archived byte-identical at
   `design-archive/v1/I07-assurance/`: `DESIGN.md` sha256
   `ad85c9c17d697ea87e9f623dbbaede284814dd3d5b15171c0f07074b564f95ec` (33,551 bytes) and
   `DECISIONS.md` sha256 `c41228fcf68a7d5a45c9451b3f42d24722c4414e88459122ef5482b3f11c4f2c`
   (17,779 bytes) — copied from the base commit with `git show`, never retyped, preserved and not
   required reading. The `artifacts/` stay live under `design/I07-assurance/artifacts/`: the two
   gates, the design census, the migration fidelity harness and I08's consumption map resolve them
   there, which is why the archive directory holds exactly these two prose files.
3. **The index, and its two-way cross-check.** Every v1 decision record is indexed above, in order
   DR-01…DR-10: a two-line stub — the archived header line with the v2 section that now states it
   appended, then one pointer line back to the archive. Each stub's named section lists that record
   in its own `**Sources:**` line, and every one of DR-01…DR-10 appears in at least one of them: the
   cross-check runs both ways, which is the anti-loss device — a re-baseline that quietly dropped a
   record fails this component's own gate. The index also carries the wrapped-title note: DR-08's
   archived header runs onto a second physical line, its stub carries the first line byte-identical,
   and the file's preamble says so.
4. **The numbering continues.** Records append to THIS file from DR-11 on, in the house form — never
   a restart: the `DR-nn` citations under `config/`, `lib/`, `test/`, `script/`, `app/` and `slices/`
   at the base keep resolving. The six required record headers are carried verbatim through the
   stubs, because `artifacts/check-coverage.sh` step 2b matches its required set by header token —
   audited cadence, spot-check sampling, conflict-ledger shape, stall-signal thresholds, blind-spot
   scope and ladder gate criteria — and a title is data a re-baseline copies, not prose it rewrites.
   The same holds for DR-08's title: it names a posture the machine has not outgrown.
5. **The standing of the ten records.** Nine of the ten state law the machine still runs: the audit
   cadence as the verification phase's four sweeps, the sampling law as
   `verification_phase.rb#spot_check` with `verification.spot_check_n` = 20, the conflict ledger's
   shape, the blind-spot day-one scope, the ladder gate criteria, the durable-ledger projection of
   the byte predicates, the reporting-only spend posture, the non-SR threshold inventory, and the
   SIGNAL-only action law. Four have been outgrown and are stated here rather than left implied.
   (a) **DR-05's overhang deferral is retired**: `capped_listing_overhang` is measured, by the
   `cap_records` ledger and `Kquest::Ui::CapRecords#overhang_by_surface`, not by a `/metrics` family
   — the metrics module's own comment still says its family does not land, and the comment lags its
   subject. (b) **DR-06's ladder-carrier deferral is retired**: `ladder_passes` landed by migration
   `20261124000005_add_ladder_passes`, and `lib/kquest/orchestrator/ladder.rb` writes one row per
   passing rung. (c) **DR-07's and the catalog's stated size is corrected**: the artifact defines
   thirteen `CREATE OR REPLACE VIEW tw_*` predicates, not twelve, and the second edition's catalog
   table follows the artifact. (d) **DR-04's byte form of the two stall thresholds is amended**, in
   item 6 below. DR-01, DR-02, DR-03 and DR-08 are re-measured and stand.
6. **The dated note: `AMEND SR-15` and `AMEND SR-16`, under DR-04, 2026-12-06.** DR-04 records the
   stall-signal thresholds as matching I06 and amending nothing; that posture stands for four of the
   six rows and is amended for two. The two ceiling bands are no longer byte counts: SR-15 (warn) and
   SR-16 (hard) are **fractions of the usable context window**, 0.9 and 1.0, carried by the
   `tool_config` keys `llm_providers.ceiling_warn_tokens` and `llm_providers.ceiling_hard_tokens`,
   guarded on the transition row by `context_window_fraction >= 1.0`, and measured as
   `sessions.context_tokens_peak` over `llm_providers.context_window − max_tokens`
   (`phase_runner.rb#context_window_fraction`). The landing is migration
   `20261128143000_ceiling_tokens_gigatoken`, which removed the byte-band config keys, and the live
   `tw_size_ceiling` view in `config/db/structure.sql` compares the token peak to the provider-derived
   window at the 0.9 warn line. This record notes the amendment because it is the reachable path:
   I06's frozen design record still states the retired byte defaults in
   `design/I06-quest-process/artifacts/stop-rules.tsv`, and `artifacts/check-coverage.sh` step 4
   compares this component's pair set against that file. The note is honoured by the widened gate
   (item 7) and stated in the second edition's §4.3. **SR-08, SR-17, SR-18 and SR-19 keep DR-04's
   no-amendment posture**: their values are unchanged and still match I06's record.
7. **The coverage gate is widened, under R-12, and non-vacuously.** `artifacts/check-coverage.sh` step
   2 demanded a Status field from every record and cannot read the stub shape R-2 rules. Two
   hunks make it read both: a record whose header line ends in ` → v2 §…` is a stub and must be
   exactly the archived header line plus one pointer line in the ruled form, while any other record
   is full and keeps the v1 field law unchanged; and `check_pair` consults an `AMEND SR-nn` note at
   its top, because for the two amended rows the compared values are equal and the note could
   otherwise never fire — the failure would land on the "not stated in BOTH" leg, which an amendment
   note cannot rescue. Both bites still fire on this file: a stub with its pointer line deleted, a
   full record with its Status marker removed, and this note's removal are each vetoed with the
   record or the rule named, and the gate returns to PASS after each restore. The widened file's
   sha256 is pinned in the Specification; every other assertion in it is byte-identical to the
   November gate.
8. **What this record does not do.** No code, no seeds, no migration, no `structure.sql`, no Ruby, no
   test, no script outside the one widened gate, no edit to the BRIEF, no edit to another component's
   design files. The §6.1 gaps — the rework event no code path emits, the conflict ledger's missing
   source floor, the `neighbors` read side's three-class vocabulary — are recorded there and not
   repaired here. I08's derived consumption minimum drops by the fifteen v1 metric and blind-spot
   names its checker derives from section headings this skeleton does not have; the delta is
   measured, declared in §4.3, and the re-point is I08's own instrument, so it belongs to I08's lane.

**Rationale:** The BRIEF's precedence clause makes the machine the last word, and five iterations
landed after November: the quest restructure that made verification a view as well as a phase, the
budget enforcement that turned three `quest.*` lines into a frontier the machine acts on, the token
ruling that replaced the byte ceiling with a window fraction, the cap-telemetry ledger that retired
the overhang's deferral, and the ladder carrier. The first edition no longer described the system it
governs — it stated the wall in bytes while the machine measures tokens, deferred an exposition that
ships at `GET /metrics`, and sized the catalog at twelve predicates against an artifact of thirteen.
Re-baselining rather than patching is the operator's ruling (c): the law is restated as it is, the
reasoning is preserved byte-identically, and every citation another component holds — `I07 DR-04`,
`I07 DR-06`, the `tw_*` predicate names, the section markers — keeps resolving. The two-line stub
exists because three live readers require the records to parse as records: this component's coverage
gate wants them sequential with the house fields, the design census in `test/design/` parses them the
same way, and I08's consumption checker pins four `## DR-nn` headers in this file.

**Alternatives considered:** *Leave the first edition live and add new records only* — rejected: the
document would state a byte ceiling as law while the machine pauses on a window fraction, which is
the exact failure this arc exists to prevent. *Rewrite in place with no archive* — rejected: DR-01…
DR-10 are the only record of why the assurance machinery looks like this, and the `DR-nn` citations
across the corpus must keep resolving. *Restart the numbering at DR-01 under a v2 prefix* — rejected
by R-2 and by the readers: I08 pins `## DR-01 `, `## DR-02 `, `## DR-07 ` and `## DR-08 ` in this
file, so a restart breaks a checker in another component. *Put the amendment note in a third line
under DR-04's stub* — rejected: the stub law allows a stub exactly one pointer line, and the very
widening this record lands is what vetoes a second one; a note that names DR-04 and lives in the
file's full record satisfies both readers. *Keep v1's §5 and §6 headings so that I08's derivation
still finds them* — rejected: it would put two wrong-numbered sections into a six-section corpus and
bend this document to a sibling's grep, when the sibling's instrument is the thing that should move.
