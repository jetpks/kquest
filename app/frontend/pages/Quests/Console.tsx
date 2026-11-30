import { Head, usePage } from '@inertiajs/react'
import { useEffect, useRef, useState } from 'react'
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
import { Separator } from '@/components/ui/separator'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { csrfToken } from '@/lib/csrf'
import {
  deriveConsoleState,
  eventSummary,
  eventTypeClass,
  fmtTokens,
  fmtUsd,
} from '@/lib/quest-signals'
import { useQuestStream } from '@/lib/use-quest-stream'
import AppLayout from '@/layouts/AppLayout'
import ShowingOf from '@/components/ShowingOf'
import RepairSessionPanel from '@/components/RepairSessionPanel'
import { ConsoleProps, MenuRow } from '@/types'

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

// The agent pane's line shape (lib/kquest/ui/console_agent_log.rb): every
// line carries a stable global seq — the pane's identity, its scroll-up
// cursor, and its GC boundary.
type AgentLine =
  | { kind: 'session'; label: string; started_at: string; seq: number }
  | { kind: 'thinking'; body: string; seq: number }
  | { kind: 'assistant'; body: string; seq: number }
  | { kind: 'tool_call'; tool: string; excerpt: string; seq: number }
  | { kind: 'tool_result'; tool: string; excerpt: string; is_error: boolean; seq: number }
  | { kind: 'teaching'; body: string; seq: number }

