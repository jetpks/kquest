import { act, fireEvent, render, waitFor, type RenderResult } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { ConsoleProps, SharedProps } from '@/types'

// The agent card's behavior tests through its REAL stream path (I16): the
// house page-test mocks (@inertiajs/react, AppLayout, a FakeEventSource
// stubbed onto globalThis.EventSource) + fetch doubles for the agent-log
// read. The scroll law is exercised through the same jsdom geometry rig as
// TranscriptChat.test.tsx (the primitive's edge math is rect-based while
// its scroll target is scrollHeight − clientHeight — BOTH mocked
// consistently; the rig's scrollTo IS the jsdom polyfill, defined on the
// rigged viewport element only).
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

import Console from './Console'

// A minimal EventSource double (the Console.test pattern): it records the
// subscribed URL and lets a test push frames through emit().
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
  menus: [],
  alert_param: null,
  ladder_passes: { rows: [], requested: 0, cap: 50, existed: 0 },
  // I68 AC15: the printed table rides as served (the page renders it, never re-derives).
  routing_table: `@ Kquest::Routing — the routing rules (2 rules, 2 families, 2 exit labels)
1         pause      paused            pause-and-present       briefing-init         budget_exhausted        budget-pause@briefing-init
2         mint       settle            settle-repeat           settle                 phase_complete          repeat@settle`,
  stop_rules: [],
  reopen: { theta: 'balanced', kind: 'settle' },
  lifecycle: { rows: [], requested: 0, cap: 50, existed: 0 },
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

// The initial agent-log read: four lines (thinking → assistant → tool_call)
// with the frozen server vocabularies' global seqs.
const seedLines = [
  { kind: 'thinking', body: 'scoping the sweep', seq: 1 },
  { kind: 'assistant', body: 'The sweep is clean.', seq: 2 },
  { kind: 'tool_call', tool: 'web_search', excerpt: '{"query":"decay"}', seq: 3 },
  { kind: 'tool_result', tool: 'web_search', excerpt: '3 results', is_error: false, seq: 4 },
]

function stubFetchOnce(payload: unknown) {
  vi.stubGlobal(
    'fetch',
    vi.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve(payload) }))
  )
}

const emitAll = (type: string, payload: Record<string, unknown>) => {
  for (const s of FakeEventSource.instances) s.emit(type, payload)
}

// ── the geometry rig (mirrors TranscriptChat.test.tsx) ────────────────────

const ROW_H = 100
const CLIENT_H = 300
const rig = { scrollTop: 0 }

const maxScroll = (container: HTMLElement) =>
  container.querySelectorAll('[data-slot="message-scroller-item"]').length * ROW_H - CLIENT_H

function rigItems(container: HTMLElement) {
  container.querySelectorAll<HTMLElement>('[data-slot="message-scroller-item"]').forEach((el, i) => {
    el.getBoundingClientRect = () =>
      ({
        top: i * ROW_H - rig.scrollTop,
        bottom: (i + 1) * ROW_H - rig.scrollTop,
        left: 0,
        right: ROW_H,
        width: ROW_H,
        height: ROW_H,
        x: 0,
        y: i * ROW_H - rig.scrollTop,
        toJSON: () => ({}),
      }) as DOMRect
  })
}

function installRig(container: HTMLElement) {
  const viewport = container.querySelector<HTMLElement>('[data-testid="agent-transcript-viewport"]')
  if (!viewport) throw new Error('geometry rig: no agent viewport rendered')
  rig.scrollTop = 0
  Object.defineProperty(viewport, 'clientHeight', { configurable: true, get: () => CLIENT_H })
  Object.defineProperty(viewport, 'scrollHeight', {
    configurable: true,
    get: () =>
      container.querySelectorAll('[data-slot="message-scroller-item"]').length * ROW_H,
  })
  Object.defineProperty(viewport, 'scrollTop', {
    configurable: true,
    get: () => rig.scrollTop,
    set: (v: number) => {
      rig.scrollTop = v
    },
  })
  ;(viewport as unknown as { scrollTo: (o: { top: number }) => void }).scrollTo = ({ top }) => {
    rig.scrollTop = top
  }
  viewport.getBoundingClientRect = () =>
    ({
      top: 0,
      bottom: CLIENT_H,
      left: 0,
      right: ROW_H,
      width: ROW_H,
      height: CLIENT_H,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    }) as DOMRect
  rigItems(container)
}

