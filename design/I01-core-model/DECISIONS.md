# I01 — core-model: DECISIONS (second edition)

The DR numbering CONTINUES. The records DR-01…DR-32 were decided under the first edition and
are archived byte-identical at
[design-archive/v1/I01-core-model/DECISIONS.md](../../design-archive/v1/I01-core-model/DECISIONS.md);
below, each is a two-line stub — the archived header, then a pointer to the section of the
second-edition [DESIGN.md](DESIGN.md) that now states it. New records append to this file from
DR-33 on, in the house form (`**Status:**`, `**Decision:**`, `**Rationale:**`,
`**Alternatives considered:**`). The structure is machine-checked by
`artifacts/check-coverage.sh`. A citation `I01 DR-nn` resolves here: the stub says where the law
lives now, and the archive holds the record's reasoning.

## DR-01 — Tenancy: explicit user_id on every domain row, coherence by composite FK → v2 §2.10, §3.2
**Decision:** stated at v2 §2.10, §3.2. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-02 — Source URN: preimage construction and truncation pinned → v2 §2.10
**Decision:** stated at v2 §2.10. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-03 — URL canonicalization rules for canonical_url → v2 §2.10
**Decision:** stated at v2 §2.10. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-04 — Blob keys: stored columns, GENERATED from the content hash → v2 §2.1, §2.10
**Decision:** stated at v2 §2.1, §2.10. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-05 — canonical_text: PoC normalization as a GENERATED column → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-06 — Claim URN: quest-salted content hash → v2 §2.2, §2.10
**Decision:** stated at v2 §2.2, §2.10. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-07 — Citable-only anchoring via the anchorable discriminator FK → v2 §2.3, §5
**Decision:** stated at v2 §2.3, §5. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-08 — Pinned snapshot_char_count makes offset bounds write-time law → v2 §2.1, §2.3
**Decision:** stated at v2 §2.1, §2.3. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-09 — Cross-table laws stay out of the DDL: tool-time + phase-gate → v2 §3.3
**Decision:** stated at v2 §3.3. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-10 — Frontier persistence: one table + retained history; mass snapshotted on phases → v2 §2.5, §5
**Decision:** stated at v2 §2.5, §5. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-11 — Frontier ordering: the PoC order, owned by a view, matched by an index → v2 §2.5
**Decision:** stated at v2 §2.5. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-12 — One OPEN frontier entry per claim (schema); one ACTIVE WRITER per quest (deferred to ENTRY 4) → v2 §2.5, §2.9
**Decision:** stated at v2 §2.5, §2.9. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-13 — Sessions always belong to a phase attempt (phase_id NOT NULL) → v2 §2.9
**Decision:** stated at v2 §2.9. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-14 — Usage ledger granularity: one row per API call → v2 §2.9
**Decision:** stated at v2 §2.9. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-15 — UUID primary keys + per-quest claim ordinal (quest_seq) → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-16 — Edges as two typed tables with position ordering → v2 §2.3
**Decision:** stated at v2 §2.3. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-17 — Conflicts: junction table for sources; ≥2 floor at tool-time → v2 §2.10, §3.3
**Decision:** stated at v2 §2.10, §3.3. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-18 — quest_sources: quest corpus membership is an explicit junction → v2 §2.1
**Decision:** stated at v2 §2.1. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-19 — Enumerations as text + CHECK IN (…) → v2 §2.6, §3.2
**Decision:** stated at v2 §2.6, §3.2. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-20 — Metabolism constants as config defaults, carried by quests.process_config → v2 §2.8, §5
**Decision:** stated at v2 §2.8, §5. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-21 — Source timestamps: fetched_at is fetch completion; published_at is page-claimed → v2 §2.1
**Decision:** stated at v2 §2.1. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-22 — usage_events provider-token detail columns (AMENDMENT, ruled by operator 2026-11-22) → v2 §2.9
**Decision:** stated at v2 §2.9. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-23 — ck_phases_kind catches up with the migrations: descent-drain (AMENDMENT — the I12 omission repaired, stage 2 I-0) → v2 §2.6
**Decision:** stated at v2 §2.6. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-24 — The first work kind `settle` and the quest-level question `quests.mode` (quest restructure stage 2, I19 `settle`) → v2 §2.6, §2.8
**Decision:** stated at v2 §2.6, §2.8. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-25 — The depth question's substrate: the typed independence field, the derivation-kind enum, the non-support edge relations, and the work kind `corroborate` (quest restructure stage 2, I20 `corroborate`) → v2 §2.3, §2.6, §2.7
**Decision:** stated at v2 §2.3, §2.6, §2.7. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-26 — The budget-terminated kinds `explore` and `survey`, the three-valued filed note, and the transition-table reorder law (quest restructure stage 2, I21 `explore-survey`) → v2 §2.5, §2.6
**Decision:** stated at v2 §2.5, §2.6. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-27 — `quests.token_budget` widened to bigint; the budget ceilings are the columns' own types (operator ruling 2026-12-03, post stage-2 shakedown) → v2 §2.8
**Decision:** stated at v2 §2.8. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-28 — The skeleton is seeded when the briefing records its questions → v2 §2.4
**Decision:** stated at v2 §2.4. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-29 — The decompose gate counts every staged source, and the report-mode build loops before the hand-off (the second fresh quest's premature synthesis, operator ruling 2026-12-04) → v2 §2.1, §2.4
**Decision:** stated at v2 §2.1, §2.4. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-30 — Ruling B amended (B′): the builder records two production-time facts — `claims.built_for_chapter_id` (β) and `chapter_builds` (γ); the design DDL gains the stage-1 chapter objects (operator ruling 2026-12-04) → v2 §2.4
**Decision:** stated at v2 §2.4. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-31 — The coverage-gated hand-off: the build loops until every question has been worked (`v_unbuilt_chapters`, the skeleton's own predicate, OR over the four signals) — DR-29's proxy superseded, the row kept (operator rulings (2) and (3), 2026-12-04) → v2 §2.4, §2.6
**Decision:** stated at v2 §2.4, §2.6. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-32 — The `remediate` phase kind: the three-zeros refusal routes to a bounded remediate round and returns to a NEW round of the refused kind (the stop-loud becomes the cap's fallback) — I30 `remediate`, operator rulings 2026-12-05 → v2 §2.6, §3.1
**Decision:** stated at v2 §2.6, §3.1. **Rationale:** archived with the record (design-archive/v1/I01-core-model/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-33 — The core model re-baselined under BRIEF v2: a second-edition DESIGN.md, the byte-identical archive and the stub index

**Status:** DECIDED (the re-baseline is the operator's ruling (c), 2026-12-05; this file's
shape is the driver's ruling R-2, 2026-12-05, recorded at
`notes/escalation-20261205T2023Z-design-v2-core-model-live-decisions-shape.md` in the space
root)

**Decision:** I01 core-model is re-baselined under BRIEF v2 (ratified 2026-12-05).

1. **The second edition.** [DESIGN.md](DESIGN.md) now states the design as it stands — the
   machine's columns, enumerations and derived sets (byte-denominated evidence and chunks,
   every staged source citable, four evidence relations, five closure types, the typed
   independence field, the skeleton and its coverage predicate, eleven phase kinds with three
   named retired) — with the thirty-two earlier records folded in and every section naming
   its sources. Where v1 and the BRIEF disagree, the BRIEF wins and the v1 clause is recorded
   under "Retired / superseded"; where prose and machine disagree, the machine wins.
2. **The archive.** The first edition is archived byte-identical at
   `design-archive/v1/I01-core-model/`: `DESIGN.md` sha256
   `8d3308d67319331795fd71cdd6efa19f49bc9cbf05fe533f93c33194976ca6ca` (44,542 bytes) and
   `DECISIONS.md` sha256
   `360a9fe0ed62708eb8e3b211652ff60c7112272d3e8a5452acadaf7e4abd37da` (101,778 bytes) —
   preserved, never required reading. The artifacts stay live under
   `design/I01-core-model/artifacts/`.
3. **The index.** Every v1 decision record is indexed above, in order DR-01…DR-32: a two-line
   stub per record — the archived header with the v2 section that now states it appended,
   then one pointer line back to the archive. Each stub's section names that record in its
   own sources line (the cross-check is two-way).
4. **The numbering continues.** Records append to THIS file from DR-33 on, in the house form —
   never a restart: the 607 `DR-nn` citations under `config/`, `lib/`, `test/`, `script/`,
   `app/` and `slices/` at the base keep resolving.
5. **The stub shape's authority** is the driver's ruling R-2 (2026-12-05),
   `notes/escalation-20261205T2023Z-design-v2-core-model-live-decisions-shape.md`: the plan's
   first shape for this file (a one-line index with DR-33 as its first record) failed three
   existing readers — `artifacts/check-coverage.sh` and the design census's
   `coverage_census_test.rb` want the records sequential from DR-01, and I08's
   `check-consumption.sh` pins the `## DR-12 ` header — and the readers' law stands: the
   document adapts.
6. **One deliberate anchor carry, stated as such.** I04's failure-mode catalog (FM-16,
   `design/I04-agent-loop/artifacts/failure-modes.tsv`) cited this file by the section marker
   `launch path + reaper`. Since I39 the row's evidence cell points at
   `design/I01-core-model/DESIGN.md §launch path and reaper` — §2.9 of the second edition — and
   the design census's `failure_modes_census_test.rb` asserts that anchor in the file the cell
   names, so nothing resolves through this file. The phrase stays here, in this record only, as
   the record's own words: it names the enforcement home of one active writer per quest — the
   orchestrator's launch path + reaper — which DR-12's stub points at (v2 §2.5, §2.9) and whose
   law is I04's to state ([I04 DR-05](../I04-agent-loop/DECISIONS.md)). No other v1 record body
   is carried anywhere in this file.

**Rationale:** The operator's ruling (c) of 2026-12-05: re-baseline is the preference — the
result should be an entirely new and coherent set of design documents, with the priors kept
as an archive and not required reading for future agents. A stub per archived record
satisfies all three readers without touching a checker or a test, and it keeps what the
citations in code, seeds and tests need — the record's number, its title and a path to its
reasoning — while the second-edition `DESIGN.md` carries the law.

**Alternatives considered:** (a) a one-line index per record with DR-33 as the first record —
the plan's first shape: fails the three readers, since the numbering would start at 33.
(b) amending the readers to accept a numbering that starts at the re-baseline record —
rejected: a checker-law change under a documentation re-baseline, against the entry's
constraints. (c) restarting the numbering at DR-01 in a fresh file — rejected: it breaks
every existing `DR-nn` citation. (d) copying the v1 records' bodies into the live file —
rejected: the v1 text is not required reading, and the re-baseline exists to replace it.

## DR-34 — The drained map is a build order, not a terminus: `survey-build` and `explore-build`, and the phase cap pauses for the two map-building kinds (the operator's ruling 2026-12-06; the live latch on quest `5730d954`) → v2 §2.6

**Status:** DECIDED (the operator's ruling of 2026-12-06, in session, verbatim: "the library
concept means we keep digging until i say stop. if we run out of things to dig, we build the
queue. that's the raison d'etre of library mode."; the plan
`notes/plan-20261206T0721Z-library-keeps-digging.md` §2 R-A…R-E, binding on the lane; ENTRY
`library-builds-the-queue`)

**Decision:** the two map-building phase kinds (`survey`, `explore`) gain a BUILD exit and
their own phase-cap row, and the two task texts state the law:

1. **The drained map is a build order, not a terminus.** When `v_survey_queue = 0` (or
   `v_explore_queue = 0`) and the budget stands, the boundary mints **another round of the
   SAME kind** — `survey phase_complete v_survey_queue = 0 → survey` (`survey-build`), the
   breadth twin `explore / v_explore_queue = 0 → explore` (`explore-build`). The empty queue is
   the round's work instruction: widen the map. The budget stays the only terminus
   (`budget-done`, unchanged); the operator's stop is a pause.
2. **The kind builds its own queue, never a second `decompose` round.** BRIEF §4.2 gives
   breadth and library one `decompose` round; re-entering the build would amend the BRIEF,
   which is the operator's. The kind already holds the full tool surface and already mints
   claims, so its task text carries the mining duty.
3. **Breadth gets the same law.** BRIEF §6 L6 names breadth and library in one sentence, and
   the latch, the retracted prompt clause and the pinned pause test are the same defect:
   `explore` mirrors the library cycle exactly.
4. **The phase cap pauses for the two map-building kinds, and no catalog cell moves.**
   `survey`/`explore` each carry a specific `phase_cap → paused` row (`pause-and-present`)
   above the `any-work-phase` wildcard, so a quest that reaches `quest.max_phases` keeps
   digging until the operator says stop — the cap is a horizon, raisable only on resume. The
   `stop_rules.action` cell stays byte-identical: the column is the rule's DEFAULT route (a
   closed four-token vocabulary, `ck_stop_rules_action`), a specific transition row IS the law
   for the kind it names, and the table wins; I06 §2.7 states the pair and the column's
   convention for every reader.
5. **The two task texts are amended as logged instrument changes.** `phase_task_text.survey`
   and `phase_task_text.explore` lose the "it does not build the queue / never generate
   questions" clause and the "queue empty → the phase ends and the quest pauses" clause, and
   gain the build-the-queue law (read the staged sources the chapters have not used, search
   the field for what they still lack, pose the questions the reading raises on the claim each
   bears on, then work the queue you built), the budget as the declared terminus and the cap's
   pause. Every other clause keeps its bytes; the shared `phase_task_text.system-preamble` is
   **byte-identical** (it already teaches the hinge-posing law). Each provenance cell carries
   the amendment note naming the live observation.
6. **Nothing else moves.** No new config key, stop rule, tool, budget line, mode or kind; no
   `lib/` change (the rows are DATA and the runner encodes no transition); one CHECK widening
   (`ck_phase_transitions_phase_kind_exit` admits the two labels) and no other DDL; four new
   rows in `config/db/seeds/transitions.tsv` (62 rows, 54 specific then 8 wildcards); BRIEF
   v2 read-only; the two v1 record files byte-pinned.

**Rationale:** the live observation is the warrant. Quest `5730d954-f6b7-4457-83a3-2f4a621e8496`
(`mode = library`, 2026-12-05) briefed ten chapters, staged 47 sources (52 by the end),
decomposed one round (15 claims, 60 evidence spans, 7 open entries) and surveyed twice: round 1
closed 5 entries and posed 1, round 2 closed the last 2. At `v_survey_queue = 0` the boundary
matched no row and the loud fallback paused the quest; every resume re-fired the identical
boundary two seconds later — a latch. Seven chapters sat at zero claims, most staged sources
were unmined, the budgets were untouched, and the session had flagged a chapter-owed question
in prose because the task text forbade posing it. The machine implemented the BRIEF's terminus
row and not its prohibition: L6 forbids the frontier's shape from ending a quest, and the shape
was the only reachable terminus. The drained queue is now the work instruction — library mode
keeps digging, the budget is its honest end, and the cap is the operator's horizon.

**Alternatives considered:** (a) route the drained map back into `decompose` — rejected: BRIEF
§4.2 gives breadth and library exactly one agenda round (R-B; amending it is the operator's).
(b) a self-invented stop rule for a round that widens nothing — rejected: R-F (no new rule) and
BRIEF L6 (never by the frontier's shape); the nets are the three budgets, SR-01 now pausing for
these kinds, the 128-turn cap and the slow-stall rules. (c) leave breadth alone and fix only
library — not taken: BRIEF L6 names both modes in one sentence and the breadth latch is the
same defect (R-C). (d) a new phase kind for the build — rejected: R-F and R-B; the row is DATA
and the kind already holds the surface.
