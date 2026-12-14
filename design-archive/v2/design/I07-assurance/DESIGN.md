# I07 — assurance: DESIGN
> **Second edition — re-baselined 2026-12-06** from the November ratification and its ten decision records, under BRIEF v2. The first edition is archived byte-identical at `design-archive/v1/I07-assurance/` and is not required reading. Every leaf section names its sources. Where this document and the machine disagree, the machine wins.

This is the assurance component as it now stands: the guarantee map and the points at which each guarantee is actually enforced, verification as a continuous view and as a finisher phase, the conflict adjudication workflow with its four relations, thirteen tripwire predicates that signal and never act, the metric families and the `/metrics` exposition, the five blind spots and what measures each, and the model-qualification ladder with its durable carrier. It is written against the machine — `lib/kquest/queries/`, `lib/kquest/orchestrator/`, `lib/kquest/ui/`, `lib/kquest/tools/`, `slices/`, `app/`, the seeds and `config/db/structure.sql` — not against the November prose. `I07 DR-nn` resolves from [DECISIONS.md](DECISIONS.md), where each record is a two-line stub naming the section that states it; the full records are in the [archive](../../design-archive/v1/I07-assurance/DECISIONS.md). §5 lists what was retired; §6 what is open and whose question it is.

## 1. What this component is for

Assurance exists to make the BRIEF's honesty claim mechanical rather than aspirational: *fabrication cannot happen for free, or silently, because every claim has a return address — which span, which fetch, which session, which phase.* Its job is to make "findable and attributable" a property a reader can audit, and where a guarantee is only behavioural or simply absent, to carry a label that says so instead of coverage that pretends. The guarantee map is the component's instrument (§2.1): every guarantee gets a named layer, a named piece of evidence, and one of three honest labels. The discipline is the product; this document makes the discipline watchable.

Assurance is **not** the enforcement machinery. The three zeros are computed by the phase boundary and by nothing else; the budgets are the loop's and the boundary's law; the stop rules are the phase machine's. Assurance **reads** those surfaces and reports on them — it is where the machine's honesty is made legible, not where it is imposed. Nor is it the loop (I04 owns the turn cycle and the walls), nor the phase machine and the transition law (I06), nor the app surfaces and the event envelope (I08). It asserts no DDL: the tables and views it reads are I01's and I02's, named here and never redefined — `claims`, `evidence`, `evidence_edges`, `sources`, `sessions`, `tool_calls`, `usage_events`, `phases`, `frontier_entries`, `conflicts`, `conflict_sources`, `cap_records`, `ladder_passes`, `v_path_status`, `v_claim_closure`, `v_unmined_sources`, `v_canonical_claims`, `v_quest_graph_fingerprint`.

Three boundaries are worth stating because they are the component's honesty:

- **It takes no consequence.** No tripwire transitions a phase, kills a session, throttles spend or blocks a write (§2.5). Signals are observations; the machine acts on budgets and stop rules, which are other components' law.
- **It adjudicates nothing by machinery.** A conflict is ledgered, hypothesized and cross-examined; the spot check's mechanical half proves a byte range slices cleanly out of the snapshot, and the *reading* stays a judgment. Nothing here decides whether a source is true (BRIEF §7, UNTOUCHED).
- **It counts what was never seen.** The blind spots (§2.7) are coverage accounting, not defects: an unmined source, an uncited claim and an aging need are the complement of the guarantee map, and they are measured rather than assumed away.

**Sources:** v1 DESIGN §0 (the defensible claim), §1 (scope and method), §2.7 (the deferrals); v1 DECISIONS preamble; BRIEF §7 (the honesty ladder), §4.4, §6 L7, L8, L12, L17, §11.

## 2. The design

The component has seven moving parts, and two of them are one subsystem seen from two sides: verification is a **view** that grades the graph at every instant, and a **finisher phase** that audits it before the quest may complete. The rest are the guarantee map, the conflict ledger, the tripwire catalog, the metrics, the blind spots and the qualification ladder.

### 2.1 The guarantee map as it stands

BRIEF §7 states three levels, and the second edition adds what November did not have to: **where** each enforced guarantee is enforced. The distinction is not bookkeeping — the 2026-12-05 operator amendment (R-5) moved the three-zeros guarantee from the claim's write to the phase boundary, and a document that still said "enforced at write" would be describing a machine that does not exist.

| Level | What holds | The enforcement point |
|---|---|---|
| **Enforced** | No claim without a verbatim span. The three zeros are computed at **every phase boundary** and shown as enforced; `unreferenced > 0` routes the work to a bounded `remediate` round (BRIEF §6 L8). | **The phase boundary.** `evaluate_boundary` sweeps `bare_claims`, `unreferenced` and `dual_arm_claims` before the stop rules and before the transition table; a violation fires `graph_invalid`, and the transition row at ordinal 55 routes to `remediate` while `v_remediate_streak < quest.remediate_max_rounds` (4), else the stop-loud row at ordinal 56 (BRIEF §7, amended 2026-12-05). |
| **Enforced** | No span without a fetched source on file. | **At write time**, on the tool surface: `evidence_add` refuses an anchor that does not resolve to a fetched snapshot, and the schema's conditional citable FK refuses an agenda source as evidence (I01, I05). |
| **Enforced** | Every citation in a bound report resolves mechanically. | **At bind time**: the binding pass re-resolves every inline ordinal, and the `synthesis / phase_complete` row's guard carries `citation_coverage` (I02, I06). |
| **Reduced** (behaviourally) | Misreadings and cherry-picking — rarer and catchable, never impossible. | The view's grades and rival sets (§2.2), the finisher's four sweeps (§2.3), the conflict workflow (§2.4), the thirteen signals (§2.5), the blind-spot metrics (§2.7). |
| **Untouched** | Whether the sources themselves are true; adversarial poisoning of sources; the logical validity of a derivation. | No surface claims these. The machine's honesty here is recording the hole — `residual-uncertainty` with its search trail — not filling it. |

**The three failure modes are the standing agenda**, not a solved problem, because each survives all write-time enforcement:

1. **Quote-mining** — the claim faithfully cites a span it misreads. Detection surface: the finisher's stratified spot check re-reading the evidence against the snapshot (§2.3), the view's rival set (§2.2) where a contrary span is on file, conflict-ledger review. Never write-enforceable — REDUCED, catchable.
2. **Provenance ≠ truth** — the span matches the fetch and the fetch is on file, and the content is garbage. Detection surface: the finisher's provenance review by source role, refusal-with-trail, `residual-uncertainty` typing with the search trail on the books. UNTOUCHED at the machine level.
3. **Cherry-picking** — the favourable line cited, the contrary line un-logged. Detection surface: the conflict workflow and ledger (§2.4), the blind-spot counts (§2.7), citation-coverage sweeps at the boundary. Behavioural, never write-enforced — REDUCED.

**The layer-by-layer exposure** is where the map stops being a slogan: each layer below enforces what it can and is honestly labelled on the three modes it cannot see.

