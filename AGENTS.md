# AGENTS.md

Working rules for agents (and humans) editing this repo. The design basis
for the UI is `notes/kquest-design-basis-20261127.md` in the
`20261127-pretty-website` space — read it before touching any page: it
derives every screen's job from the operator's actual quest-tending
workflow.

## Verification gates

Run all of these before calling work done — backend and frontend both gate:

```
bundle exec rake test:serial  # THE Ruby gate (one process — `rake test` IS `test:serial`;
                             # see "Two commands, one gate" below)
npm run check              # tsc over both tsconfigs
npm test                   # vitest (frontend component tests)
npm run build              # production vite build sanity
script/readme_census.sh --check  # README's structural census == source (registered tools, frozen refusal
                                 # texts, phase kinds, transition rows, stop rules, migrations, frontend test
                                 # files). After such a change: `script/readme_census.sh --write`, commit
                                 # README.md with it. CI runs the check.
bundle exec rake test:perf # MEASUREMENT, not a gate: the serial suite under the per-test timing
                           # reporter (script/perf_plugin.rb) — the wall/CPU split + per-class and
                           # per-test tables (PERF_OUT=<prefix>); the suite's budget is ≤ 60 s wall
bundle exec rake test:parallel # SECOND command: the same suite in N worker processes on per-worker DB clones — must agree with the serial summary (runs/assertions/0/0/0)
bundle exec rake test:sweep     # every test method ALONE in a fresh process (the order-independence proof; ~minutes, sharded)
```

