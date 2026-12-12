import { Head, usePage } from '@inertiajs/react'
import { memo, useEffect, useRef, useState, type ReactNode } from 'react'
import { PauseIcon } from 'lucide-react'

import {
  Alert,
  AlertDescription,
  AlertTitle,
} from '@/components/ui/alert'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Progress } from '@/components/ui/progress'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { csrfToken } from '@/lib/csrf'
import {
  deriveConsoleState,
  fmtDuration,
  fmtTokens,
  fmtUsd,
} from '@/lib/quest-signals'
import { useQuestStream } from '@/lib/use-quest-stream'
import AppLayout from '@/layouts/AppLayout'
import ShowingOf from '@/components/ShowingOf'
import ProposalsBlock from '@/components/ProposalsBlock'
import RepairSessionPanel from '@/components/RepairSessionPanel'
import ReopenQuest from '@/components/ReopenQuest'
import { AgentTranscript } from '@/components/TranscriptChat'
import { AgentLine, AgentLive, applyLiveOps, ConsoleProps, Coverage, LiveBlock, LiveOp, MenuRow, StopRuleRow } from '@/types'

// THE STEERING CONSOLE (I08 §4 row 6 / I08 §5 / I17 Part 1 / 2026-11-27 UI
// revamp) — mission control, not a listing page. The operator's glance, top
// to bottom: page header (topic + state + parity) → DERIVED SIGNAL BANNERS
// (the genesis incidents — server assurance alerts, transcript silence, tool
// streaks, budget pressure — surfacing as banners instead of requiring
// transcript peeks + byte forensics) → the LIVE TRANSCRIPT (the main thing:
// the I15 frozen stream rendered as a terminal, newest first) beside the
// SNAPSHOT RAIL (state, budgets, knowledge — server truth at load, live
// deltas from the stream) → the steering surfaces BELOW THE FOLD, tabbed.
//
// The frozen laws ride unchanged: ZERO auto-enforcement (no pre-selects, no
// defaults — every choice is an explicit operator POST through the landed
// doors); while `active` every steering control is DISABLED, rendered from
// state (structural, I08 §5.2) — the console is the live view + the pause
// door while the quest runs. The UI never spawns workers and never runs LLM
// turns.

// The agent pane's line shape (lib/kquest/ui/console_agent_log.rb) and the
// in-flight tail ride the shared vocabulary in types/index.ts — ONE
// definition, the chat module's agent entry consumes the same shape. The
// page-local fetch envelope stays here (only the pane reads it).
type AgentPage = {
  lines?: AgentLine[]
  live?: AgentLive | null
  total?: number
  has_more?: boolean
  oldest_seq?: number | null
  session_id?: string | null
}

// The windowed pane's memory law (the operator's 2026-11-28 ask): load a
// visible area's worth; page upward on scroll-to-top; while pinned to the
// bottom (normal streaming) let the top expire off — it reloads on demand.
const WINDOW_MAX = 128 // 2x the server window: pinned mode GCs past this