// The in-flight turn's aggregated deltas — the streaming tail.
type AgentLive = { kind: 'live'; body: string }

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
function AgentPane({ questId, streamUrl }: { questId: string; streamUrl: string }) {
  const [lines, setLines] = useState<AgentLine[]>([])
  const [live, setLive] = useState<AgentLive | null>(null)
  const [total, setTotal] = useState(0)
  const [hasMore, setHasMore] = useState(false)
  const [expandedUp, setExpandedUp] = useState(false)
  const [loadingUp, setLoadingUp] = useState(false)
  const [failed, setFailed] = useState(false)
  const [streamed, setStreamed] = useState(false)
  const paneRef = useRef<HTMLDivElement>(null)
  const stickRef = useRef(true)
  const seqRef = useRef(0)
  // the last-drawn launch identity (phase_id:attempt_no) — the projector
  // re-publishes phase.state(running) on frontier changes while a phase
  // runs; a marker draws once per LAUNCH, deduped by its own identity
  const lastLaunchRef = useRef<string | null>(null)
  const anchorRef = useRef<{ top: number; height: number } | null>(null)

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
          // Each agent.live carries only the deltas SINCE the last publish
          // (the server's buffer clears per publish — increments, never
          // snapshots): ACCUMULATE into the in-flight tail, never replace.
          // The displayed tail caps like the server's own clamp; agent.turn
          // resets it (the persisted turn supersedes the stream).
          const chunk = String(parsed.body ?? '')
          setLive((prev) => ({
            kind: 'live',
            body: ((prev?.body ?? '') + chunk).slice(-4_000),
          }))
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
          if (alive) setFailed(true)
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
    const el = paneRef.current
    const oldest = lines[0]?.seq
    if (!el || oldest === undefined || loadingUp || !hasMore) return
    anchorRef.current = { top: el.scrollTop, height: el.scrollHeight }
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

  // Scroll-anchor: after a prepend, keep the viewport where it was — the
  // content grew above it.
  const lineCount = lines.length
  const liveLength = live ? live.body.length : 0
  const wasLoadingUp = loadingUp
  useEffect(() => {
    const el = paneRef.current
    const anchor = anchorRef.current
    if (el && anchor && wasLoadingUp) {
      el.scrollTop = el.scrollHeight - anchor.height + anchor.top
      anchorRef.current = null
    }
    if (el && stickRef.current) el.scrollTop = el.scrollHeight
  }, [lineCount, liveLength, wasLoadingUp])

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
        <div
          ref={paneRef}
          onScroll={() => {
            const el = paneRef.current
            if (el) {
              stickRef.current = el.scrollHeight - el.scrollTop - el.clientHeight < 80
              if (el.scrollTop < 60) loadUp()
            }
          }}
          className="max-h-[36rem] space-y-2 overflow-y-auto rounded-lg p-1"
        >
          {loadingUp && (
            <p className="text-xs text-muted-foreground">loading earlier turns…</p>
          )}
          {failed && lines.length === 0 && (
            <p className="text-sm text-destructive">the agent log could not be read</p>
          )}
          {!failed && lines.length === 0 && (
            <p className="text-sm text-muted-foreground">
              no turns yet — the orchestrator has not run a session.
            </p>
          )}
          {lines.map((line) => {
            if (line.kind === 'session') {
              return (
                <p key={line.seq} data-testid="session-boundary"
                   className="flex items-baseline gap-2 pt-2 font-mono text-[11px] text-primary/80">
                  <span className="h-px flex-1 bg-primary/20" />
                  {line.label} · {line.started_at} — fresh context window
                  <span className="h-px flex-1 bg-primary/20" />
                </p>
              )
            }
            if (line.kind === 'thinking') {
              return (
                <p key={line.seq} className="rounded-lg border border-border/40 bg-muted/30 p-2 text-xs text-muted-foreground whitespace-pre-wrap">
                  {line.body}
                </p>
              )
            }
            if (line.kind === 'assistant') {
              return (
                <p key={line.seq} className="text-sm whitespace-pre-wrap">{line.body}</p>
              )
            }
            if (line.kind === 'tool_call') {
              return (
                <p key={line.seq} className="font-mono text-xs text-muted-foreground">
                  → {line.tool}({line.excerpt})
                </p>
              )
            }
            if (line.kind === 'teaching') {
              return (
                <p key={line.seq} data-testid="teaching-line"
                   className="rounded-lg border border-chart-3/30 bg-muted/20 p-2 text-xs text-muted-foreground whitespace-pre-wrap">
                  <span className="font-mono text-[10px] uppercase tracking-wide text-chart-3">taught</span>{' '}
                  {line.body}
                </p>
              )
            }
            return (
              <p key={line.seq} className={`font-mono text-xs ${line.is_error ? 'text-destructive' : 'text-muted-foreground'}`}>
                ← {line.tool}{line.is_error ? ' (error)' : ''}: {line.excerpt}
              </p>
            )
          })}
          {live && (
            <p data-testid="live-tail" className="rounded-lg border border-dashed border-border/60 bg-muted/20 p-2 text-xs text-muted-foreground whitespace-pre-wrap">
              <span className="mr-1 inline-block size-1.5 animate-pulse rounded-full bg-chart-3 align-middle" />
              {live.body}
            </p>
          )}
        </div>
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
}

