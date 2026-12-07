import type { ConsoleSnapshot } from '@/types'
import { num, str, type ConsoleEvent, type QuestStream } from './use-quest-stream'

// The console's DERIVED layer (2026-11-27 UI revamp) — the mission-control
// law (AGENTS.md): signals, not rows. Every signal here traces to an
// operator incident in the genesis records:
//   - assurance_alert    → the server's own pathology predicates (the
//                          watcher/poller publish them; the console just
//                          surfaces what arrived instead of requiring a
//                          transcript peek + byte forensics).
//   - transcript silence → the bolt2 phase-60 lesson: the watchdog reaped
//                          healthy sessions mid-decode (480s of
//                          transcript-silence vs continuous decode).
//   - tool streak        → the bolt2 dup-loop lesson: 82 identical mints,
//                          zero refusals — nothing ever taught the model
//                          to stop. The span-level detector is server
//                          work; the visible symptom (same tool, over and
//                          over) is honest to surface client-side.
//   - budget pressure    → budgets are economic steering (the genesis
//                          workflow); 90%+ is the operator's decision
//                          point, not a wall to hit.
export type Signal = {
  id: string
  severity: 'critical' | 'warning'
  headline: string
  detail: string
}

const SILENCE_WARN_MS = 5 * 60_000
const TOOL_STREAK_WARN = 8
const BUDGET_WARN = 0.9

// The live overlay: snapshot (server truth at load) + stream deltas.
export type TokenLegs = {
  input: number
  output: number
  cacheRead: number
  cacheWrite: number
  reasoning: number
}

export type LiveConsoleState = {
  // The reconciled quest state (the 2026-11-28 #6 fix): quest.state
  // transitions arrive on the stream — a page loaded mid-flip renders the
  // flip instead of lying with its load-time snapshot until refresh.
  questState: string | null
  signals: Signal[]
  phase: NonNullable<ConsoleSnapshot['phase']> | null
  knowledge: {
    frontierOpen: number
    frontierMass: number
    bareClaims: number
    unreferenced: number
    dualArm: number
    decomposeRemaining: number
    claims: number
    evidence: number
  }
  budgets: {
    webCallsUsed: number
    tokensUsed: number
    usdUsed: number
    lastModel: string | null
    legs: TokenLegs
  }
}

