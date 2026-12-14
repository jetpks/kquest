# I04 — agent-loop: DESIGN
> **Second edition — re-baselined 2026-12-06** from the November ratification and its fourteen decision records, under BRIEF v2. The first edition is archived byte-identical at `design-archive/v1/I04-agent-loop/` and is not required reading. Every section names its sources. Where this document and the machine disagree, the machine wins.

This is the native Ruby engine loop as it now stands: the ten components and three seams, the turn cycle and its classifier, the provider boundary, the harness contract and its frozen refusal texts, the transcript and the spend ledger, the retry classes, the session lifecycle, the budgets as the machine enforces them, the two walls, the seed policy, the subagent profile, the inference-busy hold, the prompt-echo prohibition. It is written against the machine — `lib/kquest/engine/`, `lib/kquest/orchestrator/`, the seeds, `structure.sql` — not against the November prose. `I04 DR-nn` resolves from [DECISIONS.md](DECISIONS.md), where each record is a two-line stub naming the section that states it; the full records are in the [archive](../../design-archive/v1/I04-agent-loop/DECISIONS.md). §5 lists what was retired; §6 what is open and accepted.

## 1. What this component is for

The engine loop is the product's heart: every model call, every tool call, every phase turn and every report passes through it. Its job is to make a long autonomous round survivable — bounded in context, honest in cost, audited in full, impossible to wedge silently. The laws it carries are the BRIEF's and enforced here: **L9** (refusals that teach; mutations, audit rows and transcript lines fused in one transaction), **L13** (durable state, audited calls, never-raw errors), **L14** (budgets enforce, at every boundary, with a per-quest opt-out — §2.8, §6.1), **L15** (steering lands only through pause), **L16** (the context window is the bound). The frame is BRIEF §4 — a round has 128 turns and ends at the boundary rather than in the operator's lap — and the operator's part is BRIEF §5: the agent proposes with provenance, the operator disposes, and a judgment call gets a surface rather than a policy that pre-empts it.

It is **not** the tool surface (I05 owns the tools, their canonical calls and the frozen refusal fixtures), not the phase machine and the transition law (I06), not the tripwire predicates and the assurance ladder (I07), not the slices, job topology or SSE surfaces (I08), and not the schema. I04 asserts no DDL: the tables it writes are I01's, named here, never redefined — `sessions`, `tool_calls`, `usage_events`, `phases`, `quests`, `quest_lifecycle_events`.

**Sources:** v1 DESIGN §1 (scope and method), §12 (deferrals); v1 DECISIONS preamble; BRIEF §4, §5, §6 L9, L13, L14, L15, L16, §11.

## 2. The design

### 2.1 The ten components and the turn cycle

Ten components, all application code inside the Engine subsystem. The block below is the **component registry**: `artifacts/check-coverage.sh` step 3 proves this set equals `artifacts/failure-modes.tsv`'s `destination` column both ways, and I08's consumption checker derives its I04 component requirements from the same fence.

```components
LoopDriver
ProviderDesk
RetryGovernor
ToolHarness
TranscriptLedger
SpendRecorder
SessionSupervisor
SubagentRunner
ContextBudgeter
StreamWatch
```

| component | role |
|---|---|
| `LoopDriver` | the turn cycle: assembly through the caller's contract, one `Chat#step`, classification, the kept-call teaching, the turn transaction, the turn-boundary checks |
| `ProviderDesk` | the only component that knows providers: the gem's `Client`/`Model`/dialect from an `llm_providers` row, `api_key_ref`, the seed decorator, the ceiling bands, the cache wall |
| `RetryGovernor` | the failure-table executor: `class_for`, the per-class caps, the jittered backoff above the gem's retry, the identical-(body, seed) refusal, banking, pause escalation |
| `ToolHarness` | registers the legal surface (the registration **is** the restriction); per call a savepoint, the write-guard recheck, the budget guard and the deadline, the same-transaction audit row, the result cap |
| `TranscriptLedger` | the append-only JSONL blob and the `tool_calls` rows; the `teaching` and `operator` lines; salvaged partials as audit |
| `SpendRecorder` | a gem telemetry sink: asserts the terminal invariant, buffers and writes one row per call in the turn transaction |
| `SessionSupervisor` | the launch gate, cold boot, pause delivery, the reaper, the ceiling menu, the inference standby marker |
| `SubagentRunner` | the run registry, the profile gate, the band check, spawn-returns-immediately, the suspending deadline |
| `ContextBudgeter` | ingestion accounting, the token rollup from the ledger, the ceiling bands, shrink-once, the append-only check, the cache wall |
| `StreamWatch` | SLOWSTALL (alert only), dropped-chunk counts, the size-ceiling warning, empty-completion counts |

**Three seams are not components**, and no gate counts them: `Engine::Error` is the loop's only refusal type — a message naming the violated rule *and* the legal alternative, plus an `error_class` for the audit; `InferenceBusy` is a process-wide `Set` of sessions inside a capacity backoff, the signal a child's deadline suspends on; `SeedDecorator` is the one seed/session-id delivery path (§2.10). The gem's `CancelledError` stands outside the loop's `Error` tree, so a rescue of the loop's own class never swallows a cancellation.

**The turn cycle** (`LoopDriver#run`). One turn is one `Chat#step` plus its tool batch. Each iteration, in order:

1. `boundary_checks!` — the token-budget rollup (`FM-17`), the pause flag (`FM-19`), the ceiling band (`FM-02`); a stop returns a verdict instead of a turn;
2. the contract's `terminal?` plus `terminal_remediation_gate` — the seam that lets a red three-zeros terminal *teach* instead of ending;
3. the turn cap (`max_turns`, default 128, §2.9);
4. `assemble_context` from the caller's contract, then `apply_context!` — E-NOECHO, then the assembled context tokenized with the provider's own tokenizer, writing `sessions.context_tokens_peak` with `GREATEST` so the peak never regresses;
5. `Chat#step`, with every event observed by the ledger and the streaming tap;
6. `classify` — the three outcomes: `:tools_ran` (a tool-call block is present), `:empty_completion` (no blocks, or text-only and blank), `:final`;
7. `persist_turn` — the turn transaction — then `teach_kept_tool_calls!` (`FM-27`, §2.4), then the next iteration.

The two rescue paths are the whole failure surface. `CancelledError` → `drop_buffer!` (the half-streamed turn is never appended), flush the spend, pause the quest, bank the session, `:paused`. `Fast::Completions::Error` → record the request facts, then *inside one transaction* flush the salvage and the spend, then `handle_failure!` — the class, the shrink-once arm for `:context_length`, the terminal arm, the capacity arm, the retry arm.

The **terminal-remediation seam** is `respond_to?`-guarded by construction: a contract implementing `terminal_remediation` and returning a String gets a USER message carrying it, a transcript `teaching` line, one `assurance_alert` (predicate `graph_invalid_terminal`, signal `terminal_remediation`), and the terminal is **not** accepted. A contract without the hook — the briefing exchange has none — accepts its terminal as before.

**Sources:** v1 DESIGN §2.1, §2.2, §10 (E-AUDIT, E-SEED); v1 DECISIONS DR-13; I06's `remediate` law; BRIEF §6 L9, L13, L16.

### 2.2 The provider boundary and the dialects

**One row, one client, one declaration.** An `llm_providers` row is the entire provider surface: `name`, `base_url`, `api_key_ref`, `dialect`, `model_id`, `context_window`, `max_tokens`, `reasoning`, `thinking_level_map`, `timeout_s` / `ttfb_timeout_s` / `inactivity_timeout_s`, `max_retries`, `tokenizer_encoding`, `cache_wall_tokens`, `cost_per_mtok_in` / `cost_per_mtok_out`. `api_key_ref` is a **reference** (`env:…`) resolved by `Kquest::Pipeline::KeyRef` — never a secret in a row; NULL or empty resolves to nil, so no `authorization` header is sent, which is how a local gateway needs no key.

**The dialect resolves at boot, loudly** (`ProviderDesk#resolve_dialect!`). nil or empty means the plain OpenAI arm; anything else must be a *declared* dialect over the gem's closed vocabulary — the shipped `:zai`, `:deepseek`, `:fireworks`, or a custom declaration — and an undeclared name raises `ArgumentError` **at construction**, with the row name and the registered set in the message. A mis-declared dialect is a config defect caught at boot, never a mistranslation on the wire and never a silent plain-arm fallback (`FM-10`). There is no provider detection and no base-URL constant.

