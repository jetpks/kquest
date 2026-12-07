import { act, fireEvent, render } from '@testing-library/react'
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { BriefingProps, BriefingTerminus, Outline, OutlineSection, SharedProps } from '@/types'

// THE PAGE'S LIVENESS (I54 `pen-liveness`; AC4). The operator, working the
// briefing live: "every button refreshes the entire page which makes filling
// out the form a nightmare." This file mounts the REAL page and proves the
// sentence false: type into the composer and into a chapter's title, fire a pen
// door, let the stream reload the props — and read the same two texts back.
//
// The library's own half (a preserved visit keeps the React key and therefore
// does not remount) is CITED from the installed packages, not re-proved here:
// `post` sets `preserveState: true` (core/dist/index.js:3302–3304), `doReload`
// sets `preserveScroll` + `preserveState` (…:3317–3333), and the adapter keys
// the page component on `preserveState ? current.key : Date.now()`
// (react/dist/index.js:126–128). What is proved here is this lane's half: the
// options we pass, the handler we write, and a DOM that survives a props merge.
const props: SharedProps = { current_user: null, flash: {} }
const pageProps: Record<string, unknown> = {}
const { reload, posted } = vi.hoisted(() => ({ reload: vi.fn(), posted: [] as unknown[][] }))

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
  router: { reload, post: (...args: unknown[]) => posted.push(args) },
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import Briefing from './Briefing'

// Radix's select touches browser APIs jsdom lacks (the repo's own stubs, as in
// `QuestThetaSelect.test.tsx:37`–`:45`).
beforeAll(() => {
  Element.prototype.hasPointerCapture ||= (() => false) as Element['hasPointerCapture']
  Element.prototype.releasePointerCapture ||= (() => {}) as Element['releasePointerCapture']
  Element.prototype.scrollIntoView ||= (() => {}) as Element['scrollIntoView']
})

// jsdom has no EventSource — the landed page test's mock: it records the
// subscribed URL and lets a test push frames through onmessage.
class MockEventSource {
  static instances: MockEventSource[] = []
  static lastUrl = ''
  url: string
  onmessage: ((e: MessageEvent<string>) => void) | null = null
  closed = false

  constructor(url: string) {
    this.url = url
    MockEventSource.lastUrl = url
    MockEventSource.instances.push(this)
  }

  close() {
    this.closed = true
  }

  push(id: string, data: string) {
    this.onmessage?.({ data, lastEventId: id } as MessageEvent<string>)
  }
}

const OriginalEventSource = window.EventSource

// ── the fixture (minimal, and it asserts no label text) ────────────────────
const chapter: OutlineSection = {
  address: '1', level: 1, parent_address: null, kind: 'chapter', title: 'The first chapter',
  chapter: { position: 1, title: 'The first chapter', state: 'active' },
  chain: [], section: 'fresh', open: 0, closed: 0,
  theta: { value: 'depth', set_by: 'operator', reason: 'warrant first', set_on: 'chapter', inherited: false },
  warrant: { claims: 0, terminal: 0, path_closed: 0, open: 0 },
}

function outline(over: Partial<Outline> = {}): Outline {
  return {
    quest_id: 'q1', cap: 200, sections: [chapter], more: 0, map: { open: 0 },
    totals: { sections: 1, settled: 0, partial: 0, fresh: 1, owed: 1, with_content: 0, out_of_scope: 0 },
    label: { sections: 's', coverage: 'c', warrant: 'w', map: 'm' },
    staged: [{
      position: 2, title: 'how fast does it decay?', intent: 'the decay question', state: 'proposed',
      expansion: { kind: 'aspect', set_by: 'model', reason: 'another face of the topic' },
    }],
    ...over,
  }
}

function terminusOf(over: Partial<BriefingTerminus> = {}): BriefingTerminus {
  return {
    finalized: false, finalized_at: null, finalized_session_id: null,
    open_session: { id: 'sess-1', purpose: 'briefing', started_at: '' },
    build_begun: false, awaiting: true,
    staged: 1, accepted: 1,
    budget: { web_calls: 16, tokens: 1_000_000, spend_usd: 1.0 },
    can_finalize: true, finalize_refusal: null,
    label: { terminus: 't', signal: 'g' },
    ...over,
  }
}

