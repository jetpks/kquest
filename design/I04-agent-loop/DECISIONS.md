# I04 — agent-loop: DECISIONS (second edition)

The DR numbering CONTINUES. The records DR-01…DR-14 were decided under the first edition and are
archived byte-identical at
[design-archive/v1/I04-agent-loop/DECISIONS.md](../../design-archive/v1/I04-agent-loop/DECISIONS.md);
below, each is a two-line stub — the archived header, then a pointer to the section of the
second-edition [DESIGN.md](DESIGN.md) that now states it. New records append to this file from
DR-15 on, in the house form (`**Status:**`, `**Decision:**`, `**Rationale:**`,
`**Alternatives considered:**`). The structure is machine-checked by `artifacts/check-coverage.sh`,
widened on 2026-12-06 (R-12, the I06 precedent) to read this stub shape because the shape is the
ruling and the document adapts to its readers. A citation `I04 DR-nn` resolves here: the stub says
where the law lives now, and the archive holds the record's reasoning.

## DR-01 — Provider seam: gateway OpenAI-wire first, dialects as data, no vendor SDKs → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-02 — Retry policy layering: the gem's immediate retry below, the loop's jittered classes above; wedge guards are deadlines → v2 §2.6
**Decision:** stated at v2 §2.6. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-03 — Spend recording at the call site (R-046): a telemetry-sink recorder with structural completeness → v2 §2.12
**Decision:** stated at v2 §2.12. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-04 — Pause mechanics: pause-reconfigure-resume; steer-while-running REJECTED (D5) → v2 §2.7, §5
**Decision:** stated at v2 §2.7, §5. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-05 — One-writer enforcement point: the launch gate + reaper + write-guard → v2 §2.7
**Decision:** stated at v2 §2.7. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-06 — Transcript-ceiling policy: a RUNTIME operator decision — the loop refuses, reports, and presents options (size-correlated empty completions) → v2 §2.9
**Decision:** stated at v2 §2.9. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-07 — Seed default: random per request, fill-if-absent, explicit wins (L14) — plus the gem patch proposal → v2 §2.10
**Decision:** stated at v2 §2.10. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-08 — Subagent tool-surface restriction: the read-only survey profile, no recursion → v2 §2.11
**Decision:** stated at v2 §2.11. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-09 — Context budget: all lines advisory by default, per-line toggleable to hard, values adjustable (the 78% lesson) → v2 §2.8, §5
**Decision:** stated at v2 §2.8, §5. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-10 — Subagent spawn discipline + band-survey codified → v2 §2.11
**Decision:** stated at v2 §2.11. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-11 — Prompt-echo prohibition: live config reads, audit-column identity → v2 §2.14
**Decision:** stated at v2 §2.14. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-12 — Prior-law amendment proposal: usage_events cache/reasoning/seed columns → v2 §2.12, §5
**Decision:** stated at v2 §2.12, §5. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-13 — Streaming protocol consumption: adopt the gem's dispatch wholesale; hooks for audit; never re-implement → v2 §2.1, §2.3, §2.4
**Decision:** stated at v2 §2.1, §2.3, §2.4. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-14 — The context window is the bound: the turn cap is a 128 backstop for every phase kind, and the hard wall on a work phase ends the session and the boundary routes (end-and-route); finishers keep pause-and-present — I31 `turn-cap-and-wall`, operator rulings 2026-12-05 → v2 §2.9
**Decision:** stated at v2 §2.9. **Rationale:** archived with the record (design-archive/v1/I04-agent-loop/DECISIONS.md). **Alternatives considered:** archived with the record.
## DR-15 — The component is re-baselined under BRIEF v2: the second edition, the byte-identical archive, the record index, the catalog's twenty-seventh row, and the amendment of DR-09

**Status:** DECIDED (the re-baseline is the operator's ruling (c), 2026-12-05; this file's shape is
the driver's ruling R-2, 2026-12-05; the budget amendment is BRIEF §6 L14 as amended by R-13, landed
by ENTRY 4b `budget-enforcement`)