**Two commands, one gate.** `bundle exec rake test` IS `test:serial` — THE Ruby gate (one strict run,
`0 failures / 0 errors / 0 skips`, every failure real, never re-run past). `rake test:parallel` is a SECOND
command, never the gate: the same files in N worker processes (`min(nproc, 8)`, capped by the free Redis
indexes; `PARALLEL_WORKERS=` overrides), each on its own `createdb -T` clone of the exported `DATABASE_URL`'s
prepared database and its own Redis database (`1..8` minus `REDIS_URL`'s own) — the collector's summary must
AGREE with the serial summary; `rake test:sweep` runs every method alone in a fresh process on the
fresh-prepare state (the order-independence proof). Laws: ONE database per process (a clone per worker),
never two suites on ONE database, never `kquest_test` from a lane (export your own `DATABASE_URL`; the runner
reads the EXPORTED value first), prepare the template before cloning (`hanami db prepare`), the clones are
dropped after every run. Transactional isolation is the default (`test/support/test_isolation.rb`; a class
opts out with `non_transactional! "<reason>"` and gets a per-test reset) — the 2026-12-02 ruling stands as to
the GATE; the runner is resurrected only behind that isolation (I29).

## kquest is mission control, not CRUD

The UI's unit of value is **derived signals from live streams + safe
interventions** — never rows on a page. The operator tends long-running
quests: they need pathology banners (same-span evidence streaks,
transcript-silence vs. decode, budget burn rate), not raw transcript dumps;
interventions (pause/resume/stop/restart/recalibrate) that record their
reason; and audit surfaces (corpus quality, terminal anchoring), not
listings. If a screen renders data without deriving its operational meaning,
it is wrong regardless of how clean the code is.

- **Every screen designs four states**: loading, empty, error, success —
  each rendered, not implied. Live feeds additionally show connection
  status.
- **The app is permanently dark.** `<html class="dark">` is static in
  `config/providers/inertia.rb`'s layout callable. Never assume light mode;
  never hardcode colors — semantic tokens only (`bg-primary`,
  `text-muted-foreground`, `border-border`; chart series `--chart-1..5`).

## The frontend is composed, not accumulated

- Every page renders inside `AppLayout` — never build your own nav or
  header. The sidebar's groups are workflow stages: **Fleet** (dashboard),
  **Quests** (dynamic, from the `sidebar_quests` shared prop), **Knowledge**
  and **Ops** surfaces hang off quests.
- Page shape: a **page header** (eyebrow / serif `h1` / lede / actions slot
  right — see the template's `Home/Index.tsx` pattern) followed by content
  sections with consistent rhythm. A page that is a `<Card>` floating
  top-left is a wireframe, not a page.
- Hierarchy comes from **scale contrast**, never from more color. The `h1`
  is the page's one serif element (`font-heading`); UI text stays sans.
  `primary` appears sparingly.
- Repeated content is **data, not markup**: grids render arrays.
- **Never hand-style form controls.** No raw `<input className="rounded
  border px-2 ...">` — use `components/ui/input`, `checkbox`, `textarea`,
  etc. (This shipped 69 times before this rule existed; the
  `html.dark` form-control patch in `application.css` exists because of it.)
- Missing primitive? `npx shadcn@latest add <name> --overwrite`. It must
  land in `app/frontend/components/ui/` — the `@/*` alias lives in the ROOT
  `tsconfig.json`; a literal `@/` directory at the repo root means alias
  resolution broke.
- **When a control has a shadcn primitive, add it** (operator, 2026-12-02:
  *"usually worth it, but not required"*). A hand-rolled substitute — a row of
  buttons standing in for a `Select`, say — is the exception, not the default;
  reach for it only when the primitive genuinely doesn't fit.
- Flash surfaces as **toasts** (sonner, wired in `AppLayout`); pages never
  render `flash` themselves.
- Interaction affordances tell the truth: click-only controls get
  `cursor-pointer`, not resize cursors.

## Prefer streaming over periodic

- When a surface can be updated by **server-pushed events, it must be**:
  SSE first, polling never. A poller samples; a stream delivers the moment
  a thing happens (the agent pane: `agent.live`/`agent.turn`/
  `agent.result` on the quest stream — the 4s poll is gone).
- Periodic processes that MUST exist (a safety reconciliation, a watchdog)
  **reconcile into streamed state — they never reset it**. Clearing
  session refs or replacing accumulated buffers from a timer regresses
  the stream's own invariants (the boundary-marker bug: a 60s fetch
  reset the session ref, drawing a bogus fresh-context divider per
  minute while streaming).
- Streamed chunks that are **increments must accumulate** (the live
  tail); a chunk that is a **snapshot may replace** — know which the
  server sends before choosing.
- **Render server-declared signals; never detect them client-side.** A
  marker for "a new phase started" comes from the server's `phase.state`
  event — in stream order with everything else. A client-side detector
  (session-id comparison, ref resets) draws out of order and breaks on
  every reconcile (the boundary-marker bug was this shape).
- The truth layer (durable state, read back through a windowed fetch on
  demand) always wins in the end; the stream is the live view, not the
  record.

## The shadcn model

- `components/ui/*` is **vendored, owned code** — edit freely; there is no
  upgrade path by design. Registry drift check:
  `npx shadcn@latest add <name> --diff`.
- Blocks (`npx shadcn@latest add sidebar-07` etc.) vendor composed examples
  with demo content — **adapt after adding**: strip sample data, wire real
  props and Inertia links, delete what you don't use.
- Theming is tokens in `application.css`, changed wholesale via the shadcn
  generator + `npx shadcn@latest apply <code> --only theme,font` — never
  per-component.

## Inertia + backend discipline

- Pages live at `app/frontend/pages/<Name>/Index.tsx`, mapped 1:1 to the
  component name an action passes to `render_inertia`. Props come only from
  the server; fetch nothing client-side the action can pass.
- **Test the page route, not just the pipe** — every page needs an action
  test asserting the page object (component name, url, props). The ticker
  lesson (a page shipped unroutable with the whole suite green because only
  the transport was tested) is why.
- A live feed is **two routes**: page (Inertia) + stream (EventSource) —
  see the watch slice (`/quests/:id` pages, `/quests/:id/stream`,
  `/alerts/stream`).
- Backend: slices own their routes (`slices/{quest,graph,reports,watch}`);
  actions stay thin; DB access is Sequel datasets over the gateway
  connection; listings use `Kquest::Ui::CappedListing` and render
  "showing N of M" — never silent truncation; state transitions go through
  the audited lifecycle events; LLM work happens in the worker, never in
  the web process.
