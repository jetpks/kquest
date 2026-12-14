# I08 — app-architecture: DECISIONS (second edition)

The DR numbering CONTINUES. The records DR-01…DR-08 were decided under the first edition and are
archived byte-identical at `design-archive/v1/I08-app-architecture/DECISIONS.md`; below, each is a
two-line stub — the archived `## DR-nn` header line with the section of the second-edition
[DESIGN.md](DESIGN.md) that now states it appended, then one pointer line back to the archive. New
records append to this file from DR-09 on, in the house form (`**Status:**`, `**Decision:**`,
`**Rationale:**`, `**Alternatives considered:**`). A citation `I08 DR-nn` resolves here: the stub
says where the law lives now, and the archive holds the record's reasoning. No archived title
wraps: all eight headers are single physical lines in the archive, so no joined-header note is
needed. The structure is machine-checked by `artifacts/check-coverage.sh` (step 2) and by the design
census in the serial suite.

## DR-01 — Slice boundaries: six domain slices + root app; the Engine is not a slice → v2 §2.1
**Decision:** stated at v2 §2.1. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-02 — Worker process model: one quest worker per ACTIVE quest + one job worker → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-03 — SSE event envelope: the substrate's shape, adopted unchanged → v2 §2.5, §2.6
**Decision:** stated at v2 §2.5, §2.6. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-04 — Redis's exact role: job queues + SSE streams + worker-registry liveness → v2 §2.3, §2.9
**Decision:** stated at v2 §2.3, §2.9. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-05 — Steering console interaction law: pause → interactive session → resume; menus present, never enforce → v2 §2.8
**Decision:** stated at v2 §2.8. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-06 — The `ladder_passes` durable carrier: adopt the I07-named table as a schema patch at arc entry 2 → v2 §2.8, §4.3
**Decision:** stated at v2 §2.8, §4.3. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-07 — Dev/prod parity posture: same seven parts; the substrate's environment switches are the only differences → v2 §2.14, §3.3
**Decision:** stated at v2 §2.14, §3.3. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-08 — Production process supervision: falcon service blocks vs containers vs OS-level units → v2 §2.2, §2.14
**Decision:** stated at v2 §2.2, §2.14. **Rationale:** archived with the record (design-archive/v1/I08-app-architecture/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-09 — The component is re-baselined under BRIEF v2: the second edition, the byte-identical archive, the record index, and the two instruments re-pointed at the live records

**Status:** DECIDED (the re-baseline is the operator's ruling (c), 2026-12-05; this file's shape is
the driver's ruling R-2, 2026-12-05; the two instrument re-points are the driver's ruling R-24,
2026-12-06; the coverage checker's widening and this component's index/README duties are the
driver's ruling R-25, 2026-12-06)

**Decision:** I08 app-architecture is re-baselined under BRIEF v2 (ratified 2026-12-05, §5's
judgment-call bullet amended 2026-12-06 by R-19), and the corpus this component closes is closed
with three instrument-and-index changes.

1. **The second edition.** [DESIGN.md](DESIGN.md) now states the host as the machine runs it: the
   six slices and the root app (§2.1), the process topology (§2.2), Redis's exact role (§2.3), the
   store (§2.4), the SSE transport and the two stream families (§2.5), the ten events (§2.6), the
   nine operator surfaces (§2.7), the steering console with its ten derived menus and the enforcing
   budget posture (§2.8), the worker registry and the launch gate (§2.9), the corpus pipeline
   (§2.10), the assurance wiring (§2.11), the security posture (§2.12), the test topology (§2.13),
   deployment (§2.14) and the implementation arc as it ran (§2.15). §5 retires sixteen
   first-edition claims; §6 carries the open items with their owners named. No byte target of any
   kind governed the text (R-22): what the document states is what the machine warrants.
2. **The archive.** The first edition's two prose files are archived byte-identical at
   `design-archive/v1/I08-app-architecture/` — `DESIGN.md` sha256
   `1477ce9627d561253d48b3069984d19a946ee9b219d3e77f1662e5eb7b096d06` (62,986 bytes) and
   `DECISIONS.md` sha256 `f1fb1fb4a89b8c6b13b399c6dd021b9006206085599d75ad7fb85dade3ae870d`
   (18,565 bytes), copied from the base's committed bytes, never retyped — and the archive index's
   I08 row is filled in the I01 row's form. `artifacts/` does NOT move: the checkers, the fidelity
   harness and CI resolve them under `design/I08-app-architecture/artifacts/`.
3. **The record index.** DR-01…DR-08 are the two-line stubs above, each carrying the archived header
   line byte-identical through the title plus the v2 section that now states it. Nothing else of the
   v1 records is copied here; the reasoning stays in the archive.
4. **The pair derivation moves to the seeds.** `artifacts/check-consumption.sh` derived I06's
   transition `(from_phase, event)` minimum from the byte-pinned November copy
   (`design/I06-quest-process/artifacts/transitions.tsv`, **16** distinct pairs). It now reads
   `config/db/seeds/transitions.tsv` — the law of record (I06 §4.1, R-7/R-13) — which carries
   **25**. The nine the relic lacks are `settle / phase_complete`, `corroborate / phase_complete`,
   `explore / phase_complete`, `explore / budget_exhausted`, `survey / phase_complete`,
   `survey / budget_exhausted`, `remediate / phase_complete`, `descent-drain / phase_complete` and
   `decompose / budget_exhausted`; every one of the relic's sixteen is in the seeds (measured, no
   pair in the other direction). `consumption-map.tsv` gained the rows that carry them, and the
   derivation now fails loudly when the seeds yield fewer than 25 pairs.
5. **The I07 derivation moves to the component's tables.** It derived I07's metric-family and
   blind-spot names from two first-edition section headings (`## 5. Metric definitions`,
   `## 6. Blind-spot metrics`); the second edition's six-section skeleton has no such headings, so
   fifteen names silently left the derived minimum (223 → 208) without a single gate turning red. It
   now reads the tables themselves, selected by each table's own first header cell (`Family`,
   `Blind spot`) — 11 families and 5 blind spots at this base — and **fails loudly** when either
   table yields fewer rows than the machine has, so a renamed header is a broken derivation rather
   than a quieter minimum. With both re-points the derived minimum is **224** over **25** pairs.