function base(over: Partial<BriefingProps> = {}): BriefingProps {
  return {
    quest: { id: 'q1', topic: 'the briefed quest', state: 'active' },
    session: { id: 'sess-1', model: 'operator', started_at: '', phase_id: 'p1', purpose: 'briefing' },
    agenda: { rows: [], requested: 0, cap: 30, existed: 0 },
    agenda_staged: false,
    skeleton: outline(),
    terminus: terminusOf(),
    topic: 'momentum decay',
    transcript: { lines: [], omitted: 0 },
    queued: [],
    unsent: [],
    binding_phase_id: null,
    binding_phase: null,
    stream_url: '/quests/q1/stream',
    console_url: '/quests/q1/console',
    view_url: '/quests/q1',
    ...over,
  }
}

function setProps(page: Partial<BriefingProps> = {}) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  for (const key of Object.keys(pageProps)) delete pageProps[key]
  Object.assign(pageProps, base(page))
}

function renderPage(page: Partial<BriefingProps> = {}) {
  setProps(page)
  return render(<Briefing />)
}

// ── the drivers (the pen test's, kept local: no shared helper file) ────────
type DoorVisit = {
  preserveScroll?: boolean
  // the composer passes no onFinish; the pen's seam always does
  onFinish?: () => void
  onSuccess: () => void
  onError: (errors: unknown) => void
  onHttpException: (response: { status: number; data: unknown }) => boolean
}

function submitsOf(form: HTMLFormElement): HTMLButtonElement[] {
  return Array.from(form.querySelectorAll('button'))
    .filter((button) => button.type === 'submit') as HTMLButtonElement[]
}

function fillRequired(scope: HTMLElement, value = 'because the operator said so') {
  for (const field of Array.from(scope.querySelectorAll('[required]'))) {
    const el = field as HTMLInputElement | HTMLTextAreaElement
    if (el.value === '') fireEvent.input(el, { target: { value } })
  }
}

function choose(container: HTMLElement, triggerTestId: string, label: string) {
  const trigger = container.querySelector(`[data-testid="${triggerTestId}"]`) as HTMLElement
  expect(trigger, triggerTestId).not.toBeNull()
  act(() => { fireEvent.click(trigger) })
  const option = Array.from(document.querySelectorAll('[role="option"]'))
    .find((o) => (o.textContent ?? '').startsWith(label))
  expect(option, `the ${label} option`).toBeDefined()
  act(() => { fireEvent.click(option!) })
}

function visitAt(index: number): DoorVisit {
  return (posted[index] as [string, FormData, DoorVisit])[2]
}

const TITLE_TEXT = 'The operator is typing this chapter'
const DRAFT_TEXT = 'and this is the message they are halfway through'
const COMPOSER = '[data-testid="send-turn"] textarea'
const TITLE = '[data-testid="chapter-title-form"] input[name="title"]'

function type(page: HTMLElement) {
  fireEvent.input(page.querySelector(COMPOSER)!, { target: { value: DRAFT_TEXT } })
  fireEvent.input(page.querySelector(TITLE)!, { target: { value: TITLE_TEXT } })
}

function texts(page: HTMLElement) {
  return {
    composer: (page.querySelector(COMPOSER) as HTMLTextAreaElement).value,
    title: (page.querySelector(TITLE) as HTMLInputElement).value,
  }
}