**The ceiling bands are derived, never stored.** `ceiling_hard_tokens = context_window − max_tokens`, the subtraction happening only when `max_tokens` is present *and* smaller than the window — a missing or over-large `max_tokens` reserves nothing, because the request itself must fit. `ceiling_warn_tokens = (hard × 9) / 10`. The measure compared to them is the **real token count** of the assembled context (§2.9), never a byte estimate. `cache_wall_tokens` is the row's prefix-cache wall (NULL = none configured) and feeds `FM-24`'s alert only; `reports_usage?` reads the dialect's `supports_usage_in_streaming`, and a dialect that cannot carry usage makes every row a zero-token honesty marker (`FM-25`).

**The seed decorator is the ONE delivery path.** `Chat#step` calls `#stream` with a fixed keyword set (no temperature, no seed, no session id), so a bare client-level keyword is dead code on the Chat path. `ProviderDesk#client` therefore returns the session-scoped `SeedDecorator`, whose `#stream` fill-injects the seed and defaults the session id before delegating; everything else forwards through `method_missing`. That is why `DR-07`'s mechanism (a) landed and the alternatives stay rejected (§2.10). `raw_stream` is never used: it is the gateway surface (no accumulation, no tool interpretation), and smuggling a seed through hand-built bodies would re-implement the Chat.

**Sources:** v1 DESIGN §3 (provider seam, dialect map, transport posture); v1 DECISIONS DR-01, DR-07; BRIEF §6 L13.

### 2.3 The streaming protocol and the tool batch — adopted wholesale

The loop never re-implements streaming, request building or tool dispatch (`DR-13`) — those are the gem's law. What it consumes:

- **The event set.** `:start`, text and thinking deltas, `:tool_call_start` / `:tool_call_delta` / `:tool_call_end`, `:done` (reason `stop` / `length` / `tool_use`), and `:error` — which precedes every raise-out and carries the salvaged partial in the terminal events' `message` field.
- **Finalize is the sole authority.** `:tool_call_end` carries `{id, name, arguments}`; the whole-buffer parse and its repair walk happen *there*, and a non-empty unparseable scratch finalizes to the loud `ToolArgumentsFailure` marker — never a silent `{}`. The loop never parses argument fragments; the gem does.
- **Batch semantics, adopted whole.** One reactor child per call; results append **in call order**; a raising `execute` isolates to that call's error result; `CancelledError` re-raises out of the batch (a cancel is never a result); and **`ArgumentError` re-raises out of the batch** — a dispatch-boundary arity failure is a tool-declaration defect, terminal by construction, never a per-call retry (§6.2).
- **Drop-and-count tolerance.** A malformed chunk is repaired at the seam or dropped and counted (`Client#dropped_chunks`), never raised; the loop records the count, alerts at `engine.dropped_chunk_alert_threshold` and **must not re-add the strictness the gem deliberately removed** (`FM-14`). The residual consequences are already modes: a dropped finish-carrying chunk lands in the salvage path, a lost argument fragment in the malformed-call path.
- **Cancellation and salvage.** `Chat#cancel` latches and cancels — no phantom terminal, nothing appended, and a cancelled chat does not revive (the successor is a cold-booted session, §2.7). Any exception after a 2xx emits the partial and its usage and then raises: that partial is audit, not history, and its usage is the only recoverable mid-turn token count (§2.5, §2.12).

**Sources:** v1 DESIGN §4 (streaming protocol), §1.1 findings 1–9; v1 DECISIONS DR-13; BRIEF §6 L9.

### 2.4 The tool harness contract — every outcome frozen

Every model-visible outcome of a tool call is frozen here; four are frozen *texts*, byte-compared by the tests against I05's `artifacts/fixtures/harness.md` — the fixture is the law of record, the constants the implementation, drift a test failure.

| frozen text | when | what it carries |
|---|---|---|
| `UNKNOWN_TOOL_TEXT` | the call names no registered tool (`FM-12`) | the name, **this session's legal-tools list**, and "the tool name IS the operation; there is no op key" |
| `WRITE_GUARD_TEXT` | a second live writer holds the quest (`FM-16`) | the quest id, the holder **session** and its **driver**, and "pause-and-resume to take over" |
| `TOOL_DEADLINE_TEXT` | the call passed `engine.tool_timeout_s` (`FM-04`) | the tool, what **ran**, the elapsed seconds, how to narrow, and that the session survives |
| `TOOL_FAILURE_TEXT` | any non-domain exception inside the tool (never-raw) | the tool, the **exception class name only**, and the tool's **route-around** |

**The arms, in the machine's order** (`ToolHarness#invoke`): (1) a `ToolArgumentsFailure` marker never executes — its message becomes that call's `is_error` result, audited `ok: false`; (2) every real call runs inside a **savepoint** nested in the harness's outer transaction: the write-guard recheck (mutating tools only), the budget guard (the ceiling band refuses new ingestion), the deadline; (3) `Engine::Error` → an in-band teaching result carrying the refusal's own `error_class`, never a wedge; (4) `CancelledError` / `Async::Cancel` → **re-raised**, never a result; (5) `ArgumentError` → **re-raised out of the batch** (§6.2); (6) `PG::CheckViolation` / `Sequel::CheckConstraintViolation` → the `CONSTRAINT` teaching, whose rule *is* the constraint's name — never a raw DETAIL row at the model; (7) `StandardError` → the **never-raw** arm: `error_class` becomes the exception's own class name (or `(anonymous class)` — a nil class violates the audit CHECK and would throw the audit row away with the frozen line), one operator-log line with the raw message and backtrace, the frozen `TOOL_FAILURE_TEXT` to the model. The savepoint is why a SQL failure inside a tool rolls back to its own frame while the audit row still lands in the healthy outer transaction.

**The audit row, same transaction, and its law.** Every call — refusal, success, the malformed-call arm — writes one `tool_calls` row in the same transaction as its mutation, plus one transcript `tool_result` line, plus the ingestion accounting. The row's shape is the schema's (`ok`, or `error_class` present; never both absent): `ok: false` with `error_class` for every refusal, the raw class for the never-raw arm, the refusal's own class for an in-band teaching.

**The result cap.** A rendered result over `DEFAULT_RESULT_CAP_BYTES` (50,000) is truncated **with a teaching note** telling the model to narrow the request — never a silent truncation. The per-tool cap *values* are I05's; the mechanism is the loop's.

**Unknown-tool interception.** The gem's `before_tool_call` hook fires for every call, before the look-up: a name not in the registered set is rewritten to the harness's refusal sink, the original name carried under a reserved argument key (the history block is never mutated), and audited under the name the *model* called. `engine.unknown_tool_alert_at` (3) consecutive unknown calls raise one wedge-guard alert and a watcher signal — a stuck model, not a bad call.

**The kept-call teaching (`FM-27`), in full.** Some serving engines emit a tool-call envelope the model *believes* it made, as assistant **text**, because the envelope named an unoffered tool or was malformed — nothing executed. Only a dialect that declares the engine-metadata field reports it, on the final `Message`: an engine that writes no metadata leaves the seam inert, and **no content heuristic ever flags it**. When `final.engine_metadata["kept_tool_calls"]` arrives with a non-zero `unoffered + malformed` total the loop: appends a corrective **USER** message built from `KEPT_TOOL_CALL_TEACHING` — the leaked names (or `(malformed markup)`) and *this session's legal surface* from the harness — saying the markup rode as text, no call happened and nothing was mutated, and to re-issue the operation as a call to a legal tool; writes an audit row (`ok: false`, `error_class UnofferedToolCall`, the leaked names as the tool cell); appends one `teaching` transcript line so the operator reads exactly what the model was taught, in stream order; publishes one `assurance_alert` (predicate `unoffered_tool_call`, signal `kept_tool_calls`). The turn **continues**. The teaching is bounded by `engine.tool_leak_teach_cap` (3): below the cap a phase attempt is never burned, and past it the leak escalates through the **same** phase-attempt machinery as an empty completion — the counter resets for the escalated attempt and the exhaustion is loud, never silent.

**Sources:** v1 DESIGN §2.4 (tool-call assembly); v1 DECISIONS DR-13; I15's never-raw law (BACKLOG H0); `artifacts/failure-modes.tsv` FM-04, FM-11, FM-12, FM-16, FM-27; BRIEF §6 L9, L13.

### 2.5 The transcript ledger, the audit and the never-raw law

