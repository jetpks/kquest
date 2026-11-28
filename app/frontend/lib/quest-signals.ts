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
export type LiveConsoleState = {
  // The reconciled quest state (the 2026-11-28 #6 fix): quest.state
  // transitions arrive on the stream — a page loaded mid-flip renders the
  // flip instead of lying with its load-time snapshot until refresh.
  questState: string | null
  signals: Signal[]
  phase: ConsoleSnapshot['phase'] & { state?: string } | null
  knowledge: {
    frontierOpen: number
    frontierMass: number
    bareClaims: number
    unreferenced: number
    decomposeRemaining: number
    claims: number
    evidence: number
  }
  budgets: {
    webCallsUsed: number
    tokensUsed: number
    usdUsed: number
    lastModel: string | null
  }
}

export function deriveConsoleState(
  stream: QuestStream,
  snapshot: ConsoleSnapshot,
  questActive: boolean
): LiveConsoleState {
  const { events, now, connection } = stream

  // --- the live overlay: newest-first events, latest wins ------------------
  const last = (type: string): ConsoleEvent | undefined =>
    events.find((e) => e.type === type)

  // The reconciled quest state (the 2026-11-28 #6 fix): quest.state
  // transitions arrive on the stream — a page loaded mid-flip renders the
  // flip instead of lying with its load-time snapshot until refresh.
  const questEvent = last('quest.state')
  const questState = questEvent ? str(questEvent.payload.to_state) : null

  const phaseEvent = last('phase.state')
  const phaseState =
    phaseEvent && str(phaseEvent.payload.phase_state)
      ? (str(phaseEvent.payload.phase_state) as string)
      : null
  const phase = snapshot.phase
    ? { ...snapshot.phase, ...(phaseState ? { state: phaseState } : {}) }
    : phaseEvent
      ? {
          kind: str(phaseEvent.payload.phase_kind) ?? '—',
          round_no: num(phaseEvent.payload.attempt_no),
          attempt_no: num(phaseEvent.payload.attempt_no),
          state: str(phaseEvent.payload.phase_state) ?? '—',
        }
      : null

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
    decomposeRemaining: latest(
      phaseEvent,
      'decompose_remaining',
      snapshot.decompose_remaining
    ),
    claims: snapshot.claims,
    evidence: snapshot.evidence,
  }

  // --- budget deltas: every spend.tick since load adds to the snapshot ----
  const spends = events.filter((e) => e.type === 'spend.tick')
  const tokensDelta = spends.reduce(
    (sum, e) =>
      sum +
      num(e.payload.input_tokens) +
      num(e.payload.output_tokens) +
      num(e.payload.cache_read_tokens) +
      num(e.payload.cache_write_tokens),
    0
  )
  const usdDelta = spends.reduce((sum, e) => sum + num(e.payload.cost_usd), 0)
  const budgets = {
    webCallsUsed: snapshot.web_calls_used,
    tokensUsed: snapshot.tokens_used + tokensDelta,
    usdUsed: num(snapshot.spend_used_usd) + usdDelta,
    lastModel: spends.length > 0 ? str(spends[0].payload.model) : null,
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

export function fmtDuration(ms: number): string {
  const s = Math.floor(ms / 1_000)
  if (s < 60) return `${s}s`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m${s % 60 ? `${s % 60}s` : ''}`
  return `${Math.floor(m / 60)}h${m % 60 ? `${m % 60}m` : ''}`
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