// One streamed turn (the agent.turn append path), then wait for the stick.
async function stickThroughTurn(view: RenderResult, lines: unknown[]) {
  const viewport = view.container.querySelector('[data-testid="agent-transcript-viewport"]')!
  await act(async () => {
    emitAll('agent.turn', { session_id: 's1', lines })
  })
  rigItems(view.container)
  await waitFor(() => expect(viewport.scrollTop).toBe(maxScroll(view.container)))
  return viewport
}

describe('Quests/Console agent card', () => {
  afterEach(() => {
    FakeEventSource.instances = []
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
  })

  it('resolves a streamed turn — thinking, tool_call, tool_result all visible with nothing collapsed', async () => {
    // agent.live accumulates the in-flight tail; agent.turn supersedes it
    // with the persisted blocks + results in conversation order — and the
    // resolved turn keeps everything expanded (ruling a, by test).
    stubFetchOnce({ lines: [], live: null, total: 0, has_more: false })
    vi.stubGlobal('EventSource', FakeEventSource)
    const view = renderPage()
    // the initial read settles first (its `live: null` must not clobber the
    // streamed tail — the stream and the read are concurrent in a real
    // session too, and the reconciliation replaces the WINDOW, not the tail)
    await waitFor(() => {
      expect(view.container.querySelector('[data-testid="agent-transcript-empty"]')).not.toBeNull()
    })
    // the live frame is the in-flight turn's BLOCKS snapshot: a thinking
    // block streams AS THINKING — an open "Thinking" row (status running)
    await act(async () => {
      emitAll('agent.live', { session_id: 's1', kind: 'live', delta: [{ type: 'thinking', text: 'weighing the sweep' }] })
    })
    await waitFor(() => {
      expect(view.container.textContent).toContain('Thinking')
    })
    expect(view.container.querySelector('[data-testid="live-tail"]')?.textContent).toContain('weighing the sweep')
    // the next snapshot: the thinking block and a call that has started —
    // a running tool row with its arguments; the edge (the last block)
    // moves to the call
    // the call arrives as its START op, then its argument deltas
    // (`append: true`) — ONE call block, arguments growing in place
    await act(async () => {
      emitAll('agent.live', { session_id: 's1', kind: 'live', delta: [{ type: 'tool_call', tool: 'probe', arguments: '' }] })
      emitAll('agent.live', { session_id: 's1', kind: 'live', delta: [{ type: 'tool_call', tool: '', arguments: '{"node":', append: true }] })
      emitAll('agent.live', { session_id: 's1', kind: 'live', delta: [{ type: 'tool_call', tool: '', arguments: '"E1"}', append: true }] })
    })
    await waitFor(() => {
      expect(view.container.textContent).toContain('Running probe')
    })
    expect(view.container.querySelectorAll('[data-testid="live-tool-input"]')).toHaveLength(1)
    expect(view.container.querySelector('[data-testid="live-tool-input"]')?.textContent).toContain('{"node":"E1"}')
    await act(async () => {
      emitAll('agent.turn', {
        session_id: 's1',
        lines: [
          { kind: 'thinking', body: 'weighing the sweep', seq: 5 },
          { kind: 'tool_call', tool: 'probe', excerpt: '{"node":"E1"}', seq: 6 },
          { kind: 'tool_result', tool: 'probe', excerpt: 'ok', is_error: false, seq: 7 },
        ],
      })
    })
    await waitFor(() => {
      const text = view.container.textContent ?? ''
      // the persisted turn: a "Thought" row (open), and the call WITH its
      // result in one open tool row — "Ran probe(…)", input + output blocks
      expect(text).toContain('Thought')
      expect(text).toContain('Ran probe')
      expect(text).toContain('ok')
    })
    // the in-flight rows were superseded; nothing collapsed anywhere — every
    // trace row is open, its content in the DOM (ruling a)
    expect(view.container.querySelector('[data-testid="live-tail"]')).toBeNull()
    expect(view.container.textContent).not.toContain('Thinking')
    expect(view.container.textContent).not.toContain('Running probe')
    const triggers = view.container.querySelectorAll('[data-slot="trace-collapsible-trigger"]')
    expect(triggers.length).toBeGreaterThanOrEqual(2)
    triggers.forEach((t) => expect(t.getAttribute('aria-expanded')).toBe('true'))
    expect(view.container.textContent).not.toContain('[expand]')
  })

  it('renders the initial loading state while the first read is in flight', async () => {
    // a never-resolving fetch — the read is in flight; the empty line NEVER
    // renders before the first read settles
    vi.stubGlobal('fetch', vi.fn(() => new Promise(() => undefined)))
    const view = renderPage()
    expect(view.container.querySelector('[data-testid="agent-transcript-loading"]')?.textContent).toContain(
      'reading the agent log'
    )
    expect(view.container.querySelector('[data-testid="agent-transcript-empty"]')).toBeNull()
    expect(view.container.querySelector('[data-testid="agent-transcript-error"]')).toBeNull()
  })

  it('renders the lawful error line when the read fails — names the agent log and the next step, never the raw message', async () => {
    vi.stubGlobal('fetch', vi.fn(() => Promise.reject(new Error('fetch returned 500'))))
    const view = renderPage()
    const line = await waitFor(() => {
      const el = view.container.querySelector('[data-testid="agent-transcript-error"]')
      expect(el).not.toBeNull()
      return el!
    })
    expect(line.textContent).toContain('the agent log could not be read')
    expect(line.textContent).toContain('reload the page')
    // never raw: the failure's own message never renders
    expect(view.container.textContent).not.toContain('fetch returned 500')
    expect(view.container.textContent).not.toContain('Error')
  })

  it('renders the empty line when the read settles empty', async () => {
    stubFetchOnce({ lines: [], live: null, total: 0, has_more: false })
    const view = renderPage()
    await waitFor(() => {
      expect(view.container.querySelector('[data-testid="agent-transcript-empty"]')?.textContent).toContain(
        'no turns yet — the orchestrator has not run a session.'
      )
    })
    expect(view.container.querySelector('[data-testid="agent-transcript-error"]')).toBeNull()
    expect(view.container.querySelector('[data-testid="agent-transcript-loading"]')).toBeNull()
  })

  it('sticks, floats, and re-anchors on its live edge through agent.turn appends', async () => {
    stubFetchOnce({ lines: seedLines, live: null, total: 4, has_more: false })
    vi.stubGlobal('EventSource', FakeEventSource)
    const view = renderPage()
    // the seed read lands; the viewport appears; rig it and engage the
    // live-edge stick through the append path
    await waitFor(() => {
      expect(view.container.querySelector('[data-testid="agent-transcript-viewport"]')).not.toBeNull()
    })
    installRig(view.container)
    // (a call and its result are ONE tool row — the seed's 4 lines are 3
    // items; this turn appends a paired row and a reply → 5 items)
    const viewport = await stickThroughTurn(view, [
      { kind: 'tool_call', tool: 'probe', excerpt: '{"node":"E1"}', seq: 5 },
      { kind: 'tool_result', tool: 'probe', excerpt: 'ok', is_error: false, seq: 6 },
      { kind: 'assistant', body: 'a reply', seq: 7 },
    ])
    expect(view.container.querySelectorAll('[data-slot="message-scroller-item"]')).toHaveLength(5)
    // the operator scrolls up — ANY amount, no window to wait out — and
    // the card floats off its live edge
    act(() => {
      viewport.scrollTop = 80
      fireEvent.scroll(viewport)
    })
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).toContain('end'))
    const button = view.container.querySelector('[data-slot="message-scroller-button"]')!
    await waitFor(() => expect(button.getAttribute('data-active')).toBe('true'), { timeout: 2000 })
    // an agent.turn append NEVER yanks a floated view
    await act(async () => {
      emitAll('agent.turn', {
        session_id: 's1',
        lines: [{ kind: 'assistant', body: 'a later reply', seq: 8 }],
      })
    })
    rigItems(view.container)
    await act(async () => {
      await new Promise((r) => setTimeout(r, 30))
    })
    expect(viewport.scrollTop).toBe(80)
    // catch-up re-anchors: back to the live edge, the button goes inert
    act(() => {
      viewport.scrollTop = maxScroll(view.container)
      fireEvent.scroll(viewport)
    })
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).not.toContain('end'))
    expect(view.container.querySelector('[data-slot="message-scroller-button"]')!.getAttribute('data-active')).toBe(
      'false'
    )
    // the next streamed turn sticks again
    await stickThroughTurn(view, [{ kind: 'assistant', body: 'the newest reply', seq: 9 }])
  })
})