// THE AGENT PANE — the console's primary reading surface. STREAMED, not
// polled (the operator's 2026-11-28 ask): the pane holds its own
// EventSource on the quest stream, consuming the agent cadence —
// agent.turn (the persisted turn's blocks AND its tool results, in the
// conversation's own order — the results ride the same event as the
// blocks that produced them), agent.live (the in-flight turn's thinking,
// throttled server-side). The
// windowed HTTP fetches remain for PAGE-LOAD state and scroll-up history
// (paged reads are request/response questions, not streams); a slow 60s
// reconciliation is the safety net for any missed event. Local seqs extend
// the server's (its global assignment is a stable prefix — the orders
// agree, so reconciliation dedupes by seq cleanly).
// U12 (2026-12-06): MEMOIZED. The pane owns its own EventSource and state,
// so a Console re-render (its own stream hook fires on every quest event)
// has no reason to touch the transcript. Props are two strings — shallow.
const AgentPane = memo(function AgentPane({ questId, streamUrl }: { questId: string; streamUrl: string }) {
  const [lines, setLines] = useState<AgentLine[]>([])
  const [live, setLive] = useState<AgentLive | null>(null)
  const [total, setTotal] = useState(0)
  const [hasMore, setHasMore] = useState(false)
  const [expandedUp, setExpandedUp] = useState(false)
  const [loadingUp, setLoadingUp] = useState(false)
  const [failed, setFailed] = useState(false)
  const [streamed, setStreamed] = useState(false)
  // The four-states law (I16): an initial-loading flag — true until the
  // FIRST read settles, so the empty line never renders while the initial
  // read is in flight. The shared box renders the state lines outside the
  // scroller; the pane hands the state it owns, never a client-side guess.
  const [loading, setLoading] = useState(true)
  const seqRef = useRef(0)
  // the last-drawn launch identity (phase_id:attempt_no) — the projector
  // re-publishes phase.state(running) on frontier changes while a phase
  // runs; a marker draws once per LAUNCH, deduped by its own identity
  const lastLaunchRef = useRef<string | null>(null)

  // ── the stream: the pane's own EventSource, the agent cadence only ──
  useEffect(() => {
    if (typeof window.EventSource === 'undefined') return
    const source = new window.EventSource(streamUrl)
    source.onmessage = (e: MessageEvent<string>) => {
      try {
        const parsed = JSON.parse(e.data) as { type?: string } & Record<string, unknown>
        if (!parsed.type) return
        setStreamed(true)
        // The CANONICAL boundary marker (the 2026-11-28 ruling): phase.state
        // events render the fresh-context divider, in stream order with every
        // other event — never client-side detection. One marker per attempt
        // LAUNCH (phase_state 'running'): a re-launch on the same phase is a
        // new session and a new context window, and it draws its own line.
        if (parsed.type === 'phase.state' && parsed.phase_state === 'running') {
          const launch = `${String(parsed.phase_id ?? '')}:${Number(parsed.attempt_no ?? 0)}`
          if (launch === lastLaunchRef.current) return
          lastLaunchRef.current = launch
          const marker: AgentLine = {
            kind: 'session',
            label: `${String(parsed.phase_kind ?? 'phase')} r${Number(parsed.round_no ?? 0)} · attempt ${Number(parsed.attempt_no ?? 0)}`,
            started_at: new Date().toLocaleTimeString(),
            seq: ++seqRef.current,
          }
          setLines((prev) => [...prev, marker].slice(-WINDOW_MAX))
          return
        }
        if (!parsed.type.startsWith('agent.')) return
        if (parsed.type === 'agent.live') {
          // Each agent.live is a PER-DELTA INCREMENT (2026-12-01: every
          // engine event passes straight through — no ~1/s coalescing):
          // ACCUMULATE its op(s) into the live blocks, never replace
          // (AGENTS.md: increments accumulate). A `blocks` frame is a
          // snapshot and may replace; a legacy single-body frame reads as
          // one text op. agent.turn resets the live state (the persisted
          // turn supersedes the stream).
          const delta = Array.isArray(parsed.delta) ? (parsed.delta as LiveOp[]) : []
          if (delta.length > 0) {
            setLive((prev) => applyLiveOps(prev, delta))
          } else if (Array.isArray(parsed.blocks)) {
            setLive({ kind: 'live', blocks: parsed.blocks as LiveBlock[] })
          } else if (typeof parsed.body === 'string' && parsed.body.length > 0) {
            setLive((prev) => applyLiveOps(prev, [{ type: 'text', text: String(parsed.body) }]))
          }
        } else if (parsed.type === 'agent.turn') {
          setLive(null)
          const nextSeq = () => ++seqRef.current
          const newLines: AgentLine[] = []
          // no boundary detection here (the 2026-11-28 ruling): the marker
          // renders from phase.state events — canonical, in order.
          for (const raw of (parsed.lines as unknown[]) ?? []) {
            const l = raw as Partial<AgentLine>
            if (l.kind === 'thinking' || l.kind === 'assistant') {
              newLines.push({ kind: l.kind, body: String(l.body ?? ''), seq: nextSeq() })
            } else if (l.kind === 'tool_call') {
              newLines.push({ kind: 'tool_call', tool: String(l.tool ?? ''), excerpt: String(l.excerpt ?? ''), seq: nextSeq() })
            } else if (l.kind === 'teaching') {
              // FM-27: the engine's kept-tool-call corrective — what the model
              // was taught (a hallucinated tool call leaked as text), in stream order.
              newLines.push({ kind: 'teaching', body: String(l.body ?? ''), seq: nextSeq() })
            } else if (l.kind === 'tool_result') {
              // results ride agent.turn AFTER the blocks (the 2026-11-28
              // ordering fix): the same event carries the thinking, the
              // calls, then their results — conversation order, never the
              // mid-turn publish that inverted the pane.
              newLines.push({ kind: 'tool_result', tool: String(l.tool ?? ''), excerpt: String(l.excerpt ?? ''), is_error: l.is_error === true, seq: nextSeq() })
            }
          }
          setLines((prev) => [...prev, ...newLines].slice(-WINDOW_MAX))
        }
      } catch {
        // a malformed frame never breaks the pane
      }
    }
    return () => source.close()
  }, [streamUrl])

  // ── the fetches: load-state + scroll-up pages + the slow safety net ──
  useEffect(() => {
    let alive = true
    const load = () =>
      fetch(`/quests/${questId}/console/agent-log`)
        .then((r) => (r.ok ? r.json() : Promise.reject(new Error(`fetch ${r.status}`))))
        .then((d: AgentPage) => {
          if (!alive) return
          setLoading(false)
          setLive(d.live ?? null)
          setFailed(false)
          const fresh = d.lines ?? []
          seqRef.current = Math.max(seqRef.current, ...fresh.map((l) => l.seq))
          // no boundary bookkeeping here (the 2026-11-28 ruling): the window
          // carries the server's canonical boundary lines; streamed markers
          // render from phase.state events. Reconciliation replaces the
          // window with server truth — the stream's lines re-append after.
          setLines((prev) => {
            // Pinned mode: replace with the newest window (the top expires
            // off — history reloads on scroll). Expanded mode: merge-union
            // by seq so streamed lines reconcile with server truth.
            if (!expandedUp) return fresh
            const bySeq = new Map<number, AgentLine>()
            for (const l of [...prev, ...fresh]) bySeq.set(l.seq, l)
            return [...bySeq.values()].sort((a, b) => a.seq - b.seq)
          })
          setTotal(d.total ?? 0)
          setHasMore(d.has_more ?? false)
        })
        .catch(() => {
          if (alive) {
            setFailed(true)
            setLoading(false)
          }
        })
    load()
    // The safety net (the 2026-11-28 streaming law): no 4s polling — the
    // stream carries the cadence; this slow pass only reconciles seqs the
    // stream may have missed (a trimmed backlog on reconnect).
    const t = setInterval(load, 60_000)
    return () => {
      alive = false
      clearInterval(t)
    }
  }, [questId, expandedUp])

  const loadUp = () => {
    const oldest = lines[0]?.seq
    if (oldest === undefined || loadingUp || !hasMore) return
    setLoadingUp(true)
    fetch(`/quests/${questId}/console/agent-log?before=${oldest}`)
      .then((r) => (r.ok ? r.json() : Promise.reject(new Error(`fetch ${r.status}`))))
      .then((d: AgentPage) => {
        const page = d.lines ?? []
        setExpandedUp(true)
        setLines((prev) => {
          const bySeq = new Map<number, AgentLine>()
          for (const l of [...page, ...prev]) bySeq.set(l.seq, l)
          return [...bySeq.values()].sort((a, b) => a.seq - b.seq)
        })
        setHasMore(d.has_more ?? false)
        setTotal(d.total ?? 0)
      })
      .catch(() => undefined)
      .finally(() => setLoadingUp(false))
  }

  return (
    <Card data-testid="agent-pane">
      <CardHeader>
        <div className="flex items-center justify-between gap-2">
          <CardTitle className="text-base">Live transcript</CardTitle>
          <span className="font-mono text-xs text-muted-foreground">
            {streamed ? 'streamed' : 'no orchestrator session yet'}
          </span>
        </div>
        <CardDescription className="text-xs">
          the model's thinking, tool calls, and replies — streamed over SSE;
          windowed: scroll to the top for history
        </CardDescription>
      </CardHeader>
      <CardContent>
        {loadingUp && (
          <p className="pb-2 text-xs text-muted-foreground">loading earlier turns…</p>
        )}
        <AgentTranscript
          lines={lines}
          live={live}
          loadingText={loading ? 'reading the agent log…' : undefined}
          errorText={failed ? 'the agent log could not be read — reload the page to try again' : undefined}
          emptyText="no turns yet — the orchestrator has not run a session."
          className="max-h-[36rem]"
          testId="agent-transcript"
          onScroll={(e) => {
            const el = e.currentTarget
            if (el.scrollTop < 60) loadUp()
          }}
        />
        {total > 0 && (
          <p className="pt-2 text-xs text-muted-foreground">
            showing the last {lines.length} of {total} lines.
            {hasMore
              ? ' scroll to the top of the pane for earlier turns.'
              : ' this is the whole log.'}
          </p>
        )}
      </CardContent>
    </Card>
  )
})

// THE ROUTING LAW'S LISTINGS (I68 `router-cutover` AC15, BRIEF §6 L17):
// every listing surface has an ordering and a cap. Both surfaces are
// ordered by the law's own order (the printed table's ordinal order; the
// stop rules' rule_id order — the sweep's rule order) and capped: the head
// shows first and "show all" expands — never silent truncation. Neither
// surface re-derives the law: the printed table IS the server renderer's
// output (the same bytes `rake routing:table` prints), and the stop rules
// ride the quest's EFFECTIVE values from the ONE builder's State.
const ROUTING_LISTING_CAP = 12
const ROUTING_TABLE_RULES_CAP = 8

// The cap caption: "showing N of M" + the expansion door (L17 — never
// silent truncation). Renders nothing once the whole list is shown.
function ListingCap({ shown, total, onShowAll }: { shown: number; total: number; onShowAll: () => void }) {
  if (shown >= total) return null
  return (
    <p className="flex items-center gap-2 pt-1 text-xs text-muted-foreground" data-testid="listing-cap">
      showing {shown} of {total}
      <Button type="button" size="xs" variant="ghost" onClick={onShowAll}>
        show all
      </Button>
    </p>
  )
}