**Decision:** I04 agent-loop is re-baselined under BRIEF v2 (ratified 2026-12-05, §5's judgment-call
bullet amended 2026-12-06 by R-19).

1. **The second edition.** [DESIGN.md](DESIGN.md) now states the loop as the machine runs it — the ten
   components and the three seams, the turn cycle and its classifier, the provider boundary and the
   boot-loud dialect resolution, the gem's batch dispatch adopted wholesale, the harness contract and
   its four frozen refusal texts, the transcript and the never-raw seam, the retry classes and their
   layers, the session lifecycle, the budget lines as enforcing, the two walls, the seed policy, the
   subagent profile, spend at the call site, the inference-busy hold, the prompt-echo prohibition —
   the fourteen earlier records folded in, every section naming its sources. Where v1 and the BRIEF
   disagree the BRIEF wins and the v1 clause is recorded under "Retired / superseded"; where prose and
   machine disagree the machine wins, and every machine claim was checked against
   `lib/kquest/engine/`, `lib/kquest/orchestrator/`, `config/db/seeds.rb`,
   `config/db/seeds/transitions.tsv` and `config/db/structure.sql` at the base.
2. **The archive.** The first edition is archived byte-identical at
   `design-archive/v1/I04-agent-loop/`: `DESIGN.md` sha256
   `4dff7313b8f03aa084c3b0fe9eed45f4b2ce0638bc05233b943095a3d0d86d78` (47,059 bytes) and `DECISIONS.md`
   sha256 `94e29c2c3c70c92ec11cc3d9d9154361fba4f8d15fc59837be690b6fc4ce37c7` (40,242 bytes) — copied from
   the base commit with `git show`, never retyped, preserved and not required reading. The
   `artifacts/` stay live: the two gates, the design census and I08's map all resolve them there.
3. **The index.** Every v1 decision record is indexed above, in order DR-01…DR-14: a two-line stub —
   the archived header with the v2 section that now states it appended, then one pointer line back to
   the archive. Each stub's section names that record in its own sources line and every one of
   DR-01…DR-14 appears in at least one of them: the cross-check is two-way, and it is the anti-loss
   device — a re-baseline that quietly dropped a record fails its own gate.
4. **The numbering continues.** Records append to THIS file from DR-15 on, in the house form — never a
   restart: the `DR-nn` citations under `config/`, `lib/`, `test/`, `script/`, `app/` and `slices/` at
   the base keep resolving. DR-09's title is carried verbatim although the posture it names is
   superseded: `artifacts/check-coverage.sh` step 2b requires a record header matching that title's own
   token, and a title is data a re-baseline copies, not prose it rewrites.
