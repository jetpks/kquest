# I06 — quest-process: DECISIONS (second edition)

Fifteen records were archived on 2026-12-05, byte-identical, at
`design-archive/v1/I06-quest-process/DECISIONS.md`. The numbering continues: each record below
is a two-line stub — the archived header, the v2 section that now states it, one pointer line
back to the archive — and new records append from DR-16 on, in the house form. The structure
is machine-checked by `artifacts/check-coverage.sh`.

## DR-01 — Exit discipline defaults per phase kind → v2 §2.3, §3.2
**Decision:** stated at v2 §2.3, §3.2. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-02 — Plateau window + mass floor defaults → v2 §2.7, §5
**Decision:** stated at v2 §2.7, §5. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-03 — MAX_PHASES + decompose-counts-toward-cap → v2 §2.5, §2.7
**Decision:** stated at v2 §2.5, §2.7. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-04 — Briefing autonomy threshold → v2 §2.1
**Decision:** stated at v2 §2.1. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-05 — Re-synthesis model defaults → v2 §2.12, §5
**Decision:** stated at v2 §2.12, §5. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-06 — Phase-cap vs never-reportless interplay → v2 §2.5, §2.6
**Decision:** stated at v2 §2.5, §2.6. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-07 — Mass-decay cut calibration → v2 §2.7, §5
**Decision:** stated at v2 §2.7, §5. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-08 — Frontier-build rounds cap default → v2 §2.7, §5
**Decision:** stated at v2 §2.7, §5. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-09 — Token and spend cap defaults → v2 §2.5, §2.7
**Decision:** stated at v2 §2.5, §2.7. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-10 — Budget-line modes consumed exactly → v2 §2.5, §2.13
**Decision:** stated at v2 §2.5, §2.13. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-11 — The loud-stop shape (stop-loud + pause-and-present) → v2 §2.6, §2.9
**Decision:** stated at v2 §2.6, §2.9. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-12 — Quest-local law overlay mechanics → v2 §2.11, §3.2
**Decision:** stated at v2 §2.11, §3.2. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-13 — Prompt-assembly discipline → v2 §2.10, §2.11
**Decision:** stated at v2 §2.10, §2.11. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-14 — Prior-law amendment proposals: none → v2 §2.6, §4.2
**Decision:** stated at v2 §2.6, §4.2. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-15 — The citation-coverage boundary guard reads the binding pass's index (every staged source, any role) → v2 §2.4, §3.3
**Decision:** stated at v2 §2.4, §3.3. **Rationale:** archived with the record (design-archive/v1/I06-quest-process/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-16 — The component is re-baselined under BRIEF v2; the transition law has no design twin

**Status:** DECIDED
**Decision:** I06 quest-process is re-baselined under BRIEF v2 (ratified 2026-12-05). The
first edition's `DESIGN.md` and its fifteen decision records are archived byte-identical at
`design-archive/v1/I06-quest-process/` (not required reading); each archived record is a two-line
stub above, naming the v2 section that now states it; decision records append to this file from
DR-16 on. **The transition law's machine-readable record is not a twin.** The law of record is the
machine's own files — `config/db/seeds/transitions.tsv` (57 rows, eleven kinds) and
`config/db/seeds/stop-rules.tsv` (19 rules) — loaded by `config/db/seeds.rb` and read by
`PhaseRunner` at every boundary. The two files under `artifacts/` (`transitions.tsv`, 27 rows;
`stop-rules.tsv`) are I06's v1 record of the November tables: not law, not required reading,
retained because three readers resolve them by path (`test/design/transitions_census_test.rb`,
I07 `artifacts/check-coverage.sh` §4, I08 `artifacts/check-consumption.sh` step 4). They never
move: `artifacts/check-transitions.sh` pins their sha256
(`487822faf053496fdea1251379cfdaec00f68a41d5557e953bdff78360e150a7` and
`34c860b0c59b87af3cac5829c97032a21c2a3c5b9872d97ae40a1d27c3186ef7`) and checks the record for its
bytes only — its content is not re-validated, because it is not the subject. The checker's subject
is the seeds: the phase-kind vocabulary read from `ck_phases_kind`, the first-match reorder law
(every `any-*` row below every specific row), reachability with the runner's own wildcard
expansions, every guard identifier resolved in the machine, and the law as it runs.
**Rationale:** The plan's acceptance direction asked for `artifacts/*.tsv` to become a byte-identical
mirror of the seeds. Measured at the base, a mirror cannot land inside a docs lane: the serial
suite's design census asserts the v1 record's wildcards-first order on the design copy
(`test/design/transitions_census_test.rb`, I29 item G — "the design copy never moves"),
`config/db/seeds.rb`'s header states the record-not-twin doctrine, and I07's threshold-parity
checker reads the record's defaults. The driver ruled the twin's shape in-seat on 2026-12-05
(R-7), conservatively: the checker's subject moves to the law, the record is named honestly in
v2 §4.1 and byte-pinned, and the mirror stays open for the operator in v2 §6. The four calibrations
the PoC never measured stay as ruled on 2026-11-22 — `quest.frontier_floor_mass` (DR-02),
`descent.mass_decay_cut_fraction` (DR-07), `quest.token_budget` and `quest.spend_budget_usd`
(DR-09) — carried by the seeds' catalog; the frontier floor and the mass-decay cut are read only by the
retired kinds' legacy rows until the Retire entry, and the two budget caps are the quest's columns.
**Alternatives considered:** (a) the byte-identical mirror, with the design census's design-copy
order case re-pointed, I07's pairs amended and the I08 map's I06 rows rewritten — REJECTED for this
lane: it changes a Ruby test outside the ENTRY's declared exception and reverses a CI-enforced
reading (the same class R-2 rejected); it remains the operator's one-line call (v2 §6).
(b) dropping the record and pointing the readers at the seeds — REJECTED: the census errors on the
missing file and I07's and I08's checkers are outside the touch set. (c) re-validating the record's
content in the checker as well as its bytes — REJECTED: a checker that validates a file it declares
not to be law says two things at once; the census test already reads the record's structure
against this checker's vocabulary lines.