export function deriveConsoleState(
  stream: QuestStream,
  snapshot: ConsoleSnapshot,
  questActive: boolean
): LiveConsoleState {
  const { events, latest: latestByType, now, connection } = stream

  // --- the live overlay: the newest event PER TYPE, latest wins ------------
  // `latest` never ages out (the flood below would evict phase.state from the
  // 300-entry window within seconds — the 2026-12-06 rail that snapped back
  // to its load snapshot between publications).
  const last = (type: string): ConsoleEvent | undefined => latestByType[type]

  // The reconciled quest state (the 2026-11-28 #6 fix): quest.state
  // transitions arrive on the stream — a page loaded mid-flip renders the
  // flip instead of lying with its load-time snapshot until refresh.
  const questEvent = last('quest.state')
  const questState = questEvent ? str(questEvent.payload.to_state) : null

  const phaseEvent = last('phase.state')
  const nullableNum = (v: unknown): number | null => {
    const n = num(v, -1)
    return n >= 0 ? n : null
  }
  // The newest phase.state IS the live phase (U16): its payload carries the
  // attempt identity plus the phase's timing, its tool calls, and the
  // session's peak context vs the provider's usable window. A phase with no
  // event yet falls back to the load snapshot.
  const phase: NonNullable<ConsoleSnapshot['phase']> | null = phaseEvent
    ? {
        kind: str(phaseEvent.payload.phase_kind) ?? '—',
        round_no: num(phaseEvent.payload.round_no),
        attempt_no: num(phaseEvent.payload.attempt_no),
        state: str(phaseEvent.payload.phase_state) ?? '—',
        started_at: str(phaseEvent.payload.started_at),
        session_id: str(phaseEvent.payload.session_id),
        session_started_at: str(phaseEvent.payload.session_started_at),
        model: str(phaseEvent.payload.model),
        turns: num(phaseEvent.payload.turns),
        tool_calls: num(phaseEvent.payload.tool_calls),
        context_tokens: nullableNum(phaseEvent.payload.context_tokens),
        context_window: nullableNum(phaseEvent.payload.context_window),
      }
    : (snapshot.phase ? { ...snapshot.phase } : null)

  // The INVOCATION count (2026-12-06): the harness publishes `tool.start` at
  // DISPATCH with the session's cumulative call count, so the rail moves when
  // the model CALLS — not when a slow call finishes and audits (a first-touch
  // source_read constructs its source's chunks first; the audit-derived count
  // sat still, and "completed" read as "successful"). The audit count is the
  // FLOOR, so a replayed or stale start can never undercount calls already
  // recorded; a start from another session (an operator session, an earlier
  // one) is ignored.
  const startEvent = latestByType['tool.start']
  if (phase) {
    const startCalls =
      startEvent && (!phase.session_id || startEvent.payload.session_id === phase.session_id)
        ? num(startEvent.payload.calls)
        : 0
    phase.tool_calls = Math.max(phase.tool_calls, startCalls)
  }

  // The overlay law: the newest positive reading wins — a wire 0 that means
  // "no reading" can't exist because the load snapshot fills the gap.
  const latest = (
    event: ConsoleEvent | undefined,
    key: string,
    fallback: number
  ): number => {
    const v = event ? num(event.payload[key], -1) : -1
    return v >= 0 ? v : fallback
  }

  const massEvent = last('frontier.mass')
  const frontierEvent =
    phaseEvent && num(phaseEvent.payload.frontier_open, -1) >= 0
      ? phaseEvent
      : massEvent
  const massSource =
    phaseEvent && num(phaseEvent.payload.frontier_mass, -1) >= 0
      ? phaseEvent
      : massEvent

  const knowledge = {
    frontierOpen: latest(frontierEvent, 'frontier_open', snapshot.frontier_open),
    frontierMass: latest(massSource, 'frontier_mass', snapshot.frontier_mass),
    bareClaims: latest(phaseEvent, 'bare_claims', snapshot.bare_claims),
    unreferenced: latest(phaseEvent, 'unreferenced', snapshot.unreferenced),
    dualArm: latest(phaseEvent, 'dual_arm_claims', snapshot.dual_arm_claims),
    decomposeRemaining: latest(
      phaseEvent,
      'decompose_remaining',
      snapshot.decompose_remaining
    ),
    claims: latest(phaseEvent, 'claims', snapshot.claims),
    evidence: latest(phaseEvent, 'evidence', snapshot.evidence),
  }

  // --- budgets: the projector's CUMULATIVE mirror, newest reading wins -----
  // spend.tick carries `cum` (all usage rows through this event). The client
  // never SUMS ticks: a reconnect's backlog replay would double-count (the
  // pre-U16 bug), and the 300-event ring would silently undercount. The
  // snapshot is the load-time fallback when no tick has arrived yet.
  const newestSpend = last('spend.tick')
  const cum = (newestSpend?.payload.cum ?? null) as Record<string, unknown> | null
  const leg = (key: string, fallback: number) => (cum ? num(cum[key], fallback) : fallback)
  const legs: TokenLegs = {
    input: leg('input_tokens', snapshot.token_legs.input_tokens),
    output: leg('output_tokens', snapshot.token_legs.output_tokens),
    cacheRead: leg('cache_read_tokens', snapshot.token_legs.cache_read_tokens),
    cacheWrite: leg('cache_write_tokens', snapshot.token_legs.cache_write_tokens),
    reasoning: leg('reasoning_tokens', snapshot.token_legs.reasoning_tokens),
  }
  // The SR-03 budget line sums the four billed legs (reasoning is inside
  // output at the provider, so it is display-only here).
  const legSum = legs.input + legs.output + legs.cacheRead + legs.cacheWrite
  const budgets = {
    webCallsUsed: latest(phaseEvent, 'web_calls_used', snapshot.web_calls_used),
    tokensUsed: cum || legSum > 0 ? legSum : snapshot.tokens_used,
    usdUsed: cum
      ? num(cum.cost_usd, num(snapshot.spend_used_usd))
      : num(snapshot.spend_used_usd),
    lastModel: newestSpend ? str(newestSpend.payload.model) : null,
    legs,
  }

  // --- the signals ---------------------------------------------------------
  const signals: Signal[] = []

  for (const alert of events.filter((e) => e.type === 'assurance_alert').slice(0, 3)) {
    signals.push({
      id: `alert-${alert.id}`,
      severity: 'critical',
      headline: `alert · ${str(alert.payload.signal) ?? 'assurance'} (${str(alert.payload.predicate) ?? 'predicate'})`,
      detail: str(alert.payload.detail) ?? '',
    })
  }

  // Transcript silence — only while the quest is expected to be producing
  // (active + a live connection), and only with an anchor to measure from:
  // the last growth-bearing watcher.bytes, else the last event at all.
  if (questActive && connection === 'live') {
    const anchor = events.find(
      (e) => e.type === 'watcher.bytes' && num(e.payload.growth_bytes) > 0
    )?.at ?? (events.length > 0 ? events[events.length - 1].at : null)
    if (anchor !== null && now - anchor > SILENCE_WARN_MS) {
      signals.push({
        id: 'transcript-silence',
        severity: 'warning',
        headline: `no transcript growth for ${fmtDuration(now - anchor)}`,
        detail:
          'the watchdog reaps silent transcripts — a healthy long decode can look silent (the bolt2 phase-60 lesson); check before intervening',
      })
    }
  }

  // Tool streak: N consecutive identical tool calls with nothing else
  // between (the dup-loop's visible symptom).
  if (events.length > 0 && events[0].type === 'tool.event') {
    const tool = str(events[0].payload.tool) ?? 'tool'
    let streak = 0
    for (const e of events) {
      if (e.type !== 'tool.event' || str(e.payload.tool) !== tool) break
      streak += 1
    }
    if (streak >= TOOL_STREAK_WARN) {
      signals.push({
        id: 'tool-streak',
        severity: 'warning',
        headline: `${tool} ×${streak} in a row`,
        detail:
          'the same tool over and over with nothing between is the dup-loop symptom — the span-level detector is server work; this is the visible cue',
      })
    }
  }

  // Budget pressure (>=90% is the operator's decision point).
  const webCap = snapshot.web_call_budget
  const tokenCap = snapshot.token_budget
  const usdCap = num(snapshot.spend_budget_usd)
  if (webCap > 0 && budgets.webCallsUsed / webCap >= BUDGET_WARN) {
    signals.push({
      id: 'budget-web',
      severity: 'warning',
      headline: `web calls at ${Math.round((budgets.webCallsUsed / webCap) * 100)}% of budget`,
      detail: `${budgets.webCallsUsed}/${webCap} — budgets are economic steering; raise or finish via the resume door`,
    })
  }
  if (tokenCap > 0 && budgets.tokensUsed / tokenCap >= BUDGET_WARN) {
    signals.push({
      id: 'budget-tokens',
      severity: 'warning',
      headline: `tokens at ${Math.round((budgets.tokensUsed / tokenCap) * 100)}% of budget`,
      detail: `${fmtTokens(budgets.tokensUsed)}/${fmtTokens(tokenCap)}`,
    })
  }
  if (usdCap > 0 && budgets.usdUsed / usdCap >= BUDGET_WARN) {
    signals.push({
      id: 'budget-usd',
      severity: 'warning',
      headline: `spend at ${Math.round((budgets.usdUsed / usdCap) * 100)}% of budget`,
      detail: `${fmtUsd(budgets.usdUsed)}/${fmtUsd(usdCap)}`,
    })
  }

  return { questState, signals, phase, knowledge, budgets }
}