5. **DR-09 is amended here, in this component's own record, and the landing is named.** The three
   `quest.*` budget lines — `quest.web_call_budget`, `quest.token_budget`, `quest.spend_budget_usd` —
   are **hard for every quest and every mode**, and the per-quest `process_config["modes"]` toggle is
   the only path back to a non-enforcing line; an advisory crossing signals and never routes. `0 = OFF`
   at both readers of the value. A crossing in the build pauses through its own transition row at
   ordinal 50, above every wildcard, so the build never routes to synthesis. The loop's per-turn token
   pause runs before any phase boundary runs — FM-17's accepted gap (R-16), stated as law in §6.1. An
   embed job names one quest and the per-source idem key carries none, so the second quest
   under-counts its own embeddings until split attribution is built — R-15 (a), accepted, post-arc. The
   landing was ENTRY 4b `budget-enforcement` (I38, merged at this lane's base), and each fact was
   re-measured against `phase_runner.rb#rule_mode`, `context_budgeter.rb#budget_exhausted?`,
   `GuardValues#config_value`, `config/db/seeds/transitions.tsv` and `loop_driver.rb#boundary_checks!`
   before §6.1 was written. The per-line shape DR-09 established — `{scope, value, mode}`, adjustable,
   hard lines enforcing at turn boundaries — stands for every other line; what is superseded is the
   non-enforcing default of the three budget lines, not the shape.
6. **The catalog's twenty-seventh row (FM-27), written from the landed code.** `artifacts/
   failure-modes.tsv` gains the kept-tool-call teaching: the engine reports `kept_tool_calls` on the
   final message, the loop appends a corrective user message naming the leaked tools and the legal
   surface, lands an audit row (`ok: false`, `error_class UnofferedToolCall`), a transcript `teaching`
   line and one `assurance_alert`, and the turn continues — bounded by `engine.tool_leak_teach_cap`
   (3), past which it escalates through the same machinery as FM-01. The class is `retryable` (the
   FM-01/FM-12 shape), the destination `LoopDriver,ToolHarness`. The effect on I08's derived
   consumption minimum is exactly one required pair (222 → 223), discharged by one new I04-owned map
   row. Modes the engine can signal that the catalog does *not* carry — the capacity hold, the
   never-raw backstop, the constraint teaching, the terminal-remediation gate — are named in the second
   edition and left uncatalogued; this record adds nothing beyond FM-27.
7. **FM-16's evidence cell is re-pointed, and one stale sentence is recorded rather than repaired.** The
   cell moves from `design/I01-core-model/DECISIONS.md` to
   `design/I01-core-model/DESIGN.md §launch path and reaper`, where the one-writer law's home now
   states it (I01's second-edition §2.9). I01's DR-33 item 6 kept the older marker in that file on
   purpose "so the citation resolves"; after this re-point that rationale is spent and the marker is an
   orphan in a file this lane may not touch. Recorded for the driver, not repaired.
8. **The coverage gate is widened, under R-12, and non-vacuously.** `artifacts/check-coverage.sh` step 2
   demanded a Status field from every record and could not read a stub. Two hunks and one message
   make it read both shapes — a stub is accepted only when it is exactly one non-blank line, under a
   header carrying ` → v2 §`, with the ruled pointer line — and both bites still fire: a stub whose
   pointer line is deleted and a full record whose Status is removed are vetoed, with the record named.
   The widened file's sha256 is pinned in the Specification; it is the smallest diff that keeps every
   other assertion byte-identical.
9. **What this record does not do.** No code, no seeds, no migration, no `structure.sql`, no Ruby, no
   test, no script, no `check-failure-modes.sh`, no edit to the BRIEF. The deliverable is a docs delta
   on nine paths — the two archive files, the second edition, this index, the catalog, the coverage
   gate, and three index rows: this component's row in `design/README.md`, its row in
   `design-archive/v1/README.md`, and the one I04-owned row in I08's `consumption-map.tsv` carrying
   FM-27.

**Rationale:** The BRIEF's precedence clause makes the machine the last word, and the machine had moved
a long way from the November design: five iterations landed after it (the mid-turn inference hold, the
context-wall ruling, the seed path's re-baseline, the never-raw backstop, and the budget enforcement
this record amends), so the first edition no longer described the system it governs. Re-baselining —
rather than patching — is the operator's ruling (c): the law is restated as it is, the reasoning is
preserved byte-identically, and every citation other components hold (`I04 DR-04`, the FM ids, the
section markers) keeps resolving. The two-line stub exists because three live readers require the
records to parse as records: the coverage gate wants them sequential with the house fields, the design
census wants the same, and I08's checker pins four `## DR-nn` headers here.

**Alternatives considered:** *Leave the first edition live and add new records only* — rejected: the
document would state a non-enforcing budget default as law while the machine pauses on it, which is the
failure this arc exists to prevent. *Rewrite in place with no archive* — rejected: DR-01…DR-14 are the
only record of why the loop looks like this, and 607 `DR-nn` citations across the tree must keep
resolving. *Restart the numbering at DR-01 under a v2 prefix* — rejected by R-2 and by the readers:
I08 pins `## DR-04 `, `## DR-05 `, `## DR-06 `, `## DR-07 ` in this file, so a restart breaks a checker
in another component. *Carry the full records forward* — rejected: the pair would exceed the first
edition, and a second edition longer than what it replaces argues against its own purpose. *Shape the
file to the old gate* — rejected: it would demand a Status line from every stub, which is the shape R-2
forbids; the gate is this component's own instrument and widening it is the honest repair (R-12).
