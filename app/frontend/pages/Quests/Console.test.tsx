import { render, waitFor } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { ConsoleProps, SharedProps } from '@/types'

// The house page-test pattern (the Home page's mocks + AppLayout stub).
const props: SharedProps = { current_user: null, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

// A minimal EventSource double (the suite's first stream mock — the
// reconciliation family's tests need live events).
class FakeEventSource {
  static instances: FakeEventSource[] = []
  onmessage: ((e: { data: string; lastEventId: string }) => void) | null = null
  onopen: (() => void) | null = null
  onerror: (() => void) | null = null
  url: string
  constructor(url: string) {
    this.url = url
    FakeEventSource.instances.push(this)
    this.onopen?.()
  }
  emit(type: string, payload: Record<string, unknown>) {
    this.onmessage?.({
      data: JSON.stringify({ type, ...payload }),
      lastEventId: `${Date.now()}-0`,
    })
  }
  close() {}
}

import Console, { StopRuleRef } from './Console'

const menu = {
  id: 'transcript-ceiling',
  trigger: { rule_ids: ['SR-16'], note: 'PROCESS_STOP: SR-16 …' },
  options: [
    { id: 'swap-at-the-wall', label: 'swap at the wall' },
    { id: 'compact-and-continue', label: 'compact-and-continue' },
    { id: 'refuse-and-report', label: 'refuse-and-report' },
  ],
  evidence: { stop_rule: { rule_id: 'SR-16', config_key: 'engine.transcript_ceiling_hard_bytes' } },
}

const base: ConsoleProps = {
  quest: {
    id: 'q1', topic: 'the steered quest', state: 'paused',
    web_call_budget: 16, token_budget: 1000000, spend_budget_usd: '1.00',
    process_config: { keep: 1 }, model_config: { decompose: 'planner-x' },
  },
  snapshot: {
    web_calls_used: 3, web_call_budget: 16,
    tokens_used: 12000, token_budget: 1000000,
    spend_used_usd: '0.10', spend_budget_usd: '1.00',
    token_legs: {
      input_tokens: 9000, output_tokens: 2000, cache_read_tokens: 1000,
      cache_write_tokens: 0, reasoning_tokens: 0, cost_usd: '0.10',
    },
    caps: { turns: 128, phases: 200, phases_used: 43 },
    claims: 5, evidence: 6, bare_claims: 1, unreferenced: 2, dual_arm_claims: 0,
    frontier_open: 35, frontier_mass: 12.4, decompose_remaining: 3,
    phase: {
      kind: 'decompose', round_no: 2, attempt_no: 1, state: 'complete',
      started_at: '2026-12-06T01:00:00Z', session_id: 's1',
      session_started_at: '2026-12-06T01:20:00Z',
      model: 'planner-x', turns: 9, tool_calls: 17,
      context_tokens: 42000, context_window: 100000,
    },
  },
  menus: [menu],
  alert_param: null,
  ladder_passes: {
    rows: [{ id: 'l1', model: 'planner-x', rung: 'full', serving_stack: 's', passed_at: 't',
             evidence_ref: 'rung=full', passed_by: 'the rig' }],
    requested: 1, cap: 50, existed: 1,
  },
  // I68 AC15: the printed table rides as served (the page renders it, never
  // re-derives); the stop rule carries its quest-EFFECTIVE value/threshold/mode.
  routing_table: `@ Kquest::Routing — the routing rules (2 rules, 2 families, 2 exit labels)
1         pause      paused            pause-and-present       briefing-init         budget_exhausted        budget-pause@briefing-init
2         mint       settle            settle-repeat           settle                 phase_complete          repeat@settle`,
  stop_rules: [{ rule_id: 'SR-16', scope: 'quest', metric: 'transcript', default: '450000.0',
                 operator: '>=', action: 'pause-and-present',
                 config_key: 'engine.transcript_ceiling_hard_bytes',
                 value: '410000', threshold: '450000.0', mode: 'hard' }],
  reopen: { theta: 'balanced', kind: 'settle' },
  lifecycle: {
    rows: [{ id: 'e1', from_state: 'active', to_state: 'paused', actor: 'orchestrator',
             occurred_at: '', note: 'PROCESS_STOP: SR-16 …' }],
    requested: 1, cap: 50, existed: 1,
  },
  mutes: { rows: [], requested: 0, cap: 50, existed: 0 },
  session: null,
  stream_url: '/quests/q1/stream',
  view_url: '/quests/q1',
  briefing_url: '/quests/q1/briefing',
}

function renderPage(page: Partial<typeof base> = {}) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Console />)
}

