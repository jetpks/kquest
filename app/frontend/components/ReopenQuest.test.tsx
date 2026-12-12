import { act, fireEvent, render } from '@testing-library/react'
import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest'
import type { ReactNode } from 'react'
import type { ConsoleProps, SharedProps } from '@/types'

// The re-open control's tests (quest restructure stage 2, I19 — the console
// half of the I18 re-open door, I02 DR-18; re-pointed at θ by I47
// `theta-replaces-mode`): the FOUR STATES each rendered, never implied —
// empty (the θ names no band: θ named, no button), idle (the vendored Button,
// the θ and the kind the band mints), loading (disabled, says so), error (the
// door's refusal verbatim in the vendored Alert; an unreadable 422 falls back
// to the line naming the door and the next step), success (the callbacks
// settle — the success state IS the re-rendered page, proven by the
// mounted-console sibling at the bottom: the quest active + the minted settle
// phase render together). The wired path is pinned:
// router.post('/quests/q1/reopen', FormData{kind, _csrf_token}, callbacks) —
// never a native <form>.
const { posted } = vi.hoisted(() => ({ posted: [] as unknown[][] }))
const { usePageProps } = vi.hoisted(() => ({ usePageProps: { props: {} as Record<string, unknown> } }))

vi.mock('@inertiajs/react', () => ({
  router: { post: (...args: unknown[]) => posted.push(args) },
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: usePageProps.props }) as unknown as { props: SharedProps },
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import ReopenQuest from './ReopenQuest'
import Console from '@/pages/Quests/Console'

function renderControl(page: Partial<Parameters<typeof ReopenQuest>[0]> = {}) {
  return render(
    <ReopenQuest questId="q1" theta="balanced" reopenKind="settle" {...page} />,
  )
}

function clickSubmit(container: HTMLElement) {
  const button = container.querySelector('[data-testid="reopen-submit"]')!
  fireEvent.click(button)
  expect(posted.length).toBe(1)
  const callbacks = posted[0][2] as {
    onStart?: () => void
    onSuccess?: () => void
    onError?: (errors: unknown) => void
  }
  return callbacks
}

describe('ReopenQuest', () => {
  beforeEach(() => {
    posted.length = 0
  })
  afterEach(() => {
    vi.restoreAllMocks()
  })

  it('renders the empty state when the θ names no band (θ said, no button)', () => {
    const { container } = renderControl({ theta: 'library', reopenKind: null })
    const card = container.querySelector('[data-testid="reopen-quest"]')!
    expect(card.getAttribute('data-state')).toBe('empty')
    expect(card.querySelector('[data-testid="reopen-empty"]')?.textContent).toContain('library')
    expect(container.querySelector('[data-testid="reopen-submit"]')).toBeNull()
  })

  it('renders the idle state with the vendored Button naming the θ and the minted kind', () => {
    const { container } = renderControl()
    expect(container.querySelector('[data-testid="reopen-quest"]')?.getAttribute('data-state')).toBe('idle')
    const button = container.querySelector('[data-testid="reopen-submit"]')!
    expect(button.textContent).toBe('Re-open onto settle')
    expect(container.textContent).toContain('the quest re-opens at θ balanced')
    expect(button.hasAttribute('disabled')).toBe(false)
  })

  it('posts the ledgered door with the kind and the csrf token as FormData', () => {
    const { container } = renderControl()
    const callbacks = clickSubmit(container)
    expect(posted[0][0]).toBe('/quests/q1/reopen')
    const data = posted[0][1] as FormData
    expect(data).toBeInstanceOf(FormData)
    expect(data.get('kind')).toBe('settle')
    expect(data.has('_csrf_token')).toBe(true)
    expect(typeof callbacks.onStart).toBe('function')
    expect(typeof callbacks.onSuccess).toBe('function')
    expect(typeof callbacks.onError).toBe('function')
  })

  it('renders the loading state while the POST is in flight (disabled, says so)', () => {
    const { container } = renderControl()
    const callbacks = clickSubmit(container)
    const card = container.querySelector('[data-testid="reopen-quest"]')!
    expect(card.getAttribute('data-state')).toBe('loading')
    const button = container.querySelector('[data-testid="reopen-submit"]')!
    expect(button.hasAttribute('disabled')).toBe(true)
    expect(button.textContent).toBe('Re-opening…')
    act(() => callbacks.onStart?.())
    expect(container.querySelector('[data-testid="reopen-quest"]')?.getAttribute('data-state')).toBe('loading')
  })

  it('renders the door refusal verbatim in the vendored Alert on error', () => {
    const { container } = renderControl()
    const callbacks = clickSubmit(container)
    act(() =>
      callbacks.onError?.({ errors: ['quest is not complete (state "paused") — end the session first'] }),
    )
    const card = container.querySelector('[data-testid="reopen-quest"]')!
    expect(card.getAttribute('data-state')).toBe('error')
    const alert = container.querySelector('[data-testid="reopen-error"]')!
    expect(alert.textContent).toContain('the re-open door refused')
    expect(alert.textContent).toContain('quest is not complete (state "paused") — end the session first')
    expect(container.querySelector('[data-testid="reopen-submit"]')!.hasAttribute('disabled')).toBe(false)
  })

  it('falls back to the door-naming line when the 422 carries nothing readable', () => {
    const { container } = renderControl()
    const callbacks = clickSubmit(container)
    act(() => callbacks.onError?.({}))
    const alert = container.querySelector('[data-testid="reopen-error"]')!
    expect(alert.textContent).toContain('the re-open door refused the request without a reason')
    expect(alert.textContent).toContain('try again')
  })

  it('settles the posting state on success (the page re-render is the success state)', () => {
    const { container } = renderControl()
    const callbacks = clickSubmit(container)
    expect(container.querySelector('[data-testid="reopen-quest"]')?.getAttribute('data-state')).toBe('loading')
    act(() => callbacks.onSuccess?.())
    expect(container.querySelector('[data-testid="reopen-quest"]')?.getAttribute('data-state')).toBe('idle')
  })
})

// The mounted-console sibling (AC8's success state): the door's redirect
// re-renders the console from the server — a COMPLETE quest's console
// renders the control; the re-rendered ACTIVE console (quest.state active)
// renders the minted settle phase row. No local copy of server truth.
const consoleBase: ConsoleProps = {
  quest: {
    id: 'q1', topic: 'the reopened quest', state: 'complete',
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
      kind: 'settle', round_no: 1, attempt_no: 1, state: 'pending',
      started_at: null, session_id: null, session_started_at: null, model: null, turns: 0,
      tool_calls: 0, context_tokens: null, context_window: null,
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
  lifecycle: { rows: [], requested: 0, cap: 50, existed: 0 },
  mutes: { rows: [], requested: 0, cap: 50, existed: 0 },
  session: null,
  stream_url: '/quests/q1/stream',
  view_url: '/quests/q1',
  briefing_url: '/quests/q1/briefing',
  reopen: { theta: 'balanced', kind: 'settle' },
}

function renderConsole(page: Partial<ConsoleProps>) {
  usePageProps.props = { ...consoleBase, ...page } as unknown as SharedProps
  return render(<Console />)
}

describe('ReopenQuest mounted on the console', () => {
  beforeEach(() => {
    posted.length = 0
  })
  afterEach(() => {
    vi.restoreAllMocks()
  })

  it('mounts only on a complete quest: the control renders there', () => {
    const { container } = renderConsole({})
    expect(container.querySelector('[data-testid="reopen-quest"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="reopen-submit"]')?.textContent).toBe('Re-open onto settle')
  })

  it('the re-rendered active console shows the minted settle phase and no control', () => {
    const { container } = renderConsole({
      quest: { ...consoleBase.quest, state: 'active' },
    })
    const text = container.textContent ?? ''
    expect(text).toContain('active')
    // U16(c): the phase is rendered as labelled fields, never the old
    // `settle r1/1 · pending` sentence.
    const state = container.querySelector('[data-testid="state-card"]')!
    expect(state.textContent).toContain('settle')
    expect(state.textContent).toContain('pending')
    expect(container.querySelector('[data-testid="reopen-quest"]')).toBeNull()
  })
})