describe('Quests/Briefing — liveness (AC4)', () => {
  beforeEach(() => {
    ;(window as unknown as { EventSource: unknown }).EventSource = MockEventSource
    posted.length = 0
    reload.mockClear()
  })
  afterEach(() => {
    window.EventSource = OriginalEventSource
    MockEventSource.instances = []
    vi.restoreAllMocks()
  })

  it('a pen door leaves both typed texts in place — before and after the door\'s own re-render', () => {
    const { container, rerender } = renderPage()
    type(container)

    // the real submit path: the operator clicks Accept on a staged row
    const accept = container.querySelector('[data-testid="staged-accept"]') as HTMLFormElement
    act(() => { fireEvent.click(submitsOf(accept)[0]) })
    expect(posted).toHaveLength(1)
    const [url, data] = posted[0] as [string, FormData, DoorVisit]
    expect(url).toBe('/quests/q1/briefing/dispose')
    expect(data.get('disposition')).toBe('accept')
    expect(data.get('position')).toBe('2')
    // the page did not navigate: the same DOM still carries both texts
    expect(texts(container)).toEqual({ composer: DRAFT_TEXT, title: TITLE_TEXT })

    // …and the door's own redirect render (new props, same shapes: the staged
    // row is now scope) does not reset either field
    setProps({
      skeleton: outline({ staged: [] }),
      terminus: terminusOf({ staged: 0, accepted: 2 }),
    })
    rerender(<Briefing />)
    expect(texts(container)).toEqual({ composer: DRAFT_TEXT, title: TITLE_TEXT })
  })

  it('a stream frame reloads with NO arguments, and both typed texts survive the props merge', () => {
    const { container, rerender } = renderPage()
    type(container)
    expect(MockEventSource.instances).toHaveLength(1)

    act(() => { MockEventSource.instances[0].push('1-1', JSON.stringify({ type: 'tool.event' })) })
    expect(reload).toHaveBeenCalledTimes(1)
    // no options at all: anything that disabled state preservation would show here
    expect(reload.mock.calls[0]).toEqual([])

    setProps({
      transcript: { lines: [{ kind: 'final', body: 'the agent replied while you typed' }], omitted: 0 },
      terminus: terminusOf({ staged: 1 }),
    })
    rerender(<Briefing />)
    expect(texts(container)).toEqual({ composer: DRAFT_TEXT, title: TITLE_TEXT })
    expect(container.querySelector('[data-testid="chat-transcript"]')!.textContent)
      .toContain('the agent replied while you typed')
  })

  it('cancels the submit event on every form the page renders — the composer too, before it has anything to send', () => {
    const { container } = renderPage()
    const forms = Array.from(container.querySelectorAll('form'))
    // one staged row (2) + the card (6) + the terminus (1) + the add form (1) +
    // the composer (1, the only action-less form on this page)
    expect(forms).toHaveLength(11)
    expect(forms.filter((f) => f.getAttribute('action') === null)).toHaveLength(1)
    for (const form of forms) {
      expect(fireEvent.submit(form), form.getAttribute('data-testid') ?? 'form').toBe(false)
    }
    // a dispatched submit on a pen form legitimately reaches the seam (and the
    // seam cancels the native half before it posts) — but an EMPTY send box
    // cancels without sending, which is the composer's own landed contract
    expect(posted.filter((args) => (args as [string])[0] === '/quests/q1/briefing/turns'))
      .toHaveLength(0)
  })

  it('posts every control of the live page through the router — one visit per click, to the door its action names', () => {
    const { container } = renderPage()
    // make the two guarded controls submittable the way the operator does: pick
    // the stance in the dial and in the add form, and type the send box
    choose(container, 'expansion-trigger', 'aspect')
    choose(container, 'add-stance-trigger', 'aspect')
    fireEvent.input(container.querySelector(COMPOSER)!, { target: { value: 'steer once more' } })

    const forms = Array.from(container.querySelectorAll('form'))
    expect(forms).toHaveLength(11)
    for (const form of forms) {
      fillRequired(form)
      const before = posted.length
      act(() => { fireEvent.click(submitsOf(form)[0]) })
      expect(posted.length, 'exactly one visit per click').toBe(before + 1)
      const action = form.getAttribute('action')
      expect((posted[before] as [string])[0]).toBe(action ?? '/quests/q1/briefing/turns')
      act(() => { visitAt(before).onFinish?.() })
    }
  })

  it('THE DECLARED RESIDUAL: without a session exactly ONE form still submits natively — the adopt door', () => {
    const { container } = renderPage({ session: null })
    const native = Array.from(container.querySelectorAll('form'))
      .filter((form) => fireEvent.submit(form) !== false)
    expect(native).toHaveLength(1)
    expect(native[0].getAttribute('action')).toBe('/quests/q1/briefing/session')
    // …and the page says so out loud: no session, so the only way in is a POST
    expect(container.querySelector('[data-testid="session-absent"]')).not.toBeNull()
  })
})