**Where the bytes live.** One append-only blob per session at `sessions/<session-uuid>/transcript.jsonl` — the layout's single home is `Kquest::BlobUploader.location_for(:transcript, session_id:)`, stored on `sessions.transcript_blob_key`, which the schema CHECK pins to exactly that shape. The sink is in-memory in the test env and append-mode files under the uploader's own store root otherwise; the switch is the uploader's, never a second one.

**Every line type.** `text_delta` and `thinking_delta` (the model's own output, byte-verbatim); `tool_call_start` / `tool_call_end` (the call as it formed); `tool_result` (what the model was told, refusals included, in call order); `final` (the closing message, its stop reason, the engine metadata it carried); `salvage` (a mid-stream partial, marked as audit and **never** merged into live history); `teaching` (what the model was taught); `operator` (the operator's own turn, landed by the worker at consume time so it enters the audit where the agent's turns do).

**The turn transaction.** A turn lands as one transaction: `persist_turn` writes the `final` line and flushes the buffer, records the transcript's byte size on the budgeter, and flushes the spend rows — together. A salvage flushes on the failure path in the same transaction as the spend; a cancel flushes nothing (`drop_buffer!`). Transcript growth then feeds the watcher outside the transaction, because a signal is not law.

**The `seq` law.** `tool_calls` is `(session_id, seq)`-unique. `seq` is `max + 1` per session, allocated inside its own savepoint with a bounded retry on the unique violation (5 attempts): a turn's tool calls run concurrently, two can read the same max, and a cosmetic ordering value must never wedge an audit write. Uniqueness is the law, contiguity is not — gaps are allowed, lies are not: attribution comes from the gem's registration-order dispatch, never a fiber-local pairing.

**The never-raw law and its operator seam.** The model never sees raw error text. Every non-domain exception inside a tool becomes the one frozen `TOOL_FAILURE_TEXT` line (§2.4); the **raw class name stays in the audit row** — the census key is truthful — and the raw message with its backtrace goes to the operator log **exactly once**, through one injectable sink whose subject literal is `tool-failure`. A broken log sink is swallowed: a logging failure may never mask the frozen outcome or the audit row.

**Sources:** v1 DESIGN §2.4 (audit), §5.1 (durable state); v1 DECISIONS DR-11, DR-13; I01's `tool_calls` and `sessions` law; I15's never-raw law; BRIEF §6 L9, L13.

### 2.6 Retry classes, layers and deadlines

**The four classes** are the handling table's enum, and they are the loop's whole vocabulary of failure: `retryable` (a bounded number of re-attempts with a fresh seed each, then escalate), `terminal` (no retry — surface loudly, pause or fail the unit), `wedge-guard` (a deadline **plus** a teaching refusal that makes the mode structurally impossible, plus an alert), `budget-guard` (a quantified ceiling whose crossing **changes behaviour** — refuse ingestion, shrink, bank, route — never a silent continue).

**The four layers.** L0 is the gem's own creation retry: immediate, `max_retries` (default 1), creation-phase only, never after a 2xx. L1 is the governor — jittered exponential backoff **above** L0, `sleep = rand · min(30, 0.5 · 2^attempt)`, per-class caps, a fresh seed per attempt. L2 is phase-attempt accounting — an exhausted L1 banks the session at the turn boundary (committed mutations survive) and ends the phase attempt; `phases.attempt_no` counts them, with exactly one writer per path. L3 is escalation to pause — an exhaustion implying an operator-visible condition pauses the quest through I02's ledgered `active → paused` transition instead of looping.

| class | the seeded cap line | value |
|---|---|---|
| `timeout`, `connection` | `engine.transport_retry_cap` | 3 |
| `stream` | `engine.stream_retry_cap` | 2 |
| `rate_limit` | `engine.rate_limit_retry_cap` | 5 |
| `server_error` | `engine.server_error_retry_cap` | 3 |
| `site: :embed` | `engine.embed_retry_cap` | 3 |

`PAUSE_ON_EXHAUSTION` names exactly `rate_limit`: a rate-limited provider is an operator-visible condition, not a loop problem. Class mapping is the gem's frozen taxonomy — `ContextLengthExceededError` → `:context_length` (never retried here; it is the budgeter's shrink-once path), timeout, connection, `RateLimitError` → `:rate_limit` **unless** the parsed body's `error.code` is the gateway's capacity signal (§2.13), `ServerError` → `:server_error`, `StreamError` → `:stream`, everything else → `:terminal`. `:inference_busy` is deliberately absent: its retries are unbounded and the cap machinery is never consulted.

**Never retried:** anything after a 2xx (the gem salvages), a user cancel (never a failure), a terminal class, and any re-attempt with an identical `(body, seed)` pair — the replay mechanism itself, made structurally impossible by the decorator's fresh seed and refused here as the complement.

**The deadline set.** `engine.tool_timeout_s` 120 per tool call; `engine.subagent_timeout_s` 1800 per child with `engine.subagent_status_poll_s` 30; the gem client's own `timeout` (30 s default) with per-provider TTFB and read-inactivity overrides where prefill-scale waits are first-class; and `engine.transport_drain_s` 45 — the **drain window** an empty completion waits before its retry turn, because the client's pooled connection and the gateway's per-model pool are one-stream-at-a-time and a fresh-seed retry fired into a still-draining original truncates or hangs behind it. Wedge guards are deadlines, not retries: the escalation is bounded at every step, and wherever subprocesses exist the kill is the process **group's**.

**Sources:** v1 DESIGN §2.5 (retry policy), §1.1 findings 2–4; v1 DECISIONS DR-02; `config/db/seeds.rb`'s `engine.*` defaults; BRIEF §6 L9, L16.

### 2.7 The session lifecycle — the gate, the cold boot, pause, the reaper

**The law's home is the launch path and the reaper.** One active writer per quest is **not** a schema constraint — a killed session leaves an unfinished row until reaped, which a partial unique key would refuse — it is enforced by the orchestrator's launch path and reaper, and that home is stated in I01's second edition ([I01 §2.9](../../design/I01-core-model/DESIGN.md)). `I04 DR-05` specifies its mechanics; `FM-16` is the mode.

1. **The gate: `SELECT … FOR UPDATE` first.** `SessionSupervisor#launch` takes the **quests row** `FOR UPDATE` first, then the liveness check, then the `sessions` insert. The row lock serializes two racing launches — a plain pre-insert check is a TOCTOU, and two racers would both see no live holder and both insert; the second blocks until the first commits, then is refused in the frozen `WRITE_GUARD_TEXT` words naming the holder **session** and its **driver**. In-transaction row locking is not what I01's DR-12 rejected — it rejected an advisory-lock enforcement *home*.
2. **The liveness port.** Worker liveness is a port, not a pidfile: `claim_session!` / `release_session!` / `session_live?`. The **in-process registry** is the day-one adapter (one process, one registry); a registry-backed source is constructor-injected, so the gate, the reaper and the banking paths ask one question through one seam.
3. **The reaper.** Sessions with `ended_at IS NULL` whose owner is not live are stamped `ended_at` — a ledgered sweep at cold-boot scan and periodically. After reaping the gate is open again, which **is** the cold-boot restart path. A dead holder is never a violation.
4. **Why detection takes no locks.** `live_holder` is a plain read that owns no mutual exclusion. It used to take the session rows `FOR UPDATE`, holding them until the *calling* transaction committed — mutexing every mutating tool call's whole work while other paths touched the same rows in another order, which closed a three-to-four-way deadlock ring observed live. Removing the lock removed the ordering divergence; the semantics are unchanged and the write-guard's per-tool granularity stays as defense in depth.
5. **The write-guard.** `write_guard_for` returns the proc the harness calls before every mutation batch: a **different** live holder raises the same frozen refusal; the session's own row and a dead holder pass.
6. **The cold boot.** Every session reconstructs from durable state and **no in-memory-only state exists**: closure status, the open frontier, the unmined sources — store-backed reads (`v_claim_closure`, `v_frontier_open`, `v_unmined_sources`), never an exported file view. `phase_id` is NOT NULL, so initiation work runs as the build's round 1.
7. **Kill semantics.** The session's kill semantics are the loop's floor: a session may be killed at any moment. Committed transactions — graph mutations, their `tool_calls` audit rows, usage rows — survive; the orphaned `sessions` row is reaped at the next scan. No schema constraint marks liveness; the reaper does. That is why the loop's state is the store, and why a cold-booted successor is a substitute rather than a recovery ritual.
8. **Pause delivery.** Steering lands only through pause. A pause request is delivered at the **next turn boundary** when the in-flight turn can complete — the quest transitions and the session is banked — else mid-turn by `Chat#cancel`, where `CancelledError` produces no phantom terminal, the half-streamed turn is never appended, and committed mutations survive. The steering payload is durable config re-read at session start and at phase boundaries, **never injected into a running session** (§5).
9. **The pause is idempotent.** Pause sources converge — the engine's bank path and the boundary's unmatched-pause route deliver the same verdict — so the second arrival is a no-op, not a crash. The ledgered transition also clears the inference standby marker inside its own transaction: a paused quest is never "awaiting inference".
10. **Two launch modes, one gate.** `sessions.driver` is `orchestrator` or `operator`, `sessions.mode` is `autonomous` or `interactive`; an operator attach and an orchestrator attempt compete for the same gate and carry identical tools, constraints and audit. The operator's session is inherently the pause-and-steer surface.