| Layer | What it enforces mechanically | Quote-mining | Provenance ≠ truth | Cherry-picking |
|---|---|---|---|---|
| **Storage / schema** (I01) | The span is byte-exact against a fetched snapshot; citable-only anchoring; offset bounds; URN identity; the derivation tree is acyclic and single-arm | UNTOUCHED — the schema proves the span exists, never that the reading follows from it | UNTOUCHED — a mis-saved paper anchors as legally as a true one; the schema certifies the fetch, not the world | UNTOUCHED — a faithful quote from the favourable half of a page passes every constraint |
| **Tool surface** (I05) | Refusal-that-teaches on every malformed write; span-copy discipline; fused atomic forms; `status=gate` parity; the four legal edge relations | REDUCED — span-copy discipline and a per-evidence reading force a second look | UNTOUCHED | REDUCED — source-role law removes one systematic surface; the tool cannot see what the model chose *not* to cite |
| **Process / phase gates** (I06) | The closure contract's three zeros at every boundary, the coverage gate's hand-off, the budgets, the stop rules, never-reportless exits | UNTOUCHED at the gate — closure is structural, not semantic | UNTOUCHED | REDUCED — frontier mass and re-entry keep unresolved mass on the books, so a question cherry-picked away stays visible as open mass |
| **Cross-quest hub** (I02) | Divergence is detected, never prevented: the same canonical text with conflicting typed terminals coexists and is flagged | REDUCED — a re-derivation in a second quest typed differently is a recorded disagreement | REDUCED — conflicting sources surface as terminal-type divergence or non-support edges | REDUCED — the hub makes the same text's treatment across quests comparable |
| **Runtime loop** (I04) | Transport honesty, retry classes, exactly-one telemetry hook, the context wall, seed variation | — | — | — |
| **Assurance** (I07, this) | WATCHABLE: thirteen executable predicates, metrics with units, five measurable blind spots, a durable ladder carrier | REDUCED — the spot check and the rival set | UNTOUCHED — the machine records the hole, it cannot verify the world | REDUCED — the blind-spot counts and the conflict workflow |

**Sources:** v1 DESIGN §1.1–§1.3; BRIEF §7 (the ladder as amended 2026-12-05, R-5), §6 L7, L8, L12, L17; `phase_runner.rb#evaluate_boundary`, `boundary_read`, `zeros_exempt?`; `config/db/seeds/transitions.tsv` ordinals 55–56; `config/db/seeds.rb` (`quest.remediate_max_rounds` = 4); `evidence_add.rb`; `design/I01-core-model/artifacts/schema.sql`; DR-01.

### 2.2 Verification, first half — the view

BRIEF §6 L12 has two halves and the first is continuous: *the view is reality and grades every claim at every instant*. The machine's answer is one reader, `Kquest::Queries::ClaimGrade`, and nothing else re-derives a grade.

**Seven grades, first match wins.** The order is the decision, and it is frozen:

| Grade | Test |
|---|---|
| `residual` | `terminal_type = 'residual-uncertainty'` — recorded, not solved |
| `open` | no terminal and not path-closed, **or** zero channels (a closure that reaches no source is closed in form, unwarranted in fact) |
| `circular` | ≥ 2 sources and exactly one channel — the witnesses collapse into one through a declared `derives-from` / `same-sphere` reference |
| `established` | a terminal claim on one channel — its own anchor closes it; the claim reads as a *report* of what the anchor says |
| `single-source` | a derived, path-closed claim on one channel — closed, one witness: judgment withheld |
| `synthesis` | path-closed with derivation kind `synthesis` on ≥ 2 channels — coherence-warranted, comparative only |
| `independent-attested` | ≥ 2 channels — the burden shifts to the denier |

