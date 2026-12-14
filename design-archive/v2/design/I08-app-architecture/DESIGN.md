# I08 — app-architecture: DESIGN

> **Second edition — re-baselined 2026-12-06** from the November ratification and its eight decision
> records, under BRIEF v2. The first edition is archived byte-identical at
> `design-archive/v1/I08-app-architecture/` and is not required reading. Every section names its
> sources. Where this document and the machine disagree, the machine wins.

This is the application that hosts the other seven components: the six Hanami slices and the root app,
the process topology (a launcher, one quest worker per active quest, one job worker), Redis's exact
role, the object store, the SSE stream and its eleven events, the nine operator surfaces with the
steering console, the security posture, the test topology, deployment, and the consumption law that
ties the corpus together. It owns R-073–R-081 and consumes I01–I07 as they now stand; it proposes no
new law about the graph, the loop, the process or the assurance machinery.

## 1. What this component is for

The design phase's last component answers one question: given the model (I01), the cross-quest law
(I02), retrieval (I03), the loop (I04), the tool surface (I05), the process (I06) and assurance
(I07), what process runs what kind of work, what crosses the wire, what the operator sees, how it is
built and tested, and how it is deployed? I08 answers with the HOST and nothing else — which slice
serves which subsystem, which process executes which job, which event carries which change, which
page reads which view, and in what order the implementation arc built it. The host is not a
subsystem of the quest engine; it is the surface through which a human and a browser reach one.

Two boundaries are worth stating because they are the ones a reader gets wrong. **The engine is not
an HTTP surface**: I04's ten components live in `lib/kquest/engine/`, hosted only by a quest-worker
process; no slice runs the loop and no route reaches it (§2.1, DR-01). **The stream is not the
record**: the durable ledgers are the truth and the SSE streams are a live tail plus a reconnect
backlog (§2.5); every panel that must survive a reconnect reads the ledger, and the stream's cap
bounds memory rather than history.

The consumption law is this component's own contribution to the corpus (§3.2): every artifact
inherited from I01–I07 has a named consumer here, expressed in `artifacts/consumption-map.tsv` and
proven by `artifacts/check-consumption.sh`, which derives its required set from the prior artifacts
themselves. Seven components and a host that consumes none of them would be seven essays; the map is
what makes the corpus one design.

**Sources:** v1 §0, §1; DR-01; BRIEF §2, §6 L11, §8.

## 2. The design

This section states the host as the machine now has it: the slices and the root app (§2.1), the
process topology (§2.2), Redis's exact role (§2.3), the store (§2.4), the event stream (§2.5, §2.6),
the operator surfaces (§2.7), the steering console and its menus (§2.8), the launch gate and the
worker registry (§2.9), the corpus pipeline (§2.10), the assurance wiring (§2.11), the security
posture (§2.12), the test topology (§2.13), deployment (§2.14) and the implementation arc as it ran
(§2.15).

**Sources:** v1 §1–§12; DR-01–DR-08; BRIEF §4, §6 L10, L13, L15, §8, §11.

### 2.1 The six slices and the root app