6. **The coverage checker reads the stub shape.** `artifacts/check-coverage.sh` required
   `**Status:**` and anchored Decision/Rationale/Alternatives lines from every record, which R-2's
   one-line stub cannot carry; the widened step 2b accepts the ruled two-line stub (the archived
   header with ` → v2 §…`, then exactly one non-blank pointer line) and leaves the full-record law
   intact for every other record — the R-12 precedent, sha256-pinned, with mutation probes.
7. **Why the derivation, and not the map alone.** A minimum that shrinks when a document is
   re-baselined is the defect class this arc removes: the instrument's job is to derive the consumed
   set from the live records, so a prior component's growth turns this gate RED until a host
   consumes it. The re-point was deferred at every earlier lane because the instrument is this
   component's; the closing entry owns it (R-24).
8. **What this record does not do.** No law is changed. The SR-id and config-key derivation still
   reads I06's design record (`artifacts/stop-rules.tsv`), which is the byte-pinned November record
   the map's SR rows cite; its SR-15/SR-16 keys are the retired byte names and the machine's live
   keys are `llm_providers.ceiling_warn_tokens` / `llm_providers.ceiling_hard_tokens` (I04 DR-14).
   The map's SR-15/SR-16 row names the record's two byte keys and nothing else — the derivation
   requires exactly those names — so the machine's token keys appear in no map row; the corpus
   states them instead (I06 §2.7's catalog rows and this document's §5). The surface vocabulary, the
   kind classes and the prior-law immutability group are untouched.

**Rationale:** An instrument that reads a superseded record reports a smaller truth than the corpus
holds, and a derivation that fails silently is worse than one that fails loudly. The two re-points
make the closing corpus's central claim — every inherited artifact has a named consumer — true of
the machine rather than of the November text. The archive and the stub index are R-2's shape, which
three readers demand: this component's `check-coverage.sh`, the design census inside the serial
suite, and the earlier components' `check-consumption.sh` anchors.

**Alternatives considered:** (a) leave the derivation on the relic and declare the delta — rejected:
the corpus would close with its one coverage instrument reading a record its own §5 retires. (b)
Rewrite the minimum as a hand-kept list — rejected: that is the hand-kept-list failure the derived
minimum exists to prevent. (c) Have the checker read the metric names from
`lib/kquest/orchestrator/metrics.rb` — rejected: a design checker reads the design artifacts, and the
Ruby module is the machine's own record, not the corpus's. (d) Repair the map only, leaving the
derivation where it was — rejected: the fifteen names would stay outside the minimum, so the map
could quietly drop them again.

## DR-10 — The event catalog gains `tool.start`; the state events carry the console rail's live counters

**Status:** DECIDED (operator ruling 2026-12-06, inline: *"tool.start would be better —
'completed' gives the illusion of 'successful' … it's better to do it at start"*).

**Decision:** §2.6's catalog grows to eleven names. `tool.start` (`quest_id, session_id,
phase_id, tool, calls`) is published by the tool harness at DISPATCH, before the tool runs, with
the session's CUMULATIVE invocation count; it is not an audit projection — `tool.event` keeps
that role and still lands on completion. The same amendment records two payload deltas the
console work forced on existing events: `phase.state` carries the running phase's `started_at`,
`ended_at`, `model`, `session_id`, `session_started_at`, `turns`, `tool_calls`,
`context_tokens`, `context_window`, `web_calls_used`, `claims` and `evidence` beside the frozen
parity fields, and re-publishes at tool-call cadence (its change-tuple carries the session's
tool count and context peak); `spend.tick` carries `cum`, the cumulative per-leg mirror. No
event carries a delta a client must sum.

**Rationale:** A call is an act of the model, not of the tool. Counting on completion
mis-reports the rail twice: the number sits still for the length of a slow call (a first-touch
`source_read` constructs the source's chunks through the serve door), and "completed" invites
the reading "successful", which the audit's `ok` is for. A session-cumulative count rather than
a delta keeps the client idempotent under the stream's backlog replay (§2.5), and leaving
`tool.event` untouched keeps the audit projection — and its never-raw census — exactly as it
was.

**Alternatives considered:** (a) Count at completion and label it "completed" — rejected: the
label was the operator's objection. (b) A per-event delta plus a client-side sum — rejected:
reconnect replays would double-count, the same bug `spend.tick`'s `cum` closed. (c) A second
catalog or stream family for progress — rejected: one catalog, additive names. (d) Pre-insert
the audit row at dispatch and update it on completion — rejected: the audit row is
completion-time and same-transaction with the tool's writes (E-AUDIT); splitting it would let a
crash leave a phantom call in the census.