// A firing rule's definition, shown CONTEXTUALLY (the 2026-11-28 ruling
// that retired the stop-rules wall): when a signal's detail names SR-XX,
// the banner carries that rule's own metric line — the operator learns the
// rule exactly when it matters, never as a wall of prose.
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

  // The ops cadence filter (2026-11-27): spend.tick and watcher.bytes are
  // the heartbeat, not the story — every few seconds while a session runs,
  // they drowned the state changes and tool events the operator actually
  // reads. Hidden by default; the toggle (with the hidden count) shows all.
  // The SIGNALS still see every event (budgets sum the ticks regardless).
  const [showOps, setShowOps] = useState(false)
  const OPS_CADENCE = new Set(['spend.tick', 'watcher.bytes',
    'agent.turn', 'agent.live'])
  const shownEvents = showOps
    ? stream.events
    : stream.events.filter((e) => !OPS_CADENCE.has(e.type))
  const hiddenOps = stream.events.length - shownEvents.length

  // The RepairSession panel's live refresh key (I06 Lane B): a repair
  // exchange lands as an agent.turn stream event — the NEWEST one's id
  // (events arrive newest-first) is the panel's trigger to re-read the
  // boundary audit through the preview door. Null until one arrives.
  const lastAgentTurnId = stream.events.find((e) => e.type === 'agent.turn')?.id ?? null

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
              {p.session && (
                <span>
                  operator session {p.session.id.slice(0, 8)} live ({p.session.model})
                </span>
              )}
              {active && (
                <span>the console is the live view + the pause door while the quest runs</span>
              )}
            </div>
            <p
              data-testid="parity-block"
              className="font-mono text-xs text-muted-foreground"
            >
              {p.parity_line}
            </p>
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

        {/* The main grid: transcript dominates; the snapshot rail sits beside. */}
        <div className="grid gap-4 lg:grid-cols-3">
          <div className="space-y-4 lg:col-span-2">
            <AgentPane questId={questId} streamUrl={p.stream_url} />
            <Card data-testid="live-view">
            <CardHeader>
              <div className="flex items-center justify-between gap-2">
                <CardTitle className="text-base">Ops feed</CardTitle>
                <span className="flex items-center gap-2 text-xs text-muted-foreground">
                  <span
                    className={`size-2 rounded-full ${CONNECTION[stream.connection].dot}`}
                  />
                  {CONNECTION[stream.connection].label}
                  <Separator orientation="vertical" className="h-3" />
                  <span className="font-mono">{p.stream_url}</span>
                  <Separator orientation="vertical" className="h-3" />
                  <button
                    type="button"
                    onClick={() => setShowOps(!showOps)}
                    className="rounded px-1.5 py-0.5 text-xs text-muted-foreground hover:bg-muted/60"
                  >
                    {showOps ? 'hide ops cadence' : `ops cadence${hiddenOps ? ` (+${hiddenOps})` : ''}`}
                  </button>
                </span>
              </div>
              <CardDescription className="text-xs">
                newest first · the I15 event stream: state changes, alerts, budgets — the machine cadence
              </CardDescription>
            </CardHeader>
            <CardContent>
              <div className="max-h-[18rem] space-y-2 overflow-y-auto rounded-lg bg-muted/50 p-3 font-mono text-xs">
                {stream.events.length === 0 ? (
                  <p className="text-muted-foreground">
                    {stream.connection === 'unavailable'
                      ? 'live feed unavailable in this environment'
                      : 'waiting for events…'}
                  </p>
                ) : shownEvents.length === 0 ? (
                  // The 2026-11-28 affordance: during a long decode the ONLY
                  // events are cadence ticks — a filtered-blank feed is
                  // indistinguishable from a dead one (the morning's "quiet
                  // feed" while the transcript visibly worked). Never render
                  // ambiguity: say the stream is alive and where the events
                  // went.
                  <p className="text-muted-foreground">
                    stream is alive — {hiddenOps} ops-cadence event
                    {hiddenOps === 1 ? '' : 's'} hidden by the filter (toggle
                    above to show); a long decode ticks quietly, state changes
                    and tool events still land here
                  </p>
                ) : (
                  shownEvents.map((e, i) => (
                    <div key={e.id || i} className="space-y-0.5">
                      {/* The operator's line law (2026-11-27 ruling): time and
                          event type on one muted line ABOVE the message — the
                          message gets the full width, untruncated. */}
                      <p className="text-muted-foreground/70">
                        {new Date(e.at).toLocaleString()} —{' '}
                        <span className={eventTypeClass(e.type)}>{e.type}</span>
                      </p>
                      <p className="break-words text-foreground/80">
                        {eventSummary(e)}
                      </p>
                    </div>
                  ))
                )}
              </div>
            </CardContent>
            </Card>
          </div>

          <div className="space-y-4">
            <Card data-testid="state-card">
              <CardHeader>
                <CardTitle className="text-sm">State</CardTitle>
              </CardHeader>
              <CardContent className="space-y-1.5 text-sm">
                <p>
                  phase{' '}
                  <span className="font-medium text-foreground">
                    {live.phase
                      ? `${live.phase.kind} r${live.phase.round_no}/${live.phase.attempt_no} · ${live.phase.state}`
                      : '—'}
                  </span>
                </p>
                <p className="text-muted-foreground">
                  writer model{' '}
                  <span className="font-medium text-foreground">
                    {live.budgets.lastModel ?? '—'}
                  </span>
                </p>
                <p className="text-muted-foreground">
                  operator session{' '}
                  <span className="font-medium text-foreground">
                    {p.session ? `${p.session.id.slice(0, 8)} (${p.session.model})` : 'none'}
                  </span>
                </p>
              </CardContent>
            </Card>

            <Card data-testid="budget-card">
              <CardHeader>
                <CardTitle className="text-sm">Budgets</CardTitle>
                <CardDescription className="text-xs">
                  server truth at load + live spend ticks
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
                  label="tokens"
                  used={live.budgets.tokensUsed}
                  cap={p.snapshot.token_budget}
                  fmt={fmtTokens}
                />
                <BudgetRow
                  label="spend"
                  used={live.budgets.usdUsed}
                  cap={Number(p.snapshot.spend_budget_usd)}
                  fmt={fmtUsd}
                />
              </CardContent>
            </Card>

            <Card data-testid="knowledge-card">
              <CardHeader>
                <CardTitle className="text-sm">Knowledge</CardTitle>
                <CardDescription className="text-xs">
                  frontier + claim hygiene; live at phase boundaries
                </CardDescription>
              </CardHeader>
              <CardContent className="grid grid-cols-2 gap-x-4 gap-y-1.5 text-xs">
                <Stat label="frontier open" value={live.knowledge.frontierOpen} />
                <Stat label="frontier mass" value={live.knowledge.frontierMass} />
                <Stat label="claims" value={live.knowledge.claims} />
                <Stat label="evidence" value={live.knowledge.evidence} />
                <Stat label="bare" value={live.knowledge.bareClaims} />
                <Stat label="unreferenced" value={live.knowledge.unreferenced} />
                <Stat label="decompose left" value={live.knowledge.decomposeRemaining} />
              </CardContent>
            </Card>
          </div>
        </div>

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
          <TabsList>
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
              <DoorForms questId={questId} state={p.quest.state} sessionOpen={!!p.session} muted={p.mutes.rows} />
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
      <div className="flex items-baseline justify-between">
        <span className="text-muted-foreground">{label}</span>
        <span className="font-mono">
          {fmt(used)} / {fmt(cap)}
        </span>
      </div>
      <Progress
        value={ratio * 100}
        className={pressure === 100 ? '[&>div]:bg-destructive' : pressure ? '[&>div]:bg-chart-3' : ''}
      />
    </div>
  )
}