// ── formatting + per-event humanization (the terminal's line summaries) ───

export function fmtTokens(n: number): string {
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`
  if (n >= 1_000) return `${(n / 1_000).toFixed(1)}k`
  return String(n)
}

export function fmtUsd(n: number): string {
  if (n >= 1) return `$${n.toFixed(2)}`
  return `$${n.toFixed(4)}`
}

export function fmtBytes(n: number): string {
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}MB`
  if (n >= 1_000) return `${(n / 1_000).toFixed(1)}kB`
  return `${n}B`
}

// Zero-padded seconds/minutes (U16 feedback, 2026-12-06): an elapsed clock
// whose width shifts as it crosses 9s -> 10s (and 9m -> 10m) reads as a
// jittering field. Seconds are always two digits; the hours form pads its
// minutes the same way.
export function fmtDuration(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1_000))
  const ss = String(s % 60).padStart(2, '0')
  if (s < 60) return `${ss}s`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m${ss}s`
  return `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}m`
}

// One terminal line per event: the type chip's text + the humanized payload.
export function eventSummary(e: ConsoleEvent): string {
  switch (e.type) {
    case 'tool.event': {
      const ok = e.payload.ok === true
      return `${str(e.payload.tool) ?? 'tool'} ${ok ? '✓' : `✗ ${str(e.payload.error_class) ?? 'failed'}`}`
    }
    case 'spend.tick':
      return `${fmtTokens(num(e.payload.input_tokens) + num(e.payload.output_tokens) +
        num(e.payload.cache_read_tokens) + num(e.payload.cache_write_tokens))} tok · ${fmtUsd(num(e.payload.cost_usd))} · ${str(e.payload.model) ?? '?'}`
    case 'watcher.bytes':
      return `transcript ${fmtBytes(num(e.payload.transcript_bytes))} (+${fmtBytes(num(e.payload.growth_bytes))})`
    case 'phase.state':
      return `${str(e.payload.phase_kind) ?? 'phase'} r${num(e.payload.attempt_no)} ${str(e.payload.phase_state) ?? ''} · frontier_open=${num(e.payload.frontier_open)}`
    case 'session.state':
      return `session ${str(e.payload.session_state) ?? '?'} · ${str(e.payload.driver) ?? ''}`
    case 'quest.state':
      return `${str(e.payload.from_state) ?? '?'} → ${str(e.payload.to_state) ?? '?'} (${str(e.payload.actor) ?? '?'})`
    case 'quest.stop':
      return `stop · ${str(e.payload.reason) ?? ''}`
    case 'frontier.mass':
      return `frontier ${num(e.payload.frontier_open)} open · mass ${num(e.payload.frontier_mass)}`
    case 'subagent.run':
      return `subagent ${str(e.payload.run_state) ?? '?'} · ${str(e.payload.profile) ?? ''}`
    case 'assurance_alert':
      return `${str(e.payload.signal) ?? 'alert'} · ${str(e.payload.predicate) ?? ''}`
    default:
      // Untruncated — the operator's 2026-11-27 ruling: the message gets
      // the full width, never a mystery truncation. Unknown types render
      // their whole envelope, wrapping.
      return JSON.stringify(e.payload)
  }
}

// The type chip's tone class by event category — restrained: state changes
// carry the accent, pathologies carry destructive, the machinery is muted.
export function eventTypeClass(type: string): string {
  switch (type) {
    case 'assurance_alert':
    case 'quest.stop':
      return 'text-destructive'
    case 'quest.state':
    case 'phase.state':
    case 'frontier.mass':
      return 'text-primary'
    case 'session.state':
      return 'text-chart-3'
    default:
      return 'text-muted-foreground'
  }
}