describe('Quests/Console', () => {
  it('renders the header (topic, state pill, stream status) and the live transcript', () => {
    const { container } = renderPage()
    const text = container.textContent ?? ''
    expect(text).toContain('the steered quest')
    expect(text).toContain('paused')
    // U16(b): the `quest_status:` parity line is gone from the console; the
    // State rail carries the same information labelled.
    expect(text).not.toContain('quest_status:')
    // the transcript card is the main surface (the old Ops feed box is gone)
    expect(container.querySelector('[data-testid="agent-pane"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="live-view"]')).toBeNull()
  })

  // The reconciliation law (2026-11-28 #6): a quest.state transition on the
  // stream flips every state-bearing surface live — a page loaded mid-flip
  // shows the flip, never lies until refresh.
  it('flips the state pill live when a quest.state event arrives', async () => {
    FakeEventSource.instances = []
    vi.stubGlobal('EventSource', FakeEventSource)
    try {
      const { container } = renderPage({ quest: { ...base.quest, state: 'active' } }) // loaded while active
      expect(container.querySelector('[data-testid="quest-state-pill"]')?.textContent)
        .toBe('active')
      expect(FakeEventSource.instances.length).toBeGreaterThan(0)
      for (const source of FakeEventSource.instances) {
        source.emit('quest.state', { from_state: 'active', to_state: 'paused' })
      }
      await waitFor(() => {
        expect(container.querySelector('[data-testid="quest-state-pill"]')?.textContent)
          .toBe('paused')
      })
      // the header's pause door disappears with the reconciled state
      expect(container.querySelector('[data-testid="pause-door"]')).toBeNull()
    } finally {
      vi.unstubAllGlobals()
    }
  })

  // The streamed pane (2026-11-28): the agent cadence rides the pane's own
  // EventSource — agent.turn renders the boundary divider + the turn's
  // lines, agent.live renders the in-flight tail. No polling.
  it('renders agent.turn and agent.live events from the pane stream', async () => {
    FakeEventSource.instances = []
    vi.stubGlobal('EventSource', FakeEventSource)
    try {
      const { container } = renderPage()
      expect(FakeEventSource.instances.length).toBeGreaterThan(0)
      const emitAll = (type: string, payload: Record<string, unknown>) => {
        for (const s of FakeEventSource.instances) s.emit(type, payload)
      }
      // tool results ride agent.turn AFTER the blocks (the 2026-11-28
      // ordering fix): the same event carries the thinking, the calls, then
      // their results — conversation order, never the mid-turn publish
      // that landed results above the thinking that produced them.
      emitAll('agent.turn', {
        session_id: 's1',
        lines: [
          { kind: 'tool_call', tool: 'node_get', excerpt: '{"node":"E1"}' },
          { kind: 'tool_result', tool: 'node_get', excerpt: 'REFUSAL: UNKNOWN-NODE: E1 does not exist', is_error: true },
        ],
      })
      await waitFor(() => {
        expect(container.querySelector('[data-testid="agent-pane"]')?.textContent)
          .toContain('Failed node_get')
        expect(container.querySelector('[data-testid="agent-pane"]')?.textContent)
          .toContain('REFUSAL: UNKNOWN-NODE: E1 does not exist')
      })
      // the call and its result are ONE tool row: the input block before
      // the output block — conversation order (2026-12-01 trace family)
      const row = container.querySelector('[data-testid="agent-pane"]')!
      expect(row.querySelectorAll('[data-slot="code-block"]')).toHaveLength(2)
      expect(row.querySelector('[data-slot="code-block"][data-variant="destructive"]')?.textContent).toContain('REFUSAL: UNKNOWN-NODE')

      // the canonical marker: phase.state(running) draws the divider
      emitAll('phase.state', {
        phase_id: 'p1', phase_kind: 'decompose', round_no: 2, attempt_no: 3,
        phase_state: 'running',
      })
      emitAll('agent.turn', {
        session_id: 's1',
        lines: [
          { kind: 'thinking', body: 'thinking about fibers' },
          { kind: 'assistant', body: 'the streamed reply' },
          { kind: 'tool_call', tool: 'web_search', excerpt: '{"query":"fibers"}' },
        ],
      })
      await waitFor(() => {
        expect(container.querySelector('[data-testid="session-boundary"]')?.textContent)
          .toContain('decompose r2 · attempt 3')
      })
      const pane = container.querySelector('[data-testid="agent-pane"]')!
      expect(pane.textContent).toContain('the streamed reply')
      expect(pane.textContent).toContain('Ran web_search')
      expect(pane.textContent).toContain('fresh context window')

      // agent.turn NEVER draws a divider — canonical markers only
      emitAll('agent.turn', {
        session_id: 's1',
        lines: [{ kind: 'assistant', body: 'the second turn' }],
      })
      await waitFor(() => {
        expect(container.querySelectorAll('[data-testid="session-boundary"]').length)
          .toBe(1)
      })
      // a re-published phase.state(running) for the SAME launch (frontier
      // fields change while a phase runs) draws NOTHING — dedup by identity
      emitAll('phase.state', {
        phase_id: 'p1', phase_kind: 'decompose', round_no: 2, attempt_no: 3,
        phase_state: 'running', frontier_open: 12,
      })
      await waitFor(() => {
        expect(container.querySelectorAll('[data-testid="session-boundary"]').length)
          .toBe(1)
      })
      // a NEW attempt launch (same phase, fresh context) draws the divider
      emitAll('phase.state', {
        phase_id: 'p1', phase_kind: 'decompose', round_no: 3, attempt_no: 2,
        phase_state: 'running',
      })
      await waitFor(() => {
        expect(container.querySelectorAll('[data-testid="session-boundary"]').length)
          .toBe(2)
        expect(container.querySelectorAll('[data-testid="session-boundary"]')[1]?.textContent)
          .toContain('decompose r3 · attempt 2')
      })
      // agent.live frames are PER-DELTA INCREMENTS (2026-12-01: every
      // engine event passes straight through — no ~1/s coalescing): the
      // pane ACCUMULATES them into the live blocks — two text deltas land
      // in ONE block, in order, token by token
      emitAll('agent.live', { session_id: 's1', kind: 'live', delta: [{ type: 'text', text: 'mid-decode ' }] })
      emitAll('agent.live', { session_id: 's1', kind: 'live', delta: [{ type: 'text', text: 'thinking…' }] })
      await waitFor(() => {
        const tail = container.querySelector('[data-testid="live-tail"]')?.textContent ?? ''
        expect(tail).toContain('mid-decode thinking…')
        expect(tail.split('mid-decode')).toHaveLength(2) // once, not twice
      })
      // a LONG thinking block never expires off the top: 6,000 chars in
      // deltas, the first word still there at the end (the operator,
      // 2026-12-01 — the old 4,000-char tail clamp dropped it)
      const words = Array.from({ length: 600 }, (_, i) => `w${i}`)
      for (const w of words) {
        emitAll('agent.live', { session_id: 's1', kind: 'live', delta: [{ type: 'thinking', text: `${w} ` }] })
      }
      await waitFor(() => {
        const rows = container.querySelectorAll('[data-testid="live-tail"]')
        expect(rows[rows.length - 1]?.textContent ?? '').toContain('w599')
      })
      const last = container.querySelectorAll('[data-testid="live-tail"]')
      expect(last[last.length - 1]?.textContent ?? '').toContain('w0 ')
    } finally {
      vi.unstubAllGlobals()
    }
  })

  it('renders the snapshot rail: budgets, knowledge counts, phase — the derived-signal load state', () => {
    const { container } = renderPage()
    const budget = container.querySelector('[data-testid="budget-card"]')!
    expect(budget.textContent).toContain('3 / 16')
    expect(budget.textContent).toContain('12.0k / 1.0M')
    expect(budget.textContent).toContain('$0.1000 / $1.00')
    // the four token legs (U16) + the hidden caps
    expect(budget.textContent).toContain('input cached')
    expect(budget.textContent).toContain('cache %')
    expect(budget.textContent).toContain('43 / 200')
    const knowledge = container.querySelector('[data-testid="knowledge-card"]')!
    expect(knowledge.textContent).toContain('the three zeros')
    expect(knowledge.textContent).toContain('frontier open')
    expect(knowledge.textContent).toContain('35')
    // the zeros are owed at BOUNDARIES, not during a run: the fixture's phase
    // is complete, so the boundary caption renders.
    expect(knowledge.textContent).toContain('the phase is at a boundary')
    const state = container.querySelector('[data-testid="state-card"]')!
    expect(state.textContent).toContain('decompose')
    expect(state.textContent).toContain('17')
    // the turn bound is a PHASE bound — its count/cap bar lives in the State
    // card, never the quest-lifetime Budgets box (operator, 2026-12-06)
    expect(state.textContent).toContain('turns')
    expect(state.textContent).toContain('9 / 128')
    // the started stamp carries the YEAR (operator, 2026-12-06)
    expect(state.textContent).toContain('2026')
    // the context ratio is a bar (the Budgets rows' shape), not a text field
    expect(state.textContent).toContain('context window')
    expect(state.textContent).toContain('42.0k / 100.0k')
    // the deleted lines (U16(c)): no "writer model", no "operator session"
    expect(state.textContent).not.toContain('writer model')
    expect(state.textContent).not.toContain('operator session')
  })

  it('updates the phase rail from a phase.state event (turns, context, started)', async () => {
    FakeEventSource.instances = []
    vi.stubGlobal('EventSource', FakeEventSource)
    try {
      const { container } = renderPage()
      for (const source of FakeEventSource.instances) {
        source.emit('phase.state', {
          phase_kind: 'survey', round_no: 25, attempt_no: 1, phase_state: 'running',
          started_at: '2026-12-06T20:40:00Z', model: 'planner-y', turns: 7,
          tool_calls: 22, context_tokens: 88000, context_window: 229376,
          web_calls_used: 40, claims: 9, evidence: 11, bare_claims: 0,
          unreferenced: 1, dual_arm_claims: 0, decompose_remaining: 2,
          frontier_open: 12, frontier_mass: 30,
        })
      }
      await waitFor(() => {
        const state = container.querySelector('[data-testid="state-card"]')!
        expect(state.textContent).toContain('25')
        expect(state.textContent).toContain('7 / 128')
        expect(state.textContent).toContain('88.0k / 229.4k')
        expect(state.textContent).toContain('planner-y')
      })
    } finally {
      vi.unstubAllGlobals()
    }
  })

  // U16 (2026-12-06): the rail counts a call when the model MAKES it. The audit
  // row lands on completion, so a slow source_read left the number still — and
  // "completed" read as "successful". `tool.start` carries the session's
  // cumulative invocation count; the audit count stays the floor.
  it('counts tool calls at dispatch: tool.start raises the rail, another session is ignored', async () => {
    FakeEventSource.instances = []
    vi.stubGlobal('EventSource', FakeEventSource)
    try {
      const { container } = renderPage()
      const dd = (label: string) => {
        const dt = Array.from(container.querySelectorAll('dt')).find((n) => n.textContent === label)
        return dt?.nextElementSibling?.textContent ?? ''
      }
      const emit = (payload: Record<string, unknown>) => {
        for (const s of FakeEventSource.instances) s.emit('tool.start', payload)
      }

      expect(dd('tool calls')).toBe('17') // the audit-derived load state
      emit({ session_id: 's1', tool: 'source_read', calls: 8423 })
      await waitFor(() => expect(dd('tool calls')).toBe('8423'))

      // a start from ANOTHER session (an operator session, an earlier one)
      emit({ session_id: 'other', tool: 'source_grep', calls: 9977 })
      await waitFor(() => expect(dd('tool calls')).toBe('8423'))

      // the audit-derived count is the FLOOR: a lower/older start never regresses it
      emit({ session_id: 's1', tool: 'status', calls: 5 })
      await waitFor(() => expect(dd('tool calls')).toBe('17'))
    } finally {
      vi.unstubAllGlobals()
    }
  })

  it('does not present mid-run zeros as a fault: a running phase says they fluctuate', () => {
    const { container } = renderPage({
      snapshot: { ...base.snapshot, phase: { ...base.snapshot.phase!, state: 'running' } },
    })
    const knowledge = container.querySelector('[data-testid="knowledge-card"]')!
    expect(knowledge.textContent).toContain('zero is owed at each boundary')
    expect(knowledge.textContent).not.toContain('the phase is at a boundary')
  })

  it('renders the signal banner empty state (no fabricated pathologies)', () => {
    const { container } = renderPage()
    const banners = container.querySelector('[data-testid="signal-banners"]')!
    expect(banners.textContent).toContain('no signals')
  })

  it('renders the presented menus with their evidence and option labels — never a picker default', () => {
    const { container } = renderPage()
    expect(container.querySelector('[data-testid="menu-transcript-ceiling"]')).not.toBeNull()
    const text = container.textContent ?? ''
    expect(text).toContain('swap at the wall')
    expect(text).toContain('engine.transcript_ceiling_hard_bytes')
    // the evidence echoes the crossed config row, not a hardcoded literal
    expect(text).toContain('SR-16')
    // the mute select renders a blank lead option and no default value anywhere
    const select = container.querySelector('select[name="predicate"]') as HTMLSelectElement
    expect(select.options[0].value).toBe('')
    expect(select.value).toBe('')
    Array.from(container.querySelectorAll('input, select, textarea')).forEach((el) => {
      const v = (el as HTMLInputElement).defaultValue
      expect(v === undefined || v === '').toBe(true)
    })
  })

  // Superseded 2026-11-28: while active, the doors do not render AT ALL
  // (disabled controls taught nothing) — the header's pause door is the
  // whole active-state set. AMENDED 2026-11-30: the I06 RepairSession open
  // door (the wiring fix) is a second actionable door while active — the
  // composed ledgered pause+open; the resume/stop/restart/mute set stays
  // absent while the quest runs.
  it('renders only the pause and repair-session doors while active', () => {
    const { container } = renderPage({ quest: { ...base.quest, state: 'active' }, menus: [] })
    const forms = Array.from(container.querySelectorAll('form')).map((f) => f.getAttribute('action'))
    expect(forms).toContain('/quests/q1/pause')
    expect(forms).toContain('/quests/q1/console/repair-session')
    expect(forms.filter((a) => a !== '/quests/q1/pause' && a !== '/quests/q1/console/repair-session'))
      .toEqual([])
  })

  // The 2026-11-28 visibility law: only CURRENTLY actionable doors render —
  // paused shows resume + stop (never restart); stopped shows restart; the
  // session-end door only while a session is open; active shows none (the
  // header's pause is the whole set).
  it('renders only the actionable doors when paused (resume + stop present, restart absent)', () => {
    const { container } = renderPage()
    expect(container.querySelector('[data-testid="resume-form"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="stop-form"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="restart-form"]')).toBeNull()
    expect(container.querySelector('[data-testid="session-end-form"]')).toBeNull()
    expect(container.querySelector('[data-testid="mute-form"]')).not.toBeNull()
  })

  it('renders only the restart door when stopped', () => {
    const { container } = renderPage({ quest: { ...base.quest, state: 'stopped' } })
    expect(container.querySelector('[data-testid="restart-form"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="resume-form"]')).toBeNull()
    expect(container.querySelector('[data-testid="stop-form"]')).toBeNull()
  })

  it('renders no disposition doors while active (pause + the composed repair-open only)', () => {
    const { container } = renderPage({ quest: { ...base.quest, state: 'active' } })
    expect(container.querySelector('[data-testid="resume-form"]')).toBeNull()
    expect(container.querySelector('[data-testid="stop-form"]')).toBeNull()
    expect(container.querySelector('[data-testid="restart-form"]')).toBeNull()
    expect(container.querySelector('[data-testid="session-end-form"]')).toBeNull()
    expect(container.querySelector('[data-testid="mute-form"]')).toBeNull()
    // the repair-open door is actionable while active (the composed pause+open)
    const openForm = container.querySelector('[data-testid="repair-open-form"]')!
    expect(openForm).not.toBeNull()
    expect(openForm.getAttribute('action')).toBe('/quests/q1/console/repair-session')
    expect(openForm.textContent).toContain('PAUSES the quest')
  })

  // The 2026-11-30 wiring fix (the I06 orphaned door): the RepairSession
  // open route existed server-side with ZERO frontend callers — the menu
  // card could only present the option as text. The door renders in the
  // doors tab whenever no session is open; paused/stopped open directly.
  it('renders the open-RepairSession door when paused (no session open)', () => {
    const { container } = renderPage()
    const openForm = container.querySelector('[data-testid="repair-open-form"]')!
    expect(openForm).not.toBeNull()
    expect(openForm.getAttribute('action')).toBe('/quests/q1/console/repair-session')
    expect(openForm.textContent).toContain('opens directly')
  })

  it('renders the open-RepairSession door when stopped', () => {
    const { container } = renderPage({ quest: { ...base.quest, state: 'stopped' } })
    expect(container.querySelector('[data-testid="repair-open-form"]')).not.toBeNull()
  })

  it('renders no open-RepairSession door while a session is open (the panel owns the surface)', () => {
    const { container } = renderPage({
      session: { id: 'sess-uuid-9abc', model: 'operator', started_at: '', phase_id: 'p1' },
    })
    expect(container.querySelector('[data-testid="repair-open-form"]')).toBeNull()
  })

  it('renders the ladder evidence beside the routing map with showing-of on truncated listings', () => {
    const { container } = renderPage({
      lifecycle: { rows: [], requested: 80, cap: 50, existed: 80 },
      ladder_passes: { ...base.ladder_passes, rows: [], requested: 60, cap: 50 },
    })
    const text = container.textContent ?? ''
    expect(text).toContain('showing 0 of 80')
    expect(text).toContain('showing 0 of 60')
  })

  // The stop-rules wall is retired (2026-11-28): definitions surface
  // CONTEXTUALLY in the signal banner when a rule fires, never as a list.
  it('retires the stop-rules list and shows a firing rule contextually in its banner', () => {
    const { container } = renderPage({
      mutes: {
        rows: [{ key: 'alerts.mute.q1.tw_churn', text_value: 'slow local model',
                 provenance: 'operator u1 2026-11-25T00:00:00Z — slow local model' }],
        requested: 1, cap: 50, existed: 1,
      },
    })
    expect(container.querySelector('[data-testid="stop-rules-echo"]')).toBeNull()
    const text = container.textContent ?? ''
    expect(text).toContain('alerts.mute.q1.tw_churn')
    expect(text).toContain('operator u1 2026-11-25T00:00:00Z')
    expect(text).toContain('PROCESS_STOP: SR-16') // the history note still carries it
  })

  it('renders a firing stop rule definition inside its signal banner', () => {
    // No stream mock exists in this suite (jsdom: no EventSource), so the
    // banner's contextual rule line is unit-tested directly.
    const { container } = render(
      <StopRuleRef
        detail="PROCESS_STOP: SR-16 at phase 3 (descent) — retry cap — route: pause-and-present"
        stopRules={base.stop_rules}
      />
    )
    const ref = container.querySelector('[data-testid="stop-rule-ref"]')!
    expect(ref.textContent).toContain('SR-16')
    expect(ref.textContent).toContain('pause-and-present')
    // a detail naming no rule renders nothing
    const { container: bare } = render(
      <StopRuleRef detail="provider empty generation" stopRules={base.stop_rules} />
    )
    expect(bare.querySelector('[data-testid="stop-rule-ref"]')).toBeNull()
  })

  it('renders the steering history with timestamps, actor lines, and separated events', () => {
    const { container } = renderPage()
    const history = container.querySelector('[data-testid="steering-history"]')!
    const text = history.textContent ?? ''
    expect(text).toContain('newest first')
    expect(history.querySelector('li')).not.toBeNull()
    expect(text).toContain('—')
  })

  it('renders the adjudication menu with the docket link and the not-muteable posture', () => {
    const { container } = renderPage({
      menus: [{
        id: 'adjudication',
        trigger: { alert: 'tw_hub_divergence' },
        options: [{ id: 'open-the-docket', label: 'open the courtroom docket' }],
        evidence: { alert: 'tw_hub_divergence', browser_url: '/quests/q1/graph', muteable: false },
      }],
    })
    const hrefs = Array.from(container.querySelectorAll('a')).map((a) => a.getAttribute('href'))
    expect(hrefs).toContain('/quests/q1/graph')
  })

  // ── the I06 RepairSession panel (Lane B, additive) ──────────────────────

  const repairPreview = {
    zeros: { bare_claims: 0, unreferenced: 0, dual_arm_claims: 2 },
    zeros_ok: false,
    crossed_rules: [],
    firing_rule: null,
    transition: null,
    verdict: 'red' as const,
    failing: { check: 'three_zeros' as const, values: 'bare=0 unreferenced=0 dual_arm=2' },
  }

  it('points the repair-session menu card at the doors tab (the menu presents, the door acts)', () => {
    const { container } = renderPage({ menus: [{
      id: 'repair-session',
      trigger: { state: 'paused', door: 'open the RepairSession' },
      options: [{ id: 'open-repair-session', label: 'open a RepairSession — the operator\u2019s directed-repair path' }],
      evidence: { state: 'paused' },
    }] })
    const menuCard = container.querySelector('[data-testid="menu-repair-session"]')!
    expect(menuCard).not.toBeNull()
    expect(menuCard.textContent).toContain('open it through the Steering doors tab')
  })

  it('renders the RepairSession panel under the console when a session is open', () => {
    const { container } = renderPage({
      session: { id: 'sess-uuid-9abc', model: 'operator', started_at: '', phase_id: 'p1' },
      session_transcript: {
        lines: [{ kind: 'operator', body: 'clear the terminal on K15' }],
        omitted: 0,
      },
      repair_preview: repairPreview,
    })
    const panel = container.querySelector('[data-testid="repair-session"]')!
    expect(panel).not.toBeNull()
    expect(panel.textContent).toContain('RepairSession')
    expect(panel.textContent).toContain('clear the terminal on K15')
    // the audit result rides inline from the server-truth prop
    expect(panel.querySelector('[data-testid="repair-audit"]')!.textContent)
      .toContain('dual_arm=2')
    // the panel's doors point at the RepairSession routes (the flip is a
    // native form POST; the send box is the Inertia pattern — a textarea +
    // submit, not a form action)
    expect(panel.querySelector('[data-testid="repair-end-resume"]')!.getAttribute('action'))
      .toBe('/quests/q1/console/repair-session/end-and-resume')
    expect(panel.querySelector('[data-testid="repair-send"] textarea')).not.toBeNull()
  })

  it('renders no RepairSession panel without an open session', () => {
    const { container } = renderPage()
    expect(container.querySelector('[data-testid="repair-session"]')).toBeNull()
  })
})