**Sources:** v1 DESIGN §5.1–§5.4 (cold-boot, pause, one-writer enforcement, launch modes); v1 DECISIONS DR-04, DR-05, DR-11; I01 §2.9 and its DR-12; `artifacts/failure-modes.tsv` FM-16, FM-19, FM-21; BRIEF §5, §6 L13, L15.

### 2.8 Context budgets — the lines, their modes, and the opt-out

**Hard for every quest and every mode.** The three `quest.*` budget lines are the three quest columns, and the column *is* the line — one naming, no second list:

| line | the live value | default mode | what a crossing does |
|---|---|---|---|
| `quest.web_call_budget` | `quests.web_call_budget` (integer ≥ 0), used = the successful web-tool `tool_calls` rows | **hard** | routes by mode at the boundary: breadth/library → `done (budget)`; a report-bearing work phase → synthesis, never reportless; the build → pause for the operator |
| `quest.token_budget` | `quests.token_budget` (bigint ≥ 0), used = the `usage_events` token rollup | **hard** | same routing |
| `quest.spend_budget_usd` | `quests.spend_budget_usd` (numeric ≥ 0), used = `usage_events.cost_usd` | **hard** | same routing |

**The one enforcement point is the boundary.** The loop's turn-boundary check and the phase boundary sweep are the only two places a line is read, both re-read the value every time (configuration is re-read at every boundary, because steering happens through pause), and hard lines enforce **at turn boundaries** — never mid-flight, so no live context is truncated and no committed work stranded.

**The per-quest opt-out is the only path back to a non-enforcing line.** A quest's `process_config["modes"]` may carry a mode for any config key, and a budget key set to a non-enforcing mode there is the operator's deliberate choice; an advisory crossing **signals** — through the assurance alert surface — and never routes. What the opt-out cannot do is reach another quest: it is the quest's own `process_config`, re-read with the rest of the config.

**`0 = OFF` at both readers of the value.** An accepted zero budget is *no cap*, not a cap of zero. The loop's reader returns early on a zero token budget (a zero is not "exhausted", it is absent — otherwise `0 >= 0` would pause an accepted quest at its first turn boundary, mode-blind), and the boundary sweep's reader resolves a zero budget column to a nil threshold, which cannot be crossed, and the transition guards' right-hand side resolves nil to false. Both readers were written for the same ruling; neither may drift.

**The two rollups are not the same rollup.** The loop's is **session-scoped and `kind: "llm"` only** — what a single turn's budget decision can honestly see. The boundary sweep's is **quest-scoped and over every kind**, embedding spend included, because the quest's budget is the quest's. The difference is deliberate: §6.1's fourth accepted consequence.

**The per-line shape stands for everything else.** Every other `quest.*` line and every `engine.*` line keeps the shape the context-budget record established: `{scope, value, mode}`, values adjustable, hard lines enforcing at the boundary and advisory lines teaching — never a silent truncation. `engine.*` lines read the seeded `engine_config` row's mode; exactly one engine line ships hard, the read-slice cap, because the corpus-read economy is where a teaching note was measured to be too late. Retry caps never consult a mode: they are bounds, not budgets.

