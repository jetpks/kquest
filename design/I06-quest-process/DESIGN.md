# I06 — quest-process: DESIGN
> Second edition — re-baselined 2026-12-05 from the November ratification (2026-11-22/23) and its
> 15 decision records under BRIEF v2. The first edition is archived byte-identical at
> `design-archive/v1/I06-quest-process/` and is not required reading. Every section names its
> sources. Where this document and the machine disagree, the machine wins.

This is the quest process as it now stands: the phase kinds a quest moves through, the boundary that decides the next move, the transition table and the stop-rule catalog the boundary reads, the codebook the prompts are assembled from, and the configuration the operator steers with. It is written against the machine — `config/db/seeds/transitions.tsv` and `config/db/seeds/stop-rules.tsv` (the law of record, loaded by `config/db/seeds.rb`), `lib/kquest/orchestrator/phase_runner.rb` and `phase_contract.rb` (the reader), `config/db/structure.sql` (`ck_phases_kind`) — not against the November tables under `artifacts/`, which are a byte-pinned record (§4.1). Each section ends with its sources: the v1 sections it replaces, the decision records folded in and the BRIEF clauses it derives from. `DR-nn` resolves from the live `DECISIONS.md`, where each record is a two-line stub naming the section that now states it; the full records are in the [archive](../../design-archive/v1/I06-quest-process/). [§5](#5-retired--superseded) lists what was retired or superseded; [§6](#6-open) what is still open.

## 1. What this component is for

I06 owns the quest PROCESS: how a quest moves from its briefing to a complete, bound report (BRIEF §4) — the phase kinds it steps through and the entry state it steps from (§2.2), the boundary that is checked exactly once per phase and in a fixed order (§2.4), the transition table that decides the next move as first-match data (§2.3), the stop rules that end or pause a quest (§2.5, §2.7), the codebook rows every phase prompt is assembled from (§2.10, §2.11), and the per-quest configuration that steers all of it through pause (§2.12, §2.13). Its machine-readable law is two seed files and the reader that evaluates them; its prose law is this document.

It does not own what it consumes. I01 owns the model the guards read — claims, evidence, chapters, the map, the phase row and the `v_*` views and queues ([I01 §2.6](../I01-core-model/DESIGN.md#26-the-mode-and-the-phase-kinds), [I01 §2.8](../I01-core-model/DESIGN.md#28-the-quest--state-budgets-configuration)). I02 owns the lifecycle the routes land in (`quest_lifecycle_events`, the re-open door), report versions and citation binding. I03 owns retrieval and embedding. I04 owns the agent loop, the session, the context wall's mechanics and the retry policy. I05 owns the tool surface and its frozen refusals. I07 owns the verification machinery the finisher runs and the tripwires that watch the process. I08 owns the worker topology, the event stream and the console. The process consumes each exactly as ratified; the archived record DR-14 proposed no amendment to any of them, and this edition proposes none.

**Sources:** v1 DESIGN §1, §14, §15; DR-14; BRIEF §4, §11.

## 2. The design

The process as it runs, section by section: the path (§2.1), the kinds (§2.2), the transition table (§2.3), the boundary (§2.4), what ends a quest and how nothing ends reportless (§2.5, §2.6), the stop rules (§2.7), the context bound (§2.8), integrity and `remediate` (§2.9), the codebook and prompt assembly (§2.10, §2.11), model routing (§2.12) and live configuration (§2.13).

**Sources:** v1 DESIGN §2, §3, §4, §5, §6, §7, §8, §9, §10; DR-01, DR-05, DR-09, DR-11, DR-13; I01 DR-24–DR-32; I04 DR-14; BRIEF §4.

### 2.1 How a quest runs

The path, as the transition table wires it (`config/db/seeds/transitions.tsv`; rows are cited by their ordinal, which is file order):

1. **The briefing** — interactive. An open operator session on an active quest is served turn by turn (`serve_briefing`); the briefing's session is bound to the quest's `decompose` round 1 (I01 DR-13: every session belongs to a phase attempt). The operator stages agenda documents and records the topic questions; the questions seed the skeleton (I01 DR-28). The gate is `agenda_staged` — at least one agenda source staged. Autonomy is sign-off-only: the operator ends the briefing session and the orchestrator resumes. No numeric threshold exists, because none was ever measured (DR-04).
2. **`briefing-init` → the mode's kind** — the phase-less path. With no phase row yet, the runner evaluates the `briefing-init` rows on `phase_complete`: `agenda_staged AND quest_mode = report → settle`, `depth → corroborate`, `breadth → explore`, `library → survey` (rows 3, 6, 9, 14; exit `autonomy-handoff`). A quest whose latest phase is a pending, never-started `decompose` round 1 with no staged agenda waits honestly (`:awaiting_briefing`); the runner never starts it. The mode is read exactly once per entry — the briefing hand-off, a resume, or a re-open (BRIEF §4.2) — and here it is the phase-less entry that fires.
3. **The `decompose` build loop** — every mode's work begins in `decompose`, minting claims beside the chapters. On report the build loops while staged sources remain unmined (`quest_mode = report AND v_decompose_remaining > 0 → decompose`, row 19 — the structural backstop, I01 DR-29) and while an active chapter is unbuilt (`quest_mode = report AND v_unbuilt_chapters > 0 → decompose`, row 20 — the coverage gate, I01 DR-31); on depth it loops on the coverage gate alone (row 22). The hand-off rows follow — `report → settle`, `depth → corroborate`, `breadth → explore`, `library → survey` (rows 21, 23, 24, 25): breadth and library hand off after ONE round; their terminus is the budget, never coverage.
4. **The mode's kind** — `settle` (report), `corroborate` (depth), `explore` (breadth), `survey` (library), one kind per mode (BRIEF L5). `settle` and `corroborate` repeat while their queue owes (`v_settle_queue > 0`, `v_corroborate_queue > 0` — rows 4, 7) and hand off to `synthesis` when it is empty (rows 5, 8; exit `queue-drained-exit`). `explore` and `survey` repeat while posed-but-untouched questions or never-worked entries remain (rows 10, 15) and complete the quest at their budget (rows 12, 17; `budget-done`). Their queue DRAINED while the budget stands is not a terminus but the next round's work instruction: the boundary mints another round of the SAME kind — `explore phase_complete v_explore_queue = 0 → explore` (row 11, `explore-build`) and `survey phase_complete v_survey_queue = 0 → survey` (row 16, `survey-build`; I01 DR-34). Each build row sits directly BELOW its `> 0` repeat row, so an owed question still wins the boundary (first applicable row fires), and their `phase_cap` rows (13, 18) pause for the operator instead of routing to synthesis (§2.6, §2.7).
5. **`synthesis` → `verification` → `complete`** — the report is written from the graph; the boundary hands off on `citation_coverage` (row 45); the finisher audits it; `verification_clean → quest-done` (row 46) writes `complete` with the lifecycle note "the verification phase completed clean — the never-reportless finisher holds: the quest completes with a bound report".

A mode-bearing quest never reaches the PoC's control chain (`frontier-build`, `descent`, `descent-drain`): its rows sit below every mode row (§2.3). `complete → active` is a re-open through I02's ledgered door, and the kind it re-opens onto is the mode's own (`REOPEN_KIND_BY_MODE` in `lib/kquest/ui/operator_write.rb`: `report → settle`, `depth → corroborate`, `breadth → explore`, `library → survey`). Every mode has two entries because the table carries a row from each — the no-phase path (`briefing-init`) and the post-agenda hand-off (`decompose`) — and the checker asserts they agree for all four modes.

**Sources:** v1 DESIGN §2.1, §2.2, §8, §9; DR-04; I01 DR-13, DR-24, DR-25, DR-26, DR-28, DR-29, DR-31, DR-34; BRIEF §4, §6 L3, §6 L5.

### 2.2 The phase kinds and the entry state

`ck_phases_kind` (`config/db/structure.sql`) carries eleven kinds: `decompose`, `frontier-build`, `descent`, `synthesis`, `verification`, `descent-drain`, `settle`, `corroborate`, `explore`, `survey`, `remediate`. Three are retired — `frontier-build`, `descent` and `descent-drain`, the PoC's control chain (BRIEF §4 "Retired"; the operator's ruling (b), 2026-12-05): unreachable for every mode-bearing quest, because every row that leads into them sits below a mode row that always fires first. Their transition rows, their codebook rows and the six frontier-shape stop rules (SR-09..SR-14) leave the seeds in the Retire entry (§6); until then the catalog is stated as the machine carries it, retirement included.

- **`briefing-init` is not a kind.** It is the entry state — the runner's name for "no phase row yet" (`from_phase` is the phase's kind, or `briefing-init` when there is no phase); it appears in `from_phase` and in the `any-phase` expansion only. Initiation work runs as `decompose` round 1 in the briefing's interactive session (§2.1).
- **The three targets.** `quest-done`, `paused` and `stopped` are not kinds either: they are the `to_phase` values that leave the phase table and land in I02's lifecycle ([I02 §2.3](../I02-cross-quest/DESIGN.md#23-the-quest-lifecycle--ten-legal-pairs-the-archive-and-the-re-open-door)) — `complete`, `paused`, `stopped`. They are terminal-by-law — they never appear as `from_phase`; what continues from them (a resume, a restart, a re-open) is I02's ledgered law, not the table's.
- **Work kinds and finishers — two lists behind one predicate.** `PhaseRunner::WILDCARDS` expands `any-phase` to every kind plus `briefing-init`, `any-work-phase` to `decompose frontier-build descent descent-drain settle corroborate explore survey remediate`, and `any-finisher-phase` to `synthesis verification`. The predicate `finisher_phase?` reads the finisher list and nothing else, so the classifier, the ceiling law and the rows agree by construction. `remediate` is a work phase — in `any-phase` and `any-work-phase`, and not in `any-finisher-phase`.
- **The phase row** carries `kind`, `round_no` (a re-entry mints a new round), `attempt_no` (the one-writer ledger of failed attempts — SR-08's metric), a `state` (`pending`, `running`, `complete`, `failed`), the `result` jsonb (the stop markers, the wall record, `resumes_kind`, the verification result) and the two boundary snapshots (`frontier_open`, `frontier_mass`).

**Sources:** v1 DESIGN §2.1, §2.2; I01 DR-13, DR-23, DR-24, DR-25, DR-26, DR-32; BRIEF §4, §6 L5.

### 2.3 The transition law — first-match data

The transition table is DATA: `config/db/seeds/transitions.tsv` — 62 rows, six tab-separated columns (`from_phase`, `event`, `guard`, `to_phase`, `phase_kind_exit`, `evidence`) — loaded by `config/db/seeds.rb` into `phase_transitions` with `ordinal: i + 1` in file order, nothing re-encoded. File order is therefore law, and the runner encodes no transition: no target and no route exists in `phase_runner.rb` outside a table read.

**How a row fires.** For the boundary's event, the reader walks the table in `ordinal` order and the FIRST applicable row whose guard holds fires (`boundary_read`; `fire_event` for a stop rule's event). A row applies when its `event` equals the boundary's and its `from_phase` is the phase's kind or a wildcard that expands to it (`row_applies?`). The guard is a string. `none` is true. Otherwise the text splits on AND and every group must hold, each group splitting on OR so that any one alternative suffices (`evaluate_guard` — a conjunction of OR-groups; the budget rows are one group of three alternatives). A bare identifier resolves through `GuardValues#value` (§3.3) and is tested for truth; `identifier <op> rhs` compares the resolved left side against a number or another resolved value; an identifier that resolves nowhere RAISES — a guard is never silently false.

**The reorder law — every `any-*` row below every specific row.** Rows 1–54 name their `from_phase` (48–53 are `remediate`'s return rows; 54 is the build's budget pause, §2.5); rows 55–62 are the wildcards — `any-phase` ×5, `any-work-phase` ×2, `any-finisher-phase` ×1. Because the first applicable row fires, a kind-specific row must sit above the wildcard it competes with: `explore`'s and `survey`'s `budget_exhausted → quest-done` rows (12, 17) win over `any-work-phase budget_exhausted → synthesis` (60), their `phase_cap → paused` rows (13, 18) win over `any-work-phase phase_cap → synthesis` (62), and the build's own budget row (54) wins it for `decompose`; the `graph_invalid` route to `remediate` (55) wins over the stop-loud row (56); `briefing-init`'s two stop rows (1, 2) answer for the entry state before any wildcard. The checker asserts the class sequence — fifty-four specific rows, then eight wildcards — and the proof run over the November record is RED exactly here (§4.2): that table put its wildcards first.

**Ordinals are position-dependent; the citation map is pinned.** A row's ordinal is its file position (`ordinal: i + 1`), never its identity — one insertion renumbers every row below it — and this document's prose cites rows by ordinal (§2.1, §2.5, §2.6, §2.7, §2.9, §3.1). **Add, delete or reroute a row → re-check every prose ordinal.** The guard is the suite's `test/design/row_citations_test.rb`: it pins every cited ordinal to the live row's `(from_phase, event, to_phase, phase_kind_exit)`, and a renumbering fails there naming the file and the citation, so the next insertion is loud instead of a silent drift.

**The legacy rows.** Rows 26–44 are the PoC's decompose, frontier-build, descent and descent-drain rows. Every `decompose` row that does not read `quest_mode` sits below the seven that do, and `quests.mode` is NOT NULL — so a quest in any mode fires a mode row first and the legacy rows are dead law until the Retire entry deletes them in a census-verified deletion. They stay because the catalog still carries their kinds.

**No row → the loud fallback.** When no row matches, the runner never continues silently: with a phase row it pauses for the operator with the note `PROCESS_BOUNDARY: no transition row matched <kind> / <event> — the loud fallback pauses for the operator` (`fire_unmatched_pause`); without one (the `briefing-init` state) it returns `:awaiting_briefing`. The one stop event with no finisher row — the phase cap — meets this path on a finisher (§2.6).

**Sources:** v1 DESIGN §2.2, §12; DR-01; I01 DR-26, DR-29, DR-31, DR-32, DR-34; BRIEF §4, §6 L5.

### 2.4 The boundary — what is checked, in what order

The boundary runs once, at a phase attempt's end — never mid-turn (P-BND). `evaluate_boundary` composes the ONE reader, `boundary_read`, which the dry-run (`preview_boundary` — zero writes, zero publishes) and the turn-end guard also call, so the boundary, the preview and the prompt cannot drift. The order is fixed:

1. **The parity snapshot.** `snapshot_parity!` writes `frontier_open` and `frontier_mass` from `v_frontier_mass` onto the phase row — the mass and plateau metrics read the freshly snapshotted columns.
2. **The three zeros.** `bare_claims`, `unreferenced`, `dual_arm_claims` are computed over the I05 parity fields (`StatusSnapshot`) — exactly the values the agent's STATUS line shows. All three zero, or an exempt kind (§2.9) → green. Otherwise the event is `graph_invalid` and the boundary stops there: the table is evaluated for THAT event (the `remediate` route, or stop-loud at the cap).
3. **The stop-rule sweep**, in rule order SR-01..SR-19 (§2.7). Every crossed rule is collected; each ADVISORY crossing signals (`assurance_alert`, predicate `boundary_crossing`, mode `advisory`) and never routes; the first ROUTEABLE crossing ends the sweep and fires the table FOR ITS EVENT — the matched row's `to_phase` and `phase_kind_exit` decide (a work phase's `phase_cap → synthesis` — except `survey` and `explore`, whose own rows pause (`pause-and-present`, I01 DR-34); a finisher's loud fallback pause).
4. **The transition table** for `phase_complete` — the first applicable row whose guard holds (§2.3).

Two deliverable gates read the durable record, never a re-derivation. `citation_coverage` reads the binding pass's own index (`ReportBinding#citation_index`, I02 DR-19 — every staged source of the quest, no role predicate: a role is provenance, never a citation permission) and the standing, bound report version. `verification_clean` reads the verification result the machinery landed on the phase row ([I07 §2.3](../I07-assurance/DESIGN.md#23-verification-second-half--the-finisher)) — the guard reads it, never recomputes it. DR-15 closed the drift between the bind pass and the guard.

A phase row already marked `complete` when the runner picks it up is evaluated for its transition row alone (`evaluate_transition`, `run_next`'s `complete` branch); the attempt's own boundary is the path above.

**Sources:** v1 DESIGN §3, §5; DR-15; I01 DR-31, DR-32, DR-34; I02 DR-19; I07 DR-01, DR-02; BRIEF §4, §6 L8, §7.

### 2.5 What ends a quest

Per mode, as the table wires it:

| how it ends | mode | the row and what it writes |
|---|---|---|
| `verification_clean → quest-done` | report, depth | row 46; `complete`, the lifecycle note "the verification phase completed clean — the never-reportless finisher holds: the quest completes with a bound report" |
| `budget-done` | breadth, library | rows 12, 17 — `explore`/`survey budget_exhausted → quest-done`; the note `done (budget) — <rule> at phase <n> (<kind>): the budget is the declared terminus of the <kind> question; the map remains unturned — …` (I01 DR-26) |
| paused | any | `retry_cap_exhausted → paused` (59), `transcript_ceiling → paused` (57), `slow_stall_unattended → paused` (58), `verification_failed → paused` (47, `rework-pause`), `any-finisher-phase budget_exhausted → paused` (61), `decompose budget_exhausted → paused` (54, the build's budget pause, §2.7), `explore`/`survey phase_cap → paused` (13, 18 — the map-building kinds keep digging until the operator stops them, I01 DR-34), the two `briefing-init` stop rows (1, 2), a finisher at the phase cap (§2.6), and the loud fallback when no row matches |
| stopped | any | only the fifth consecutive zeros-red boundary: `any-phase graph_invalid → stopped` (56, `stop-loud`); no other row targets `stopped` |
| the operator | any | a pause, and `complete → active` through I02's ledgered re-open door onto the mode's kind (I02 DR-18) |
| session hygiene | any | SR-08 (retries), SR-16 (the context ceiling on a finisher) and SR-17/18/19 (slow stall, operator absent) route to `paused`; SR-05, SR-06 and SR-07 (the walls and the reaper) never route from the sweep (§2.7) |

**The frontier's shape never ends a quest.** Mass decay, plateau, the mass floor and the frontier-build rounds cap — SR-09..SR-14 — are skipped by the sweep and read only by the legacy guards of the retired kinds; no mode-bearing quest can reach them (BRIEF §4, L6).

**The budget lines enforce — every quest, every mode.** `quest.web_call_budget`, `quest.token_budget` and `quest.spend_budget_usd` are HARD by default (BRIEF §6 L14; the operator's ruling R-13, 2026-12-06; landed by ENTRY 4b `budget-enforcement`, 2026-12-06): a crossing routes as the table wires it (§2.6). The per-quest `process_config["modes"]` toggle is the operator's escape hatch back to advisory — `{"quest.token_budget" => "advisory"}` (`rule_mode`) — and an advisory crossing signals and never routes (DR-09's advisory shape, kept). **0 = OFF** for all three: `create_quest.rb` accepts a 0 budget, and a 0 threshold would fire on the first token or cent (`tokens_used > 0`) — an accepted quest would pause at its first boundary. A zero budget is therefore *no cap configured*: `GuardValues#config_value` resolves it as no threshold, so the sweep cannot cross it and a guard's `quest.<line>` right-hand side resolves nil (§2.13). The token line has a second, PRE-TABLE reader: the loop's FM-17 turn-boundary ceiling (§6), which pauses the quest when a SESSION's llm tokens reach the column — a token crossing observed inside a session pauses the quest and never reaches the mode's row. `quest.max_phases` is hard by nature.

**Never reportless, as the machine has it.** A budget spent on a report-bearing work phase — `settle`, `corroborate`, `remediate` — routes through `any-work-phase budget_exhausted → synthesis` (60), never to a paused operator and never without a report (the R-6 law). `explore` and `survey` are work phases too, but their specific rows sit above the wildcard and complete the quest `done (budget)` (12, 17). The BUILD is the operator's by ruling (R-13): a budget crossing in `decompose` takes its own row (54) and pauses `pause-and-present` — what remains is the map (staged sources unmined, active chapters unbuilt), and disposing of it is the operator's. (The BRIEF §4.2 depth row reads "budget → the operator"; the machine routes `corroborate` to synthesis — BACKLOG D21, §6. This document states the machine.)

**Sources:** v1 DESIGN §5, §6.1; DR-03, DR-06, DR-09, DR-10; I01 DR-26, DR-34; I02 DR-18; BRIEF §4, §5, §6 L6, §6 L14.

### 2.6 The never-reportless finisher and the loud shape

The law (R-058): every stop routes to synthesis, or is loud, explicit and operator-visible. There is no third kind of stop. The table wires it row by row:

| row | route | why |
|---|---|---|
| `decompose budget_exhausted → paused` (54) | `pause-and-present` | the build's map is the operator's to dispose (BRIEF §6 L14, R-13) |
| `any-work-phase budget_exhausted → synthesis` (60) | a report is owed | the report-bearing work kinds end at synthesis, never reportless |
| `explore`/`survey phase_cap → paused` (13, 18) | `pause-and-present` | the map-building kinds keep digging until the operator says stop — the cap is a horizon, raisable only on resume (I01 DR-34; §2.7) |
| `any-work-phase phase_cap → synthesis` (62) | the cap is a floor, not a cliff | a work phase out of phases still gets its report — `survey` and `explore` never reach it (their rows above pause) |
| `any-finisher-phase budget_exhausted → paused` (61) | `pause-and-present` | a half-written report is preserved; the operator disposes |
| `briefing-init budget_exhausted → paused`, `briefing-init phase_cap → paused` (1, 2) | `pause-and-present` | the briefing is interactive; the operator is present by definition |
| `any-phase retry_cap_exhausted → paused` (59) | `pause-and-present` | a phase that cannot complete; resume re-runs the row as a fresh attempt |
| `any-phase slow_stall_unattended → paused` (58) | `pause-and-present` | alert-only until the operator has been absent past the unattended window; never auto-kill |
| `any-phase transcript_ceiling → paused` (57) | `pause-and-present` | the context wall on a finisher (§2.8) |
| `verification verification_failed → paused` (47) | `rework-pause` | violations beyond in-phase repair; the operator reworks — the graph is reworkable in place (I02 DR-17) |
| `any-phase graph_invalid → remediate` (55), then `→ stopped` (56) | `graph-remediate`, then `stop-loud` | a refused boundary is repaired first; only the fifth consecutive refusal stops (§2.9) |

`stopped` is targeted only by the one stop-loud row; `quest-done` only through `verification-terminal` and `budget-done`; every other stop routes or pauses — the checker asserts all three.

**The finisher at the phase cap pauses — no finisher exemption exists.** SR-01 is hard by nature and counts every phase kind; its event is `phase_cap`. The table carries four `phase_cap` rows — `briefing-init → paused` (2), `any-work-phase → synthesis` (62), and the two map-building kinds' own rows (13, 18; I01 DR-34) — and `any-work-phase` does not list the finishers. A `synthesis` or `verification` phase that crosses the cap therefore matches no row: `fire_event` emits the four-part line with `route: pause-and-present` and takes `fire_unmatched_pause` — the quest is paused, the lifecycle note reads `PROCESS_BOUNDARY: no transition row matched synthesis / phase_cap — the loud fallback pauses for the operator`. A `settle` phase at the same cap routes `:entered` to `synthesis` with `route: route-to-synthesis`. The archived DR-06 exempted the finishers from the cap as a reserve; the machine builds no reserve — the cap binds every kind, the finisher's protection is the operator's pause, and the cap may only be raised on resume (§2.13). DR-06 is amended by the machine.

**A failed attempt.** A finisher that spends its turns (`:turn_cap`, classified `:failed`), or any attempt the engine fails loudly, is marked `failed` — its `attempt_no` incremented once — and evaluated under the event `retry_cap_exhausted`: over `phase.retry_cap` the row above fires with the four-part line; under it no row matches and the loud fallback pauses. Resume re-runs the phase row as a fresh attempt.

**The four-part loud shape** (`fire_stop!`) — every stop, and every drain firing, emits all four:

1. **A stderr line**: `PROCESS_STOP: <rule> at phase <n> (<kind>) — <reason> — route: <exit>` — the rule id, the phase and kind, the crossing's value and threshold (or the zeros' counts), and the route read from the row.
2. **A ledger marker**: `result.stop` on the boundary phase row (`rule_id`, `phase_no`, `phase_kind`, `reason`, `route`) and, where the route is a lifecycle target, the `quest_lifecycle_events` row (actor `orchestrator`, the same text as its note). The marker's carrier is the phase row's `result` jsonb — DR-14's decision: no DDL change.
3. **The operator surface**: `quest.stop` (alert class) and `assurance_alert` (predicate `boundary_crossing`, the rule id) on the quest's event stream.
4. **The route recorded in the report's provenance**: every phase prompt's boundary state carries the quest's stop markers (`STOP MARKERS: PROCESS_STOP: …`), so the report says what kind of arc produced it.

Two non-synthesis stop classes exist (DR-11): `pause-and-present` (and `rework-pause`) — the quest is `paused`, the operator disposes — and `stop-loud` — the quest is `stopped`. Every stop is loud in the same four parts; the classes differ only in where the lifecycle lands.

**Sources:** v1 DESIGN §5; DR-06, DR-11, DR-14; I01 DR-26, DR-32, DR-34; I02 DR-17; I04 DR-14; BRIEF §4, §6 L6.

### 2.7 The stop rules — the catalog as it runs

`config/db/seeds/stop-rules.tsv` — nineteen rules, eight columns (`rule_id`, `scope`, `metric`, `default`, `operator`, `action`, `provenance`, `config_key`) — is loaded in file order and swept in that order at every boundary. Each rule's default is anchored in a PoC-path citation (R-018); the calibrations the PoC never measured were ruled, not invented.

| rule | metric, as the catalog words it | default | config key | what its crossing does |
|---|---|---|---|---|
| SR-01 | phases launched, all kinds | 200 | `quest.max_phases` | hard by nature; routes `phase_cap` — the DEFAULT action (`route-to-synthesis`) is a work phase to synthesis, and the two map-building kinds PAUSE for the operator (`survey` and `explore` each carry their own `phase_cap → paused` row, `pause-and-present`, I01 DR-34); a finisher takes the loud fallback pause (§2.6) |
| SR-02 | web calls used | 1400 (unreachable — the column is NOT NULL) | `quest.web_call_budget` | HARD by default; routes `budget_exhausted`; signals only when the quest opts the line back to `advisory` |
| SR-03 | tokens used | 0 (off) | `quest.token_budget` | as SR-02 |
| SR-04 | spend used, USD | 0 (off) | `quest.spend_budget_usd` | as SR-02 |
| SR-05 | phase wall-clock elapsed | 2700 | `phase.wall_timeout_s` | hard by nature, NO route event — signals; the machinery continues differently (`adjust`), never a route from the sweep |
| SR-06 | phase total elapsed | 7200 | `phase.timeout_s` | as SR-05 — the sweep reads the same `phase_elapsed_s` for both (`phase_runner.rb:963`), so with the catalog's own defaults SR-05's lower threshold fires first |
| SR-07 | session transcript inactivity | 1800 | `phase.activity_timeout_s` | as SR-05 — the activity reaper |
| SR-08 | phase attempts — honest failures only | 3 | `phase.retry_cap` | hard by nature; routes `retry_cap_exhausted → paused` |
| SR-09 | frontier mass vs running peak over completed descent rounds | 0.25 | `descent.mass_decay_cut_fraction` | retired from routing — skipped by the sweep; read only by the legacy guard `mass_decay_sustained` |
| SR-10 | consecutive decayed descent boundaries | 10 | `descent.mass_decay_window` | as SR-09 |
| SR-11 | plateau range over the descent window | 2 | `descent.plateau_range_max` | as SR-09 — `plateau_flat` |
| SR-12 | plateau window size | 10 | `descent.plateau_window` | as SR-09 |
| SR-13 | frontier mass at a build gate | 200 | `quest.frontier_floor_mass` | as SR-09 — the legacy `fb_eligible` gate |
| SR-14 | frontier-build rounds used | 3 | `quest.frontier_build_max` | as SR-09 — the legacy `fb_eligible` gate |
| SR-15 | context tokens as a fraction of the usable window (warn) | 0.9 | `llm_providers.ceiling_warn_tokens` | never routeable — signals: pressure, not a stop |
| SR-16 | the same fraction (hard) | 1.0 | `llm_providers.ceiling_hard_tokens` | hard by nature, kind-conditional — routes `transcript_ceiling → paused` on a finisher and at every phase-less boundary; signals on a work phase (§2.8) |
| SR-17 | transcript growth in bytes | 100 | `engine.slow_stall_bytes` | hard by nature; the composite's first arm |
| SR-18 | the stall window, seconds | 1200 | `engine.slow_stall_window_s` | the composite's second arm |
| SR-19 | seconds operator-absent while stalled | 3600 | `engine.unattended_pause_s` | the composite's third arm; all three arms route `slow_stall_unattended → paused` |

**HARD_BY_NATURE** — `SR-01 SR-05 SR-06 SR-07 SR-08 SR-16 SR-17 SR-18 SR-19`: machinery, not steering. **The three budget lines are HARD by default** (BRIEF §6 L14, R-13; DR-09's advisory shape survives only as the quest's opt-out): SR-02, SR-03 and SR-04 route `budget_exhausted` for every quest and every mode, and a quest that opts a line back to `advisory` gets the signal instead. They stay OUT of `HARD_BY_NATURE` — the hard MODE is what makes them routeable, and the structural list above is the machinery's own. **0 = OFF** for all three: a zero column or a zero override is no cap (no crossing, no signal, no route, §2.5). **The `action` cell is the rule's DEFAULT route, never the whole of its law.** The column is a closed four-token vocabulary (`ck_stop_rules_action`: `route-to-synthesis`, `pause-and-present`, `stop-loud`, `adjust`) because the console renders it verbatim and a checklist is not a dispatch table: the routes a kind actually takes are the transition table's rows, and for any kind a specific row IS the law — the table wins. That is why SR-01's cell reads `route-to-synthesis` while `survey` and `explore` pause at the cap through their own rows (13, 18; I01 DR-34), and why SR-02's, SR-03's and SR-04's read the same token while a `breadth` or `library` quest completes `done (budget)` and `decompose` pauses (§2.5). **SR-15 is never routeable.** **SR-16 is kind-conditional** (`wall_pauses?`): on a work phase the driver has already ended the session at the wall and the boundary evaluates `phase_complete` normally, so the crossing reports and signals; on a finisher it routes. **SR-09..SR-14 are retired from routing**: the sweep skips them outright — "consumed through the transition guards / the fb gate"; firing them there would double-route — so they stay in the catalog, unread by any mode-bearing quest, until the Retire entry. The session-hygiene rules are the ONLY stop rules whose action is `pause-and-present` — SR-08, SR-16, SR-17, SR-18 and SR-19 all route to `paused` — while SR-05, SR-06 and SR-07 are hard by nature with no route event: they signal, and the machinery acts on the attempt outside the table.

**The calibrations, named with their records.** Ruled on 2026-11-22 where the PoC never measured: `quest.frontier_floor_mass` (DR-02), `descent.mass_decay_cut_fraction` (DR-07), `quest.token_budget` and `quest.spend_budget_usd` (DR-09) — the first two are read only by the retired kinds' legacy rows until the Retire entry; the last two are the quest's own columns (SR-03 and SR-04 read the columns, and so does SR-02 — the catalog's `default` is unreachable for all three, because the quest columns are `NOT NULL`). `quest.frontier_build_max` (DR-08), `descent.mass_decay_window` and `descent.plateau_window` (DR-02) and `quest.max_phases` (DR-03) complete the ledger. The November record's two byte ceilings for the transcript — a 450,000-byte warning and a 496,000-byte hard wall — are dead: the catalog states the bound as the token fractions 0.9 and 1.0 (I04 DR-14), the session's peak context tokens over the provider's usable window. The record is byte-pinned (§4.1) and I07's threshold parity still reads its bytes (§6).

**Sources:** v1 DESIGN §6.1; DR-02, DR-03, DR-07, DR-08, DR-09, DR-10; I01 DR-34; I04 DR-09, DR-14; BRIEF §4, §5, §6 L14, §6 L16.

### 2.8 The context bound

The context window is the bound (BRIEF L16; I04 DR-14; [I04 §2.9](../I04-agent-loop/DESIGN.md#29-the-context-wall-and-the-turn-cap--the-window-is-the-bound)). `DEFAULT_MAX_TURNS = 128` is a backstop for every kind, never the bound; a quest overrides it through `process_config["phase.max_turns"]` (a number, else the default). The wall itself is measured as a fraction — the session's peak context tokens over the provider's usable window (`context_window − max_tokens`); an unmeasured session never fires.

- **The warn band — 0.9 (SR-15).** Pressure: new ingestion is refused mid-flight, the session wraps up, the crossing signals. Never a stop, never a route.
- **The hard band — 1.0 (SR-16).** On a WORK phase the driver ends the session at the turn boundary (`:ceiling_ended`); the runner classifies the round complete, records the wall on the phase row (`result.ceiling` — tokens, window, percent — and a `result.note` saying the round is complete and the boundary routes) and the boundary evaluates normally — loop, hand-off or remediate. The quest stays active and is never paused: end-and-route. On a FINISHER the same wall pauses: the driver is launched with `pause_at_ceiling: finisher_phase?(kind)`, the session pauses for the operator and the attempt is marked `failed` with the note that the quest is paused — pause-and-present is the outcome. The boundary's SR-16 crossing is the backstop for a session that ended over the band on a `phase_complete` boundary: it routes `transcript_ceiling → paused` on a finisher and at every phase-less boundary, and signals on a work phase.
- **The turn cap.** A work phase that spends its 128 turns is a complete round like any other; a finisher that does is an exhausted attempt (`:failed`), and SR-08 owns the escalation (§2.6).

**Sources:** v1 DESIGN §6.1; I04 DR-14; BRIEF §4, §6 L16.

### 2.9 Integrity at the boundary — the three zeros and remediate

The three zeros are defined ONCE (`THREE_ZERO_DEFINITIONS`, `phase_contract.rb`) and every phase prompt and every remediation message carries the same text:

> bare_claims = a claim with NO terminal, NO derives_from edge, and NO open frontier entry — neither terminated, nor derived, nor marked open work; unreferenced = a claim with NO evidence anchor; dual_arm_claims = a claim carrying BOTH a terminal AND derives_from edges — a claim TERMINATES or DERIVES, never both (clear the terminal via claim_set first)

**Computed at every boundary, shown as enforced** (BRIEF §7: enforced at the phase boundary, not at the claim's write). The sweep reads the three counts over the I05 parity fields — the same numbers the agent's STATUS line carries — so no rule is enforced that the agent cannot see.

**The exempt kinds.** `ZEROS_EXEMPT_KINDS` is `settle corroborate explore survey`: a work kind bounded by a derived queue is not halted by the zeros — they are computed and reported, what it cannot close honestly stays open, and the next round sees it. `decompose`, `synthesis`, `verification` and `remediate` are swept (the retired kinds too, for as long as they are in the catalog).

**A red boundary routes to `remediate`** (I01 DR-32; L8). The event is `graph_invalid`; the first applicable row is `any-phase graph_invalid` under the guard `v_remediate_streak < quest.remediate_max_rounds` (55) — the streak counts the trailing `remediate` rows of the quest's phase sequence; the cap defaults to 4 (`quest.remediate_max_rounds`, a seeded config row a quest may override). Entering `remediate` mints a new round whose `result.resumes_kind` is the refused kind — the boundary phase's own kind, or through a chain of refused remediate rounds the ORIGINAL refused kind. The remediate round's boundary, zeros holding, returns through the row for that kind (`resumes_kind = <kind> → <kind>`, rows 48–53: decompose, synthesis, verification, frontier-build, descent, descent-drain) to a NEW round of it — a fresh round, never a continuation. Zeros red again: the streak grows and another remediate round is minted. The refusal of the fourth remediate round in a row — the fifth consecutive red boundary — finds the streak at the cap, falls to the stop-loud row (56) and stops the quest for the operator. A `resumes_kind` the return rows cannot read (an operator-minted row carrying none) takes the loud fallback pause — never a guessed kind.

**The turn-end guard** (`phase.repair_teach_cap`, default 2). Before a phase-ending terminal is accepted, the contract consults the dry-run reader; zeros red and under the cap, a REMEDIATION message rides the conversation with the definitions and the repair directive, and the loop continues — the terminal is not accepted. At or over the cap the terminal is accepted and the boundary refuses as above. The remediate prompt names the three zeros by K-name, the counts the STATUS line carries, and the kind the round returns to.

**Sources:** v1 DESIGN §3; DR-11; I01 DR-32; BRIEF §4, §6 L8, §7.

### 2.10 The codebook — task texts and the per-phase contracts

The prompt is the codebook (L10): every phase's task text is a versioned config row — `phase_task_text.<kind>` in `config/db/seeds.rb` — thirteen rows: one per catalog kind (eleven, the retired kinds' included until the Retire entry), the briefing's (`phase_task_text.briefing`) and the shared `phase_task_text.system-preamble`, prepended to every kind's text at the one load site (`TASK: <preamble>` then the kind's text). A missing row fails loud at assembly (`Kquest::Engine::Error` — "a config defect is caught loud at assembly, never silently"); every edit to a row is a logged change. The per-phase contracts, as the rows and the table state them:

| kind | the question its text names | what it works | gate at its boundary | exit |
|---|---|---|---|---|
| `decompose` | build the corpus beside the chapters, one or two directions per window | the unmined staged sources; the unbuilt chapters the boundary state lists | the three zeros; the coverage gate (`v_unbuilt_chapters`; report also `v_decompose_remaining`) | `counter-exit` (loop) or `autonomy-handoff` |
| `settle` | does this warrant P? | the SETTLE QUEUE — filed needs, then claims that neither terminate nor close by derivation | zeros reported, never halting; `v_settle_queue` | `settle-repeat` / `queue-drained-exit` |
| `corroborate` | what independent LINES support P? | the CORROBORATE LINES — derived claims reaching fewer than two channels | as settle; `v_corroborate_queue` | `corroborate-repeat` / `queue-drained-exit` |
| `explore` | what else could explain this? | the EXPLORE QUEUE — posed-but-untouched questions beside chapters, at light effort; a drained queue builds it (read, pose beside the claim, then work it) | as settle; `v_explore_queue` | `explore-repeat` / `explore-build` / `budget-done` |
| `survey` | what is here? | the SURVEY QUEUE — the map's never-worked entries, at full effort; a drained queue builds it (mine the staged sources, mint the claim, pose beside it, then work it) | as settle; `v_survey_queue` | `survey-repeat` / `survey-build` / `budget-done` |
| `synthesis` | write the report from the graph, chapter by chapter, cited by staging ordinal | the graph; the context is constructed, never inherited | the three zeros; `citation_coverage` | `citation-coverage-exit` |
| `verification` | path-checking and spot checks against the graph and the blobs | the standing report | the three zeros; `verification_clean` | `verification-terminal` / `rework-pause` |
| `remediate` | clear the VIOLATIONS block honestly | the three zeros' claims by K-name | the three zeros | `remediated-return` / `graph-remediate` (another round) / `stop-loud` |

The retired kinds' texts (`frontier-build`, `descent`, `descent-drain`) remain in the codebook for the Retire entry. Every phase runs on the one tool surface — `OPERATOR_SURFACE`, the operator profile's 25 registered tools (the claim, evidence, frontier, chapter, search, source, web, retrieval and report tools plus `quest_status`); the subagent surface is I04's. The phase contract does not re-teach what a refusal already teaches: I05's frozen refusals teach in band at the tool surface ([I05 §3.3](../I05-tool-surface/DESIGN.md#33-the-refusal-dialect-and-the-locate-law); I05 DR-01).

**Sources:** v1 DESIGN §9, §10.1; DR-13; I01 DR-24, DR-25, DR-26, DR-31, DR-34; I05 DR-01; BRIEF §4, §6 L10.

### 2.11 Prompt assembly and quest-local law overlays

Every phase prompt is assembled at session cold-boot (`PhaseContract#instructions`) and is a pure function of durable state and the then-current config:

1. **The task text** — the codebook row with the system preamble (§2.10).
2. **The topic block** — the code's "part 1.5", added on 2026-11-28: the quest's topic, the briefing's topic questions numbered, and the chapter list (`chapter N answers question N`) — never silence where a chapter or a question is absent.
3. **Quest-local law overlays** — `process_config["overlays"]`, an array of `{name, phase_kinds, text}`; an overlay applies to the kinds it names (to every kind when it names none) and is rendered `OVERLAY <name>: <text>`. Overlays TEACH; they never widen a gate, relax schema law or add tools (DR-12) — they are prompt-assembly inputs, read with the rest of the config at every boundary, so the operator steers them at pause.
4. **The status surface** — `STATUS:` (exactly the I05 parity fields the gate enforces), `QUEST_STATUS:`, the kind-aware zero laws (the exempt kinds are taught the contract they run under, never the refusal), the three definitions and the budgets note that separates the quest's ledger from the session's window.
5. **The boundary state** — per kind: the mass snapshot; `decompose`'s unmined list and unbuilt chapters; the settle, corroborate, explore and survey queues (each read through the ONE query its guard reads — the prompt and the gate cannot disagree); `remediate`'s violations and resumes kind; the carried stop markers (§2.6).

Never in a prompt: model or config identity strings (I04 DR-11 — the prompt-echo prohibition), report bodies (I02 DR-11 — context is constructed, never inherited), stale artifacts. A line enters no prompt without its phase-kind condition (DR-13).

**Sources:** v1 DESIGN §10.1, §10.2; DR-12, DR-13; I02 DR-11; I04 DR-11; I05 DR-16; BRIEF §5, §6 L10, §6 L13, §6 L15.

### 2.12 Model routing

Model routing is configuration, never law and never prose: `quests.model_config[kind]` names an `llm_providers` row; an unmapped kind falls back to the sole provider row; with none the runner refuses loudly (`resolve_provider` raises `Kquest::Engine::Error` — provider rows are operator- or session-minted config; none is seeded). The model identity lives in the routing map and the audit columns, never in a prompt (§2.11). A swap lands through pause — pause, edit `quests.model_config`, resume (I04 DR-04; steering through pause, L15); the phase attempt numbering continues. The archived seeder/closer routing and the re-synthesis builder/writer split (DR-05) are PoC history: the machine reads a name per kind from the map and nothing else, and no row of the law names a model.

**Sources:** v1 DESIGN §7; DR-05; I04 DR-04, DR-11; BRIEF §5, §6 L15.

### 2.13 Live, re-readable configuration

Nothing is cached. `read_config` re-reads the whole process config at every boundary and every session start — the engine, the tools, the quest's `process_config` and `model_config`, the stop rules and the transition table — fresh from the database, every time (P-REREAD). The defect this kills is the PoC's env-frozen phase cap, discovered five slots from a reportless stop: the cap is a config FIELD here, re-read at every boundary.

**Where a value comes from** (`GuardValues#config_value`, in order): the quest's `process_config` override for the key; for the three budget lines the quest's own columns (`web_call_budget`, `token_budget`, `spend_budget_usd` — the columns ARE the live budget values, L14 (amends v1 L9)); the stop-rule catalog's default; the engine and tool lines. **The three budget caps** live on the quest's columns; their used values are derived from the ledgers at every boundary, never stored. **`modes`** is the operator's opt-out back to `advisory` — the three budget lines are hard by default — and a zero budget resolves as no threshold (§2.5); **`overlays`** carries the quest's law overlays (§2.11); `phase.max_turns`, `phase.repair_teach_cap` and the `quest.*` and `descent.*` thresholds are overridden the same way.

**Changes land only through pause.** One active writer per quest; steering is pause → set → resume, and a change takes effect at the next boundary (L15; I04 DR-04: steer-while-running is rejected). **A cap may only be RAISED on resume** — the console's override door refuses a lowered cap with that text (`slices/quest/actions/console_override_params.rb`), the PoC's own precedent for a recorded cap. A paused or stopped quest's open repair session is served through the full registered surface; sign-off is the only end of an open operator session.

**Sources:** v1 DESIGN §6.2; DR-09, DR-10; I01 DR-20, DR-27; I04 DR-04; BRIEF §5, §6 L13, §6 L14, §6 L15.

## 3. Laws and invariants

The component's share of the nineteen laws (§3.1), the six process laws with P-PRIO amended (§3.2), the guard vocabulary every transition guard resolves in (§3.3), and the refused-when list (§3.4). Each law names its enforcement point; the machine is the proof.

**Sources:** v1 DESIGN §3, §12; DR-01, DR-10, DR-12; BRIEF §4, §6.

### 3.1 The component's share of the nineteen laws

| Law | Where it lands here | What it rules out |
|---|---|---|
| L3 The skeleton is the scope | the decompose build loops on `v_unbuilt_chapters` (rows 20, 22) above the hand-off; the boundary state lists the unbuilt chapters | a hand-off while an active chapter is unbuilt; a count-only proxy as the gate (I01 DR-31) |
| L4 The frontier is the map | mass and open counts are SNAPSHOTTED on the phase row and shown in the prompt; no live guard reads the map's shape to end a quest | the frontier as a queue the build drains; SR-09..SR-14 as routing |
| L5 The mode is the question | `quest_mode` in the entry rows, read once per entry; one kind per mode; the codebook's task text names the question | a second mode read mid-quest; a phase kind shared by two modes |
| L6 Termination is practical | the queue-empty rows (5, 8), the budget-done rows (12, 17), the two build rows (11, 16 — a drained queue is a work instruction, never a terminus), `verification_clean → quest-done` (46) | the frontier's shape as a terminus; a budget stop that pauses a breadth or library quest |
| L8 Integrity at the boundary | the three zeros computed and shown as enforced; `ZEROS_EXEMPT_KINDS`; the `remediate` route with its cap (§2.9) | a silent halt of the work; a red boundary ignored |
| L10 The prompt is the codebook | the `phase_task_text.*` rows; a missing row fails loud; every edit logged | a task text that is prose in a document rather than a versioned row |
| L13 Durable state, audited calls | the stop markers, `resumes_kind`, the wall record and the verification result live on the phase row's `result`; every prompt assembles from durable state | an in-memory-only stop; a prompt assembled from a stale artifact |
| L14 Budgets enforce | the three budget lines hard by default for every quest and every mode (the quest's `process_config["modes"]` opt-out is the escape hatch); `budget-done` on breadth and library; a report-bearing work phase's budget routes to synthesis; the build and a finisher pause for the operator | a budget crossing that leaves a report-bearing quest reportless; a breadth or library quest paused at the budget instead of `done (budget)` |
| L15 Steering through pause | config re-read at every boundary; changes only through pause; a cap may only be raised on resume | steer-while-running; a lowered cap on resume |
| L16 The context window is the bound | SR-15 and SR-16 as token fractions; end-and-route on a work phase; `pause_at_ceiling` on a finisher; the 128-turn backstop | the turn cap as the bound; a work phase paused at the wall |

**Sources:** v1 DESIGN §12; DR-06, DR-10, DR-12; I01 DR-24, DR-26, DR-31, DR-32; I04 DR-14; BRIEF §4, §5, §6.

### 3.2 The process laws

| id | law | enforcement point |
|---|---|---|
| P-PRIO (**amended**) | transition rows evaluate in `ordinal` order and the first applicable row whose guard holds fires — and every `any-*` row sits BELOW every specific row (the I21 reorder law) | `phase_transitions` loaded in file order; `check-transitions.sh` step 2 asserts the class sequence; the census test asserts it on the live seeds |
| P-NOREPORT | every stop routes to synthesis or is loud + explicit + operator-visible (§2.6's four-part shape) | the route column — `stopped` only through `stop-loud`, `quest-done` only through `verification-terminal` or `budget-done`; the unmatched pause |
| P-REREAD | the full process config is re-read from the database at every boundary and every session start; changes land only through pause | `read_config`; `process_config` the carrier (I01 DR-20) |
| P-BND | budget and integrity checks run at boundaries only, never mid-turn; advisory crossings signal, routeable crossings fire the transition row | `evaluate_boundary` at the attempt's end; the turn-end guard is a dry-run consult |
| P-OVERLAY | quest-local overlays teach; they never widen gates or relax schema law | `overlay_text` is prompt-assembly input only |
| P-GATEPARITY | phase gates sweep ONLY the I05 parity fields | `GuardValues` reads `StatusSnapshot`; the same fields ride the STATUS line |

The archived P-PRIO — the wildcard rows ahead of the specific ones — is amended: the first-match law stands; its order is inverted (§5).

**Sources:** v1 DESIGN §12; DR-01, DR-10, DR-12; I01 DR-20, DR-26; BRIEF §4, §5, §6 L14, §6 L15.

### 3.3 The guard vocabulary

Every identifier a transition guard names resolves in `GuardValues#resolve`; one that resolves nowhere raises. The vocabulary, by family:

- **The eight live law views** — the `v_*` tokens of the seeds' guard column, each read from ONE query and never re-derived: `v_decompose_remaining` (the unmined staged sources), `v_unbuilt_chapters` (`ChapterCoverage`), `v_settle_queue`, `v_corroborate_queue`, `v_explore_queue`, `v_survey_queue` (the four derived queues), `v_frontier_open` (the map's open entries), `v_remediate_streak` (the trailing remediate rounds). A ninth arm, `v_frontier_mass`, is read by the legacy `fb_eligible` gate and by SR-13's metric, not by any live guard.
- **The three zeros** — `bare_claims`, `unreferenced`, `dual_arm_claims`, over `v_claim_closure`.
- **The entry state** — `agenda_staged` (at least one staged agenda source), `quest_mode`, and the four mode literals `report depth breadth library`, which resolve to themselves.
- **Budgets and counters** — `web_calls_used`, `tokens_used`, `spend_used_usd`, `phases_launched`, `phase_attempts`, `context_window_fraction`, `transcript_growth`, `stall_window_s`, `operator_absent`, `session_inactivity_s`, `phase_elapsed_s`.
- **The deliverable gates and the return** — `citation_coverage` (the binding pass's index, DR-15), `verification_clean`, `resumes_kind`, and the eleven kind literals, which resolve to themselves.
- **The retired kinds' guards** — `fb_eligible`, `frontier_build_rounds_used`, `drain_rounds_used`, `mass_decay_sustained`, `running_peak_mass`, `plateau_flat`, `plateau_range`, `plateau_window_size`, `mass_decay_ratio`, `mass_decay_run`: present in the machine, read only by the legacy rows and the skipped rules.
- **Dotted keys** — any `quest.*`, `phase.*`, `descent.*`, `engine.*`, `tools.*` or `assurance.*` key resolves through `config_value` (§2.13's order); the catalog's nineteen keys and the machine's own (`quest.remediate_max_rounds`, `descent.drain_rounds_max`) are the legal population.

**Sources:** v1 DESIGN §3; DR-15; I01 DR-24, DR-25, DR-26, DR-31, DR-32; BRIEF §6 L8.

### 3.4 The refused-when list

| refused when | the refusal |
|---|---|
| no transition row matches the boundary's event | the loud fallback pause — `PROCESS_BOUNDARY: no transition row matched …`; never a silent continue |
| a guard names an identifier that resolves nowhere | the evaluator raises (`unresolvable transition guard clause`, `unresolvable guard identifier`) — the attempt fails loudly; SR-08 owns the escalation |
| a phase's task-text row or the system preamble is missing | assembly raises (`Kquest::Engine::Error`): a config defect is caught loud, never silently |
| the three zeros are red at a swept kind's boundary | `graph_invalid` → a bounded `remediate` round; the fifth consecutive refusal → stop-loud |
| verification finds violations beyond in-phase repair | `verification_failed → paused` (`rework-pause`); the operator reworks |
| a finisher would be marked complete without its terminal artifact | `mark_phase!` raises before any write — the attempt is FAILED, never complete (a bound, standing report for `synthesis`; the landed verification result for `verification`) |
| a cap would be lowered on resume | the console's override door refuses: "a cap may only RAISE on resume" |
| no provider row exists for a phase | `resolve_provider` raises — mint one before running the quest |
| an overlay would change a gate | impossible by construction — overlays are assembly input; no gate reads them |

**Sources:** v1 DESIGN §5, §10.1; DR-11, DR-13, DR-14; BRIEF §7.

## 4. Artifacts and checkers

What is machine-checked here and what is not: the law of record and the record (§4.1), the two checkers and the census (§4.2), the traceability rows (§4.3).

**Sources:** v1 DESIGN §1, §13, §14, §15; DR-14, DR-16; BRIEF §11.

### 4.1 There is no design twin — the v1 record and the law

**The law of record is the machine's own files**: `config/db/seeds/transitions.tsv` (62 rows, eleven kinds) and `config/db/seeds/stop-rules.tsv` (19 rules), loaded by `config/db/seeds.rb` and read by `PhaseRunner` at every boundary. There is no design twin. The two files under `design/I06-quest-process/artifacts/` — `transitions.tsv` (27 rows: the November table, its wildcards first, no mode rows) and `stop-rules.tsv` (the November catalog, with the two byte ceilings) — are I06's v1 record: not law, not required reading, byte-pinned. They never move, because three readers resolve them by path — `test/design/transitions_census_test.rb` (the design copy's structure and its wildcards-first order, inside the serial suite's design census), I07's `artifacts/check-coverage.sh` §4 (SR-15's and SR-16's defaults, read from the record's bytes) and I08's `artifacts/check-consumption.sh` step 4 (the SR ids and config keys, read from the record, and the distinct `(from_phase, event)` pairs of its derived minimum — read from `config/db/seeds/transitions.tsv` since ENTRY 7's R-24 re-point: 27 there, 16 in the record, where this paragraph said "the live table has 24", true at its date and one short since ENTRY 4b's `decompose / budget_exhausted` row). `artifacts/check-transitions.sh` pins both files by sha256 — `487822fa…` and `34c860b0…` — and checks the record for its bytes only; its content is not re-validated, because it is not the subject. The subject is the seeds (DR-16, ruling R-7). The November prose called its design copy the law; that clause is retired (§5), and restoring a byte-identical mirror is the operator's one-line call (§6).

**Sources:** v1 DESIGN §1, §2.2, §6.1; DR-16; BRIEF §11.

### 4.2 What is machine-checked here, and how to run it

| check | command, from the repository root | what it proves |
|---|---|---|
| the transition law | `bash design/I06-quest-process/artifacts/check-transitions.sh` | the v1 record pinned (step 0); the SEEDS' structure against the kinds read from `ck_phases_kind` (1); the first-match reorder law — fifty-four specific rows, then eight wildcards (2); entry, reachability and no dead ends, the wildcard expansions read from `PhaseRunner::WILDCARDS` (3); every guard identifier resolved in the machine (4); the law as it runs — the four modes' hand-offs from both entries, the build loops above their hand-offs, no coverage loop for breadth or library, the legacy rows below every mode row, the kind loops, the finisher gates, the `graph_invalid` route above stop-loud, the six `remediate` returns, never-reportless (5); every `design-law (I0N/DR-nn)` evidence citation resolving to a live record (6) |
| the proof run | `I06_TRANSITIONS=design/I06-quest-process/artifacts/transitions.tsv bash design/I06-quest-process/artifacts/check-transitions.sh` | the same checker over the v1 record is RED, and its first FAIL is the reorder law — `first any-* row=1, last specific row=27`, class sequence `WWWWWWWSSSSSSSSSSSSSSSSSSSS`: the checker bites |
| the design side | `bash design/I06-quest-process/artifacts/check-coverage.sh` | the R-056..R-065 traceability rows (1); `DECISIONS.md` in the stub shape — fifteen stubs byte-equal to the archive's headers, DR-16 a full record, the six required header tokens (2, 2b); the LAW's stop-rule catalog — structure, sequential ids, unique keys, the enums, every default anchored in a PoC-path citation (3); the four ruled calibrations named (3b); every dotted key named in this document and in the seeds a real key (4); I01–I05 byte-identical to `HEAD` (5) |
| the census | `HANAMI_ENV=test DATABASE_URL=postgres:///kquest_<lane>_test bundle exec hanami db migrate`, then `… hanami db prepare`, then `HANAMI_ENV=test TEST='test/design/*_test.rb' bundle exec rake test:serial` | the serial suite's design readers over the live seeds and the record: `35 runs, 0 failures, 0 errors, 0 skips` |

The migration fidelity harness (`script/design_fidelity_check.sh`) compares the design DDL artifacts with the migrations; this component carries no DDL artifact, so nothing here is in its mismatch set. The two checkers are local law — CI runs the I01–I03 checkers, I07's tripwires and the fidelity harness, not these ("the I06 checkers grep absolute PoC paths — never CI"); the design census runs inside the suite job. I07's and I08's coverage checkers pin this directory byte-identical to `HEAD`, so they are RED while a change to it sits in a lane — on that drift alone — and green again once it lands.

**Sources:** v1 DESIGN §13, §15; DR-14; BRIEF §11.

### 4.3 The traceability table — R-056 to R-065

| R-item | status | carrier | notes |
|---|---|---|---|
| R-056 | DESIGNED | §2.2, §2.3 — `config/db/seeds/transitions.tsv` (62 rows, eleven kinds); `artifacts/check-transitions.sh` | the phase set as the catalog carries it; the law as first-match data with the reorder law; the PoC's re-entry rows retired with their kinds |
| R-057 | DESIGNED | §2.5, §5 — `config/db/seeds/stop-rules.tsv` | termination is practical (L6); the exit disciplines are retired from routing — SR-09..SR-14 stay in the catalog until the Retire entry |
| R-058 | DESIGNED | §2.6 — the route column of `config/db/seeds/transitions.tsv` | never-reportless as the table wires it; the four-part loud shape (`fire_stop!`); a finisher at the cap pauses |
| R-059 | DESIGNED | §2.7 — `config/db/seeds/stop-rules.tsv` | the catalog as it runs; the ruled calibrations named with their records |
| R-060 | DESIGNED | §2.13 — `read_config`, `process_config` | live re-readable config at every boundary; changes through pause |
| R-061 | DESIGNED | §2.12 — `quests.model_config`, `resolve_provider` | routing as configuration |
| R-062 | DESIGNED | §2.1 — the `briefing-init` rows; `agenda_staged` | the interactive briefing; sign-off-only autonomy (DR-04) |
| R-063 | DESIGNED | §2.10, §2.11 — the `phase_task_text.*` rows of `config/db/seeds.rb`; `phase_contract.rb` | the per-phase contracts; prompt assembly |
| R-064 | DESIGNED | §2.11 — `process_config["overlays"]` | overlays teach, never widen a gate (DR-12) |
| R-065 | DESIGNED | §2.1, §2.4 — the path and the boundary's reads | the data flow as the transition table and `boundary_read` wire it; the corpus-pipeline and canonical-merge diagrams were I03's and I02's subjects |

**Sources:** v1 DESIGN §13; DR-16; BRIEF §9.

## 5. Retired / superseded

What v1 stated as law and no longer is. Each row names the v1 clause in this document's words, the verdict and its authority; where v1 and the BRIEF disagree the BRIEF wins (BRIEF §9), and where v1 and the machine disagree the machine wins (BRIEF §11). The full v1 text is in the archive (`design-archive/v1/I06-quest-process/`); the reasoning, in its decision records.

| v1 clause, in this document's words | Verdict | Authority |
|---|---|---|
| The quest as the PoC's control chain — decompose, frontier-build, descent, descent-drain — this document's gloss, not v1's words: each phase undoing the last (v1 §1, §2.1, §4, §9) | Retired | BRIEF §2, §4 "Retired"; the operator's ruling (b), 2026-12-05; the three kinds are unreachable and their rows leave in the Retire entry (§2.2, §6) |
| Mass-decay as the primary exit, plateau-cut as its backstop, the mass floor and the frontier-build rounds cap as ROUTING — SR-09..SR-14 (v1 §4, §9.2, §9.3) | Retired | BRIEF §6 L4, §6 L6, §9 (the process clause); the sweep skips SR-09..SR-14 and the legacy guards alone read them (§2.7) |
| Exit as an economics decision — the frontier's shape ends a quest (v1 §1, §4) | Retired | BRIEF §4 "What ends a quest": the queue, the budget, the operator, infrastructure — never the frontier's shape (§2.5) |
| A five-kind phase set, frozen at ratification (v1 §2.1) | Superseded | I01 DR-23, DR-24, DR-25, DR-26, DR-32: eleven kinds, three retired; the mode kinds and `remediate` (§2.2) |
| Row order as priority with the wildcard rows FIRST — the stop rows ahead of the succession rows (v1 §2.2 rule 1, §12 P-PRIO) | Amended | I01 DR-26 (the I21 reorder law): every `any-*` row BELOW every specific row; first match stands (§2.3, §3.2) |
| The design copy of the two tables as the law — a 27-row twin that the prose merely accompanies (v1 §1, §2.2, §6.1) | Retired | R-7 (2026-12-05): the law is the seeds; the copy is a byte-pinned record with three path-resolving readers (§4.1) |
| The decompose exit as a bare counter — every staged source mined, and questions the corpus cannot answer never gate it (v1 §3, §9.1) | Superseded | I01 DR-29, DR-31: the unmined row stays as the structural backstop under the coverage gate; the build loops on `v_unbuilt_chapters` (§2.1) |
| The entry edge from the phase-less state straight into decompose (v1 §2.2's succession core) | Superseded | I01 DR-24, DR-26: the entry rows hand off to the mode's kind and the briefing binds `decompose` round 1 (§2.1); BACKLOG D14 records the mint |
| The re-entry laws — the mass floor opening from both the decompose and descent tails, the one-way law reversed, decompose re-entry from a drained frontier (v1 §2.2) | Retired | The kinds that carried them are retired (§2.2); their rows are dead law until the Retire entry (§2.3) |
| Agenda documents as non-citable direction, shut out of the decompose gate by schema (v1 §8; R-003) | Retired | BRIEF §6 L1, §9; the R-003 amendment (2026-11-28); I01 DR-29; I02 DR-19: role is provenance, every staged source is citable (§2.4) |
| The finisher's exemption from the phase cap — two reserved slots (v1 §5, DR-06) | Amended by the machine | `phase_runner.rb`: no finisher `phase_cap` row exists; a finisher at the cap takes the loud fallback pause (§2.6) |
| A refused boundary as an immediate stop — `graph_invalid → stopped`, the one unroutable stop (v1 §3, §5, DR-11) | Amended | I01 DR-32; BRIEF §6 L8: `remediate` first, bounded at four consecutive rounds; stop-loud is the fifth refusal (§2.9) |
| The transcript ceilings as bytes — a 450,000-byte warning and a 496,000-byte hard wall (v1 §6.1) | Superseded | I04 DR-14: the bound is the token fraction of the usable window — 0.9 warns, 1.0 ends and routes (§2.8) |
| Model routing as a law of profiles — seeders, closers, a cheap local builder and a remote writer (v1 §7) | Retired | DR-05 as history; the machine reads `model_config[kind]` and nothing else (§2.12) |
| The `gates` block as the guard vocabulary (v1 §3) | Superseded | `GuardValues#resolve` is the vocabulary; the block's `transcript_bytes` is gone and its per-phase additions are the table's rows (§3.3) |
| Overlays as a table of PoC overlay rows shipped as examples (v1 §10.2) | Superseded | `process_config["overlays"]` entries — an operator's config, never seeded rows (§2.11) |
| The retry metric as the greater of sessions minted and launches (v1 §3) | Superseded | SR-08's 2026-11-28 calibration: `phases.attempt_no`, the one-writer ledger of honest failures — session churn never counts (§2.7) |
| Consequence enforcement, tripwire predicates, the qualification ladder, the runner and console wiring — deferred to ENTRY 7 and ENTRY 8 (v1 §14) | Landed elsewhere | I07 (the verification machinery, the tripwires, the ladder) and I08 (the worker, the event stream, the console) as built; I04 DR-14 the wall (§1) |
| The phase attempt as counting every minted session; the cap as env-frozen (v1 §3, §6.2) | Superseded | The cap is a config field re-read at every boundary; `attempt_no` the metric (§2.7, §2.13) |

**Sources:** v1 DESIGN §1, §2, §3, §4, §5, §6, §7, §8, §9, §10, §12; DR-01, DR-03, DR-05, DR-06, DR-11; I01 DR-23, DR-24, DR-25, DR-26, DR-29, DR-31, DR-32; I02 DR-19; I04 DR-14; BRIEF §2, §4, §6, §9.

## 6. Open

BRIEF §10 carries the named-but-unruled questions. Those that touch the process, in the BRIEF's words, with the owner of the fix where it is not I06's:

- **D14 — the `decompose` r1 mint** (BACKLOG D14). A fresh quest runs exactly one agenda round and enters its mode's kind; the residual is the operator's option — the round-one mint reads `quests.mode` directly, no agenda round, the briefing binds a work-kind row. It resolves with the Retire entry; this document states the mint as it runs (§2.1).
- **The Retire entry**: the three legacy kinds' rows, codebook rows and SR-09..14 leave the seeds, with D14. Precondition: export the Ruby quest (`99173bc4`) and the truth quest (`8d243ae9`) — a filesystem dump and a tarball, no tooling — ruling (b). Until then the catalog carries the three kinds, unreachable (§2.2), and the six rules ride the catalog unread (§2.7).
- **The briefing over-produces.** It carries its exhaustive baggage: many chapters and questions even on a narrow prompt, which sets up long autonomous sessions rather than the interactive process stage 2 intended. The fix is codebook and skeleton work (a thin skeleton widened by proposal): the codebook rows are this component's (§2.10), the briefing surface I08's — ruling (d).
- **D21 — depth's budget exit** (BACKLOG D21; R-6 F1). The BRIEF §4.2 depth row reads "budget → the operator"; the landed table routes a `corroborate` budget crossing to `synthesis` through the wildcard (§2.5). Since I21 the fix, if the operator wants a pause, is one row of DATA above the wildcard block — the operator's call; this document states the machine.
- **D29 (3) — whether depth should also loop on unmined sources.** DR-29's unmined row names report alone; a depth quest with every chapter built hands off to `corroborate` with unmined sources. Not ruled (ruling (3) says "depth gets the coverage loop"); an open design question, not a defect (§2.1).
- **Breadth's and library's terminus — CLOSED 2026-12-06 (R-13; ENTRY 4b `budget-enforcement`).** The three budget lines enforce for every quest and every mode (§2.5, §2.7), so `explore` and `survey` reach `done (budget)` by default — their declared terminus is now the machine's. ONE gap stays open, and it is the LOOP's, not the table's: `LoopDriver#boundary_checks!` pauses at the FM-17 turn-boundary ceiling (a session's llm tokens against `quests.token_budget`) before any phase boundary runs, so a TOKEN crossing observed inside a session pauses the quest and never reaches the mode's row — the terminus is real for every crossing the boundary sweep observes, and a token crossing that happens mid-session waits for the operator's raise-and-resume. That pause is FM-17's declared law (the loop's, I04's), not a table defect; the web-call and spend lines have no pre-table reader. The loop's stop law is ENTRY 5's to state ([I04 §2.9](../I04-agent-loop/DESIGN.md#29-the-context-wall-and-the-turn-cap--the-window-is-the-bound), whose DR-09 owns the advisory-versus-hard posture); carried to the operator's list.
- **The finisher at the phase cap** — DR-06's exemption is unbuilt. The machine pauses a finisher that crosses `quest.max_phases`; the operator resumes with a raised cap (§2.6). Whether the reserve is built — a finisher `phase_cap` row — or the archived decision is re-graded is the operator's; until then the pause is the reserve. **Closed 2026-12-06 (R-13, item 2):** left as-is; the cap pause is the reserve; the finisher redesign is post-arc.
- **The mirror — CLOSED 2026-12-06 (R-13, item 1):** no twin — the artifacts stay the byte-pinned November record. R-7 left it open: restoring `artifacts/transitions.tsv` and `artifacts/stop-rules.tsv` as a byte-identical mirror of the seeds would have re-pointed the census test's design-copy order case (`test_the_design_copy_keeps_the_p_prio_order` in `test/design/transitions_census_test.rb`, a Ruby test outside a docs lane), carried I07's SR-15 and SR-16 pairs through its checker's own amendment path (`AMEND SR-15`, `AMEND SR-16` in I07's `DECISIONS.md`), and rewritten the I08 consumption map's I06 rows for the live pairs — 24 when that item was written, 25 since ENTRY 4b added `decompose / budget_exhausted`. The record stays byte-pinned (§4.1).
- **I08's minimum derives from the record — CLOSED 2026-12-06 (R-24; ENTRY 7 `design-v2-app-architecture`).** This item described the checker's step 4 as this edition found it: 16 pairs read off `artifacts/transitions.tsv`, so the derived minimum followed the November table. ENTRY 7 re-pointed that step at `config/db/seeds/transitions.tsv`, so the minimum now follows the law of record — 25 distinct pairs against the record's 16 — and `check-consumption.sh` is GREEN at a minimum of 224.
- **I07's threshold parity reads the record** — bytes against fractions: `check_pair SR-15 450000` and `SR-16 496000` match the record's defaults while the seeds carry 0.9 and 1.0; I07's edition repaired it through its own amendment path — `AMEND SR-15` and `AMEND SR-16` under DR-04, dated 2026-12-06, consulted by I07's own checker's step 4 (§4.1).
- **`config/db/seeds.rb`'s row-count comment — CLOSED 2026-12-06.** The loader's header said "50 rows" through five table generations; it now states 62, the count this document states (§2.3). A code comment, but one that sat in the file this entry amended.
- **The drained map — CLOSED 2026-12-06 (I01 DR-34; ENTRY `library-builds-the-queue`).** This list carried no item for it because the corpus called the pause the design: `explore` and `survey` had two rows each — the `> 0` repeat and the budget terminus — and a drained queue with the budget standing matched nothing, so the loud fallback paused the quest and every resume re-stopped in two seconds (the live observation: quest `5730d954`, 2026-12-05, 15 claims against 10 chapters, seven chapters at zero, 52 sources staged and most unmined, the budgets untouched). The operator's ruling of 2026-12-06 made the empty queue a work instruction: the two kinds gained a BUILD exit (`survey-build`, `explore-build`), each directly below its repeat row, and their own `phase_cap → paused` rows; the two task texts stopped forbidding the queue's growth (§2.1, §2.3, §2.5, §2.6, §2.10). One residual risk is named, not closed: a round that widens nothing mints another round — the nets are the three budgets, SR-01 (now pausing for these two kinds), the 128-turn phase cap and the slow-stall rules.
- **The fidelity residue** (BACKLOG D28) — the 130-line design↔migration mismatch set and the artifacts' lag; Phase C's measured target. This component carries no DDL artifact (§4.2).

**Sources:** BRIEF §10, §4; BACKLOG D14, D21, D28, D29; DR-06; I01 DR-26, DR-29, DR-31, DR-34.