function Stat({ label, value }: { label: string; value: number }) {
  return (
    <p className="flex items-baseline justify-between gap-2">
      <span className="text-muted-foreground">{label}</span>
      <span className="font-mono font-medium text-foreground">{value}</span>
    </p>
  )
}

// The steering doors (I17 Part 2), rebuilt on the ui primitives: resume
// (with the recorded-merge fields), stop, restart, session end, and the
// mute — native form POSTs with the landed csrf.ts idiom. EVERY control is
// disabled while the quest is active (structural, from state); no field
// carries a pre-set value (zero auto-enforcement). The mute selects stay
// NATIVE <select> deliberately: the doors submit named native fields over a
// full-page POST, and a radix Select is not a form control — when a
// ui/select with form semantics is vendored, these move to it.
function DoorForms({ questId, state, sessionOpen, muted }: {
  questId: string
  state: string
  sessionOpen: boolean
  muted: { key: string }[]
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
      {!showResume && !showStop && !showRestart && !showRepairOpen && !sessionOpen && (
        <p className="text-sm text-muted-foreground md:col-span-2">
          nothing to steer — the quest is complete or archived; a finished
          quest has no doors.
        </p>
      )}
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
                <Input id="resume-web" name="web_call_budget" type="number" min={0} />
              </div>
              <div className="space-y-1">
                <Label htmlFor="resume-tokens" className="text-xs">token_budget (only-raise)</Label>
                <Input id="resume-tokens" name="token_budget" type="number" min={0} />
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