**Sources:** v1 DESIGN §7 (context-budget policy, the ingestion lesson); v1 DECISIONS DR-09 (the per-line shape, amended by this edition's DR-15), DR-06; BRIEF §4, §5, §6 L6, L14; `config/db/seeds/transitions.tsv`; §6.1.

### 2.9 The context wall and the turn cap — the window is the bound

**The cap is a backstop; the window is the bound.** `DEFAULT_MAX_TURNS = 128` for every phase kind, finishers included: the previous 64-turn cap ended four of twenty-eight live sessions before any reached the wall, so it was raised and the wall became the real bound. The quest-local `phase.max_turns` override keeps its shape. The interactive exchanges keep their own smaller cap — the briefing contract's `DEFAULT_MAX_TURNS = 64`, inherited by the repair contract — because a briefing is not an autonomous round.

**The wall is measured, not estimated.** The driver tokenizes the **assembled context** — instructions plus every message as its wire JSON — with the provider's own tokenizer, per turn, recording the count on the budgeter and the running peak on the session row. The bands are the derived ones (§2.2): hard is the usable window (`context_window − max_tokens`), warn is ninety percent of it.

**Warn is pressure; hard is the wall.** The warn band refuses **new ingestion** mid-flight — the harness's budget guard raises, the model wraps up with what it has — and the session **continues** at the boundary with one advisory note per session. It is not a stop.

**Hard ends and routes, or pauses and presents — one predicate decides which.** At the hard band the session ends at the turn boundary, and what that end means is stated by the **caller**, not guessed by the driver: the phase runner passes `pause_at_ceiling: finisher_phase?(kind)`. The predicate is one predicate — `finisher_phase?` reads the phase-kind wildcard `any-finisher-phase`, never a second literal list, and `wall_pauses?` is `phase.nil? || finisher_phase?`, so a phase-less boundary holds the finisher law.

- **On a work phase** (`false`): end-and-route. The driver ends the session with **no supervisor call at all** — no menu record, no pause — the runner banks it, marks the round **complete** with the wall as provenance, and the boundary routes (loop, hand-off, or `graph_invalid` → `remediate`); the quest is not paused, and `classify_verdict` maps `:ceiling_ended` to `:completed`.
- **On a finisher** (`true`, also the default for every constructor that states nothing — the briefing and repair exchanges): pause-and-present, for real. The supervisor records the runtime menu on the phase row, ends the session and the quest pauses; `classify_verdict` keeps `:ceiling_ended`. The menu is the two ruled options — **A swap-at-the-wall, B compact-and-continue** — and it is a *record*, because `DR-06` ruled this a runtime operator decision: the loop refuses, reports and presents; it never truncates a live context mid-flight and never casts a compaction policy up front.

**The boundary backstop is kind-conditional.** The stop-rule crossing over the context-window fraction backs up a session that ended over the band: on a work phase it reports and signals and **never routes** — a fresh round cold-boots a fresh context, and routing would double-count the driver's own decision; on a finisher, and at every phase-less boundary, pause-and-present holds as before.

**The declared limit.** `max_turns` is declared, not hoped for: the loop returns `:turn_cap` at the counter, and the classifier maps that to `:failed` on a finisher and `:completed` on a work kind — a work round that hits the cap has done a round's work, a finisher that hits it has not finished the report. Both recorded, neither silent.

**Sources:** v1 DESIGN §7 items 5–6 (transcript ceilings, cache economics), §2.2; v1 DECISIONS DR-06, DR-14; I31 `turn-cap-and-wall`; BRIEF §4, §6 L16; §6.1.

### 2.10 The seed policy

**A fresh random seed per completion request; fill-if-absent; an explicit seed wins.** The mechanism is the decorator (§2.2) and it is the *only* path: `Chat#step` cannot be handed a seed, so the loop wraps the client instead of widening the Chat. The fill is a positive Integer from a 0…2³¹ range, satisfying the ledger's seed CHECK; an explicit seed passes through untouched.

**Every retry carries a fresh seed.** A retry with an identical body **and** seed replays byte-identically, which loops; the decorator makes a fresh pair structural and the governor refuses an identical pair as the complement, so the property survives a caller that bypasses the decorator.

**The dedup guard is the write-time complement.** Canonical-text uniqueness mutates the body at the write, breaking replay determinism at its source. Seed variation is the statistical lever, the dedup guard the mechanical one; I01 owns the second, this the first.

**The audit makes replay diagnoses mechanical.** The served seed is recorded per call on `usage_events.seed`, read from the decorator's own last-served fact — never inferred, never echoed into a prompt (§2.14).

**The substrate gap closed.** The first edition recorded that the gem's request vocabulary carried no seed field and proposed the exact passthrough as a patch, with an interim degradation recorded rather than hidden. The passthrough landed; the decorator delivers it; the interim posture is retired (§5).

**Sources:** v1 DESIGN §8 (seed policy, findings §1.1.10); v1 DECISIONS DR-07; BRIEF §9 (`§3 L14 Determinism awareness` — the seed policy as built); I01's `usage_events.seed`.

### 2.11 The subagent profile — read-only survey, no recursion

**Registration is restriction.** A child's registered tool set *is* its surface: the harness registers the profile's list and nothing else, so an unregistered tool is not reachable, not merely discouraged. The day-one profile is `survey` — status, search, the listings, paths, sliced reads and the graph's read surfaces: no mutations, no web fetch, **no subagent spawn**. Profiles are config data, not code.

**No recursion, refused at spawn.** A profile containing `subagent_spawn` is refused **at spawn time** with a teaching refusal — a child cannot spawn children — checked on the list, before any row is written.

**Spawn returns immediately; verification is a separate query.** Every spawn returns a run id while the child keeps running on a detached reactor child task. Verification is **always** a separate status query keyed by run id against the run registry. A missing tool result never implies a dead process: an unknown run id surfaces as `:unknown`, the poller retries at `engine.subagent_status_poll_s`, and only the registry's own terminal states mean death.

**Child sessions are sessions.** Each run gets its own `sessions` row — same quest, same phase (`phase_id` NOT NULL is total) — so the cost chain session → phase → quest → user covers child spend by construction, and the transcript and audit law apply identically. Detached children run on the operator's ladder (`ladder.rb`), bound to the same harness, write-guard and budgeter.

**The deadline suspends.** A child runs under `engine.subagent_timeout_s`, the countdown slicing toward it while consulting the inference-busy registry: a slice spent behind a saturated inference thread advances nothing, so a band survey queued behind busy quests cannot die en masse at the deadline — and a never-busy child fires exactly as one sleep would.

**The band-survey check.** Survey workers may run over **disjoint** numeric bands; the runner checks the partition before spawning — pairwise disjoint, gap-free, union equal to the target range — so a merge gap is detectable, never silent.

**Sources:** v1 DESIGN §6 (subagent pattern), §6 bullet "band-survey"; v1 DECISIONS DR-08, DR-10; I11 `inference-multiplex` (the suspending deadline); `artifacts/failure-modes.tsv` FM-20.

### 2.12 Spend at the call site

**The seam is the gem's telemetry sink, and its completeness is structural.** Exactly one of `on_completion_end` **XOR** `on_completion_error` fires per completion, retries inside it and tool execution outside it — so "one row per API call" is a property of the protocol, not a convention. `SpendRecorder` asserts it: a second terminal hook for one completion **raises** rather than double-recording.

**The row.** `user_id`, `quest_id`, `phase_id`, `session_id` (the tenancy chain, total); `kind` (`llm`, or `embedding` at the embed site); `model` — the model actually served, never a prompt echo; `input_tokens`, `output_tokens`, `cache_read_tokens`, `cache_write_tokens`, `reasoning_tokens` — what the provider returned; `seed` — the seed served (§2.10); `cost_usd` — from the row's own pricing columns, **NULL for a local or free call**, because a currency invented for a local engine is a lie with a long half-life.

**Buffered, then same-transaction.** Rows are buffered at the hooks and written by one `flush!` **inside the turn transaction**, with the transcript append. Every failure path flushes before it escalates — a cancelled turn, a failed creation, a salvage — so a call that cost tokens but produced nothing still lands its row. A creation failure records a zero-token row; a salvage records the **salvaged partial's usage**, the only recoverable mid-turn count; a dialect that cannot report usage records the zero row as an honesty marker.

**The embed call site is the same classes**, under the same tenancy pins, with `site: :embed` (§2.6) and resume idempotent through the embed job's own idem key. The class is shared; the job rows are not this component's.

**Budgets read the ledger, never stored counters** — the used values in §2.8 are rollups computed at the boundary, so a crash can never strand a stale counter.

**Sources:** v1 DESIGN §9 (spend recording), §1.1 finding 7; v1 DECISIONS DR-03, DR-12; I01 §2.9 (`usage_events`); I03's embed-spend wiring; BRIEF §6 L13, §8 D10.

### 2.13 The inference-busy hold — waiting, not failing

**One code, and nothing else.** A `RateLimitError` whose parsed body carries `error.code == "at_capacity"` is **our own gateway's** capacity signal: another quest holds the inference thread. An unparseable body, an absent code or any other code is *not* the signal and keeps the rate-limit class's law — a hosted provider's 429 must never be mistaken for our queue.

**Waiting, not failing.** The busy arm never consults a cap and never exhausts: nothing banks, nothing pauses, no phase attempt is burned, and the arm returns a burst record rather than an attempt count. The backoff is the same jittered shape with the busy cap substituted — `rand · min(engine.inference_busy_backoff_cap_s, 0.5 · 2^attempt)`, flattened at 180 s, repeating for as long as it takes.

**The registry.** Every session inside a busy burst is marked in a process-wide registry — a *signal*, not a state: a child's suspending deadline (§2.11) reads it, and nothing else does.

**The marker and its one alert.** On the burst's **entry** — the marker's NULL → set transition only — the supervisor sets `quests.awaiting_inference_since` and the driver publishes one `assurance_alert` (predicate `awaiting-inference`, signal `inference_busy`). Ten parked quests produce ten alerts, not a stream. The marker is a nullable timestamp, never a lifecycle state: the quest stays `active` while parked, which keeps the one-worker-per-active-quest law untouched.

**Two clear seams and the pause.** The marker and the registry die on the next successful step (`clear_inference_busy!`, gated on the registry, so a never-busy quest pays nothing) and on a failure that is not the capacity signal — a busy window outliving its cause would suspend a child's deadline forever and print a lie. The pause clears the marker **inside** the ledgered transition's transaction: a paused quest is never awaiting inference.

**Sources:** v1 DESIGN §2.5 (L1–L3 layering); I11 `inference-multiplex`; `config/db/seeds.rb`'s `engine.inference_busy_backoff_cap_s`; `artifacts/failure-modes.tsv` FM-07.

### 2.14 Prompts carry no identity — the audit columns are the only source

**The seam and the raise.** `apply_context!` runs before every step, over the instructions and every message rendered as its wire JSON, checking the provider row's own identity strings — the model id, the base URL, the row name. A hit is a refusal naming the leaked strings and the rule: identity lives in `sessions.model` and `usage_events.model` only, so fix the contract's assembly. The loop does not scrub and continue — a scrub would hide the defect in the one place the operator reads.

**Why it is a law and not hygiene.** An echoed config string is misinformation with a long half-life: the mid-quest model-swap census needed three independent signals to prove the endpoint switch *because* one echoed `quest.model` string sat in the transcript, and every later reader of that transcript read the wrong model. The audit columns are the identity source; the prompt is not.

**Sources:** v1 DESIGN §5.5 (prompt-echo prohibition), §10 (`E-NOECHO`); v1 DECISIONS DR-11; BRIEF §6 L13.

## 3. Laws and invariants

### 3.1 The component's share of the nineteen laws

| law | what this component does with it | primary enforcement point |
|---|---|---|
| **L6** — termination is practical | the budget is a real terminus: breadth and library end `done (budget)`, the build and a finisher pause; the queue's emptiness is I06's | `PhaseRunner#rule_mode` + the transition rows; §2.8 |
| **L9** — refusals that teach; fused writes | every refusal names the fix; a mutation, its audit row and its transcript line land in one transaction | `ToolHarness#invoke` + `TranscriptLedger`; §2.4, §2.5 |
| **L10** — the prompt is the codebook | the loop reads task text from the contract and never re-words it; derived values are recomputed, never stored | the `assemble_context` hand-off; §2.8 |
| **L13** — durable state, audited calls, never-raw | no in-memory-only state; every call audited; the model never sees raw error text | `SessionSupervisor#cold_boot`, the never-raw arm; §2.5 |
| **L14** — budgets enforce | hard for every quest and every mode; the boundary is the one enforcement point; the opt-out is the only way back | `rule_mode`, `GuardValues#config_value`, `ContextBudgeter#budget_exhausted?`; §2.8, §6.1 |
| **L15** — steering is through pause | pause lands at a boundary or by cancel; configuration is re-read, never injected | `SessionSupervisor#pause_quest!`; §2.7 |
| **L16** — the context window is the bound | the window, measured with the provider's tokenizer, ends and routes a work round and pauses-and-presents a finisher; the cap is a backstop | `boundary_checks!`'s hard arm, `classify_verdict`, `wall_pauses?`; §2.9 |
| **L17** — derived-ness, no blind spots | `context_tokens_peak`, the usage rows, the audit rows and the transcript line types are the measurable surface; a digest carries its band | `ContextBudgeter#record_context_tokens!`, `SubagentRunner#check_bands!`; §2.11, §6.3 |

**Sources:** v1 DESIGN §10 (the loop's constraint catalog); BRIEF §6 L6, L9, L10, L13, L14, L15, L16, L17; v1 DECISIONS DR-01–DR-14.

### 3.2 The failure-modes catalog is the law of record

[`artifacts/failure-modes.tsv`](artifacts/failure-modes.tsv) is the executable heart of this design and holds **twenty-seven rows**, FM-01 through FM-27. The first edition's prose header called the file twenty-five modes while the file held twenty-six; the prose now follows the artifact, which is the law.

**A row is a contract in four parts, plus two columns that make it auditable.** The **signature** names the mode in the model's and the provider's own terms; the **class** fixes the handling family; the **required behavior** is what the loop must do, in the imperative; the **bound** is the number, cap or deadline that makes it bounded. Then **evidence** — a `<path> §<literal>` citation that must *resolve*, path and literal both — and **destination**, the registered components that hold the law.

**What the gate proves.** `artifacts/check-failure-modes.sh` checks the exact seven-column header, seven TAB-separated fields per row, no empty cell, at least twelve rows; ids unique and sequential; every class inside the four-name enum; **every evidence cell resolving** — the path exists by absolute, repo-relative or space-root-relative form, and the literal after the `§` actually appears in the resolved file — and twelve named minimum laws present by token. The design census re-runs the structure and **every evidence anchor** as ordinary Minitest inside the serial suite, so a citation that stops resolving fails the suite as well as the shell gate.

**What each class owes.** `retryable`: a bound, a fresh seed per attempt, an escalation loud at the cap. `terminal`: no retry, a named class and status, a pause or a unit failure — never a speculative re-attempt. `wedge-guard`: a deadline **and** a teaching refusal making the mode structurally impossible, plus an alert, because the fix is a narrower request rather than a retry. `budget-guard`: a quantified ceiling whose crossing changes behaviour — refuse ingestion, shrink once, bank, route — never a silent continue.

**The §3.3 table below is the same law in prose** — one row per catalog row, same class, every destination named — so the prose cannot drift from the artifact.

**Sources:** v1 DESIGN §2.5 (the class taxonomy), §11 (R-045); v1 DECISIONS DR-02; `artifacts/failure-modes.tsv` (FM-01…FM-27); BRIEF §6 L9.

### 3.3 The failure-mode → handling table

**The bound column is this table's short form of the catalog's.** `artifacts/failure-modes.tsv` is the law of record (§3.2)
and its `bound` cell is the authoritative one; a cell here names the key and its value in the machine's own terms, or the
structure where the bound is not a number. Where the two disagree the cell is the defect — this edition corrected FM-15's,
which had named `engine.stream_retry_cap` (2) against the catalog's `engine.transport_retry_cap` (default 3) — and one
catalog cell lags the machine rather than being mirrored: FM-02's still carries the November byte ceilings
(450,000 / 496,000) where the machine's wall is the fraction of the usable window (§2.9, DR-14).

| FM | class | the handling, in one line | the bound | the component |
|---|---|---|---|---|
| FM-01 | retryable | retry the turn with a fresh seed in the same session; count the phase attempt; bank and end it at the cap | `engine.transport_retry_cap` (3), then `engine.phase_attempt_cap` (3) | LoopDriver |
| FM-02 | budget-guard | warn refuses new ingestion and the session continues; hard ends the session at the boundary and the operator decides from the recorded menu | the derived bands (`context_window − max_tokens`, 90 %) | ContextBudgeter |
| FM-03 | wedge-guard | prevented by default: a fresh seed per request, an explicit seed wins, the dedup guard mutates at the write | the per-request fill + the identical-(body, seed) refusal | ProviderDesk |
| FM-04 | wedge-guard | every tool call runs under a deadline that cancels the task and returns the loud teaching refusal | `engine.tool_timeout_s` (120) | ToolHarness |
| FM-05 | retryable | bounded jittered backoff above the gem's own immediate creation retry, a fresh seed each | `engine.transport_retry_cap` (3) | RetryGovernor |
| FM-06 | retryable | bounded jittered retry, then probe provider health and fail the attempt loudly; the failed call still lands a zero-token row | `engine.transport_retry_cap` (3) | RetryGovernor |
| FM-07 | retryable | honour the retry headers with a longer class cap; at the bound stop the attempt and escalate to pause | `engine.rate_limit_retry_cap` (5), `PAUSE_ON_EXHAUSTION` | RetryGovernor |
| FM-08 | retryable | bounded jittered retry, then fail the attempt and escalate; the spend row lands per failed call | `engine.server_error_retry_cap` (3) | RetryGovernor |
| FM-09 | budget-guard | never retry the same body: shrink the context and re-issue once; unshrinkable banks the session at the boundary | the shrink-once flag, then the FM-02 machinery | ContextBudgeter |
| FM-10 | terminal | fail loud and refuse any silent translation: the dialect key is named and the quest pauses for reconfiguration | boot-time `ArgumentError`; the terminal arm | ProviderDesk |
| FM-11 | retryable | a malformed argument finalize becomes that call's error result carrying the marker verbatim; the tool never executes | the `ToolArgumentsFailure` marker | ToolHarness |
| FM-12 | retryable | the in-band unknown-tool refusal adds the session's legal-tools list so the refusal teaches; the model re-calls | `engine.unknown_tool_alert_at` (3) consecutive unknowns → one wedge alert | ToolHarness |
| FM-13 | retryable | persist the salvaged partial and its usage as audit, never into live history, and retry with a fresh seed | `engine.stream_retry_cap` (2) | RetryGovernor, TranscriptLedger |
| FM-14 | wedge-guard | the gem's drop-and-count tolerance is never re-tightened; the count is recorded and alerted at threshold | `engine.dropped_chunk_alert_threshold` (3) | StreamWatch |
| FM-15 | retryable | persist the salvage **and** the usage row from the salvaged usage — the tokens were spent — then retry | `engine.transport_retry_cap` (3) | RetryGovernor, TranscriptLedger |
| FM-16 | terminal | refuse the second writer loudly, naming the holder session and driver; the write-guard rechecks every mutation batch | the quests-row `FOR UPDATE` gate | SessionSupervisor |
| FM-17 | budget-guard | stop starting turns at the boundary; the quest pauses and the boundary routes by mode, never reportless | the three hard `quest.*` lines, reread at every boundary | LoopDriver, SessionSupervisor |
| FM-18 | wedge-guard | alert only — the text carries the do-not-kill-on-this-alone rule; the unattended window elapsing pauses | `engine.slow_stall_bytes` 100 / `slow_stall_window_s` 1200; `unattended_pause_s` 3600 | StreamWatch |
| FM-19 | terminal | pause at the boundary when the turn can complete, else cancel: no phantom terminal, nothing appended | the turn boundary or `Chat#cancel` | SessionSupervisor |
| FM-20 | wedge-guard | spawn returns immediately; verification is always a separate run-id query; no result never means dead | `engine.subagent_timeout_s` (1800), poll 30 | SubagentRunner |
| FM-21 | retryable | the reaper stamps `ended_at` on orphaned sessions; the successor cold-boots from store-backed reads only | the reaper sweep | SessionSupervisor |
| FM-22 | budget-guard | sliced reads above the cap, extract-as-you-read, retrieval-first; a cold boot never re-reads a predecessor's work | `engine.read_slice_cap_chars` (8,000), the one hard engine line | ContextBudgeter, ToolHarness |
| FM-23 | retryable | the embed call site shares the loop's retry classes; resume is idempotent through the job's own idem key | `engine.embed_retry_cap` (3) | RetryGovernor |
| FM-24 | budget-guard | the prompt prefix stays append-only within a session; the cache wall alerts on zero cache reads at high context | `cache_wall_tokens` per provider row | ContextBudgeter, ProviderDesk |
| FM-25 | wedge-guard | the sink asserts the terminal invariant, so one row per call lands even on error paths | the gem's terminal-hook protocol | SpendRecorder |
| FM-26 | terminal | fail loud on the class and status verbatim — the gem is final, the loop adds no retry — and pause to reconfigure | the terminal arm | ProviderDesk |
| FM-27 | retryable | teach in session: the corrective message naming the leaked tools and the legal surface, the audit row, the `teaching` line, one alert | `engine.tool_leak_teach_cap` (3), then the shared phase-attempt escalation | LoopDriver, ToolHarness |

**Sources:** `artifacts/failure-modes.tsv` FM-01…FM-27 (the class column and the destination column, verbatim); v1 DESIGN §2.5; `config/db/seeds.rb`'s `engine.*` defaults; DR-15 item 6.

### 3.4 The refused-when list, and the four frozen texts

Every refusal here names the fix. Some are the frozen texts of §2.4; the rest are the loop's own — all `Engine::Error`, with an `error_class` that survives into the audit row.

| condition | frozen outcome | the alternative it names |
|---|---|---|
| a call naming no registered tool | the unknown-tool refusal, with this session's legal-tools list | "call one of those — the tool name IS the operation; there is no op key" |
| a second live writer holds the quest | the write-guard refusal, naming the holder session and driver | "pause-and-resume to take over" |
| a tool over `engine.tool_timeout_s` | the tool-deadline refusal, with what ran and the elapsed seconds | narrow it: a smaller range, a narrower pattern, fewer rows |
| any non-domain exception inside a tool | the tool-failure line, class name only | "retry the call once, then" the tool's own route-around |
| a database CHECK refusing a write | the constraint teaching, the constraint's name as the rule | adjust the call to satisfy it |
| a malformed argument finalize | the marker's message verbatim, `ok: false` | re-call with parseable arguments |
| an unoffered tool call kept as text (`FM-27`) | the kept-call teaching, the leaked names and the legal surface | re-issue the operation as a call to a legal tool |
| a prompt carrying provider or model identity | the E-NOECHO refusal, naming the leaked strings | fix the contract's assembly; identity lives in the audit columns |
| a subagent profile containing spawn | the profile-gate refusal | use a read-only profile for nested runs |
| overlapping or gapped band partitions | the band-survey refusal naming the overlap or the gap | repartition the target range |
| a retry with an identical body and seed | the replay refusal | every retry carries a fresh seed |
| a zero-token or unreported usage | not a refusal: the zero row is an honesty marker | — |

**Two texts are consumed here rather than authored.** The four frozen refusal texts are I05's — [harness.md](../../design/I05-tool-surface/artifacts/fixtures/harness.md) is the law of record and the harness constants mirror it byte-for-byte, with the tests as the comparison. The three-zeros definitions and the remediation message are I06's ([I06](../../design/I06-quest-process/DESIGN.md)), defined once in the phase contract and referenced by every contract and every remediation, this component only *carrying* the string through the terminal-remediation seam (§2.1) — re-wording them would recreate the misdefinition incident they were written to kill.

**Sources:** v1 DESIGN §2.4 (refusals, caps, the unknown-tool shape); `design/I05-tool-surface/artifacts/fixtures/harness.md`; the three-zeros definitions in the phase contract; I15's never-raw law; BRIEF §6 L9.

## 4. Artifacts and checkers

### 4.1 What is machine-checked here, and how to run it

Four machines read this component, and each is runnable from the repository root.

**The catalog's gate** — `bash artifacts/check-failure-modes.sh` — parses `artifacts/failure-modes.tsv` and prints one line per proof (§3.2): structure, ids, classes, **every evidence citation resolved**, the twelve minimum laws. Its output of record is the last line: `check-failure-modes: PASS (27 failure modes)`.

**This component's coverage gate** — `bash artifacts/check-coverage.sh` — proves four laws: (1) the traceability table in §4.2 covers R-038…R-046 exactly once each, each row `DESIGNED` or `DEFERRED` with a destination entry named; (2) `DECISIONS.md` is sequential and unique and every record is **either** a two-line stub (archived header with ` → v2 §…`, then the one ruled pointer line) **or** a full record with non-empty Status, Decision, Rationale and Alternatives considered, the six required records present by header token; (3) the component registry (§2.1's fence) equals the catalog's destination column **in both directions**; (4) I01, I02 and I03 are byte-identical to their ratified state. Step (2)'s two shapes are the R-12 widening: the gate otherwise demands a Status line from every record and cannot read a stub, so the component's own instrument was widened to the smallest diff that reads both — and it still vetoes a stub with its pointer line deleted and a full record with its Status removed, naming the record.

**The design census** rides the serial suite: `TEST='test/design/*_test.rb' bundle exec rake test:serial`. Eight census files parse the live artifacts as ordinary Minitest, re-asserting the catalog's structure and every evidence anchor, the traceability range read from the gate's own header line, and the DR parse — the record index must keep parsing as records, which is why the stubs are shaped as they are.

**I08's consumption map** is the fifth reader, from another component: `check-consumption.sh` derives its required pairs from these artifacts (every FM id, every component name) and requires each in exactly one I04-owned map row. A catalog row therefore grows that derived minimum by one, discharged here with one map row.

**Sources:** `artifacts/check-failure-modes.sh`, `artifacts/check-coverage.sh` (their own header laws); `test/design/*`; `design/I08-app-architecture/artifacts/check-consumption.sh`; DR-15 items 6–8.

### 4.2 The traceability table — R-038 to R-046

| R-item | Status | Carried by | Destination |
|---|---|---|---|
| R-038 | DESIGNED | §2.1 the components and turn cycle, §2.2 the provider boundary and dialects, §2.3 the streaming protocol, §2.4 the harness; DR-01, DR-13 | strict-mode tool-schema consequences → I05; per-phase routing → I06 |
| R-039 | DESIGNED | §2.4 the harness contract, §2.6 retry classes and layers, §2.5 the audit; DR-02 | tripwire consumption of the wedge and stall signals → I07 |
| R-040 | DESIGNED | §2.8 the budget lines, §2.9 the wall and the cap, §2.5 the transcript measure; DR-06, DR-09, DR-14 | compaction shapes → the implementation arc; per-source slicing → I06 |
| R-041 | DESIGNED | §2.10 the seed policy, §2.2 the decorator as its one path; DR-07 | both former gaps are landed: `usage_events.seed` and the passthrough |
| R-042 | DESIGNED | §2.8 the ingestion lines and the read-slice cap, §2.9 the context measure; DR-09 | read-tool caps and refusal texts → I05; mega-context routing → I06 |
| R-043 | DESIGNED | §2.7 the session lifecycle, §2.1 the terminal-remediation seam; DR-04, DR-05, DR-11 | worker-registry hosting → I08; the steering payload's re-read → I06 |
| R-044 | DESIGNED | §2.11 the subagent profile, §2.4 the profile-restricted surface; DR-08, DR-10 | band-survey law text in the task texts → I06; digest merge caps → I05 |
| R-045 | DESIGNED | `artifacts/failure-modes.tsv` (§3.2, §3.3) and its gate; the class taxonomy in §2.6 | implementation-arc contract tests; tripwire predicates → I07 |
| R-046 | DESIGNED | §2.12 spend at the call site, §2.8 the budgets read the ledger; DR-03, DR-12 | pricing config rows → I08; the embed spend site → I03 |

**Sources:** v1 DESIGN §11 (the traceability table); v1 DECISIONS DR-01–DR-14; `artifacts/check-coverage.sh` step 1.

## 5. Retired / superseded

| what v1 held | verdict | the authority |
|---|---|---|
| The three budget lines were non-enforcing per line by default. | **Superseded.** They are hard for every quest and every mode; the per-quest `process_config["modes"]` toggle is the only way back and an advisory crossing signals without routing. The per-line *shape* stands for every other line. | BRIEF §6 L14 as amended by R-13 (2026-12-06), BRIEF §5's judgment-call bullet as amended by R-19, I38, §2.8, §6.1, DR-15 |
| The turn cap was the bound the loop lived inside. | **Superseded.** 128 is a backstop; the context window is the bound, measured with the provider's tokenizer, and a work round ends at the boundary and routes while a finisher pauses and presents. | BRIEF §4, §6 L16; DR-14; §2.9 |
| The seed policy's recorded degradation — the interim sampling jitter while the substrate carried no seed field. | **Superseded.** The passthrough landed; the decorator injects the real seed; the served seed is audited. | DR-07; §2.10 |
| A non-domain exception inside a tool could surface to the model as raw text. | **Superseded, and additive.** The never-raw law: one frozen teaching line per failure, the raw class in the audit row, the raw message and backtrace in the operator log once. | BRIEF §6 L13; I15; §2.4, §2.5 |
| The ledger's cache, reasoning and seed columns were an awaited operator ruling. | **Superseded.** The additive columns landed, and they are what the spend rows write. | DR-12; §2.12 |
| Concurrent control surfaces — steering a running session without pausing it. | **Rejected, and the rejection stands.** Recorded so it is not re-litigated: a second actor mutating a running quest's configuration races the writer. | BRIEF §5, §6 L15; DR-04; v1 DESIGN §5.2 |
| The catalog's stated size in v1's own prose header. | **Corrected.** The prose follows the artifact: the file holds twenty-seven rows (§3.2). | `artifacts/failure-modes.tsv` |

**What stands.** The per-line budget shape with its adjustable values and turn-boundary enforcement (for every line that is not one of the three budget lines); the four refusal texts and the model-visible outcome law; pause-reconfigure-resume and the one-writer home; the transcript as the audit, appended verbatim and never rewritten; the retry layering with wedge guards as deadlines; the subagent discipline; the spend chain and its terminal invariant; the prompt-echo prohibition; the catalog as the executable heart. Nothing above was retired because it was wrong: each was replaced by a machine that runs better law, and the record of why is in the archive.

**Sources:** v1 DESIGN §7, §8, §10; v1 DECISIONS DR-04, DR-06, DR-07, DR-09, DR-12, DR-14; BRIEF §4, §5, §6, §9; DR-15.

## 6. Open

### 6.1 The budget lines as the machine now stands — the accepted consequences, stated as law

Five facts as the machine enforces them, then the consequences the operator accepted: facts one and two here, three to five below. **Hard for every quest and every mode**: the three `quest.*` budget lines admit no mode-blind exception and no per-mode relaxation; the per-quest `process_config["modes"]` opt-out is the only path back to a non-enforcing line, and a line made advisory there **signals** — one assurance alert at the crossing — and never routes. **`0 = OFF`** at both readers: an accepted zero is no cap, not a cap of zero, so a quest with a zero budget is never paused at its first boundary by an inequality between two zeros, and the transition guards' nil threshold cannot cross.

**Third: a budget crossing in the build pauses through its own transition row, at ordinal 54, above every wildcard.** The row is `decompose` / `budget_exhausted` → `paused` / `pause-and-present`, and it sits above the `any-work-phase` row that would otherwise carry the build to synthesis — so the build never routes to synthesis on a budget crossing, and the map that remains (staged sources unmined, active chapters unbuilt) is the operator's to dispose of. `explore` and `survey` keep their own rows above the wildcard too, because for breadth and library the budget **is** the declared terminus: `done (budget)`, never `paused`.

**Fourth: FM-17's accepted gap, in the loop's own terms.** The loop's per-turn token pause runs **before any phase boundary runs** — it is the first statement of every turn — so a token crossing observed inside a session never reaches the boundary's breadth or library terminus; the quest pauses from inside the loop instead. This is real for exactly the crossings the boundary sweep observes (the quest-scoped, all-kinds rollup) and not for the ones the loop observes (the session-scoped, `llm`-only rollup): the two rollups differ, deliberately, and the narrower one wins the race. When the gap was put to the operator the answer was: *"yep, those are the accepted results of enforcing budgets. it's understood."* It is law here because the stop law is this component's to state, and redesigning it — one rollup, or the pause moved after the boundary — is a loop-stop-law change, not a documentation arc's to draft.

**Fifth: the attribution edge.** An embed job names one quest and the per-source idem key carries no quest, so when two quests stage the same source the second **under-counts its own embeddings** until split attribution is built. The spend is not lost — it sits on the first quest's ledger — but the second's embedding total is short, a real inaccuracy in a budget input. Accepted (R-15 (a)); split attribution is post-arc.

**Sources:** I38 `budget-enforcement`'s ENTRY-5 verdict block; BRIEF §4, §5, §6 L6, L14; `phase_runner.rb#rule_mode`, `GuardValues#config_value`, `ContextBudgeter#budget_exhausted?`, `loop_driver.rb#boundary_checks!`, `config/db/seeds/transitions.tsv` ordinal 54; DR-09 (amended), DR-15.

### 6.2 The terminal arm's audit blind spot (P11)

The harness's rescue ladder re-raises `ArgumentError` **above** the audit write. That is correct for the batch — a dispatch-boundary arity failure is a declaration defect, not a call's result, and the gem re-raises it out of the batch so the whole turn fails — but it means a declaration defect escapes with **no `tool_calls` row at all**. The one arm that produces no audit is the one arm that signals a *tool author's* bug, so the blindness is invisible to the audit census and to the never-raw sweep in exactly the case where a census would help.

The arm is in `ToolHarness` and this lane may not touch Ruby. **Recorded, with the owner named — the implementation arc — and never repaired here.** A future fix would audit the defect *before* re-raising (a row with `ok: false` and a class of its own) without changing the re-raise.

**Sources:** `tool_harness.rb`'s rescue ladder (the `ArgumentError` arm above the `audit!` call); v1 DESIGN §2.4; DR-15 item 9.

### 6.3 The engine seams as measurement points

The loop's law is measured, not asserted, and these are the seams a reader or a census can measure it from:

- **`sessions.context_tokens_peak`** — the running maximum of the real token count of the assembled context, written with `GREATEST` per turn: the context ceiling's evidence and the measure the stop-rule crossing reads.
- **`usage_events`** — one row per call, failure and salvage and embedding included, with the served model, the four provider token columns, the served seed and the priced cost; the spend chain and the budget rollups both read it.
- **`tool_calls`** — one row per call, `(session_id, seq)`-unique, with the tool, op, args and result as jsonb and the `ok` / `error_class` pair. Refusals included, which is what makes the "untouched" predicate readable.
- **The transcript's line types** — `text_delta`, `thinking_delta`, `tool_call_start`, `tool_call_end`, `tool_result`, `final`, `salvage`, `teaching`, `operator`: what the model saw, was told, was taught, and what the operator said, in one append-only blob.
- **The watcher's signals** — SLOWSTALL, the size-ceiling band, dropped-chunk counts, empty-completion counts, the cache wall, the unknown-tool storm — recorded counts and signals, never implemented predicates: the tripwire *predicates* over them are I07's, and saying so is part of the seam.

**Sources:** v1 DESIGN §2.5, §9, §10 (the measurement posture); v1 DECISIONS DR-03, DR-06, DR-13; I01 §2.9; BRIEF §6 L17.

### 6.4 BRIEF §10 items that touch this component

The BRIEF's named-not-ruled list touches this loop in five places, each recorded in the BRIEF's own terms with what the loop has and whose question it is.

- **The finisher's contract (D35)** — a report-completeness term, a durable verification artifact, an `evidence_detach` primitive, report-version carry-forward. The loop has the finisher phase and the pause-and-present wall; it has no completeness term, because the report's shape is I07's audit and the contract is the BRIEF's open item. **The BRIEF's.**
- **The K279 audit gate** — when the loop asks "is this decomposition right, is more needed?". The loop has the coverage-gated hand-off (I06's rows) and the three-zeros boundary; it has no gate that asks the question. **The BRIEF's.**
- **Saturation** — structural candidates only, no terminator. The loop has the queue's emptiness (I06) and the budget (this component), and no saturation terminator, deliberately. **The BRIEF's.**
- **Whether depth should also loop on unmined sources (D29 (3))** — the build's unmined-source loop is depth's twin today; whether depth gets one changes I06's transition rows, not this loop. **The BRIEF's.**
- **The Retire entry** — the three legacy kinds' transition rows, codebook rows and stop rules leave the seeds; D14 resolves with them. The loop already treats them as unreachable for any mode-bearing quest, and **no lane may pre-empt the entry**: the rows leave when it lands, with the operator's export precondition met. **The operator's.**

And one thing this section states rather than defers: **a finisher that hits the wall or the cap pauses and presents, and that pause IS the reserve.** The loop does not spend the operator's attention while the work is progressing, and does not spend the work's remaining capacity silently — the pause is where the judgment goes, which is why it is the finisher's terminal behaviour and not a failure.

**Sources:** BRIEF §10 (each item quoted), §4, §5; v1 DESIGN §12 (deferrals); DR-14; R-13 item 2; §2.9.