**The channel law** is the count that carries the weight: a `derives-from` / `same-sphere` member collapses into the channel of the source it references, in either direction; a cycle is one channel; an undeclared source (`unknown`) stands apart. Independence is never assumed and never collapsed — N derivative copies carry the weight of one witness, never N (BRIEF §6 L7). The row reports **three** channel counts — `channels` (the leaf walk union the root's own `supports` sources), `leaf_channels` (the leaf walk alone, the depth queue's convention) and `own_channels` (the root's own anchors) — so the difference between the two conventions is visible on the row rather than hidden in a choice.

**The rival set** rides every row: each non-`supports` edge on the claim — `contradicts`, `undercuts`, `explains-away` — with its relation, evidence id, truncated reading, source and byte coordinates. A claim with a rival is not thereby wrong; it is a claim whose refutation is on file and named.

The query is **read-only by law** and is consumed by two surfaces and one query: the reports page (`slices/reports/actions/report_show.rb`) renders the rollup, the per-chapter counts and the audit pane; the frontier inspector (`slices/graph/actions/frontier_index.rb`) renders the per-chapter grade counts over the effective chapter↔claim association; `Kquest::Queries::SurpriseSample` takes the grade query's rows rather than re-deriving them.

**The surprise sample** is the view's audit pane, and its law is deterministic: `PER_CHAPTER = 5` rows per chapter, drawn from a pool of `established`, `independent-attested` and `synthesis` claims — the ones an operator would otherwise trust — ordered by

1. **contested first**: a non-`supports` edge sits on the claim;
2. then the **fewest channels at the highest grade**, ranked `synthesis`, `independent-attested`, `established`: a structure or a multi-line reading on thin warrant is the finding most worth grounding;
3. then the **greatest cosine distance** from the chapter's intent (`chapter_claims.cosine` is a distance; a claim with no cosine sorts after every measured one);
4. then the **seed**, `md5(quest_id ‖ claim_id)` — deterministic on the quest, no wall clock, no row order, no model judgment.

Each chapter reports `warranted` (the pool) and `sampled` (the rows), so a chapter with fewer warranted claims says so rather than truncating silently — the "showing N of M" law — and each row carries its reason on the row (`contested — N rival spans`, or `grade on N channels`). Each sampled row's warrant spans are the claim's own `supports` evidence first and then its terminal leaves', capped at `SPANS_CAP = 6` with `spans_total` carrying the honest count, each with byte coordinates and source urn.

**Trace-back** is the existing door, not a new one: `GET /quests/:quest_id/graph/evidence/:evidence_id/span` serves the snapshot slice those byte coordinates name. Nothing in the pane re-derives a slice.

**Sources:** `lib/kquest/queries/claim_grade.rb` (`GRADES`, `grade_for`, `by_chapter`, the `channels` / `leaf_channels` / `own_channels` rows, the `rivals` CTE), `lib/kquest/queries/surprise_sample.rb` (`PER_CHAPTER`, `SPANS_CAP`, `POOL`, `GRADE_RANK`, `rank`), `lib/kquest/queries/citation_ancestry.rb`, `slices/reports/actions/report_show.rb`, `slices/graph/actions/frontier_index.rb`, `slices/graph/routes.rb` (the span door), `lib/kquest/ui/claim_grades.rb`; BRIEF §6 L7, L12, §4.4; DR-02.

### 2.3 Verification, second half — the finisher

The second half of L12 is *final*: a `verification` phase runs before a quest may complete, and it is the clerk re-checking the exhibits. `Kquest::Orchestrator::VerificationPhase#run` performs four sweeps and lands one result object.

| Sweep | What it does |
|---|---|
| **The dangling-leaf walk** | `Queries::DerivationPaths#dangling_leaves` over the whole graph: walk nodes that satisfy nothing — no terminal, no further derivation, no open frontier. The contract is zero rows; any row is a finding corrected **in-phase**. |
| **The stratified spot check** | Sized from the `tool_config` row `verification.spot_check_n` (**20**), drawn with a recorded seed, stratified across **need bands** (`high`, `mid`, `low`, `unlinked`, banded by the evidence's claim-side frontier mass) and across **sources** — a source may contribute no more than `⌈n/|S|⌉ + 1` picks globally, so it cannot double-dip through two bands. |
| **Conflict review** | Every `conflicts` row for the quest with its `resolution_hypothesis`, listed as findings for the phase's attention. |
| **Provenance review** | The corpus counted by source role — surfaced, never adjudicated by machinery. |

The spot check's **mechanical half** is precise and deliberately narrow: the unit is one evidence node, and the check proves the cited byte range is in bounds and slices cleanly (a valid UTF-8 slice of a valid UTF-8 snapshot is aligned) from the blob read through the one canonical snapshot read. A bad range is a finding — quote-mining's measurable half. Reading *fidelity* is not claimed by this half; that is the phase's judgment job, and saying so is the point.

`clean = dangling.empty? && spot["findings"].empty?` lands in `phases.result["verification"]`. The sampler is seed-first and pure — the same rows and the same seed yield the same picks, and the seed plus the sampled evidence ids land in the result, so an audit is reproducible.

**The terminal-artifact law.** `mark_phase!` refuses to mark a finisher phase `complete` without its terminal artifact, and raises **before any write**: for `verification`, the current row's result must carry the `verification` key (re-read from the database, never a stale in-memory hash); for `synthesis`, a standing report version with `bound_at` set must exist. A refused call becomes a resumable failed attempt carrying the message in its note — a complete finisher phase never relaunches, so the wedge closes at the write.

**What "verification failed" means now**, in the boundary's own order:

| State at a `verification` boundary | What routes |
|---|---|
| The three zeros are **red** | `any-phase graph_invalid` fires (ordinal **55**) → `remediate`, while `v_remediate_streak < quest.remediate_max_rounds` (4); past the cap the stop-loud row applies (ordinal **56**) → `stopped`. |
| Zeros **green**, `verification_clean` false | The `verification / phase_complete` row's guard fails and **no row applies** → the loud fallback pause (`fire_unmatched_pause`). This is the rework pause, and it is loud by construction: an unmatched boundary never proceeds silently. |
| Both green | `verification / phase_complete` → `quest-done`. |
| A finisher's budget crossing | `any-finisher-phase / budget_exhausted` (ordinal **61**) → `paused`: the operator disposes, and a finisher is never reportless (BRIEF §6 L14, L6). |

The catalog also holds a `verification / verification_failed` row → `paused` with the `rework-pause` exit, and the console renders a rework menu on a note carrying that token. **No code path in `lib/`, `app/` or `slices/` emits that event today**: the console's trigger reader is the only reader, and the pause above is reached by the unmatched-boundary fallback rather than by this row. It is recorded in §6.1, not repaired here.

**Sources:** `lib/kquest/orchestrator/verification_phase.rb` (`run`, `path_check`, `spot_check`, `self.sample`, `BANDS`, `conflict_review`, `provenance_review`), `phase_runner.rb#evaluate_boundary`, `#mark_phase!`, `#terminal_artifact?`, `#fire_unmatched_pause`, `lib/kquest/queries/derivation_paths.rb`, `config/db/seeds.rb` (`verification.spot_check_n` = 20, `quest.remediate_max_rounds` = 4), `config/db/seeds/transitions.tsv` (ordinals 45–47, 55–56, 61), `lib/kquest/ui/console_menus.rb`; BRIEF §6 L8, L12, L14, §4.4; DR-01, DR-02.

### 2.4 The conflict adjudication workflow and its four relations

The courtroom frame is the workflow's shape, and the mapping is exact rather than decorative:

| Courtroom | kquest | Carrier |
|---|---|---|
| deposed witnesses | the fetched corpus, immutable snapshots | `sources` + snapshots |
| sworn testimony excerpt | an evidence node: a verbatim span, one source | `evidence` |
| the contention being weighed | a claim, typed by how it can be settled | `claims.terminal_type` |
| verdict classes, including "dismissed for lack of evidence" | the typed terminals, including `residual-uncertainty` | the typed-terminal law |
| precedent chains | `derives_from` edges | `claim_derivations` |
| cross-examination with the examiner's theory | conflict + resolution hypothesis | `conflicts.resolution_hypothesis` |
| the docket | the scored frontier | `frontier_entries` |
| the verdict, cite-bound | the standing report, mechanically bound | `report_versions` + `report_citations` |

**The vocabulary is four relations**, and this is the fact November's prose understated. The schema CHECKs `relation IN ('supports', 'contradicts', 'undercuts', 'explains-away')`, and `evidence_add` accepts all four. Two consequences follow, and both are law here:

- **Detection reads all four.** The grade query's rival set collects every `contradicts`, `undercuts` and `explains-away` edge, and the surprise sample ranks a claim with any rival first. An undercut is therefore gradeable and contagious to the sample.
- **The read side lags.** `lib/kquest/tools/neighbors.rb` and `lib/kquest/queries/neighborhood.rb` both carry `LEGAL_RELATION_TYPES = %w[derives_from supports contradicts]`, so an `undercuts` or `explains-away` edge is writable, gradeable and **invisible to `neighbors`**. This is recorded in §6.1 with its owner; it is not repaired here.

**The ledger's shape** is prior law: `conflicts` carries the claim, the divergence text, the examiner's `resolution_hypothesis` and the session that wrote it (the return address), and `conflict_sources` is the junction — primary key `(conflict_id, source_id)`, a citable-only conditional foreign key, `ON DELETE CASCADE` from the conflict.

**The honest floor.** The schema comment and the November design both say "≥ 2 distinct sources per conflict by construction". Measured at the base, that floor is **not enforced**: the only non-test creation path is `slices/graph/actions/conflicts_create.rb`, whose `resolve_sources` returns `[]` for an empty urn list, and the transaction then writes a conflict with zero `conflict_sources` rows and no error. The junction *can* hold two sources; the creation path does not require them. Recorded in §6.1.

**Detection → ledgering → hypotheses → cross-examination.** Three surfaces feed the ledger: `contradicts` edges written during descent; the hub type-divergence predicate (the same canonical text with conflicting typed terminals across quests — divergence is a signal, adjudicated in the source quest); and the finisher's spot-check findings. A conflict is ledgered per detected disagreement. The hypothesis is the examiner's theory of *why* the sources disagree — different windows, measures, samples or populations — and it is a commitment the next cross-examination tests, never a verdict. Cross-examination schedules the test: targeted fetches, re-reads of the deposed corpus, or a derivation that reconciles the disagreement. Outcomes: the conflict resolves into typed claims, or it is adjourned and the unsettleable is typed `residual-uncertainty` with the conflict and its hypothesis still on the books. Conflicts are never averaged away; dissent is data.

**Sources:** v1 DESIGN §3 (the courtroom frame); `design/I01-core-model/artifacts/schema.sql` (`ck_evidence_edges_relation`, `conflicts`, `conflict_sources`), `design/I02-cross-quest/artifacts/schema-i02.sql` (`v_canonical_claims`); `lib/kquest/tools/evidence_add.rb` (`EVIDENCE_RELATIONS`), `lib/kquest/tools/neighbors.rb`, `lib/kquest/queries/neighborhood.rb` (`LEGAL_RELATION_TYPES`), `slices/graph/actions/conflicts_create.rb`, `lib/kquest/queries/claim_grade.rb` (the rival set); BRIEF §6 L7, L17, §10; DR-03.

### 2.5 The thirteen predicates, signal only

**The law is one sentence and it has two halves**: a tripwire DETECTS and SIGNALS, and it never acts. The catalog is executable SQL — thirteen `CREATE OR REPLACE VIEW tw_*` predicates in `artifacts/tripwires-i07.sql`, pasted into the migration that lands them, with `tw_size_ceiling` replaced in place by the token migration. A view, not a procedure, is the argument: a view has no side effect available to it, so "never transitions, never kills" is structural rather than a promise about code discipline.

**The poller.** `Kquest::Orchestrator::AssurancePoller` evaluates the thirteen by name (`PREDICATES`) on the cadence `assurance.poll_interval_s` (**30 s**), hosted by the launcher's heartbeat as **one global pass** over live quests — because `tw_hub_divergence` and `tw_fingerprint_drift` are cross-quest predicates that a per-quest host would double-fire. Each fire publishes one `assurance_alert` onto the owning quest's stream, with the predicate id and its key columns; the two cross-quest predicates also land on the owning user's global stream. Dedup is in-process: each `(predicate, row)` fires once per poller lifetime, so a restarted poller re-fires and the alert surface dedupes by id. The poller is SELECT-only over the views — it never mutates `quests`, `phases` or `sessions`.

**The fixture law.** A tripwire that fires on clean data is a defect, so every predicate carries a seeded firing fixture **and** a clean counter-case, and `artifacts/check-tripwires.sh` self-verifies both: it applies the catalog and its fixtures to a scratch database and prints a fire/quiet verdict per predicate, failing unless all thirteen read `FIRES` and the counter-cases stay quiet.

**The catalog.** Every row's threshold is either a stop-rule value shared with I06 or a calibrated non-SR value with its own provenance; none is invented.

| Predicate | Detection | Threshold, and its provenance | Signal action |
|---|---|---|---|
| `tw_wedge` | a session that still claims to be live (`ended_at IS NULL`) whose durable event ledger has been silent longer than the stall window — the harness lost track, not the process | SR-18's 1200 s window (`engine.slow_stall_window_s`) | `assurance_alert`, carrying `last_tool`; "no tool result ≠ no process", so never infer child death from a missing result. If the operator stays absent past SR-19's 3600 s band, I06's `slow_stall_unattended` row (ordinal 58) pauses the quest — this predicate still transitions nothing |
| `tw_slowstall` | a live session whose ledger is *flowing* (≥ 1 event in the window — wedge's inverse signature) but whose window payload is under the growth line | SR-17's 100 bytes over SR-18's 1200 s window | `assurance_alert` only; a slow local model is expected pace and never a kill |
| `tw_size_ceiling` | a session whose context-token peak has entered the ceiling band of the provider-derived window (`context_window − max_tokens`) | the two window fractions — SR-15 at 0.9 (warn) and SR-16 at 1.0 (hard) — with the keys `llm_providers.ceiling_warn_tokens` and `llm_providers.ceiling_hard_tokens`; the live view compares `sessions.context_tokens_peak` to `window_tokens` | `assurance_alert` with `band` in the payload; the band's runtime handling is I04/I06 law, never this predicate's |
| `tw_churn` | a run of ≥ 10 consecutive failed tool calls in one session: the ledger flows, the results are refusals | 10 — the quest-3 dedup-search-cap law, calibrated against the measured maximum burst width of 8 | `assurance_alert`; in-band teaching refusals are the designed mechanism, so the loop keeps running |
| `tw_rotation` | a phase attempt beyond the retry cap while the phase is still unfinished — the quest cycling attempts without landing | SR-08's cap of 3, fired at `attempt_no > 3` | `assurance_alert`; the pause at cap exhaustion is I06's transition row |
| `tw_empty_storm` | ≥ 3 usage rows in one phase attempt with input billed and output zero | SR-08's 3 (three consecutive empties exhaust an attempt by the measured default) | `assurance_alert`; FM-01 is retryable with a fresh seed |
| `tw_repetition` | ≥ 3 consecutive byte-identical tool calls (same tool, op and args) in one session | 3, past the transport-retry caps (FM-05/06/08), so a legal bounded retry stays quiet | `assurance_alert`; prevention is I04's seed-variation law |
| `tw_missing_spend` | an ended session that made tool calls and recorded no `llm` usage row — spend would silently under-record | existence, not a threshold; scoped to ended sessions so a live first turn cannot false-positive | `assurance_alert`: a ledger defect, never a model defect |
| `tw_cache_wall` | ≥ 3 high-context turns in one session with `cache_read_tokens = 0` — above the effective wall every turn re-prefills the full prefix | `input_tokens >= 205000` (FM-24's measured effective wall) and count ≥ 3 (the FM family's alert default) | `assurance_alert`; the operator re-routes, the predicate never does |
| `tw_shape_storm` | ≥ 3 calls in one session refused for `unknown_tool` or `tool_arguments_failure` — designed self-correction that is not landing | 3 (`unknown_tool_alert_at`, FM-12; `dropped_chunk_alert_threshold`, FM-14) | `assurance_alert`; a stuck model, not a bad call |
| `tw_context_blowout` | ≥ 3 `non_sliced_read` refusals in one session — the teaching not landing | 3, the FM family's alert default; the near-miss fixture pair at 2 proves the quiet side | `assurance_alert`; the fix is behavioural (prompt or overlay) |
| `tw_hub_divergence` | hub entries whose `(user, canonical text)` carries more than one distinct non-null `terminal_type` | none — divergence is exact, not calibrated; a typed entry beside an unterminated one does not fire | `assurance_alert` on the quest stream **and** the user stream; the follow-up is the conflict workflow (§2.4) |
| `tw_fingerprint_drift` | any pinned graph fingerprint that no longer equals the live one — two pin kinds, report versions and archive events | none — drift is exact inequality | `assurance_alert` with `pin_kind` on the quest stream **and** the user stream; a drifted archive pin is information, not a violation |

**The contrast with the budgets is law, and it is the difference between an observation and a frontier.** The three `quest.*` budget lines are a frontier the machine **acts on**: a crossing routes by mode at the boundary — breadth and library to `done (budget)`, a report-bearing work phase to synthesis, the build and a finisher to the operator — and the machine re-reads the lines at every boundary (BRIEF §6 L14, I04 §2.8/§6.1, I38). A tripwire is the opposite kind of object: the poller reads a view and publishes a signal, and no transition, kill, throttle or refusal is reachable from it. Both are honest instruments; conflating them is how a signal quietly becomes a policy nobody ruled.

**Sources:** `design/I07-assurance/artifacts/tripwires-i07.sql` (the thirteen `CREATE OR REPLACE VIEW tw_*` predicates and their threshold comments), `artifacts/check-tripwires.sh`, `artifacts/check-coverage.sh` step 3; `lib/kquest/orchestrator/assurance_poller.rb` (`PREDICATES`, `CROSS_QUEST`, `DEFAULT_INTERVAL_S`, `fire_key`, `publish_fire`); `config/db/seeds.rb` (`assurance.poll_interval_s` = 30); `config/db/seeds/stop-rules.tsv` (SR-08, SR-15, SR-16, SR-17, SR-18, SR-19); `config/db/structure.sql` (the live `tw_size_ceiling`); `config/db/migrate/20261124000010`, `config/db/migrate/20261128143000_ceiling_tokens_gigatoken`; `design/I04-agent-loop/DESIGN.md` §2.8, §6.1; BRIEF §5 (the judgment-call bullet as amended 2026-12-06), §6 L14; DR-04, DR-07, DR-09, DR-10.

### 2.6 The metrics

The metric layer's law is **single-entry**: every family is a VIEW over the durable ledgers, never a second bookkeeping and never a new mutation surface. `Kquest::Orchestrator::Metrics` is a plain module that, given a connection and a user, produces the exact exposition text; there is no metrics gem.

| Family | Formula | Units | Provenance |
|---|---|---|---|
| `refusal_rate_session` | `count(tool_calls WHERE NOT ok) / greatest(count(*), 1)` per session | dimensionless ratio | the quest-2 refusal taxonomy |
| `refusal_class_census` | `count(*) GROUP BY error_class` per session and quest | calls | the quest-2 taxonomy classes |
| `empty_completion_rate` | `count(input_tokens > 0 AND output_tokens = 0) / count(*)` over `llm` usage rows per phase | dimensionless ratio | FM-01's empty-death cluster |
| `closure_economics_cost_per_class` | `sum(cost_usd)` attributed to the phase whose window contains the closure's `closed_at`, divided by the closures, grouped by `closure_type` (`fetch` / `internal` / `refusal`) | USD per closure | the D10 spend ledger plus the PoC closure classes |
| `cost_per_claim` | `sum(cost_usd) / count(claims)` per quest | USD per node | PoC economics, D10 |
| `cost_per_evidence` | `sum(cost_usd) / count(evidence)` per quest | USD per node | PoC economics, D10 |
| `mass_curve` | `phases.frontier_mass` at each boundary snapshot, in boundary order | mass points | the I01 mass law; the PoC arcs |
| `metabolism` | `evidence/source`, `claims/source`, web calls per fetch closure, web calls per internal closure | ratios | the R-018 measured constants |
| `spend` | `sum(cost_usd)`, `sum(input_tokens)`, `sum(output_tokens)` by session → phase → quest → user | USD and tokens | the D10 ledger |
| `transcript_audit_bytes` | `sum(octet_length(args::text) + octet_length(result::text))` per session | bytes | the L8 verbatim audit; a **lower bound** on the live transcript |
| `tripwire_fires` | the count of rows per `tw_*` view, reported only where positive | alerts | this component's catalog (§2.5) |

**The exposition** is `GET /metrics` in the watch slice: authenticated (a 403 without a user), `text/plain; version=0.0.4`, `# HELP` / `# TYPE` headers and one labelled sample line per value. Labels carry the tenancy ids — the recorded posture is that no unauthenticated internal-data surface ships day one, and scraper access is a gateway or allowlist decision at deploy.

Eleven families, not ten: the November table carried ten *rows* because `cost_per_claim` and `cost_per_evidence` shared one, while `Metrics.families` emits eleven named families. The table above follows the machine.

**One rollup, four readers.** The same `Metrics.families` feeds the endpoint, the dashboard's blind-spot panel, the costs page and the alerts page. Nothing re-derives a family.

**Reporting-only law.** No quota, throttle or lockout attaches to any family. The reason is recorded and it is a prior-law boundary: consequence machinery would reopen I03's per-quest embed-job attribution by its own revisit trigger, so it must be proposed as a decision record and never slipped in behind a metric.

**Sources:** `lib/kquest/orchestrator/metrics.rb` (`families`, `render`, `render_family`, each family), `slices/watch/routes.rb`, `slices/watch/actions/metrics.rb`, `app/actions/dashboard/index.rb`, `slices/quest/actions/costs_index.rb`, `slices/watch/actions/alerts_index.rb`; v1 DESIGN §5; BRIEF §6 L8, L17, §11; DR-08.

### 2.7 The blind spots

"What the agent never saw is measurable" (BRIEF §6 L17). Blind spots are **not** tripwires — nothing is wrong — they are the coverage complement to the guarantee map. Day-one scope is the five definitions below, and the retired part is that four are computed through the metrics families and the fifth through the cap-telemetry ledger; the November document deferred it to a later entry and the ledger landed instead.

| Blind spot | Definition | Units | What measures it |
|---|---|---|---|
| `unmined_citable` | staged, citable sources never anchored by evidence, per quest | sources | the `unmined_citable` metrics family over `v_unmined_sources` |
| `fetched_never_cited` | citable sources with zero evidence rows across the owning user's quests | sources | the `fetched_never_cited` metrics family, over `sources` minus the evidence set |
| `uncited_claims` | claims referencing zero evidence, their closure satisfied by the terminal or frontier arm | claims | the `uncited_claims` metrics family — the closure gate's bare-claims zero read at the metrics layer, which is a narrower object than the boundary's sweep and is disclosed as such |
| `aging_open_needs` | open frontier entries older than the age band | entries | the `aging_open_needs` metrics family; the band is **seven days, hard-coded in the reader** (`metrics.rb`), not a config key — stated because a reader who assumed a configurable band would be wrong |
| `capped_listing_overhang` | the rows that existed beyond what a capped listing surface showed: `sum(existed − cap)` where `existed > cap`, grouped by surface | rows | the **cap-telemetry ledger**, not a metrics family: `cap_records` is written inside the read's own transaction by `Kquest::Ui::CappedListing`, and `Kquest::Ui::CapRecords#overhang_by_surface` rolls it up for the dashboard panel and the frontier inspector's overhang badge |

The overhang's **deferral is retired**: the ledger, the writer and both surfaces exist. The metrics module's own header comment still says the tool-layer cap-telemetry family "does NOT land" — that comment lags its subject, and this document states the machine.

Nothing here is read back to throttle or block anything: the ledger is measurement.

**Sources:** `lib/kquest/orchestrator/metrics.rb` (`blind_spots` and the four families), `lib/kquest/ui/cap_records.rb` (`record!`, `overhang_by_surface`), `lib/kquest/ui/capped_listing.rb`, `app/actions/dashboard/index.rb`, `slices/graph/actions/frontier_index.rb` (the overhang badge); `config/db/structure.sql` (`cap_records` and its `ck_cap_records_*` checks); v1 DESIGN §6; BRIEF §6 L17, §7; DR-05, DR-09.

### 2.8 The model-qualification ladder

The ladder answers one question before a model is trusted with work: which rung of service has this model been *shown* to hold? Every rung mints its own scenario, runs the work through the **real** engine and the **real** tools — never a fake tool surface — and evaluates its gate.

| Rung | What it runs | The gate |
|---|---|---|
| `probe` | a sandbox probe on a fixed topic: one web search, a fetch-with-save, an anchored node write, a paragraph whose `[^1]` resolves | the search and fetch happened, the anchor resolves to the saved snapshot, and the citation binds |
| `smoke` | a scripted quest through the real harness | the fused writes land, the audit rows exist, the transcript is well-formed |
| `partial` | the smoke scenario plus mined evidence carrying typed terminals | the smoke gates plus the metabolism ratios inside the R-018 bands |
| `full` | the complete arc, riding the scripted-quest machinery | the full-quest gate, with the rung's `evidence_ref` recorded |

**The carrier is durable.** `ladder_passes` — migration `20261124000005_add_ladder_passes` — holds `model`, `rung`, `serving_stack`, `passed_at`, `evidence_ref`, `passed_by`, with `rung` CHECKed to the four values and a unique index `uq_ladder_passes_rung` on `(model, rung, serving_stack, passed_at)`. One row is written per passing rung; `evidence_ref` names the transcript, session and ledger ids the pass rested on, and `passed_by` is the operator identity argument. DR-06's deferral of this carrier is retired.

**The keyless law.** Without `--live` and its key path, a rung runs against the in-process mock wires and is a **machinery proof**: it proves the ladder executes, not that the model qualifies. The live leg loud-skips when the key is absent — never a silent pass, never a fabricated number.

**The routing rule stays reviewable.** No foreign key, no enforcement and no machine check ties `ladder_passes` to the model-routing map: the rows are evidence the routing-map editor cites. That is BRIEF §5's judgment-call pattern — the model proposes a qualification with provenance, the operator disposes — and it is the ladder's deliberate shape, not a gap.

**Sources:** `lib/kquest/orchestrator/ladder.rb` (`RUNGS`, the four rung methods and their gates, `record_pass!`, `METABOLISM`, `live_key_missing?`), `config/db/migrate/20261124000005_add_ladder_passes.rb`, `config/db/structure.sql` (`ladder_passes`, `uq_ladder_passes_rung`); v1 DESIGN §7; BRIEF §5, §6 L13, §10; DR-06.

## 3. Laws and invariants

### 3.1 The component's share of the nineteen laws

Assurance's own laws are four, and it carries three neighbours as readings rather than claims to enforce.

- **L7 — repetition is not corroboration.** The channel count is this component's central computation (§2.2): independence is a typed per-source field whose default is `unknown`, lines are counted by channels, and the derivation's kind is declared at the edge. The view does not assert independence; it computes what independence the graph declares.
- **L8 — integrity at the boundary.** The three zeros are computed at every boundary and shown exactly as enforced; a red boundary routes to a bounded `remediate`. Assurance reads that sweep and never performs it (§2.1).
- **L12 — verification is continuous and final.** The view grades at every instant; the finisher audits before completion (§2.2, §2.3). Both halves are live, and the "no verification phase" reading was superseded (§5).
- **L17 — derived-ness, no blind spots.** Every surface here is derived from the ledgers, every listing has principled ordering and a cap, and "what the agent never saw" is measured on the map (§2.6, §2.7).
- **L6 / L14 — termination and budgets** are the loop's and the phase machine's; assurance's share is the terminus *labels* it makes visible (`done (budget)` and the rework pause) and the explicit contrast in §2.5 between a frontier the machine acts on and a signal it does not.
- **L11 / L18 — the graph is the product; the lifecycle supports the work.** The report is a view and the view is read-only by law; the grade is a pure function of the graph at the instant of the read, stores nothing, and a re-opened quest's earlier reports are never touched.
- **L13 — durable state, audited calls.** Every count in §2.6 and §2.7 reads a durable ledger; nothing here keeps a second counter that could drift from the audit.

**Sources:** BRIEF §6 L6, L7, L8, L11, L12, L13, L14, L17, L18, §7; `lib/kquest/queries/claim_grade.rb` (the channel law); `phase_runner.rb#evaluate_boundary`; `metrics.rb`; `assurance_poller.rb`; v1 DESIGN §1.1.

### 3.2 What assurance can and cannot claim

**It can claim**: a grade for every claim at every instant, computed from the graph and nothing else; a deterministic, reproducible audit sample with its reason on every row; a named rival set for any claim whose refutation is on file; a measured and reported set of blind spots; thirteen predicates that are executable, fixture-proven in both directions, and incapable of a side effect; an exposition whose numbers are queries, not counters; and a durable record of which model passed which rung on which stack.

**It cannot claim**: that a source is true; that a reading follows from its span; that a derivation is logically valid; that the absence of a tripwire fire proves health (a quiet predicate may mean a silent ledger); that `uncited_claims` equals the boundary's bare-claims sweep (it is that zero read at the metrics layer, over the closure view); or that a `done (budget)` terminus was observed by the sweep (a token crossing inside a session pauses the quest before any boundary, so the breadth and library terminus is real only for crossings the boundary observes — FM-17's accepted gap, stated as law in I04 §6.1).

**Sources:** BRIEF §7 (the three levels), §4.4, §6 L6, L12, L14; `metrics.rb` (`blind_spots`, the `uncited_claims` family); `phase_runner.rb#evaluate_boundary`; `design/I04-agent-loop/DESIGN.md` §6.1; `assurance_poller.rb`; v1 DESIGN §1.2–§1.3.

### 3.3 The three machine refusals that are this component's law in executable form

Two of the three are *structural prohibitions* the machine cannot violate, and one is an executable refusal on the tool surface.

- **No side effect from a tripwire.** The predicates are views. A view cannot transition a phase, kill a session, throttle spend or block a write, and the poller only selects from them and publishes (§2.5). The SIGNAL-only action law is therefore not a discipline anyone has to keep; it is the shape of the object.
- **No finisher completes without its artifact.** `mark_phase!` raises before any write when a `synthesis` or `verification` phase is marked complete without its terminal artifact (§2.3). The refusal is the wedge's closure.
- **No evidence without a fetched, citable source on file.** `evidence_add` refuses an anchor that does not resolve, and the conditional citable FK refuses an agenda source as evidence — the enforcement point behind the guarantee map's second Enforced row (§2.1).

**Sources:** BRIEF §6 L6, L7, L8, L11, L12, L13, L14, L17, L18, §7, §9, §4.4; `design/I04-agent-loop/DESIGN.md` §6.1 (FM-17's accepted gap); `assurance_poller.rb`; `phase_runner.rb#mark_phase!`; `evidence_add.rb`; DR-10.

## 4. Artifacts and checkers

### 4.1 What is machine-checked here, and how to run it

Four machines read this component, and each is runnable from the repository root.

**The tripwire gate** — `bash design/I07-assurance/artifacts/check-tripwires.sh` — applies the catalog and its fixtures to a throwaway database and asserts fire **and** quiet per predicate, scoped to a dedicated fixture tenant so prior-law seed data cannot mask a false fire. Its output of record is the last line, `check-tripwires: PASS`, and the fire/quiet table above it must read thirteen `FIRES` verdicts.

**This component's coverage gate** — `bash design/I07-assurance/artifacts/check-coverage.sh` — proves five laws: (1) the traceability table in §4.2 covers R-066…R-072 exactly once each, each row `DESIGNED` or `DEFERRED` with a destination named; (2) `DECISIONS.md` is sequential and unique and every record is **either** a two-line stub — the archived header line with ` → v2 §…` appended and the one ruled pointer line — **or** a full record with non-empty Decision, Rationale and Alternatives considered (a ruling-needed record also carrying Options and Recommendation), with the six required records present by header token; (3) the `tw_*` views in the SQL artifact and the names in §2.5's catalog are the same set **in both directions**, so a prose-only tripwire is impossible; (4) the stop-rule values shared with I06 match, and appear in both the SQL artifact and this document — with an `AMEND SR-nn` note in `DECISIONS.md` as the one legal exemption (§4.3); (5) `design/I01`…`design/I06` are byte-identical to their ratified state. Its output of record is the last line, `check-coverage: PASS`.

**The design census** rides the serial suite: `TEST='test/design/*_test.rb' bundle exec rake test:serial`. Eight census files parse the live artifacts as ordinary Minitest — among them this component's traceability rows, read against the R-range in the gate's own header line, and the `DECISIONS.md` parse (sequential ids, the three required fields present on every record). The record index must keep parsing as records, which is why the stubs are shaped as they are.

**I08's consumption map** is a fifth reader, from another component: `check-consumption.sh` derives required pairs from these artifacts and requires each in exactly one I08-owned map row. It derives the thirteen `tw_*` names, four `## DR-nn` anchors and four anchor phrases from this component. §4.3 declares the one delta this re-baseline causes in that derivation.

**Sources:** `design/I07-assurance/artifacts/check-tripwires.sh`, `design/I07-assurance/artifacts/check-coverage.sh` (their own header laws), `design/I07-assurance/artifacts/tripwires-i07.sql`; `test/design/*`; `design/I08-app-architecture/artifacts/check-consumption.sh`; DR-11.

### 4.2 The traceability table — R-066 to R-072

| R-item | Status | Carried by | Destination |
|---|---|---|---|
| R-066 | DESIGNED | §1, §2.1 (the guarantee map, the enforcement points, the three failure modes, the layer-by-layer exposure) | the honesty ladder's own re-read at every boundary → I06; the boundary's sweep → I04 |
| R-067 | DESIGNED | §2.2 (the view: grades, channels, rivals, the surprise sample), §2.3 (the finisher: four sweeps, the terminal-artifact law, the failure routes), §3.1 | report completeness and the durable verification narrative → BRIEF §10, D35 |
| R-068 | DESIGNED | §2.4 (the courtroom frame, the four relations, the ledger, the floor as it stands) | the `neighbors` read side → the tool surface's owner; the floor's enforcement → the append path's |
| R-069 | DESIGNED | §2.5 (the thirteen predicates, the poller, the fixture law, the contrast with the budgets) and `artifacts/tripwires-i07.sql` | new predicates arrive with their fixtures and their gate row |
| R-070 | DESIGNED | §2.6 (the eleven metric families, the exposition, the one rollup, the reporting-only law) | consequence machinery, if ever ruled → a decision record that reopens I03's attribution |
| R-071 | DESIGNED | §2.7 (the five blind spots and what measures each) | the age band as a config key → the metrics reader's own change |
| R-072 | DESIGNED | §2.8 (the four rungs, the durable carrier, the keyless law, the reviewable routing rule) | surfacing the qualification on the routing editor → I08 |

**Sources:** v1 DESIGN §8 (the traceability table); v1 DECISIONS DR-01–DR-10; `artifacts/check-coverage.sh` step 1; BRIEF §10.

### 4.3 The SR-15/SR-16 lag, its repair, and the one declared consumption delta

**The lag is real and it is stated, not hidden.** I06's frozen design record, `design/I06-quest-process/artifacts/stop-rules.tsv`, states the two ceiling bands as **byte counts** — the November ceilings that the 2026-11-28 token ruling retired. The machine's answer is nothing like it: SR-15 and SR-16 are **0.9 and 1.0 of the usable context window**, keyed on `llm_providers.ceiling_warn_tokens` and `llm_providers.ceiling_hard_tokens`, guarded on the transition row by `context_window_fraction >= 1.0`, and measured as `sessions.context_tokens_peak` over the provider-derived window. The config keys the I06 table still maps are the retired byte-band keys, deleted by migration `20261128143000_ceiling_tokens_gigatoken`.

By I06's own ruling, that table is a **byte-pinned record of what was decided, not law** — so the record is not edited here, and no lane may edit it. What was repaired is the two things that were wrong on this side of the reading:

1. **This document states the machine.** §2.5's catalog row for `tw_size_ceiling` carries the token form, and §5 records the byte ceiling as superseded law with its authority. Nothing here presents the byte bands as the wall.
2. **The gate's own `AMEND` path is reachable.** `artifacts/check-coverage.sh` step 4 compares this component's pair set against the I06 record, and its header has always named an explicit amendment note in `DECISIONS.md` as the legal exemption — but the exemption was unreachable. For these two rows the compared values are **equal** (the gate's own literals are the record's byte defaults), so the mismatch branch never ran, and the failure landed on the *"the pair is not stated in BOTH the SQL artifact and DESIGN.md"* leg, which an amendment note could not rescue. The widening moves the note's consultation to the top of `check_pair`, so the declared path now fires; the note itself is **DR-11's dated note under DR-04, 2026-12-06**. It lives in the full record rather than under DR-04's stub because a stub is exactly one pointer line and the same widening is what vetoes a second one — and the gate greps the file, so both readers are satisfied.

SR-08, SR-17, SR-18 and SR-19 keep DR-04's no-amendment posture; their values are unchanged and still match I06's record.

**The declared consumption delta.** I08's `check-consumption.sh` derives a required-pair set from this component, and one part of its derivation changes. Its derived minimum is **223 at the base and 208 on this document** — a fall of exactly fifteen: the **ten** metric names it read from the first cell of each row under the v1 heading `## 5. Metric definitions`, and the **five** blind-spot names it read under `## 6. Blind-spot metrics`. The six-section skeleton does not carry those two headings, so it no longer finds them. Everything else it derives from this component is unchanged and still derives: the thirteen `tw_*` names (§2.5), the four `## DR-nn` anchors in `DECISIONS.md` (`DR-01`, `DR-02`, `DR-07`, `DR-08`), and the four anchor phrases (`guarantee map`, `qualification ladder`, `conflict adjudication`, `verification machinery`). Its **failure set is byte-identical to the base's** — the same nine missing pairs and the same two unresolved basenames at one map row — and the I07-owned rows of `consumption-map.tsv` are untouched and still true of this document, because the fifteen names are carried in §2.6 and §2.7 in full.

The re-point of that derivation — teaching the sibling checker to read the names from a component's tables rather than from two v1 heading strings — is **a change in I08's own instrument**, and it belongs to I08's lane. Reintroducing v1's `## 5` and `## 6` headings here to keep a sibling's grep satisfied would put two wrong-numbered sections into a six-section corpus and bend this document to another component's parser; that trade was refused. The delta is measured, declared here and in §6.1, and it is the only movement this re-baseline causes outside this component.

**Sources:** `design/I06-quest-process/artifacts/stop-rules.tsv` (the frozen record, lines for SR-15 and SR-16); `config/db/seeds/stop-rules.tsv`; `config/db/seeds/transitions.tsv` (the `context_window_fraction >= 1.0` guard); `config/db/migrate/20261128143000_ceiling_tokens_gigatoken`; `config/db/structure.sql` (the live `tw_size_ceiling`); `phase_runner.rb#context_window_fraction`; `design/I07-assurance/artifacts/check-coverage.sh` steps 2 and 4; `design/I08-app-architecture/artifacts/check-consumption.sh`; `design/I06-quest-process/DESIGN.md` §4.1; DR-04, DR-11.

## 5. Retired / superseded

| what the first edition held | verdict | the authority |
|---|---|---|
| Verification as the only check — and, in the other November reading, no verification phase at all because it "dissolves into continuous integrity". | **Superseded, both ways.** The BRIEF rules both: the view is continuous **and** the finisher phase audits before completion. | BRIEF §9 ("Dec 1 Reading C" — superseded), §6 L12, §4.4 (operator ruling (a), 2026-12-05); §2.2, §2.3 |
| The enforced guarantee sits at the claim's write. | **Amended.** Enforcement is at the **phase boundary**: the three zeros are computed at every boundary and a red boundary routes to a bounded `remediate`. Write-time enforcement survives only where it always was, for the span and its fetched source. | BRIEF §7, amended 2026-12-05 (R-5); §2.1, §2.3 |
| The context ceiling is a byte count on the transcript. | **Superseded.** SR-15 and SR-16 are fractions of the usable window, 0.9 and 1.0, keyed on the provider's token ceilings and measured on `sessions.context_tokens_peak`. | the 2026-11-28 token ruling; `config/db/seeds/stop-rules.tsv`; migration `20261128143000_ceiling_tokens_gigatoken`; §2.5, §4.3 |
| The Prometheus exposition is shape only, pending a gem. | **Superseded.** No such gem exists and none is needed: `GET /metrics` ships the text-exposition shape app-side from a plain module. | v1 DESIGN §5; `lib/kquest/orchestrator/metrics.rb`; `slices/watch/actions/metrics.rb`; §2.6 |
| `capped_listing_overhang` is deferred until the tool layer emits per-request cap telemetry. | **Landed.** The `cap_records` ledger is written inside the read's own transaction and rolled up for the dashboard and the frontier badge. | migration `20261124000005`'s sibling DDL in `config/db/structure.sql`; `lib/kquest/ui/{cap_records,capped_listing}.rb`; §2.7 |
| The qualification ladder's durable carrier is deferred. | **Landed.** `ladder_passes` and `lib/kquest/orchestrator/ladder.rb` write one row per passing rung. | migration `20261124000005_add_ladder_passes`; `uq_ladder_passes_rung`; §2.8 |
| The catalog states twelve executable predicates. | **Corrected.** The artifact defines thirteen `tw_*` views, and this document's catalog follows the artifact, one row per view. | `artifacts/tripwires-i07.sql`; `check-coverage.sh` step 3; §2.5 |
| The conflict ledger holds "≥ 2 distinct sources per conflict by construction". | **Corrected.** The junction can hold them and the detector intends them; the only non-test creation path writes no source rows when the urn list is empty and raises nothing. | `slices/graph/actions/conflicts_create.rb`; `design/I01-core-model/artifacts/schema.sql` (`conflict_sources`); §2.4, §6.1 |
| Four thresholds were flagged as awaiting an operator ruling. | **Settled 2026-11-22**, and recorded as decided law: the per-phase audit cadence (A, with C as the additive later mode), the spot-check sampling law (n = 20, seeded, stratified), the blind-spot day-one scope (the SQL-expressible rows), and reporting-only spend (A — no consequences bind the operator). | v1 DECISIONS DR-01, DR-02, DR-05, DR-08 (the recorded rulings); §2.3, §2.6, §2.7 |

**What stands, unchanged and re-measured.** The three-level honesty ladder and its three named failure modes (§2.1). The seven grades, the channel law and the third-count disclosure (§2.2). The finisher's four sweeps, the stratified seeded sample and the terminal-artifact law (§2.3). The courtroom mapping and the four-relation vocabulary, with detection reading all four (§2.4). Thirteen executable predicates, SIGNAL-only by construction, with the fire-and-quiet fixture law and its gate (§2.5). The eleven families as views over the ledgers, the single rollup and the reporting-only posture (§2.6). The five blind spots as coverage accounting (§2.7). The four rungs, the real-engine rule, the keyless machinery proof and the reviewable routing rule (§2.8). Nothing above was retired because it was wrong: each was replaced by a machine that runs better law, and the reasoning is in the archive.

**Sources:** v1 DESIGN §1, §2, §4, §5, §6, §7, §8; v1 DECISIONS DR-01, DR-02, DR-04, DR-05, DR-06, DR-07, DR-08, DR-09, DR-10; BRIEF §4.4, §5, §6 L12, L14, L17, §7, §9, §10; DR-05, DR-11.

## 6. Open

### 6.1 Recorded here, with the owner named

Five things the machine does not do, stated as gaps rather than repaired — each is a code or process-law change and this is a documentation lane.

- **The rework event is reserved and unemitted.** The catalog holds a `verification / verification_failed` row → `paused` with the `rework-pause` exit, and the console renders a rework menu when a note carries that token — but **no code path in `lib/`, `app/` or `slices/` emits `verification_failed`**. A failed audit therefore reaches its pause through the boundary's unmatched-row fallback, which is loud but carries no rework token. **Owner: the process law's** — a transition row's emitter is the phase runner's, and choosing which boundary emits this event is a law change nobody has ruled.
- **The conflict floor is unenforced.** The ledger's two-source minimum — the floor the November design called "≥ 2 distinct sources by construction" — has no enforcement behind it: `slices/graph/actions/conflicts_create.rb#resolve_sources` returns an empty list for an empty urn list, the transaction then writes the `conflicts` row and iterates zero sources, and the request succeeds. A conflict with no source is ledgerable today. **Owner: the append path's** — the fix is a refusal on that path (or a floor on the junction), which is code work outside this lane. Related and separately recorded: the examiner's `resolution_hypothesis` may be written after the fact through its own door, so a conflict can sit unexamined indefinitely.
- **`neighbors` sees three relation classes, not four.** `lib/kquest/tools/neighbors.rb` and `lib/kquest/queries/neighborhood.rb` both carry `LEGAL_RELATION_TYPES = %w[derives_from supports contradicts]`, so `undercuts` and `explains-away` edges are writable, gradeable as rivals, and invisible to the neighbours read and to its relation filter — which also **refuses** those two types as an unknown filter. **Owner: the tool surface's** (a read-side change in I05's territory, mirrored in the query object).
- **I06's frozen design record still states the retired byte ceilings, and this component's gate compares against it.** The record is not edited (§4.3), the machine's token law is what this document states, and the gate's `AMEND` path is now reachable. **Owner: nobody's to repair** — I06's tables are a byte-pinned record by that component's own ruling, so the lag is permanent by design and is disclosed wherever it could mislead.
- **I08's consumption derivation loses fifteen names on this document.** Measured 223 → 208; the failure set is unchanged and the names are carried in full in §2.6 and §2.7. **Owner: I08's lane** — the re-point is a change to `check-consumption.sh`, which is that component's instrument, and this lane may not touch it.

**Sources:** `config/db/seeds/transitions.tsv` (the `verification_failed` row and the unmatched-boundary fallback); `phase_runner.rb#evaluate_boundary`, `#fire_unmatched_pause`; `lib/kquest/ui/console_menus.rb`; `slices/graph/actions/conflicts_create.rb`; `lib/kquest/tools/neighbors.rb`, `lib/kquest/queries/neighborhood.rb` (`LEGAL_RELATION_TYPES`); `design/I06-quest-process/artifacts/stop-rules.tsv`; `design/I08-app-architecture/artifacts/check-consumption.sh`; the BACKLOG items D17 and D38; DR-03, DR-11.

### 6.2 BRIEF §10 items that touch this component

The BRIEF's named-not-ruled list touches assurance in four places, each in the BRIEF's own terms, with what this component has and whose question it is.

- **The finisher's contract (D35)** — a report-completeness term (every chapter has a section in the standing body), a durable verification artifact (the narrative, not `clean: true`), an `evidence_detach` primitive, and report-version carry-forward across sessions. This component has the **durable artifact**: `phases.result["verification"]` carries the four sweeps, the seed, the sampled ids, the conflict list and the provenance census, and `mark_phase!` refuses a `verification` completion without it. It has **no report-completeness term**: nothing checks that every chapter of the quest has a section in the standing report body, which is the crypto quest's failure — one chapter of six bound, and no gate could see it. The `evidence_detach` primitive and carry-forward are not built here either. **The BRIEF's, and a later lane's build.**
- **Independence elicitation** — who sets the per-source independence field beyond the model's proposal. This component *consumes* the field as law (the channel count is meaningless without it) and does not set it: `evidence_add` lets the writer declare `independent`, `derives-from`, `same-sphere` or `unknown`, and `unknown` is the honest default that never collapses. **The BRIEF's.**
- **The relatedness cross-check** — should a filing be flagged when the anchor-sharing cross-check contradicts it? `lib/kquest/queries/citation_ancestry.rb` computes exactly the dependent pairs such a check would argue from — evidence sharing one source across ancestor and descendant claims — and nothing raises a signal from it today. The mechanism is on file; the ruling is not. **The BRIEF's.**
- **Use-class on reports (STATEMENT vs TRACE)** — deferred with its trigger, the first quest whose sources are artifacts rather than prose. The grade's `established` row is where the question lands: whether a terminal claim is a *report* of what its anchor says or a single-witness fact is precisely the use-class distinction, and the row carries `terminal_type` so a reader can see which it is. **The BRIEF's, with its trigger unmet.**

**Sources:** BRIEF §10 (each item in its own terms), §4.4, §5, §6 L8, L12, L14, L17, §7; `config/db/seeds/transitions.tsv` (the `verification_failed` row); `phase_runner.rb#evaluate_boundary`, `#fire_unmatched_pause`, `#mark_phase!`, `#terminal_artifact?`; `slices/graph/actions/conflicts_create.rb`; `lib/kquest/tools/neighbors.rb`; `lib/kquest/queries/{citation_ancestry,neighborhood,claim_grade}.rb`; `lib/kquest/tools/evidence_add.rb` (`INDEPENDENCE_KINDS`); `lib/kquest/ui/console_menus.rb`; `design/I08-app-architecture/artifacts/check-consumption.sh`; `design/I06-quest-process/DESIGN.md` §4.1; DR-03, DR-05, DR-06, DR-11.