The Hanami 3 slice layout maps the HTTP-serving half of BRIEF §2's subsystems one-to-one onto slices.
The minted module name is `Kquest`; `config/routes.rb` mounts `slice :quest`, `slice :graph`,
`slice :reports` and `slice :watch` at `/` (each slice's own `routes.rb` carries its URLs) and routes
the root to the dashboard. Fifty-six route lines carry a URL across `config/routes.rb` and the four
slices' route files — a verb route or the root — and the five statements that do not are the four
`slice` mounts and the healthcheck mount at `/up`.

| slice | subsystem (BRIEF §2) | what it actually hosts | adopted substrate |
|---|---|---|---|
| `slices/corpus` | Corpus | relations and repos over `sources`, `quest_sources`, `chunk_strategies`, `chunks` and the two views `unmined_sources` / `decompose_remaining` — a data layer with **no route and no action** | the ROM relation/repo pattern |
| `slices/retrieval` | Retrieval | relations and repos over `embedding_models`, `embed_jobs` and the two per-model vector tables `emb_bge_m3_1024` / `emb_minilm_ab_384` — a data layer with **no route and no action** | the job-queue construction (`config/providers/job_queue.rb`) |
| `slices/graph` | Graph | the map (the frontier page and its CSV), the graph browser, the evidence-span door, the frontier's hand-add / file-beside-a-chapter / unfile doors, the conflict and hypothesis writes | plain ROM relations over the I01 schema; the I01 canonical-query objects |
| `slices/quest` | Process | the quest view, the lifecycle doors (pause, resume, archive, re-open), the steering console and its repair-session doors, the cost views, the interactive briefing | session auth (`app/actions/sessions/`), cookie sessions (`config/app.rb`) |
| `slices/reports` | Product | the report view and its body-blob door, and the write doors: draft, bind, flip, import mark | the uploader's storage half (§2.4) |
| `slices/watch` | Assurance surfaces | the per-quest and per-user stream actions, `/metrics`, the alerting page and its acknowledge door | `app/stream_action.rb`, `lib/kquest/sse.rb`, `lib/kquest/sse/fanout.rb` (§2.5) |

The root `app/` keeps what the substrate shipped — the auth actions, the healthcheck mount, force-ssl,
the credentials store — plus the dashboard, the create-quest form and the seven workspace/grant write
doors (`POST /workspaces`, `/workspaces/:id/rename`, `/members`, `/members/remove`, `/grants`,
`/grants/public`, `/grants/:id/revoke`). **No slice runs the agent loop** (DR-01): I04's ten
components are plain application code in `lib/kquest/engine/`, and their only host process is the
quest worker of §2.2. The `ProviderDesk` name is used verbatim; "seam" stays retired as a component
name.

Two slices are deliberately thinner than the first edition drew them. `slices/corpus` and
`slices/retrieval` carry relations and repos only — sixteen Ruby files, every one of them under
`relations/` or `repos/`: there is no registry page, no embed-job launch button and no chunk-strategy
editor in the running app (§5). Model registration and the corpus pipeline are operated at the data
layer and through the job worker today; the pages the first edition drew were never built.

**Sources:** v1 §1; DR-01; BRIEF §2, §6, §8; measured at the lane's base from `config/routes.rb`, the
four `slices/*/routes.rb`, and `find slices/corpus slices/retrieval -name '*.rb'` (16 files, all
`relations/` or `repos/`).

### 2.2 The process topology — the launcher, the quest worker, the job worker

Three process classes, one of them a supervisor of the second.

```processes
app            — the falcon web topology (bin/serve → falcon.rb service kquest.web): Inertia pages, SSE actions, auth
quest worker   — one OS process per ACTIVE quest (bin/quest-worker.rb <quest_id>), booted and reaped by the launcher
job worker     — the substrate worker (bin/worker.rb + app/jobs/delegate.rb): dequeues the corpus pipeline jobs
```

```jobs
phase runner
fetch→chunk→embed pipeline
re-chunk/re-embed job
transcript watcher
reaper sweep
cap telemetry job
```

The six names above are the job catalog the first edition fixed and this edition keeps, because the
consumption map's cells and the surface index name the same six (§4.2). Five of them are processes or
passes that run; the sixth — the cap telemetry job — is the corpus's name for a job the machine does
NOT have, and §2.11 states what replaced it (§5 row 5).

- **The quest worker** (`lib/kquest/orchestrator/quest_worker.rb`) runs one quest. It boots cold,
  registers in the worker registry (§2.9), refuses to run unless the quest is `active`, and hosts the
  phase runner's attempt loop, the transcript watcher, the ledger projector with its event publisher
  (§2.5) and the session reaper pass at boot and periodically. It exits when the quest leaves
  `active` — immediately safe by law, because nothing is live and a resume boots a fresh worker
  against the durable state (BRIEF L13) — and it stays up while an operator session is open, so the
  briefing's agent half keeps its turn loop.
- **The launcher** (`lib/kquest/orchestrator/launcher.rb`, `bin/quest-worker-launcher.rb`) is the
  only boot authority. Every tick it computes the set of quests that need a worker —
  `Launcher.workers_to_boot(quests:, live:, repair_hold:)` over the active quests that have work
  whose quest id no live registry entry claims, plus the **repair-hold** set (a paused or stopped
  quest with an open operator session, so a repair session can run the audited tool surface) — boots
  one child per quest, reaps exited children with a non-blocking wait, and hosts the assurance
  poller (§2.11). Its decisions are registry-verified, never pidfile-guessed.
- **The no-work law.** A quest in the never-started-briefing shape — no staged agenda row, no open
  operator session, and no phase beyond an unstarted `decompose` round 1 — has nothing for a worker
  to do; the launcher does not boot one. That is what stops a spawn/exit churn loop for every fresh
  quest row, and a plain paused or stopped quest gets no worker either.
- **The job worker** drains the corpus pipeline (§2.10) from the Redis job queue the substrate
  ships, and sweeps its own orphaned job rows (`lib/kquest/orchestrator/job_sweeper.rb`) — the
  `reaper sweep` of the quest side has its counterpart there, for the rows no quest worker owns.
- **Dev is prod-shaped.** `bin/dev` turns the supervised worker topology ON
  (`KQUEST_SUPERVISED_WORKERS=1`), so a dev session runs the launcher and the job worker under the
  same falcon controller as the web service exactly as a deploy does (§2.14).

The supervision itself is DR-08 ruling A, landed: `falcon.rb` declares the `kquest.web` service
always, and the launcher and job-worker services only under the `KQUEST_SUPERVISED_WORKERS`
environment switch, which the test suite leaves off so no suite ever boots a worker.

**Sources:** v1 §2, §2.1, §2.2, §2.3, §2.7; DR-02, DR-08; BRIEF §6 L13, §8 D1.

### 2.3 Redis's exact role

Redis holds three families and nothing durable (DR-04). It is runtime state, never law — the posture
I01 DR-12 fixed for liveness, applied to every use here.

1. **The job queue.** `config/providers/job_queue.rb` constructs the substrate's queue — Inline in
   test, the redis processor otherwise — under a `kquest` prefix; the web actions and the workers
   enqueue corpus jobs and the job worker dequeues them.
2. **The SSE streams.** Two key families, `kquest:sse:quest:<quest_uuid>` and
   `kquest:sse:user:<user_uuid>` (`lib/kquest/orchestrator/event_publisher.rb`), written with
   `XADD … MAXLEN ~ 5000` (§2.5).
3. **The worker registry.** `kquest:worker:<worker_uuid>` — a heartbeat key written every 10 s with
   a 30 s TTL, whose value is JSON `{pid, kind, host, boot_at, quest_id?, session_ids: []}`
   (`lib/kquest/orchestrator/worker_registry.rb`), read by the launch gate and the reaper (§2.9). A
   dead worker's entry expires with it, which is exactly I04 DR-05's honest crash signal: no reaper
   can leak a stale liveness key, and the gate reads a source that is fresh by construction.

Nothing durable lives in Redis: the ledgers, the transcripts, the config and the spend are PostgreSQL
or object storage, so a flushed Redis costs a live tail and a job queue's in-flight messages, never a
fact. A cross-quest alert fires once because the poller is hosted by the singleton launcher rather
than once per quest worker (§2.11).

**Sources:** v1 §2.3, §3.1, §6; DR-04; I01 DR-12; I04 DR-05; BRIEF §6 L13.

### 2.4 The store: fetched, not uploaded

The substrate's uploader (`app/attachment_uploader.rb`) is adopted for its STORAGE half only: the
class-load storages switch (`Hanami.env?` — in-memory in test, filesystem otherwise, resolved from
`__dir__` so the path is cwd-invariant), the `store(io) → JSON string in a text column`
representation, and the `uploaded_file` reconstitution pattern. The corpus's own uploader
(`app/blob_uploader.rb`) mirrors that switch and is the storage configuration point this component
owns: swapping the filesystem store for an S3-class store is editing those two assignments, nothing
else.

Its `location_for(kind, **ids)` map defines **four storage roots**, one name per concept:

| kind | location | what it is |
|---|---|---|
| `:snapshot` | `snapshots/<user>/<source-urn>` | the canonical anchoring target, byte-pinned to `snapshot_char_count` |
| `:raw` | `raw/<user>/<fetch-id>` | the raw response, kept as provenance |
| `:report` | `reports/<report-version-id>` | a report body (D8's third blob class) |
| `:transcript` | `sessions/<session-uuid>/transcript.jsonl` | the session transcript — append-only |

There is **no upload route**: no route accepts a file for the corpus. Sources enter only through the
fetch path — a `web_fetch` tool call (a budgeted, audited unit of I05's web-call count) stores the
snapshot blob, keeps the raw response as provenance, and registers source and quest membership in the
same transaction. Report bodies are stored the same way. Transcripts are **append-mode and never
written through the uploader**: `BlobUploader.store(kind: :transcript)` raises, and
`lib/kquest/engine/transcript_ledger.rb` appends at the one layout function — the I01 CHECK on
`sessions.transcript_blob_key` (`^sessions/[0-9a-f-]{36}/transcript\.jsonl$`) is the layout law of
record, and the first edition's `transcripts/<quest>/<session>/` path was the stale prose that the
schema beat. The fetch layer is therefore the single door through which outside text enters the
system, and every byte of it is anchored, counted and audited.

**Sources:** v1 §7; DR-01, DR-07; BRIEF §6 L1, L13, §8 D8; `app/blob_uploader.rb` (the four kinds and
the CHECK-law layout), `lib/kquest/engine/transcript_ledger.rb`.

### 2.5 The SSE stream — the carrier and the stream families

- **Carrier and cap.** One redis stream per quest (`kquest:sse:quest:<uuid>`) and one per user
  (`kquest:sse:user:<uuid>`), both `XADD`ed with `MAXLEN ~ 5000`
  (`lib/kquest/orchestrator/event_publisher.rb`). The cap bounds Redis memory; history lives in
  PostgreSQL, and the stream is a live tail plus a reconnect backlog, never a store.
- **Envelope** (DR-03 — the substrate's shape, adopted unchanged): each entry carries exactly two
  fields, `type` (the event name) and `data` (one JSON object). The redis ms-seq entry id rides the
  SSE `id:` line verbatim, so a client's `Last-Event-ID` resumes exactly: `Kquest::SSE.entry_bound`
  turns it into the exclusive `XRANGE` start bound (`"-"` — replay from the top — when it is absent
  or unparseable), and `Kquest::SSE.frame` writes the wire frame.
- **Serving** (`app/stream_action.rb`): the action gates inside `#handle` BEFORE `render_stream` —
  authentication and the quest's visibility check over `v_resource_visibility` (I02) — because once
  SSE headers are set an error can only surface as a broken stream. The body subscribes to the
  fanout FIRST and then `xrange`s the backlog, deduping against the delivered cursor with the
  numeric `[ms, seq]` tuple compare (`Kquest::SSE.entry_key`), never a string compare: at the same
  millisecond, `-10` sorts before `-9` as a string and would drop behind.
- **Fan-out** (`lib/kquest/sse/fanout.rb`): one `XREAD BLOCK 0` task per key, one `Async::Queue`
  per connected client, a 15 s heartbeat comment (`HEARTBEAT_SECONDS`), and a resilient loop whose
  timing values are constructor keywords defaulting to the production constants.
- **Two stream families.** *Per-quest*: every event about one quest's work — the eleven-name catalog of
  §2.6 — served by `GET /quests/:quest_id/stream`. *Per-user*: the cross-quest alert family, served
  by `GET /alerts/stream`, carrying the two cross-quest predicates on top of their quest-scope
  copies. A reader who needs history re-reads the ledgers; the stream is the live view, the database
  is the truth.

**Sources:** v1 §3.1, §3.3; DR-03, DR-04; I02 (the visibility law); BRIEF §6 L11, L13, L17.

### 2.6 The eleven events

```events
quest.state
quest.stop
phase.state
session.state
tool.event
tool.start
spend.tick
frontier.mass
assurance_alert
subagent.run
watcher.bytes
```

| event | payload fields | when emitted |
|---|---|---|
| `quest.state` | `quest_id, from_state, to_state, actor, note` (+ `fingerprint` on the `archived` transition) | every `quest_lifecycle_events` insert — pause, resume, complete, stopped, the `stopped → active` restart, archive (I02's ledgered state machine) |
| `quest.stop` | `quest_id, rule_id, phase_no, phase_kind, reason, route` | every stop-rule crossing the phase runner routes; the same crossing also emits an `assurance_alert` with `predicate: "boundary_crossing"` and its `rule_id`, so a filter by key sees both halves of one signal |
| `phase.state` | `quest_id, phase_id, phase_kind, round_no, attempt_no, phase_state, started_at, ended_at, model, session_id, session_started_at, turns, tool_calls, context_tokens, context_window, web_calls_used, claims, evidence, bare_claims, unreferenced, dual_arm_claims, decompose_remaining, frontier_open, frontier_mass` | every phase attempt's start, boundary and completion, and a re-publish at tool-call cadence while it runs — the sweep fields are exactly the `status` tool's parity fields (I05); the session/id/timing/count fields are the console rail's live truth (DR-10) |
| `session.state` | `quest_id, session_id, driver, mode, session_state, banked?, note` | session insert, bank, pause delivery and end (I04's session lifecycle: the durable row is the truth, the event the live mirror) |
| `tool.event` | `quest_id, session_id, tool, ok, error_class` | every `tool_calls` audit row — the projection of the audit and the transcript append (BRIEF L13) |
| `tool.start` | `quest_id, session_id, phase_id, tool, calls` | every tool INVOCATION, at dispatch before the tool runs — the console counts a call when the model makes it (a first-touch `source_read` constructs its source's chunks, so completion-time counting sat still, and "completed" reads as "successful"); `calls` is the session's cumulative invocation count, so a replay cannot double-count, and `tool.event` remains the completion-time audit projection (DR-10) |
| `spend.tick` | `quest_id, session_id, phase_id, model, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, reasoning_tokens, cost_usd, cum` | every `usage_events` insert — the D10 ledger's live mirror, feeding the cost views; `cum` is the cumulative per-leg mirror (no event ever carries a delta the client must sum — DR-10) |
| `frontier.mass` | `quest_id, frontier_open, frontier_total, frontier_mass` | a phase boundary that carries a mass snapshot — mass is reported, never owed (BRIEF L4) |
| `assurance_alert` | `predicate` plus every column of the fired predicate's row; the boundary-crossing variant carries `quest_id, predicate, rule_id` | every I07 tripwire fire, the runner's boundary crossings, and the transcript watcher's byte-accuracy signals — SIGNAL ONLY (§2.11) |
| `subagent.run` | `quest_id, parent_session_id, run_id, profile, band, run_state` | a subagent run's state change — spawn, first result, done, failed (I04 E-SPAWN) |
| `watcher.bytes` | `quest_id, session_id, transcript_bytes, growth_bytes, window_s, dropped_chunks` | the transcript watcher's periodic byte census of the session's own transcript sink — the operator sees growth, not only predicates |

Nothing in the catalog is a system state: every event is a projection of a durable row, and an event
lost to the `MAXLEN` window costs a live view, never a fact. The producers are three: the ledger
projector (`lib/kquest/orchestrator/ledger_projector.rb`) for the seven ledger families; the
runner's crossing, the poller and the watcher for `quest.stop`, `assurance_alert` and
`watcher.bytes`; and the tool harness, through the runner's dispatch seam, for `tool.start`. The catalog is a frozen constant (`EventPublisher::EVENT_TYPES`), so it cannot drift
from the ledgers silently.

**Sources:** v1 §3.2, §3.4; DR-03, DR-10; I04 (the session and spend ledgers); I07 DR-10 (the alert
slot); `lib/kquest/orchestrator/{ledger_projector,transcript_watcher,assurance_poller}.rb`,
`lib/kquest/engine/tool_harness.rb`.

### 2.7 The eight operator surfaces

Nine pages over eight catalog surface names plus the interactive briefing. Every read is
visibility-gated (`v_resource_visibility`, I02); every write is an HTTP door in its slice, owner-gated
and — where it mutates graph state — session-bearing, so it carries the same tools, constraints and
audit as the agent (BRIEF L13). Every page renders the four states (loading, empty, error, success),
and every listing renders "showing N of M" through `Kquest::Ui::CappedListing` when its rows are
capped — never a silent truncation (BRIEF L17).

| surface | reads | doors |
|---|---|---|
| `dashboard` | the user's quests and their lifecycle state, live cards fed by `quest.state`, `phase.state` and `frontier.mass`, the blind-spot panel (I07's five — four metric families plus the cap ledger's overhang), the honesty-bounds framing, workspace and grant reads | create a quest (topic, agenda, budgets, the routing map), open a quest, pause and resume shortcuts, the seven workspace/grant doors |
| `quest view` | one quest's lifecycle ledger, phase history, sessions, the live event feed, the `status` parity lines (budgets used and cap, writer, quest and phase state), the unpicked-source and unbuilt-chapter counters, `process_config` / `model_config`, the quest fingerprint | pause, resume, launch the briefing, request archive, re-open a complete quest, open the map, the graph browser, the report view or the console |
| `frontier inspector` | the map's two halves — the split (on-path versus filed) and the needs themselves — the skeleton's per-chapter rollups with their grade counts, aging bands, closure classes and the overhang badge | filter and sort, hand-add a need (session-bearing, through the `frontier_add` tool), file an entry beside a chapter or unfile it, export the snapshot as CSV |
| `graph browser` | claims, evidence, edges, derivations, closure status (`v_claim_closure`), the neighborhood and paths (the I01 canonical-query objects), lineage, the cross-quest hub tab, the conflicts docket | traverse, open the source snapshot at a span's byte offsets, record a conflict and a resolution hypothesis, adjudicate in the SOURCE quest |
| `report view` | the version chain (capped), the standing body, the bound citations, the staleness banner, the arc's stop markers, and the graph view beside the prose report as a second tab | draft a section, run the binding pass, flip standing, mark an import, download the body blob |
| `steering console` | §2.8 — the pause surface, the derived room menus, the live agent transcript, the repair session | pause request, choose a presented option, edit config, budget lines and overlays, resume, stop, restart, mute a predicate, end a session, open and end a repair session |
| `cost views` | `usage_events` rollups over the full chain (session, phase, quest, user), `spend.tick` live, closure economics, `cost_per_claim` / `cost_per_evidence`, the metabolism ratios, the empty-completion rate, embed spend through the J-SPEND-linked rows | filter by quest, phase, model or window; export CSV — reporting only, never a throttle or a block |
| `alerting` | the `assurance_alert` feed from both stream families, the thirteen predicates' current fire sets, the refusal census, `transcript_audit_bytes`, `tripwire_fires`, mass-curve anomalies | acknowledge (a UI state, never a system state), open the console pre-loaded with a quest and a menu, mute a predicate per quest (recorded with who and why, never hidden, never a block) |
| `interactive briefing` | the topic, the staged agenda with lazy snapshot expansion, the one chat surface, the sign-off state | stage an agenda source, send a turn, sign off — the door that hands autonomy to the phase runner |

Three affordances are worth naming because a reader will look for them. **The map** is the page the
catalog calls the frontier inspector: its route is `GET /quests/:quest_id/frontier`, the comment in
`app/frontend/pages/Frontier/Index.tsx` names it "THE MAP", and it states both halves — the frontier
as the stored, unowed map of the field, and the queue as derived from the skeleton (BRIEF L4). **The
report view's graph tab** renders the graded view beside the prose report as a second tab on the
vendored `Tabs`, with the server declaring the default tab
(`app/frontend/pages/Reports/Show.tsx`), and **the trace-back pane**
(`app/frontend/components/TraceBackPane.tsx`) is the report view's audit affordance: a sampled
claim's warrant spans with their byte coordinates, and the source's bytes behind each span read on
demand through the evidence-span route — nothing re-derived. **The one chat surface** is
`app/frontend/components/TranscriptChat.tsx`, whose `AgentTranscript` export serves the console's live
pane: the briefing, the steering console and the repair session all render through it, so a chat line
looks and behaves the same wherever the operator meets the agent. The **re-open control**
(`app/frontend/components/ReopenQuest.tsx`) offers one action with no kind picker, and offers nothing
when the mode has no work kind (§2.8 item 7).

The frontend's working laws are `AGENTS.md`'s, by reference and not restated: the four states on
every screen, the permanence of dark mode with semantic tokens only, one `AppLayout` per page, no
hand-styled form controls, streaming over polling, server-declared signals never client-side
detection, and capped listings that render their own "showing N of M".

**Sources:** v1 §4, §5.3; DR-05; BRIEF §5, §6 L11, L15, L17; `AGENTS.md` (the frontend laws); I07 §2.2.

### 2.8 The steering console — pause → present → resume

The console is the human-in-the-loop core's one surface (BRIEF D5, L15): the operator's hands on a
quest, and the only hands.

1. **Pause is the only door.** The pause button writes the lifecycle request; the quest ledger
   records `active → paused`; the worker's session supervisor delivers the pause at the next turn
   boundary when the in-flight turn can bank, else cancels it, and already-committed mutations survive
   the cancel (BRIEF L13). **Steer-while-running is rejected structurally**: while the quest is
   `active`, `Kquest::Ui::ConsoleMenus.derive` returns `{state: "active", menus: []}` and every config
   control is disabled — the console cannot express a mid-run injection.
2. **Steering lands as durable config, never as a message.** Edits go to `quests.process_config`,
   `quests.model_config`, the three budget columns and the quest-local overlays, and are re-read at
   session start and at every phase boundary (BRIEF L10's instrument law in wiring form).
3. **Resume re-opens the gate.** `paused → active` is ledgered, a fresh worker boots, the new session
   cold-boots and reads the config; phase attempt numbering continues across the pause.
4. **The menus are a pure derivation** (`lib/kquest/ui/console_menus.rb`): each menu is
   `{id, trigger, options, evidence}`, derived from durable state only — the quest row, the latest
   orchestrator lifecycle note (the `PROCESS_STOP: <rule-id> …` token), the latest phase row, an
   optional `?alert=` pointer, and the stop-rule config rows the caller fetched, which are the only
   evidence source. No option is pre-picked, defaulted or timed out, and nothing auto-enforces.
5. **The ten menus as the machine derives them.** `transcript-ceiling` (SR-16: swap at the wall,
   compact-and-continue, refuse-and-report), `retry-cap` (SR-08: resume as-is, raise the cap, re-route,
   stop), `budget-finisher` (SR-02/03/04 when a phase row exists: raise the crossed line, pause for
   disposition), `briefing-caps` (SR-01/02/03/04 with no phase row: raise the cap, abandon),
   `slow-stall` (SR-17/18/19, FM-18's never-killed-on-growth-alone carried verbatim: resume, re-route,
   swap, stop), `verification-failed` (correct in place, re-synthesize, leave paused), `stop-loud`
   (the one stop that cannot route to synthesis; restart or open a repair session, with the repair
   path named in the note), `repair-session` (paused and stopped open directly), `adjudication` (the
   `?alert=` pointer: open the docket, cross-examine in the source quest — `tw_hub_divergence` is
   never muteable) and `model-qualification` (any pause: edit the routing map or keep, with the
   `ladder_passes` evidence rows cited beside each model — reviewable, never a blocker).
6. **The budget posture is enforcing** (BRIEF §6 L14, as amended 2026-12-06). The three `quest.*`
   budget lines — `quest.web_call_budget`, `quest.token_budget`, `quest.spend_budget_usd` — are HARD
   by default for every quest and every mode. A crossing routes by the transition table's specific
   row first: a breadth or library work phase to `quest-done` (budget), a report-bearing work phase
   to synthesis, never reportless, and the two pauses below. **The build pauses**: the seeds carry
   `decompose / budget_exhausted → paused` as their own row at ordinal 54, and the console derives
   `budget-finisher` with the raise-or-dispose options; a finisher's crossing pauses the same way
   (`any-finisher-phase / budget_exhausted → paused`). The **per-quest opt-out**
   (`process_config["modes"]`) restores `advisory` for that quest and line — the line then still
   collects and signals and routes nothing, and **no menu fires for it**: the absence is the law, and
   making a line hard is itself an operator config decision taken at pause. A `0` written into a
   budget column is OFF — no cap — as the seeds' own evidence records for all three lines.
7. **The re-open door.** A complete quest's console renders the re-open control: one action, no kind
   picker, posting the ledgered `POST /quests/:quest_id/reopen` with the mode's work kind named by the
   server. A quest whose mode has no work kind yet says so and offers nothing — never a guess.
   Re-opening never touches a report version (BRIEF L18).
8. **The repair session.** A paused or stopped quest can open an operator session that runs through
   the full audited tool surface, with an audit-guarded end-and-resume; it is the alternative to
   restarting after a stop-loud, and it reuses the one chat surface.

The advisory **default** is gone from the machine, not merely from this prose, and the per-quest opt-out
is the only route back to advisory: the first edition's
"no menu fires" row is now the *only* fate of an opted-out line, and the ladder's rung gates remain a
reviewable default rather than a gate (DR-06 — the durable carrier I07 named is a schema patch this
host applied at arc entry 2, and its rows are the routing map's cited evidence).

**Sources:** v1 §5, §5.1, §5.2, §5.3; DR-05, DR-06; BRIEF §5, §6 L10, L13, L14, L15, L18; I04 DR-04,
DR-06, DR-09; I06 (the routes and the seeds' rows); I02 DR-18 (the re-open door).

### 2.9 The worker registry and the launch gate

The worker registry is Redis-backed liveness (§2.3): every worker process holds
`kquest:worker:<worker_uuid>` with a 10 s heartbeat and a 30 s TTL, the value naming its pid, kind,
host, boot time, quest and the sessions it holds live. A session is live-held if and only if a live
worker's entry lists it — that is the direct input to the launch gate and to the reaper sweep.

The **launch gate** is I04 DR-05 consumed exactly: the session supervisor opens its transaction with
a `SELECT … FOR UPDATE` on the quests row FIRST, then consults the registry, and refuses the session
insert when any session of the quest has `ended_at IS NULL` while its owning worker is live. The
refusal names the holder session and its driver (FM-16). The operator's interactive session and the
runner's phase attempts compete for the same gate — one active writer per quest, in both launch modes
(BRIEF L15).

The **reaper sweep** stamps `ended_at` on sessions whose worker has disappeared from the registry (a
ledgered sweep) and resumes or fails a killed `running` embed-job row from its durable cursor. The
quest worker runs the sweep at boot and periodically; the job worker self-sweeps its own orphaned job
rows. Neither can leak a stale liveness key, because the key is TTL'd rather than reaped.

**Sources:** v1 §2.3; DR-04; I04 DR-05, DR-12; BRIEF §6 L13, L15; `lib/kquest/orchestrator/{worker_registry,reaper}.rb`,
`lib/kquest/engine/session_supervisor.rb`.

### 2.10 The corpus pipeline — fetch → chunk → embed

This is the `fetch→chunk→embed pipeline` of the job catalog, consuming I03's `embed_jobs` ledger as
I03 states it. **fetch** is a `web_fetch` tool call — the web call the budget counts — whose snapshot
and raw response land through §2.4's store in the same transaction as the source and its quest
membership; fetch jobs record web-call spend and never token spend. **chunk** runs strategy-scoped;
re-chunking is a NEW strategy row plus new chunk rows, with the old generation retained in place (I03
DR-10, BRIEF L10's append-only posture) — the `re-chunk/re-embed job` of the catalog. **embed** is
model- and target-family scoped: the job worker slices batches per the registry row's
`batch_max_texts` and `input_max_chars`, writes vectors into the generated per-model table and
advances the durable resume cursor `done_items`, with per-target REPLACE semantics.

Idempotency is I03's, consumed: a caller-minted deterministic `idem_key` with at most one non-failed
row per key, so a rerun of a completed scope finds the completed row and no-ops, a failed run's retry
is a new row sharing the key, and a killed `running` row resumes from its cursor or is reaped.
**J-SPEND both ways**: a completed embed job links exactly one tenancy-pinned `usage_events` row of
kind `embedding`, and a usage row of that kind implies its job completed — enforced by the CHECKs, so
the wiring runs as the job worker's spend recording inside the job's terminal transaction, never as a
repair afterwards. A corpus-wide re-embed runs as explicit per-quest jobs, one per strategy and quest,
so every usage row lands on the quest that spent it.

The pipeline has no UI: its door is the tool call and its operator surface is the corpus reads. The
first edition's registry pages are unbuilt (§5).

**Sources:** v1 §2.2; DR-02; I03 (the pipeline, J-SPEND); I05 §7.1 (the web-call unit); BRIEF §6 L10.

### 2.11 Assurance wiring — the poller, the watcher, the cap ledger

I07's assurance machinery is hosted here, and its wiring law is that **nothing acts on a signal**.

- **The poller** (`lib/kquest/orchestrator/assurance_poller.rb`) evaluates the thirteen `tw_*`
  predicates by name on a cadence read from config (`assurance.poll_interval_s`, defaulting to 30 s),
  deduped in process by predicate and row identity, and publishes an `assurance_alert`; the two
  cross-quest predicates (`tw_hub_divergence`, `tw_fingerprint_drift`) ride both the quest stream and
  the user stream. It is hosted by the singleton launcher, so a cross-quest fire happens once
  globally rather than once per worker.
- **The transcript watcher** (`lib/kquest/orchestrator/transcript_watcher.rb`) is the byte-accurate
  live half of the ceiling signal: it tails the session transcript's byte growth from the ledger's own
  sink, evaluates the same I06 stop-rule keys the SQL projections read, and emits `watcher.bytes` and
  an `assurance_alert` under the same keys, so a filter by key sees both halves of one signal. It
  never kills, never ends a session and never transitions a phase.
- **The cap ledger.** Every capped listing surface records `{surface, requested, cap, existed}` inside
  the read's own transaction (`Kquest::Ui::CappedListing` writes through `Kquest::Ui::CapRecords`), and
  `CapRecords#overhang_by_surface` rolls the records up for the dashboard's blind-spot panel and the
  map's overhang badge. There is no `cap telemetry job`: the first edition's periodic job is not the
  machine's shape, and the in-transaction record plus a read-side roll-up is stronger — the record
  cannot be lost by a job that did not run (§5 row 5).

**Sources:** v1 §2.4, §2.5, §3.4; DR-03, DR-04; I07 DR-05, DR-10; I06 §2.7 (the stop keys);
`lib/kquest/ui/{capped_listing,cap_records}.rb`.

### 2.12 The security posture — the four pillars, translated

The PoC's four pillars were OS invariants of a sandboxed agent's world. A multi-user web app cannot
ask the OS to contain one trusted operator's process, so each pillar becomes a structural containment
of the app's own surfaces. The named carriers below are the surfaces the consumption map consumes:

| PoC pillar | translation | carrier |
|---|---|---|
| No shell, no arbitrary code | the model's tool surface contains no shell or exec tool; a tool outside the frozen registry is never instantiated and never declared on the wire, and an unoffered call gets the frozen in-band refusal | `process containment` |
| Egress through two doors | the fetch layer egresses through exactly two configured doors — the provider gateway (`ProviderDesk`'s wire clients) and the configured web fetch API; web calls are counted at the tool with no rollup lag, the frozen `web_calls=<used>/<cap>` echo teaches, and a crossing routes or refuses per the line's mode | `fetch-layer budget boundary` |
| Allowlisted reads and writes | tenancy as the allowlist: every domain row carries `user_id`, every tool is tenancy-scoped by construction (no tool takes a user parameter — the session binds it), every UI read passes `v_resource_visibility`, and spans read only through the sliced, offset-checked snapshot path, so no arbitrary filesystem read exists | `audit completeness`; the slices' visibility gate |
| Key hygiene | credentials live in exactly two places — the credentials store and `api_key_ref` references in config rows; resolution happens at wire-build time and the resolved value never enters PostgreSQL, logs, prompts, tool output, error text or the transcript; a missing reference fails loudly and names it | `credentials boundary` |

The audit paragraph is unchanged in kind and wider in scope: every tool call is recorded verbatim in
`tool_calls` and in the transcript; every mutation, its audit row and its transcript append share one
transaction; every model and embedding call is a `usage_events` row; and sessions, phases and
lifecycle rows give every row its return address. The web-app additions the PoC never needed are the
substrate's own: cookie sessions, OmniAuth sign-in, the authorization policy point, force-ssl and host
authorization in production, CSRF discipline, and SSE gating before headers.

**Sources:** v1 §8; DR-01, DR-04; BRIEF §6 L1, L9, L13, L15, L17, §8 (D1, D6, D8, D10).

### 2.13 The test topology

One gate, two second commands, and one structural property.

- **The gate.** `bundle exec rake test` IS `test:serial` — one process, one strict run, `0 failures /
  0 errors / 0 skips`, every failure real and never re-run past. Its budget is a minute, and
  `rake test:perf` is the measurement that shows the wall/CPU split.
- **The second command.** `rake test:parallel` — the same files in N worker processes, each on its own
  `createdb -T` clone of the prepared database and its own Redis database; its summary must AGREE with
  the serial summary in runs and assertions. It is a cross-check, never the gate.
- **The third command.** `rake test:sweep` — every test method alone in a fresh process on the
  fresh-prepare state: the order-independence proof.
- **Transactional isolation.** Every test runs inside one rolled-back transaction
  (`test/support/test_isolation.rb`); a class opts out with `non_transactional! "<reason>"` and gets a
  per-test reset. Order-independence is structural, so a test that depends on another fails alone.
- **One database per process.** A lane exports its own `DATABASE_URL` and prepares it; `kquest_test`
  is never a lane's; the parallel clones and the Redis indices belong to the runner. Two suites never
  run on one database, and never concurrently on one machine.
- **The design corpus is a gate too.** The design census runs inside the serial suite
  (`test/design/*_test.rb`), and the corpus's own checkers are shell gates (§4.1).
- **What CI runs** (`.github/workflows/ci.yml`): `ruby-tests` (the serial gate), `parallel-second-command`
  (the advisory second command), `design-regression` (the README census, the I01–I03 and I07
  checkers, and the migration fidelity harness), `frontend` (`npm test`, `npm run check`),
  `gem-suites` (the five in-tree gems) and `security-audit`.

**Sources:** v1 §12; DR-01; BRIEF §6 L13; `AGENTS.md` (the two-commands-one-gate law and the lane's
database laws); `Rakefile`, `lib/tasks/{parallel_tests,test_perf}.rake`.

### 2.14 Deployment

The **deployment shape** is seven parts, and dev and prod run the same seven with the substrate's
environment switches as the only differences (DR-07); supervision is falcon's (DR-08 ruling A,
landed).

| part | dev | prod |
|---|---|---|
| web app | `bin/dev` (Vite beside falcon) | `bin/serve` → `falcon.rb` service `kquest.web`, fronted by a TLS-terminating gateway |
| quest workers | the launcher under the same falcon controller (`KQUEST_SUPERVISED_WORKERS` on) | the same service and the same gate, supervised |
| job worker | the same service, supervised | the same |
| PostgreSQL + pgvector | local, `DATABASE_URL` | managed or container, the same migrations and seeds |
| Redis | local, `REDIS_URL` | managed or container, the same key families |
| object storage | `storage/{cache,store}` under the app root | the same layout on a volume, or an S3-class store by config |
| gateway | none | the TLS reverse proxy, with force-ssl and host authorization ON |

**The Containerfile** is a three-stage build — frontend assets, gems with the toolchain left behind,
the runtime image — and "no secrets are baked in": everything arrives by environment at runtime and
the credentials store stays inert in production. **Dev/prod parity** is the substrate's own switches:
in-memory storages and the Inline job processor in test, filesystem and the redis processor otherwise,
plus the gateway and force-ssl pair — the same schema, the same key families, the same worker
binaries. `falcon.rb` is the one supervision configuration: `kquest.web` always, plus the launcher and
the job worker under `KQUEST_SUPERVISED_WORKERS`, which the suite leaves off so no test ever boots a
worker.

**The README's structural census** (`script/readme_census.sh`) is a CI gate: the front page's figures
— registered tools, frozen refusal texts, phase kinds, transition rows, stop rules, migrations and
frontend test files — are generated from the source, and `--check` fails on drift.

**Sources:** v1 §6; DR-07, DR-08; BRIEF §6 L14, §11; `AGENTS.md`; `Containerfile`, `falcon.rb`,
`bin/dev`, `script/readme_census.sh`.

### 2.15 The implementation arc, as it ran

The first edition proposed six entries ordered by dependency. All six landed; the arc is history, not
a plan. It is kept here because the consumption map's cells name the entry that first consumed an
artifact, and because the order explains why some seams look the way they do.

```mermaid
flowchart TD
  E0["arc entry 0 — gems"] --> E3["arc entry 3 — engine"]
  E1["arc entry 1 — hanami-base mint"] --> E2["arc entry 2 — schema + corpus"]
  E2 --> E3
  E2 --> E4["arc entry 4 — orchestrator"]
  E3 --> E4
  E4 --> E5["arc entry 5 — UI"]
  E2 --> E5
```

- **arc entry 0 — the gems**: the embedding client and the completions seed passthrough. Landed.
- **arc entry 1 — the hanami-base mint**: the slice skeleton, the substrate's configuration points,
  the deploy skeleton, the demo actions excised. Landed.
- **arc entry 2 — schema and corpus**: the I01–I03 DDL as migrations, the `ladder_passes` patch, the
  two I06 tables loaded as seeds, the blob store, the pipeline's first jobs, the first registered
  model. Landed.
- **arc entry 3 — the engine**: I04's ten components and I05's tool surface against the frozen
  fixtures. Landed.
- **arc entry 4 — the orchestrator**: the quest worker and the launcher, the launch gate and the
  registry, the reaper, the watcher, the SSE producers, the poller, the ladder harness, `/metrics`.
  Landed.
- **arc entry 5 — the UI**: the slices' pages and the operator surfaces, the console last. Landed, then
  rebuilt on the vendored shadcn family and extended by the loop iterations that followed — the map,
  the report view and its graph tab, the re-open door, the repair session, the alerting page.

After the arc, the loop's own iterations changed the host without changing its shape: the frontend was
rebuilt, the test topology became one gate plus the parallel and sweep cross-checks behind
transactional isolation, and the README census became a CI gate. This document states the result.

**Sources:** v1 §11, §12; DR-01, DR-02, DR-06; BRIEF §11.

## 3. Laws and invariants

### 3.1 The component's share of the laws

The host carries the whole law by hosting it; the rows below are the ones where a slice, a process, an
event or a page is the enforcement point rather than the engine.

| law | how the host carries it |
|---|---|
| L9 Refusals that teach; fused atomic writes | a door's refusal is the tool's frozen text or the door's own never-raw line naming the next step, never a class name; the mutating tools' mutation, audit row and transcript append share one transaction |
| L10 The prompt is the codebook | the task texts are data in `phase_task_text`, re-read per session; the host never inlines a task text, and a config edit is a recorded change |
| L11 The graph is the product; the report is a view | the report view is read-only; a bound version is an append-only projection, and re-opening a quest never touches it |
| L13 Durable state, audited calls | one transaction per mutating tool call, the transcript append riding it; every page that matters reads the ledger, and the stream is only the live view |
| L14 Budgets enforce | the hard default on the three `quest.*` lines, the per-quest opt-out back to advisory, the specific-row-first routing and the console's crossing menu (§2.8 item 6) |
| L15 Pull-based participation; steering through pause | the console's structural rejection of mid-run steering, and the launch gate's one-writer rule (§2.8, §2.9) |
| L16 The context window is the bound | a work round that hits the wall ends at the turn boundary and the boundary routes; a finisher pauses — no route in the host raises the window instead |
| L17 Derived-ness; no blind spots | every listing is capped through one implementation with a "showing N of M" line, and the cap ledger makes the unseen countable (§2.11) |

Nothing in the host adds a twentieth law. Where a page or a job appears to make a policy call, the
call is one of the above landing in a surface, or it is the operator's at a pause (§2.8).

**Sources:** v1 §4, §5.2, §8; BRIEF §5, §6 L9–L17.

### 3.2 The consumption law — every inherited artifact has a named consumer

This is the corpus's closing law and this component's own. **Every artifact inherited from I01–I07 has
a named consumer in this design**, and the claim is machine-checked rather than asserted:
`artifacts/consumption-map.tsv` maps each inherited artifact — a table, a view, a query object, a
decision record, a fixture, a stop rule, a config key, a transition row, a tripwire predicate, a
metric family, a blind spot, a checker — to the surface here that consumes it, and
`artifacts/check-consumption.sh` derives the REQUIRED set from the prior artifacts themselves rather
than from a hand-kept list:

- the tables and views the three schema files create (I01, I02, I03);
- I01's canonical query objects and its session-law decision records;
- I02's query families and its view; I03's retrieval, dedup and registration law;
- I04's failure-mode rows, its component registry and its session-law decision records;
- I05's fixture basenames, its parity fields and its tool-law anchors;
- I06's stop-rule ids and config keys, and its transition `(from_phase, event)` pairs — **read from
  the seeds** (`config/db/seeds/transitions.tsv`), the law of record, not from the byte-pinned
  November copy;
- I07's thirteen `tw_*` predicates, and its metric families and blind spots — **read from the
  component's own tables**, with a loud failure if either table yields fewer names than the machine
  has.

Every required name must appear in exactly one map row owned by its component (extended-boundary
matching, so `status.claims` never satisfies `claims`), every consumer cell must name a surface in
this document's surface index (§4.2), and every transition pair must be carried by exactly one I06
row. The reverse direction is `artifacts/check-coverage.sh`: every surface in the index is consumed by
at least one map row, every token appears in this document's body, and the document's own
enumerations — the event catalog, the job catalog, the slice table and the surface table — are
covered by the index, so there is no prose-only surface and no orphan surface.

The law has a why. A corpus of eight documents that each restate their own subject would pass any
review that reads one file at a time; the failure it invites is an artifact that six documents
describe and no consumer reads — a design that cannot be built because nobody needs the piece. The
derived minimum is the answer: the required set is read from the artifacts, so adding an artifact to a
prior component without a consumer here turns this component's gate RED, and the fix is a consumer or
a decision, never a quieter checker.

**Sources:** v1 §0, §11; DR-01–DR-08; BRIEF §6 L10, L11, L13, L15, L17; I06 §4.1 (the seeds are the
law of record).

### 3.3 Deployment and dev/prod parity as invariants

Parity is a law, not a convenience: the same schema, the same Redis key families, the same worker
binaries, the same stream keys, and only the substrate's own switches between the two worlds. A
prod-only code path is a defect; a dev-only one is a defect that ships. The second invariant is that
**the suite never boots a worker**: `KQUEST_SUPERVISED_WORKERS` stays off under test, so the gate's
behaviour is the library's and never a supervisor's.

**Sources:** v1 §6; DR-07, DR-08; BRIEF §6 L13, §11.

## 4. Artifacts and checkers

### 4.1 What is machine-checked here, and how to run it

```sh
bash design/I08-app-architecture/artifacts/check-consumption.sh   # the map against the derived minimum
bash design/I08-app-architecture/artifacts/check-coverage.sh      # traceability, decisions, surfaces, prior law
```

- `check-consumption.sh` is the derived-minimum gate of §3.2: structure and header, consumer cells
  that name a real surface and its kind class, artifact basenames that resolve under their owning
  component, one-row-per-required-name coverage, one-row-per-transition-pair coverage, and the loud
  failure modes that make a broken derivation visible instead of silent.
- `check-coverage.sh` is this component's own four groups: the traceability table covers R-073…R-081
  exactly once with each row DESIGNED; `DECISIONS.md` is sequential from DR-01, every record carries
  the house fields or the ruled two-line stub shape, and the seven required subjects are present by
  title; the surface index is coherent in both directions with this document's enumerations; and
  `design/I01…I07` are byte-identical to `HEAD` — prior law is immutable from here.
- Everything else that bites on the corpus belongs to the components (see `design/README.md` §4): the
  DDL and constraint gates, the fixture census, the transition and stop-rule checkers, the tripwire
  checker, and the migration fidelity harness, which is judged by its **delta** — the mismatch-line
  set before and after — never by a green word.

**Sources:** v1 §11; DR-01; BRIEF §11; `design/README.md` §4.

### 4.2 The surface index — the consumption vocabulary

The map's consumer cells draw from this closed vocabulary, and the checker holds the block and its
kind table identical. The names are stable: a surface whose form changed keeps its index name, and §5
records the change, because the map is an index of consumers rather than a table of page titles.

```surfaces
slices/corpus
slices/graph
slices/retrieval
slices/quest
slices/reports
slices/watch
phase runner
fetch→chunk→embed pipeline
re-chunk/re-embed job
transcript watcher
reaper sweep
cap telemetry job
worker registry
launch gate
quest.state
quest.stop
phase.state
session.state
tool.event
tool.start
spend.tick
frontier.mass
assurance_alert
subagent.run
watcher.bytes
dashboard
quest view
frontier inspector
graph browser
report view
steering console
cost views
alerting
interactive briefing
fetch-layer budget boundary
credentials boundary
audit completeness
process containment
deployment shape
dev/prod parity
PoC fixtures plan
arc entry 0
arc entry 1
arc entry 2
arc entry 3
arc entry 4
arc entry 5
```

Four names are worth reading twice. **`cap telemetry job`** is the index's name for the cap-record
path that is now an in-transaction write plus a read-side roll-up (§2.11) — the name survives the
job's retirement because the consumption it indexes does not. **`frontier inspector`** is the index's
name for the map (§2.7). **`PoC fixtures plan`** is the index's name for the host's fixture posture:
the PoC's corpora and transcripts were the source material for fixtures, copied by hand when a test
needed one, never imported by a job (BRIEF D7) — the plan is law, the bulk copy never happened.
**`arc entry 0` to `arc entry 5`** are the index's names for the six landed entries of §2.15.

**Sources:** v1 §11, §12; DR-01, DR-02, DR-08; BRIEF §6 L17, §8 D7.

### 4.3 The traceability table — R-073 to R-081

| R | Status | Carrier |
|---|---|---|
| R-073 | DESIGNED | §2.1 the six slices and the root app (subsystem → slice, the Engine placement of DR-01, the adopted substrate per slice) |
| R-074 | DESIGNED | §2.2 the process topology (the launcher, one quest worker per active quest, the job worker, the no-work and repair-hold laws); §2.9 the worker registry and the launch gate; §2.10 the corpus pipeline over I03's `embed_jobs` including J-SPEND both ways; §2.11 the poller, the watcher and the cap ledger |
| R-075 | DESIGNED | §2.5 the SSE transport, the envelope (DR-03) and the two stream families; §2.6 the eleven-event catalog with payloads and emission triggers |
| R-076 | DESIGNED | §2.7 the eight surfaces and the interactive briefing, with reads and doors each; §2.8 the steering console (pause → present → resume, the ten derived menus, the enforcing budget posture, the re-open door, the repair session) |
| R-077 | DESIGNED | §2.14 deployment (the seven parts, the three-stage Containerfile, dev/prod parity by DR-07); §2.2 the supervised topology (DR-08 ruling A) |
| R-078 | DESIGNED | §2.4 the store (the adopted storage half as the configuration point; fetched, not uploaded; the four storage roots; the append-only transcript) |
| R-079 | DESIGNED | §2.12 the security posture (the four pillars translated, the audit paragraph widened, the four named carriers) |
| R-080 | DESIGNED | §4.2 the `PoC fixtures plan` row of the index (the PoC's corpora and transcripts as fixture source material, hand-copied when a test needs one, never a migration path) |
| R-081 | DESIGNED | §2.15 the implementation arc as it ran (arc entry 0 to arc entry 5, all landed, with the loop iterations that changed the host afterwards) |

No owned requirement is deferred. The ladder's durable carrier (DR-06) is built and stated where it
does its work: I07's table is the record, this host applied it at arc entry 2, and its rows are the
routing map's cited evidence (§2.8 item 5, §4.2).

**Sources:** v1 §11; DR-01 (the slices), DR-02 (the topology), DR-03 (the envelope), DR-04 (Redis),
DR-05 (the console), DR-06 (the ladder carrier), DR-07 (parity), DR-08 (supervision); BRIEF §4, §6, §8.

## 5. Retired / superseded

What the first edition stated as law and no longer holds. Each row names the v1 claim in this
document's words, the verdict, and the authority; the archived text is
`design-archive/v1/I08-app-architecture/DESIGN.md`, and none of the retired claims is stated as law
anywhere above.

| v1 clause, in this document's words | Verdict | Authority |
|---|---|---|
| Budgets are "signals, advisory — toggleable per line to hard", and a crossing has no menu | **Superseded** | BRIEF §5 (amended 2026-12-06) and §6 L14: the three `quest.*` lines enforce by default for every quest and mode, the per-quest opt-out restores advisory, and a crossing presents a menu (§2.8 item 6) |
| A budget crossing is handled only at a finisher phase; the build runs to its own exit | **Superseded** | The seeds' `decompose / budget_exhausted → paused` row at ordinal 54: the build pauses and presents (§2.8) |
| The transcript ceilings as byte counts read by the watcher under `engine.*` keys | **Superseded** | I04 DR-14 and the 2026-11-28 token ruling: the wall is a fraction of the usable window (`llm_providers.ceiling_warn_tokens` / `ceiling_hard_tokens`), and a work phase ends and routes rather than pausing (§2.8, §2.11) |
| The frontier inspector as a page named for inspection, reading the frontier's mass as a fuse | **Superseded** | The page is the map: the frontier is stored, unowed, and paired with the skeleton-derived queue (§2.7; BRIEF §6 L4) |
| A periodic cap-telemetry job folding cap records into a blind-spot metric | **Retired** | The record is written inside the read's own transaction and rolled up by a read; the index keeps the name, the machine has no such job (§2.11, §4.2) |
| Registry pages, embed-job launch actions and chunk-strategy config actions in the retrieval and corpus slices | **Retired** | Those slices carry relations and repos only; model and strategy work is data-layer plus the job worker, and the pages are unbuilt (§2.1) |
| One terminal per active quest, started by hand, with the operator remembering to resume | **Superseded** | The launcher: registry-verified boot, reaping, the repair-hold set and the no-work law (§2.2) |
| Supervision undecided, awaiting a ruling | **Superseded** | The DR-08 ruling landed as A: falcon service blocks under `KQUEST_SUPERVISED_WORKERS`, dev prod-shaped (§2.2, §2.14) |
| The ticker demo pair as the SSE wiring exemplar and as adopted code | **Superseded** | The ticker was excised at the mint; the producer is `Kquest::Orchestrator::EventPublisher` and the transport is `app/stream_action.rb` with `lib/kquest/sse/` (§2.5) |
| A nine- and eight-row surface map with the console's budget-advisory row | **Superseded** | Nine pages over eight catalog names; the advisory line's law is the absence of a menu (§2.7, §2.8) |
| The interactive briefing reached through a separate staging UI with its own chat rendering | **Superseded** | One chat surface across the briefing, the console and the repair session (§2.7) |
| The grant-authorization admin panel as the dashboard's shipped admin surface | **Superseded** | The seven workspace/grant write doors landed; the admin UI over them did not, and it is §6's open item rather than a shipped panel (§2.1, §6.2) |
| The implementation arc as a sequencing proposal | **Superseded** | All six entries landed; §2.15 states the arc as it ran |
| The PoC corpora and transcripts as the fixture source, to be copied per the plan's per-artifact table | **Retired as a plan** | The status quo is the index's `PoC fixtures plan`: hand-copied when a test needs one, never a bulk import, and the in-tree I05 fixtures are the law (§4.2) |
| Shrine as an upload path for corpus documents, with a `documents` upload flow | **Retired** | The storage half only; no upload route exists, and sources enter by fetch (§2.4) |
| Verification as report-view-only affordances — the surprise sample and its spot-check count | **Superseded** | The report view's graph tab renders the graded view and the trace-back pane is the audit affordance (§2.7) |

**Sources:** v1 §1–§12, DR-01–DR-08; BRIEF §5, §6 L4, L14, §9; I04 DR-09, DR-14; I06 §2.5; I07 §2.2.

## 6. Open

### 6.1 The BRIEF's named-not-ruled items that touch this component

- **The finisher's contract (D35).** A report-completeness term, a durable verification artifact, an
  evidence-detach primitive and report-version carry-forward across sessions. The host's part is the
  report view's affordances and the console's rework menu; both wait on the contract, which is the
  engine's and I07's. BRIEF §10.
- **The Retire entry.** The three legacy kinds' rows, codebook rows and SR-09…SR-14 leave the seeds;
  the host's part is the job catalog and the console menus, which name fewer rule ids afterwards.
  Precondition: export the two legacy quests. BRIEF §10.
- **The briefing over-produces.** A codebook and skeleton question with a UI half: a thin skeleton
  widened by proposal. BRIEF §10.
- **Use-class on reports (STATEMENT versus TRACE), the K279 audit gate, independence elicitation, the
  relatedness cross-check, saturation, and whether depth should also loop on unmined sources.** Each
  is a page or a wiring item here once it is ruled. BRIEF §10.

### 6.2 Recorded here, with the owner named

- **Grant-admin UI.** The seven workspace/grant write doors exist and are owner-gated, but there is
  no administration UI over them: workspaces, members and grants are administered at the data layer
  today. The doors are the seam and the page is unbuilt; this is the front page's own "grant
  administration is not yet surfaced in the UI", and it stays open.
- **Deployment beyond the Containerfile.** The image is a three-stage build and the topology is
  supervised, but nothing has run it against a managed PostgreSQL, a managed Redis, an object store or
  a gateway. Until it has, deployment is a posture with a manifest, not a proven path (§2.14).
- **The surface appends' confirm/countermand (BACKLOG D27 (5)).** Two tools joined the operator phase
  surface by a one-name append in the phase runner — `frontier_list` and `chapter_build` — under the
  operator's standing widen-the-touch-set ruling and the judge's within-bounds ruling for each. The
  operator's confirm or countermand is still owed, and a countermand is a plan amendment rather than a
  revert, because landed checkers and decision records assert the surface.
- **The cap-telemetry header comment** in `lib/kquest/orchestrator/metrics.rb` still says the
  tool-layer cap-telemetry family "does NOT land" while `cap_records` and the roll-up do. It is a
  stale comment in code, on the operator's post-arc list, named here so that this document is not read
  as endorsing it (§2.11).

**Sources:** BRIEF §10; v1 §5.3, §6; DR-06, DR-08; I07 §6.