// A firing rule's definition, shown CONTEXTUALLY (the 2026-11-28 ruling
// that retired the stop-rules wall): when a signal's detail names SR-XX,
// the banner carries that rule's own metric line — the operator learns the
// rule exactly when it matters, never as a wall of prose. The FULL rules
// listing lives in the Routing & ladder tab (I68 AC15) — the wall stays
// retired; the law is reviewable where the routing edits sit.
export function StopRuleRef({ detail, stopRules }: { detail: string; stopRules: { rule_id: string; metric: string; action: string }[] }) {
  const match = detail.match(/\bSR-(\d{2})\b/)
  if (!match) return null
  const rule = stopRules.find((r) => r.rule_id === match[0])
  if (!rule) return null
  return (
    <p data-testid="stop-rule-ref" className="font-mono text-[11px] text-muted-foreground">
      {rule.rule_id}: {rule.metric} — {rule.action}
    </p>
  )
}

// THE TWO ROUTING LISTINGS (I68 `router-cutover` AC15, BRIEF §6 L17) — the
// printed table and the stop rules, under the Routing & ladder tab beside the
// routing edits: the law is reviewable where the overrides are made. Neither
// surface re-derives the law: the printed table IS the server renderer's
// output shown as printed, and the stop rules ride the quest's EFFECTIVE
// value/threshold/mode from the ONE builder's State.
export function RoutingListings({ routingTable, stopRules }: { routingTable: string; stopRules: StopRuleRow[] }) {
  const [showAllTable, setShowAllTable] = useState(false)
  const [showAllRules, setShowAllRules] = useState(false)
  // The printed table's shape is one title line, one column-header line,
  // then three lines per rule (the row, its sentence, its evidence) — the
  // cap slices on RULE boundaries, never mid-rule. The split is
  // presentation only: the string is printed as the renderer printed it.
  const tableLines = routingTable.split('\n')
  const tableRules = Math.max(0, Math.floor((tableLines.length - 2) / 3))
  const tableShown = showAllTable ? tableRules : Math.min(ROUTING_TABLE_RULES_CAP, tableRules)
  const tableHead = tableLines.slice(0, 2 + tableShown * 3).join('\n')
  const rulesShown = showAllRules ? stopRules.length : Math.min(ROUTING_LISTING_CAP, stopRules.length)
  return (
    <div className="space-y-4">
      <Card data-testid="routing-table-card">
        <CardHeader>
          <CardTitle className="text-sm">The routing rules (the printed table)</CardTitle>
          <CardDescription className="text-xs">
            ordinal order · printed by the same renderer `rake routing:table` runs — the law is code, never seeded
          </CardDescription>
        </CardHeader>
        <CardContent>
          <pre data-testid="routing-table" className="max-h-96 overflow-auto rounded bg-muted p-2 font-mono text-xs">
            {tableHead}
          </pre>
          <ListingCap shown={tableShown} total={tableRules} onShowAll={() => setShowAllTable(true)} />
        </CardContent>
      </Card>
      <Card data-testid="stop-rules-card">
        <CardHeader>
          <CardTitle className="text-sm">Stop rules — constant defaults · this quest's effective values</CardTitle>
          <CardDescription className="text-xs">
            rule_id order (the sweep's rule order) · threshold = the landed precedence at the latest
            boundary: process override → quest budget column → constant default → engine line; `—` is the
            0 = OFF budget line (no threshold, no crossing)
          </CardDescription>
        </CardHeader>
        <CardContent>
          {stopRules.length === 0 ? (
            <span className="text-xs text-muted-foreground">no stop rules defined</span>
          ) : (
            <table data-testid="stop-rules-listing" className="w-full text-left text-xs">
              <thead>
                <tr className="text-muted-foreground">
                  <th className="py-1 pr-2 font-medium">rule</th>
                  <th className="py-1 pr-2 font-medium">default</th>
                  <th className="py-1 pr-2 font-medium">this quest</th>
                  <th className="py-1 pr-2 font-medium">threshold</th>
                  <th className="py-1 pr-2 font-medium">mode</th>
                  <th className="py-1 pr-2 font-medium">action</th>
                </tr>
              </thead>
              <tbody>
                {stopRules.slice(0, rulesShown).map((rule) => (
                  <tr key={rule.rule_id} className="border-t border-border/40 align-top">
                    <td className="py-1 pr-2 font-mono">
                      {rule.rule_id} {rule.operator}
                      <span className="block max-w-64 text-muted-foreground">{rule.config_key}</span>
                    </td>
                    <td className="py-1 pr-2 font-mono">{rule.default}</td>
                    <td className="py-1 pr-2 font-mono">{rule.value ?? '—'}</td>
                    <td className="py-1 pr-2 font-mono">{rule.threshold ?? '—'}</td>
                    <td className="py-1 pr-2">{rule.mode ?? '—'}</td>
                    <td className="py-1 pr-2">{rule.action}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
          <ListingCap shown={rulesShown} total={stopRules.length} onShowAll={() => setShowAllRules(true)} />
        </CardContent>
      </Card>
    </div>
  )
}

const STATE_VARIANT: Record<string, 'default' | 'secondary' | 'outline'> = {
  active: 'default',
  paused: 'secondary',
  complete: 'outline',
  stopped: 'outline',
  archived: 'outline',
}

const CONNECTION: Record<string, { label: string; dot: string }> = {
  live: { label: 'live', dot: 'bg-chart-2' },
  reconnecting: { label: 'reconnecting', dot: 'bg-chart-3' },
  connecting: { label: 'connecting', dot: 'bg-muted-foreground/50' },
  unavailable: { label: 'no stream', dot: 'bg-muted-foreground/50' },
}

export default function Console() {
  const p = usePage<ConsoleProps>().props
  const questId = p.quest.id

  const stream = useQuestStream(p.stream_url)
  // The reconciliation law (the 2026-11-28 #6 fix): quest.state transitions
  // arrive on the stream; every state-bearing surface — the pill, the lede,
  // the doors, the signal gating — renders the RECONCILED state, so a page
  // loaded mid-flip shows the flip instead of lying until refresh.
  const live = deriveConsoleState(stream, p.snapshot, p.quest.state === 'active')
  const questState = live.questState ?? p.quest.state
  const active = questState === 'active'
  const STATE_BADGE = STATE_VARIANT[questState] ?? 'outline'
  // The three zeros are owed at phase BOUNDARIES only (operator, 2026-12-06):
  // a running phase legitimately carries non-zero zeros. `atBoundary` gates
  // the amber highlight so the card does not cry wolf mid-run.
  const atBoundary = live.phase?.state === 'complete' || live.phase?.state === 'failed'

  // The SIGNALS still see every event (budgets, state, knowledge); the Ops
  // feed box itself is GONE (U16(a), 2026-12-06 — the operator's ruling: it
  // rarely showed anything because the ops cadence was filtered, and the
  // Audit trail is where quest history is actually read).
  const lastAgentTurnId = stream.latest['agent.turn']?.id ?? null

  return (
    <AppLayout mainClassName="max-w-7xl">
      <Head title={`Console — ${p.quest.topic}`} />
      <div className="space-y-6 py-4">
        {/* Page header: eyebrow / serif h1 / parity lede / immediate verb. */}
        <header
          data-testid="console-header"
          className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between"
        >
          <div className="min-w-0 space-y-2">
            <p className="text-xs font-semibold tracking-widest text-primary uppercase">
              console
            </p>
            <h1 className="font-heading text-3xl font-semibold tracking-tight">
              {p.quest.topic}
            </h1>
            <div className="flex flex-wrap items-center gap-2 text-sm text-muted-foreground">
              <Badge variant={STATE_BADGE} data-testid="quest-state-pill">
                {questState}
              </Badge>
              {/* The live-feed connection status (the UI law: feeds show it) —
                  it lived in the Ops feed box until U16(a) deleted that box. */}
              <span data-testid="stream-status" className="flex items-center gap-1.5">
                <span className={`size-2 rounded-full ${CONNECTION[stream.connection].dot}`} />
                <span className="font-mono text-xs">{CONNECTION[stream.connection].label}</span>
              </span>
              {p.session && (
                <span>
                  operator session {p.session.id.slice(0, 8)} live ({p.session.model})
                </span>
              )}
              {active && (
                <span>the console is the live view + the pause door while the quest runs</span>
              )}
            </div>
            {/* The `quest_status:` parity line is GONE from this page (U16(b),
                2026-12-06, operator amendment): the State rail carries the same
                information labelled. Quest View still renders the shared line. */}
          </div>

          <div className="flex shrink-0 flex-wrap items-center gap-2" data-testid="surface-links">
            {active && (
              <form data-testid="pause-door" method="post" action={`/quests/${questId}/pause`}>
                <input type="hidden" name="_csrf_token" value={csrfToken()} />
                <Button type="submit" size="sm" variant="outline">
                  <PauseIcon /> Pause
                </Button>
              </form>
            )}
            <Button size="sm" variant="ghost" asChild>
              <a href={p.view_url}>Quest view</a>
            </Button>
            <Button size="sm" variant="ghost" asChild>
              <a href={p.briefing_url}>Briefing</a>
            </Button>
          </div>
        </header>

        {/* Signal banners — the derived pathology layer. */}
        <section data-testid="signal-banners" className="space-y-2">
          {live.signals.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              no signals — the quest is behaving.
            </p>
          ) : (
            live.signals.map((s) => (
              <Alert key={s.id} variant={s.severity === 'critical' ? 'destructive' : 'default'}>
                <AlertTitle className="text-sm">{s.headline}</AlertTitle>
                <AlertDescription className="space-y-1 text-xs">
                  <p>{s.detail}</p>
                  <StopRuleRef detail={s.detail} stopRules={p.stop_rules} />
                </AlertDescription>
              </Alert>
            ))
          )}
        </section>

        {/* The main grid: transcript dominates; the snapshot rail sits beside.
            `min-w-0` on BOTH children: a grid item's default min-width is its
            min-content, so one long mono value would widen the page and scroll
            horizontally on a narrow viewport (the operator's 2026-12-06 find). */}
        <div className="grid min-w-0 gap-4 lg:grid-cols-3">
          <div className="min-w-0 space-y-4 lg:col-span-2">
            <AgentPane questId={questId} streamUrl={p.stream_url} />
          </div>

          <div className="min-w-0 space-y-4">
            {/* PHASE STATE (U16(c), 2026-12-06): the old box rendered an
                opaque `kind r15/1 · running` sentence, a "writer model" line
                that came and went (it reads the newest spend.tick, so it is
                absent until a session's first tick), and an `operator
                session none` line that was never useful — DELETED. Every
                field is labelled now: the attempt identity, the model, the
                context window vs the provider's usable window, the phase's
                clock, and its tool calls (all streamed: phase.state carries
                them; see LedgerProjector + Queries::PhaseLiveCounts). */}
            <Card data-testid="state-card">
              <CardHeader>
                <CardTitle className="text-sm">Phase state</CardTitle>
                <CardDescription className="text-xs">
                  the phase attempt · this session's context and clock · streamed
                </CardDescription>
              </CardHeader>
              <CardContent className="text-sm">
                {live.phase ? (
                  <div className="space-y-2">
                    <dl className="grid grid-cols-2 gap-x-3 gap-y-1 text-xs">
                      <Field label="kind" value={live.phase.kind} />
                      <Field label="status" value={live.phase.state} />
                      <Field label="round" value={String(live.phase.round_no)} />
                      <Field label="attempt" value={String(live.phase.attempt_no)} />
                    </dl>
                    <dl className="space-y-1 text-xs">
                      <Field label="model" value={live.phase.model ?? live.budgets.lastModel ?? '—'} />
                      {/* The clock is the SESSION's (operator, 2026-12-06): a
                          phase attempt can bank and relaunch a session — the
                          transcript draws a "fresh context window" line — and
                          the context/turns below are that session's, so the
                          clock resets with them. */}
                      <Field label="started" value={startedLabel(live.phase.session_started_at)} />
                      <Field
                        label="elapsed"
                        value={<PhaseClock startedAt={live.phase.session_started_at} />}
                      />
                      <Field label="tool calls" value={String(live.phase.tool_calls)} />
                    </dl>
                    {/* The turn cap is a PHASE bound (the LoopDriver's
                        per-session backstop), so its counter lives here, not
                        in the quest-lifetime Budgets box (operator,
                        2026-12-06). The numerator is the latest session's llm
                        calls — one per loop turn, failures included. */}
                    <div className="text-xs">
                      <BudgetRow
                        label="turns"
                        used={live.phase.turns}
                        cap={p.snapshot.caps.turns}
                        fmt={(n) => String(n)}
                      />
                    </div>
                    {live.phase.context_tokens !== null && live.phase.context_window ? (
                      // text-xs: the State card's body is text-sm for the empty
                      // state, but every FIELD here is text-xs — the bar must
                      // match its siblings, not the card (operator, 2026-12-06).
                      <div className="text-xs">
                        <BudgetRow
                          label="context window"
                          used={live.phase.context_tokens}
                          cap={live.phase.context_window}
                          fmt={fmtTokens}
                        />
                      </div>
                    ) : (
                      <p className="text-xs text-muted-foreground">context window — not measured yet</p>
                    )}
                  </div>
                ) : (
                  <p className="text-sm text-muted-foreground">
                    no phase yet — the orchestrator has not launched one.
                  </p>
                )}
              </CardContent>
            </Card>

            {/* BUDGETS (U16(d)): the four token legs are named separately (the
                aggregate is the cap, but it is not the story), and the hidden
                caps that bound a quest ride below — SR-01's phase cap with the
                phases launched, and the per-session turn backstop. */}
            <Card data-testid="budget-card">
              <CardHeader>
                <CardTitle className="text-sm">Budgets</CardTitle>
                <CardDescription className="text-xs">
                  server truth + the stream's cumulative mirror
                </CardDescription>
              </CardHeader>
              <CardContent className="space-y-3 text-xs">
                <BudgetRow
                  label="web calls"
                  used={live.budgets.webCallsUsed}
                  cap={p.snapshot.web_call_budget}
                  fmt={(n) => String(n)}
                />
                <BudgetRow
                  label="spend"
                  used={live.budgets.usdUsed}
                  cap={Number(p.snapshot.spend_budget_usd)}
                  fmt={fmtUsd}
                />
                <div className="space-y-1">
                  <BudgetRow
                    label="tokens (all legs)"
                    used={live.budgets.tokensUsed}
                    cap={p.snapshot.token_budget}
                    fmt={fmtTokens}
                  />
                  <dl className="grid grid-cols-2 gap-x-3 gap-y-0.5 pl-1 text-[11px] text-muted-foreground">
                    <Field label="input" value={fmtTokens(live.budgets.legs.input)} />
                    <Field label="input cached" value={fmtTokens(live.budgets.legs.cacheRead)} />
                    <Field label="cache %" value={cachePct(live.budgets.legs)} />
                    <Field label="output" value={fmtTokens(live.budgets.legs.output)} />
                  </dl>
                </div>
                {/* SR-01's phase cap gets the same bar shape as the budgets
                    above (operator, 2026-12-06) — it IS a quest-lifetime
                    bound; the turn cap (a phase bound) lives in Phase state. */}
                <div className="border-t border-border/40 pt-2">
                  <BudgetRow
                    label="phases launched"
                    used={p.snapshot.caps.phases_used}
                    cap={p.snapshot.caps.phases}
                    fmt={(n) => String(n)}
                  />
                </div>
              </CardContent>
            </Card>

            {/* KNOWLEDGE (U16(e)): three sections — the three zeros, the growth
                items, and the queues. Live at tool cadence: phase.state
                republishes when its tool count moves. The zeros are NOT a
                running invariant (operator, 2026-12-06): a working phase
                legitimately creates bare/unreferenced/dual-arm claims and
                clears them before it ends — ZERO IS OWED AT EACH PHASE
                BOUNDARY, so the amber highlight only applies when the phase
                sits at one (complete / failed). */}
            <Card data-testid="knowledge-card">
              <CardHeader>
                <CardTitle className="text-sm">Knowledge</CardTitle>
                <CardDescription className="text-xs">
                  the three zeros · growth · queues — live
                </CardDescription>
              </CardHeader>
              <CardContent className="space-y-3 text-xs">
                <KnowledgeGroup
                  title="the three zeros"
                  note={
                    atBoundary
                      ? 'the phase is at a boundary — these should be zero'
                      : 'they fluctuate while a phase works; zero is owed at each boundary'
                  }
                >
                  <Stat label="bare claims" value={live.knowledge.bareClaims} warn={atBoundary} />
                  <Stat label="unreferenced" value={live.knowledge.unreferenced} warn={atBoundary} />
                  <Stat label="dual-arm" value={live.knowledge.dualArm} warn={atBoundary} />
                </KnowledgeGroup>
                <KnowledgeGroup title="growth">
                  <Stat label="claims" value={live.knowledge.claims} />
                  <Stat label="evidence" value={live.knowledge.evidence} />
                </KnowledgeGroup>
                <KnowledgeGroup title="queues">
                  <Stat label="frontier open" value={live.knowledge.frontierOpen} />
                  <Stat label="frontier mass" value={live.knowledge.frontierMass} />
                  <Stat label="decompose left" value={live.knowledge.decomposeRemaining} />
                </KnowledgeGroup>
                {/* THE COVERAGE GROUP (I65 `ladder-assembly` §S2.9): accepted
                    coverage from the ONE payload — the group renders its
                    words and derives nothing (one reader, many
                    presentations). */}
                <CoverageGroup coverage={p.coverage} />
              </CardContent>
            </Card>
          </div>
        </div>

        {/* THE PROPOSALS (I59 `rivals` §S2.1): the staged rows, reviewable
            and disposable WHILE THE QUEST RUNS — the ENTRY 3 amendment's
            console block, fed from the server's ONE payload and disposed
            through the ONE door the carve-out sits behind. NOT a steering
            control: it renders in every quest state and the "disabled while
            active" law does not reach it. The Frontier badge's anchor is
            `#proposals`. */}
        <ProposalsBlock proposals={p.proposals} />

        {/* The I06 RepairSession panel — under the console WHEN AN OPERATOR
            SESSION IS OPEN: the shared transcript box, the send box, and the
            audit-guarded end-and-resume door. The initial preview rides the
            page props (server truth at load); agent.turn stream events drive
            the refresh through the preview door. */}
        {p.session && (
          <section data-testid="repair-session">
            <RepairSessionPanel
              questId={questId}
              session={p.session}
              transcript={p.session_transcript ?? { lines: [], omitted: 0 }}
              initialPreview={p.repair_preview ?? null}
              lastAgentTurnId={lastAgentTurnId}
            />
          </section>
        )}

        {/* The steering surfaces — below the fold, tabbed. forceMount keeps
            every panel in the DOM: the operator's browser-find works across
            tabs and the contracts (testids, the disabled law) stay
            machine-checkable. */}
        <Tabs defaultValue="doors" data-testid="steering">
          <TabsList className="h-auto w-full flex-wrap justify-start">
            <TabsTrigger value="doors">Steering doors</TabsTrigger>
            <TabsTrigger value="menus">Runtime menus</TabsTrigger>
            <TabsTrigger value="routing">Routing & ladder</TabsTrigger>
            <TabsTrigger value="audit">Audit trail</TabsTrigger>
          </TabsList>

          <TabsContent value="doors" forceMount className="space-y-4">
            <section data-testid="steering-doors" className="space-y-3">
              <p className="text-xs text-muted-foreground">
                every override is a ledgered transition — one lifecycle row recording every
                changed key from→to with who/why. Budgets may only RAISE, and only on
                resume/restart. A live operator session holds the write gate — end it first.
              </p>
              <DoorForms questId={questId} state={p.quest.state} sessionOpen={!!p.session} muted={p.mutes.rows} reopen={p.reopen} />
            </section>
          </TabsContent>

          <TabsContent value="menus" forceMount className="space-y-3">
            <section data-testid="menus" className="space-y-3">
              {p.menus.length === 0 && (
                <p className="text-sm text-muted-foreground">
                  {active
                    ? 'no menus while the quest runs — the live view + pause only.'
                    : 'no trigger-specific menu — the generic doors are the whole set.'}
                </p>
              )}
              {p.menus.map((menu) => (
                <MenuCard key={menu.id} menu={menu} questId={questId} disabled={active} />
              ))}
            </section>
          </TabsContent>

          <TabsContent value="routing" forceMount className="space-y-2">
            <section data-testid="routing-map" className="space-y-2">
              <p className="text-xs text-muted-foreground">
                the routing edits ride the resume/restart doors (a recorded merge); the ladder
                evidence below is cited per model — reviewable, never a blocker.
              </p>
              <div className="grid gap-4 lg:grid-cols-2">
                <Card>
                  <CardHeader>
                    <CardTitle className="text-sm">model_config (the merge target)</CardTitle>
                    <CardDescription className="text-xs">
                      keys are the five phase kinds; values non-empty strings
                    </CardDescription>
                  </CardHeader>
                  <CardContent>
                    <pre className="overflow-x-auto rounded bg-muted p-2 font-mono text-xs">
                      {JSON.stringify(p.quest.model_config, null, 2)}
                    </pre>
                  </CardContent>
                </Card>
                <Card>
                  <CardHeader>
                    <CardTitle className="text-sm">Ladder evidence (ladder_passes)</CardTitle>
                    <CardDescription className="text-xs">
                      most recent pass first · overrides are recorded, never blocked
                    </CardDescription>
                  </CardHeader>
                  <CardContent className="space-y-1 text-xs">
                    {p.ladder_passes.rows.length === 0 && (
                      <span className="text-muted-foreground">no ladder passes recorded</span>
                    )}
                    {p.ladder_passes.rows.map((r) => (
                      <p key={r.id} className="font-mono">
                        {r.model} · {r.rung} · {r.passed_at} · {r.passed_by} — {r.evidence_ref}
                      </p>
                    ))}
                    <ShowingOf listing={p.ladder_passes} />
                  </CardContent>
                </Card>
              </div>
              <RoutingListings routingTable={p.routing_table} stopRules={p.stop_rules} />
            </section>
          </TabsContent>

          <TabsContent value="audit" forceMount className="space-y-4">
            {/* The stop-rules wall is GONE (the operator's 2026-11-28 ruling):
                dense prose, huge footprint, low moment-to-moment relevance.
                A rule's definition shows CONTEXTUALLY — in the signal banner
                when that rule is actually firing (see StopRuleRef above). */}

            <section data-testid="mute-rows" className="space-y-1">
              <h2 className="text-sm font-semibold">Mutes for this quest</h2>
              {p.mutes.rows.length === 0 && (
                <p className="text-sm text-muted-foreground">none — every signal renders.</p>
              )}
              {p.mutes.rows.map((m) => (
                <p key={m.key} className="text-xs text-muted-foreground">
                  {m.key} — {m.text_value} — {m.provenance}
                </p>
              ))}
              <ShowingOf listing={p.mutes} />
            </section>

            <section data-testid="steering-history" className="space-y-1">
              <h2 className="text-sm font-semibold">Steering history</h2>
              {/* The operator's 2026-11-28 ask: order and timestamps labeled,
                  each event visually separated — the feed's own line law
                  (time + actor on one muted line ABOVE the note). */}
              <p className="text-xs text-muted-foreground">newest first</p>
              <ul className="space-y-2">
                {p.lifecycle.rows.map((e) => (
                  <li key={e.id} className="rounded-lg border border-border/40 bg-muted/30 p-2">
                    <p className="font-mono text-xs text-muted-foreground">
                      {new Date(e.occurred_at).toLocaleString()} — {e.actor}
                    </p>
                    <p className="text-sm">
                      {e.from_state} → <span className="font-medium">{e.to_state}</span>
                    </p>
                    {e.note && (
                      <p className="break-words text-xs text-foreground/80">{e.note}</p>
                    )}
                  </li>
                ))}
              </ul>
              <ShowingOf listing={p.lifecycle} />
            </section>
          </TabsContent>
        </Tabs>
      </div>
    </AppLayout>
  )
}

// One budget row: the bar IS the number's context (economic steering — the
// ratio matters more than the raw count). Amber past 90% (the same threshold
// the signal banner fires at), destructive at the cap.
function BudgetRow({
  label,
  used,
  cap,
  fmt,
}: {
  label: string
  used: number
  cap: number
  fmt: (n: number) => string
}) {
  const ratio = cap > 0 ? Math.min(used / cap, 1) : 0
  const pressure = cap > 0 && used >= cap ? 100 : ratio >= 0.9 ? 90 : 0
  return (
    <div className="space-y-1">
      <div className="flex items-baseline justify-between gap-2">
        <span className="shrink-0 text-muted-foreground">{label}</span>
        <span className="truncate font-mono">
          {fmt(used)} / {fmt(cap)}
          {cap > 0 && <span className="text-muted-foreground"> · {Math.round((100 * used) / cap)}%</span>}
        </span>
      </div>
      <Progress
        value={ratio * 100}
        className={pressure === 100 ? '[&>div]:bg-destructive' : pressure ? '[&>div]:bg-chart-3' : ''}
      />
    </div>
  )
}

function Stat({ label, value, warn = false }: { label: string; value: number; warn?: boolean }) {
  return (
    <p className="flex items-baseline justify-between gap-2">
      <span className="text-muted-foreground">{label}</span>
      <span
        className={`font-mono font-medium ${
          warn && value > 0 ? 'text-chart-3' : 'text-foreground'
        }`}
      >
        {value}
      </span>
    </p>
  )
}

// One labelled field (the State/Budgets rail's unit): the label is muted, the
// value is mono — the eye reads the value, never the sentence.
function Field({ label, value }: { label: string; value: ReactNode }) {
  return (
    <div className="flex min-w-0 items-baseline justify-between gap-2">
      <dt className="shrink-0 text-muted-foreground">{label}</dt>
      <dd className="min-w-0 truncate text-right font-mono text-foreground">{value}</dd>
    </div>
  )
}

// The phase clock (U16(c)): derived from the published started_at, ticking in
// its OWN 1s state so the rail's elapsed value advances without re-rendering
// the page (the page-level now-tick is the 15s signal-aging clock).
function PhaseClock({ startedAt }: { startedAt: string | null }) {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 1_000)
    return () => clearInterval(t)
  }, [])
  if (!startedAt) return '—'
  const ms = Date.parse(startedAt)
  if (!Number.isFinite(ms)) return '—'
  return <>{fmtDuration(Math.max(0, now - ms))}</>
}

// One Knowledge section (the three zeros | growth | queues), with an optional
// caption — the zeros' caption carries the boundary law so a mid-run non-zero
// never reads as a fault.
function KnowledgeGroup({ title, note, children }: { title: string; note?: string; children: ReactNode }) {
  return (
    <section className="space-y-1">
      <h3 className="text-[11px] font-semibold tracking-wide text-muted-foreground uppercase">
        {title}
      </h3>
      {note && <p className="text-[11px] text-muted-foreground">{note}</p>}
      <div className="space-y-0.5">{children}</div>
    </section>
  )
}

// THE COVERAGE GROUP (I65 `ladder-assembly` §S2.9/D11): accepted coverage
// from the ONE payload (`coverage`), rendered verbatim in the knowledge
// block — the pair and the percent are the payload's own
// numbers (never recomputed here), ONE line per chapter (its promised and
// accepted pair, the escalated sections' addresses NAMED, θ with its
// provenance exactly as the payload states it — R4). The four states, from
// props (AGENTS.md): success is the payload below; empty is a server that
// answered with nothing promised (promised 0 — the frontier is the report);
// error is the prop the server did not supply, said out loud instead of
// crashing on `undefined`; loading is NOT REACHABLE — the group is an
// Inertia server prop, there is no request to wait for, so it draws no
// spinner and pretends none exists.
function CoverageGroup({ coverage }: { coverage?: Coverage }) {
  // error: the server sent no payload at all
  if (!coverage) {
    return (
      <KnowledgeGroup title="coverage">
        <p className="text-[11px] text-muted-foreground" data-testid="coverage-absent">
          the coverage was not supplied by the server
        </p>
      </KnowledgeGroup>
    )
  }
  // empty: the server answered, and nothing is promised yet
  if (coverage.promised === 0) {
    return (
      <KnowledgeGroup title="coverage" note={denominatorNote(coverage)}>
        <p className="text-[11px] text-muted-foreground" data-testid="coverage-empty">
          nothing promised yet — the outline appears when the briefing stages chapters
        </p>
      </KnowledgeGroup>
    )
  }
  return (
    <KnowledgeGroup title="coverage" note={denominatorNote(coverage)}>
      <div data-testid="coverage-group">
        <p className="flex items-baseline justify-between gap-2" data-testid="coverage-headline">
          <span className="text-muted-foreground">accepted</span>
          <span className="font-mono font-medium">
            {coverage.accepted} of {coverage.promised} ({coverage.percent} %)
          </span>
        </p>
        {coverage.chapters.map((ch) => (
          <p
            key={ch.address}
            className="text-[11px] text-muted-foreground"
            data-testid="coverage-chapter"
            data-address={ch.address}
            data-promised={ch.promised}
            data-accepted={ch.accepted}
          >
            &ldquo;{ch.title}&rdquo; {ch.accepted} of {ch.promised}
            {ch.escalated.length > 0 && (
              <> · ({ch.escalated.length} escalated: {ch.escalated.join(', ')})</>
            )}
            {' · θ '}
            {ch.theta}, set by {ch.set_by}
            {ch.reason ? `: ${ch.reason}` : ''}
            {ch.inherited ? ' (inherited from the quest)' : ''}
          </p>
        ))}
      </div>
    </KnowledgeGroup>
  )
}

// The denominator's own sentence — the payload states which promise the
// numbers are read against (`denominator`), and the group says so instead of
// letting a zero read as a fault (the reader's law: never a silent zero).
function denominatorNote(coverage: Coverage): string {
  return coverage.denominator === 'baseline'
    ? "promised = the baseline's question sections"
    : 'no baseline yet — the live outline stands as the promise'
}

// A phase's start: DATE (with the year) + 24-hour time + the local time zone
// (operator, 2026-12-06 — a bare clock time neither dates the phase nor says
// which zone the reader is in; a date without the year is ambiguous across a
// long-lived quest or a stale tab). The wire carries ISO/UTC; this renders in
// the browser's zone and names it.
const STARTED_FORMAT = new Intl.DateTimeFormat(undefined, {
  year: 'numeric',
  month: 'short',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hour12: false,
  timeZoneName: 'short',
})

function startedLabel(iso: string | null): string {
  if (!iso) return '—'
  const ms = Date.parse(iso)
  return Number.isFinite(ms) ? STARTED_FORMAT.format(new Date(ms)) : '—'
}

// cache read / (input + cache read) — the share of prompt tokens served from
// cache; the four legs are honest numbers, this ratio is the useful one.
function cachePct(legs: { input: number; cacheRead: number }): string {
  const denom = legs.input + legs.cacheRead
  return denom > 0 ? `${Math.round((100 * legs.cacheRead) / denom)}%` : '—'
}

// The steering doors (I17 Part 2), rebuilt on the ui primitives: resume
// (with the recorded-merge fields), stop, restart, session end, and the
// mute — native form POSTs with the landed csrf.ts idiom. EVERY control is
// disabled while the quest is active (structural, from state); no field
// carries a pre-set value (zero auto-enforcement). The mute selects stay
// NATIVE <select> deliberately: the doors submit named native fields over a
// full-page POST, and a radix Select is not a form control — when a
// ui/select with form semantics is vendored, these move to it.
function DoorForms({ questId, state, sessionOpen, muted, reopen }: {
  questId: string
  state: string
  sessionOpen: boolean
  muted: { key: string }[]
  reopen: { theta: string; kind: string | null }
}) {
  const mutedPairs = muted.map((m) => m.key.split('.').slice(-2).join('.'))
  // The 2026-11-28 visibility law: show only what is CURRENTLY actionable.
  // Rendering every door with disabled controls taught nothing and buried
  // the one thing that could be done now. Paused → resume + stop; stopped
  // → restart; a live operator session → its end door, whatever the quest
  // state; active → the live view + pause (the header) is the whole set.
  const showResume = state === 'paused'
  const showStop = state === 'paused'
  const showRestart = state === 'stopped'
  const showMute = state === 'paused'
  // The I06 open door (the 2026-11-30 wiring fix): the RepairSession open
  // route existed server-side from I06 with ZERO frontend callers — the
  // menu card could only PRESENT the option (the menu-presents law), so the
  // operator had no way to open a session from the console at all. The door
  // renders whenever no session is open (the panel + session-end own the
  // open case): paused/stopped open DIRECTLY; active composes the ledgered
  // pause+open (the server door's own shape — a mid-flight attempt commits
  // the pause and flashes the held-gate re-open path, never a raw 422).
  const showRepairOpen = !sessionOpen && ['active', 'paused', 'stopped'].includes(state)
  return (
    <div className="grid gap-4 md:grid-cols-2">
      {!showResume && !showStop && !showRestart && !showRepairOpen && !sessionOpen && state !== 'complete' && (
        <p className="text-sm text-muted-foreground md:col-span-2">
          nothing to steer — the quest is archived; an archived quest has no doors.
        </p>
      )}
      {state === 'complete' && <ReopenQuest questId={questId} theta={reopen.theta} reopenKind={reopen.kind} />}
      {showRepairOpen && (
      <Card data-testid="repair-open-card">
        <CardHeader>
          <CardTitle className="text-sm">Open a RepairSession (the directed-repair path)</CardTitle>
        </CardHeader>
        <CardContent>
          <form data-testid="repair-open-form" method="post"
                action={`/quests/${questId}/console/repair-session`} className="space-y-2">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <p className="text-xs text-muted-foreground">
              {state === 'active'
                ? 'this PAUSES the quest and opens the session — one composed, ledgered action; if an attempt is mid-flight the pause lands and the gate opens when it exits.'
                : 'the session opens directly — the operator holds the write gate; the repair worker serves your turns at the panel above.'}
            </p>
            <Button type="submit">
              Open the RepairSession{state === 'active' ? ' (pauses the quest)' : ''}
            </Button>
          </form>
        </CardContent>
      </Card>

      )}
      {showResume && (
      <Card data-testid="resume-form-card">
        <CardHeader>
          <CardTitle className="text-sm">Resume (paused → active, the recorded-merge door)</CardTitle>
        </CardHeader>
        <CardContent>
          <form data-testid="resume-form" method="post" action={`/quests/${questId}/console/resume`} className="space-y-2">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <div className="grid gap-3 sm:grid-cols-3">
              <div className="space-y-1">
                <Label htmlFor="resume-web" className="text-xs">web_call_budget (only-raise)</Label>
                <Input id="resume-web" name="web_call_budget" type="number" min={0} max="2147483647" />
              </div>
              <div className="space-y-1">
                <Label htmlFor="resume-tokens" className="text-xs">token_budget (only-raise)</Label>
                <Input id="resume-tokens" name="token_budget" type="number" min={0} max="9223372036854775807" />
              </div>
              <div className="space-y-1">
                <Label htmlFor="resume-spend" className="text-xs">spend_budget_usd (only-raise)</Label>
                <Input id="resume-spend" name="spend_budget_usd" />
              </div>
            </div>
            <div className="space-y-1">
              <Label htmlFor="resume-process" className="text-xs">process_config JSON object, e.g. {'{"modes":{…}}'}</Label>
              <Input id="resume-process" name="process_config" />
            </div>
            <div className="space-y-1">
              <Label htmlFor="resume-model" className="text-xs">model_config JSON object, e.g. {'{"decompose":"…"}'}</Label>
              <Input id="resume-model" name="model_config" />
            </div>
            <div className="space-y-1">
              <Label htmlFor="resume-note" className="text-xs">why (required with any override)</Label>
              <Input id="resume-note" name="note" />
            </div>
            <Button type="submit">Resume</Button>
          </form>
        </CardContent>
      </Card>

      )}
      {showStop && (
      <Card data-testid="stop-form-card">
        <CardHeader>
          <CardTitle className="text-sm">Stop (paused → stopped)</CardTitle>
        </CardHeader>
        <CardContent>
          <form data-testid="stop-form" method="post" action={`/quests/${questId}/console/stop`} className="space-y-2">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <div className="space-y-1">
              <Label htmlFor="stop-note" className="text-xs">why (recorded)</Label>
              <Input id="stop-note" name="note" />
            </div>
            <Button type="submit" variant="outline">Stop</Button>
          </form>
        </CardContent>
      </Card>

      )}
      {showRestart && (
      <Card data-testid="restart-form-card">
        <CardHeader>
          <CardTitle className="text-sm">Restart (stopped → active, the repair precedent)</CardTitle>
        </CardHeader>
        <CardContent>
          <form data-testid="restart-form" method="post" action={`/quests/${questId}/console/restart`} className="space-y-2">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <div className="space-y-1">
              <Label htmlFor="restart-web" className="text-xs">web_call_budget (only-raise)</Label>
              <Input id="restart-web" name="web_call_budget" type="number" min={0} />
            </div>
            <div className="space-y-1">
              <Label htmlFor="restart-process" className="text-xs">process_config JSON object</Label>
              <Input id="restart-process" name="process_config" />
            </div>
            <div className="space-y-1">
              <Label htmlFor="restart-model" className="text-xs">model_config JSON object</Label>
              <Input id="restart-model" name="model_config" />
            </div>
            <div className="space-y-1">
              <Label htmlFor="restart-note" className="text-xs">why (required with any override)</Label>
              <Input id="restart-note" name="note" />
            </div>
            <Button type="submit" variant="outline">Restart</Button>
          </form>
        </CardContent>
      </Card>

      )}
      {showMute && (
      <Card data-testid="mute-form-card">
        <CardHeader>
          <CardTitle className="text-sm">Mute a signal for this quest (a display filter, recorded)</CardTitle>
        </CardHeader>
        <CardContent>
          <form data-testid="mute-form" method="post" action={`/quests/${questId}/console/mute`} className="space-y-2">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <div className="space-y-1">
              <Label htmlFor="mute-predicate" className="text-xs">predicate</Label>
              <select id="mute-predicate" name="predicate"
                      className="h-8 w-full rounded-md border border-input bg-transparent px-2 text-sm shadow-xs">
                <option value="">predicate…</option>
                {['tw_wedge', 'tw_cache_wall', 'tw_churn', 'tw_context_blowout', 'tw_empty_storm',
                  'tw_fingerprint_drift', 'tw_missing_spend', 'tw_repetition', 'tw_rotation',
                  'tw_shape_storm', 'tw_size_ceiling', 'tw_slowstall'].map((predicate) => (
                  <option key={predicate} value={predicate}>{predicate}</option>
                ))}
              </select>
            </div>
            <div className="space-y-1">
              <Label htmlFor="mute-reason" className="text-xs">why (required — the row records who/why)</Label>
              <Input id="mute-reason" name="reason" />
            </div>
            <Button type="submit" variant="outline">Mute</Button>
            {mutedPairs.length > 0 && (
              <div className="flex items-center gap-2 pt-1 text-xs text-muted-foreground">
                <span>muted: {mutedPairs.join(', ')}</span>
                <select name="remove_predicate" aria-label="unmute predicate"
                        className="h-7 rounded-md border border-input bg-transparent px-1.5 text-xs">
                  <option value="">predicate…</option>
                  {mutedPairs.map((pair) => (
                    <option key={pair} value={pair.split('.')[1]}>{pair}</option>
                  ))}
                </select>
                <Button type="submit" name="remove" value="true" size="xs" variant="outline">
                  remove
                </Button>
              </div>
            )}
          </form>
        </CardContent>
      </Card>

      )}
      {sessionOpen && (
      <Card data-testid="session-end-form-card" className="md:col-span-2">
        <CardHeader>
          <CardTitle className="text-sm">End the operator session (the sign-off)</CardTitle>
        </CardHeader>
        <CardContent>
          <form data-testid="session-end-form" method="post" action={`/quests/${questId}/console/session/end`}
                className="flex items-center gap-3">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <Button type="submit" disabled={!sessionOpen} variant="outline" size="sm">
              End session
            </Button>
            <span className="text-xs text-muted-foreground">
              {sessionOpen ? 'the operator holds the write gate' : 'no open operator session'}
            </span>
          </form>
        </CardContent>
      </Card>
      )}
    </div>
  )
}

// One presented menu: the trigger, the evidence (echoed config), and the
// option list. The menu PRESENTS; it never acts — each option's action is
// the operator's explicit POST through the doors above (re-synthesis is the
// resume/restart door with the routing recorded — no spawn-shaped action).
function MenuCard({ menu, questId, disabled }: { menu: MenuRow; questId: string; disabled: boolean }) {
  const evidence = JSON.stringify(menu.evidence, null, 2)
  return (
    <Card data-testid={`menu-${menu.id}`}>
      <CardHeader>
        <CardTitle className="text-sm">{menu.id}</CardTitle>
        <CardDescription className="font-mono text-xs">{JSON.stringify(menu.trigger)}</CardDescription>
      </CardHeader>
      <CardContent className="space-y-2 text-sm">
        <pre className="overflow-x-auto rounded bg-muted p-2 font-mono text-xs">{evidence}</pre>
        <ul className="space-y-1">
          {menu.options.map((option) => (
            <li key={option.id}>{option.label}</li>
          ))}
        </ul>
        {(menu.id === 'retry-cap' || menu.id === 'slow-stall' || menu.id === 'verification-failed' ||
          menu.id === 'budget-finisher' || menu.id === 'briefing-caps') && (
          <a href={`/quests/${questId}/console`}
             className={disabled ? 'text-muted-foreground' : 'underline'}>
            dispose through the doors above (resume/restart/stop)
          </a>
        )}
        {menu.id === 'adjudication' && (
          <a href={String(menu.evidence.browser_url ?? `/quests/${questId}/graph`)} className="underline">
            open the graph browser's courtroom docket
          </a>
        )}
        {menu.id === 'stop-loud' && (
          <a href={`/quests/${questId}/console`}
             className={disabled ? 'text-muted-foreground' : 'underline'}>
            the restart door is the stopped → active repair precedent
          </a>
        )}
        {menu.id === 'repair-session' && (
          <a href={`/quests/${questId}/console`}
             className={disabled ? 'text-muted-foreground' : 'underline'}>
            open it through the Steering doors tab (no session open)
          </a>
        )}
        {menu.id === 'transcript-ceiling' && (
          <span className="text-xs text-muted-foreground">
            the swap/compact routing rides the resume door's model_config merge
          </span>
        )}
      </CardContent>
    </Card>
  )
}
