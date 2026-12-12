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
const { reload, posted, autorespond } = vi.hoisted(() => ({
  reload: vi.fn(),
  posted: [] as unknown[][],
  // The hand-off tests' OPTIONAL auto-responder (I58): the landed arms never
  // set it — they keep driving the visit's own callbacks by hand, and the
  // recording `posted.push(args)` shape stays for every landed case.
  autorespond: { fn: null as ((url: string, options: unknown) => void) | null },
}))

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
  router: {
    reload,
    post: (...args: unknown[]) => {
      posted.push(args)
      autorespond.fn?.(args[0] as string, args[2])
    },
  },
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
  // the composer now carries the hand-off's own onFinish too (I58); the pen's
  // seam always does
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
    // I58 re-aim: the hand-off saves dirty pen forms before the turn, so the
    // composer's own click is asserted on a fresh mount below (nothing dirty).
    const { container, unmount } = renderPage()
    // make the two guarded controls submittable the way the operator does: pick
    // the stance in the dial and in the add form
    choose(container, 'expansion-trigger', 'aspect')
    choose(container, 'add-stance-trigger', 'aspect')

    const penForms = Array.from(container.querySelectorAll('form'))
      .filter((form) => form.getAttribute('action') !== null)
    // one staged row (2) + the card (6) + the terminus (1) + the add form (1)
    expect(penForms).toHaveLength(10)
    for (const form of penForms) {
      fillRequired(form)
      const before = posted.length
      act(() => { fireEvent.click(submitsOf(form)[0]) })
      expect(posted.length, 'exactly one visit per click').toBe(before + 1)
      expect((posted[before] as [string])[0]).toBe(form.getAttribute('action'))
      act(() => { visitAt(before).onFinish?.() })
    }
    unmount()

    // the composer's click on a fresh mount: nothing dirty in the registry,
    // so the turn goes straight to the turns door
    const fresh = renderPage()
    fireEvent.input(fresh.container.querySelector(COMPOSER)!, { target: { value: 'steer once more' } })
    const composer = fresh.container.querySelector('[data-testid="send-turn"] form') as HTMLFormElement
    expect(composer.getAttribute('action')).toBeNull()
    act(() => { fireEvent.click(submitsOf(composer)[0]) })
    const [url, data] = posted[posted.length - 1] as [string, FormData]
    expect(url).toBe('/quests/q1/briefing/turns')
    expect(data.get('body')).toBe('steer once more')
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

// ── WHOSE TURN (I58 `pen-turn-and-fold`): the page says so ─────────────────
// One derivation feeds the status line AND the pen; the hand-off saves every
// dirty pen form through its own door before the turn. The auto-responder the
// hand-off arms set is the optional one on the house mock (the landed arms in
// this file never touch it).

const TURN_TITLE = '[data-testid="chapter-title-form"] input[name="title"]'

function penControls(page: HTMLElement): HTMLButtonElement[] {
  const scope = page.querySelector('[data-testid="briefing-skeleton"]')!
  return Array.from(scope.querySelectorAll(
    'button:not([data-testid="chapter-toggle"]), input:not([type="hidden"]), textarea, [data-slot="select-trigger"]',
  )) as HTMLButtonElement[]
}

// the two choice guards keep their own arms off the turn — a dial with nothing
// picked and the add form with no stance stay disabled on the operator's turn
function isChoiceGuard(el: HTMLButtonElement): boolean {
  const text = (el.textContent ?? '').trim()
  return text === 'Set the stance' || text === 'Stage the chapter'
}

function resolveVisit(visit: DoorVisit) {
  visit.onSuccess()
  visit.onFinish?.()
}

describe('Quests/Briefing — whose turn (I58)', () => {
  beforeEach(() => {
    ;(window as unknown as { EventSource: unknown }).EventSource = MockEventSource
    posted.length = 0
    reload.mockClear()
    autorespond.fn = null
  })
  afterEach(() => {
    window.EventSource = OriginalEventSource
    MockEventSource.instances = []
    vi.restoreAllMocks()
  })

  it('off-turn every pen control is disabled, and reply in re-enables it', () => {
    // a mid-turn transcript: the tool round flushed, the agent working
    const { container, rerender } = renderPage({
      transcript: {
        lines: [
          { kind: 'operator', body: 'go' },
          { kind: 'tool_call', tool: 'web_search', excerpt: '{"query":"decay"}' },
          { kind: 'tool_result', tool: 'web_search', excerpt: '3 results', is_error: false },
        ],
        omitted: 0,
      },
    })
    const controls = penControls(container)
    expect(controls.length).toBeGreaterThan(0)
    for (const el of controls) expect(el.disabled, (el.textContent ?? el.name).slice(0, 24)).toBe(true)
    // the composer is NOT a pen control: the operator steers mid-turn
    expect((container.querySelector(COMPOSER) as HTMLTextAreaElement).disabled).toBe(false)

    // the stream's reload brings the agent's final: everything the TURN closed
    // re-opens — Finalize included, by can_finalize — while the two choice
    // guards keep their own arms
    act(() => { MockEventSource.instances[0].push('1-1', JSON.stringify({ type: 'tool.event' })) })
    expect(reload).toHaveBeenCalledTimes(1)
    setProps({
      transcript: { lines: [{ kind: 'final', body: 'the agent replied' }], omitted: 0 },
      queued: [],
    })
    rerender(<Briefing />)
    for (const el of penControls(container)) {
      if (isChoiceGuard(el)) expect(el.disabled, el.textContent!.slice(0, 24)).toBe(true)
      else expect(el.disabled, (el.textContent ?? el.name).slice(0, 24)).toBe(false)
    }
    expect((container.querySelector('[data-testid="finalize"]') as HTMLButtonElement).disabled)
      .toBe(false)
  })

  it('a fresh session with nothing enqueued is the operator turn, and a queued turn is not', () => {
    // the empty transcript and the empty queue — a fresh session: YOUR MOVE
    const fresh = renderPage()
    expect(fresh.container.querySelector('[data-testid="turn-status"]')!.textContent)
      .toContain('your move')
    expect((fresh.container.querySelector(TURN_TITLE) as HTMLInputElement).disabled).toBe(false)
    expect((fresh.container.querySelector('[data-testid="finalize"]') as HTMLButtonElement).disabled)
      .toBe(false)

    // a final last line WITH a queued turn: the turn is queued — the pen closed
    const queued = renderPage({
      transcript: { lines: [{ kind: 'final', body: 'the reply' }], omitted: 0 },
      queued: [{ id: 't9', seq: 1, body: 'and the second half?', created_at: '' }],
    })
    expect(queued.container.querySelector('[data-testid="turn-status"]')!.textContent)
      .toContain('turn queued')
    expect((queued.container.querySelector(TURN_TITLE) as HTMLInputElement).disabled).toBe(true)
  })

  it('one turn derivation feeds the status line and the pen', () => {
    // final-last + queued: the ONE derivation reads it `turn queued` — the
    // status line and the pen say the same thing (the base derivation read it
    // `reply in` and left the pen open)
    const both = renderPage({
      transcript: { lines: [{ kind: 'final', body: 'the reply' }], omitted: 0 },
      queued: [{ id: 't9', seq: 1, body: 'and the second half?', created_at: '' }],
    })
    expect(both.container.querySelector('[data-testid="turn-status"]')!.textContent)
      .toContain('turn queued')
    expect((both.container.querySelector(TURN_TITLE) as HTMLInputElement).disabled).toBe(true)

    // an operator-last line is a queued turn too, pen closed
    const operator = renderPage({
      transcript: { lines: [{ kind: 'operator', body: 'steer once more' }], omitted: 0 },
      queued: [],
    })
    expect(operator.container.querySelector('[data-testid="turn-status"]')!.textContent)
      .toContain('turn queued')
    expect((operator.container.querySelector(TURN_TITLE) as HTMLInputElement).disabled).toBe(true)

    // a repair session: the status reads the turn (`your move` on a fresh
    // transcript) but the pen is CLOSED — its doors refuse `no open briefing
    // session` server-side, so a control that can only 422 must not enable
    const repair = renderPage({
      session: { id: 'sess-1', model: 'operator', started_at: '', phase_id: 'p1', purpose: 'repair' },
    })
    expect(repair.container.querySelector('[data-testid="turn-status"]')!.textContent)
      .toContain('your move')
    expect((repair.container.querySelector(TURN_TITLE) as HTMLInputElement).disabled).toBe(true)
  })

  it('the hand-off saves every dirty pen form through its own door before the turn, in sequence, and nothing dirty remains', async () => {
    // two cards, both dirty; card 1 carries the title too (its rank is LAST
    // in its card — the title save re-keys the card)
    const second: OutlineSection = {
      ...chapter,
      address: '2', title: 'The second chapter',
      chapter: { position: 2, title: 'The second chapter', state: 'active' },
      theta: { value: 'balanced', set_by: 'model', reason: null, set_on: 'quest', inherited: true },
    }
    const { container } = renderPage({ skeleton: outline({ sections: [chapter, second] }) })
    const cards = () => container.querySelectorAll('[data-testid="chapter-pen"]')
    fireEvent.input(cards()[0].querySelector('input[name="title"]')!, { target: { value: 'Renamed chapter' } })
    fireEvent.input(cards()[0].querySelector('textarea[name="intent"]')!, { target: { value: 'the whole question, retyped' } })
    choose(container, 'theta-trigger', 'breadth')
    fireEvent.input(cards()[0].querySelector('[data-testid="theta-reason"]')!, { target: { value: 'the operator chose breadth here' } })
    choose(container, 'expansion-trigger', 'aspect')
    fireEvent.input(cards()[0].querySelector('[data-testid="expansion-reason"]')!, { target: { value: 'an aspect of the parent' } })
    fireEvent.input(cards()[1].querySelector('textarea[name="intent"]')!, { target: { value: 'the second chapter asks' } })
    fireEvent.input(container.querySelector(COMPOSER)!, { target: { value: 'steer once more' } })

    // the auto-responder HOLDS the first save's answer so the pen-closed
    // mid-hand-off state is observable, and auto-resolves every later visit
    let held: DoorVisit | null = null
    autorespond.fn = (_url, options) => {
      const visit = options as DoorVisit
      if (held === null) { held = visit; return }
      resolveVisit(visit)
    }

    await act(async () => {
      fireEvent.submit(container.querySelector('[data-testid="send-turn"] form')!)
    })

    // the first save is in flight; the pen is closed for the whole hand-off,
    // and the composer (not a pen control) stays enabled
    expect(posted).toHaveLength(1)
    expect((container.querySelector(TURN_TITLE) as HTMLInputElement).disabled).toBe(true)
    expect((container.querySelector(COMPOSER) as HTMLTextAreaElement).disabled).toBe(false)

    // release: the rest resolves one at a time, and the turn posts last
    await act(async () => { if (held) resolveVisit(held) })

    expect(posted).toHaveLength(6)
    const urls = posted.map((args) => (args as [string])[0])
    expect(urls).toEqual([
      '/quests/q1/briefing/edit',
      '/quests/q1/briefing/edit',
      '/quests/q1/briefing/edit',
      '/quests/q1/briefing/edit',
      '/quests/q1/briefing/edit',
      '/quests/q1/briefing/turns',
    ])
    // the order within card 1 is intent, θ, stance, THEN the title; card 2's
    // intent follows; the turn is last
    const dataOf = (i: number) => (posted[i] as [string, FormData])[1]
    expect(dataOf(0).get('position')).toBe('1')
    expect(dataOf(0).get('intent')).toBe('the whole question, retyped')
    expect(dataOf(1).get('position')).toBe('1')
    expect(dataOf(1).get('theta')).toBe('breadth')
    expect(dataOf(1).get('reason')).toBe('the operator chose breadth here')
    expect(dataOf(2).get('position')).toBe('1')
    expect(dataOf(2).get('expansion')).toBe('aspect')
    expect(dataOf(2).get('reason')).toBe('an aspect of the parent')
    expect(dataOf(3).get('position')).toBe('1')
    expect(dataOf(3).get('title')).toBe('Renamed chapter')
    expect(dataOf(4).get('position')).toBe('2')
    expect(dataOf(4).get('intent')).toBe('the second chapter asks')
    expect(dataOf(5).get('body')).toBe('steer once more')

    // nothing dirty remains: the intents and the whys read empty, the title
    // reads the saved value, the composer is empty
    expect((cards()[0].querySelector('textarea[name="intent"]') as HTMLTextAreaElement).value).toBe('')
    expect((cards()[0].querySelector('[data-testid="theta-reason"]') as HTMLInputElement).value).toBe('')
    expect((cards()[0].querySelector('[data-testid="expansion-reason"]') as HTMLInputElement).value).toBe('')
    expect((cards()[1].querySelector('textarea[name="intent"]') as HTMLTextAreaElement).value).toBe('')
    expect((cards()[0].querySelector('input[name="title"]') as HTMLInputElement).value).toBe('Renamed chapter')
    expect((container.querySelector(COMPOSER) as HTMLTextAreaElement).value).toBe('')
  })

  it('a refused save stops the hand-off — the turn is never enqueued and the door line is visible', async () => {
    const { container } = renderPage()
    // the card's intent is dirty, and the θ is chosen with NO why: the
    // hand-off posts the θ save without the native `required` check, so the
    // server's `reason-required` refusal is what stops the send
    const card = () => container.querySelector('[data-testid="chapter-pen"]')!
    fireEvent.input(card().querySelector('textarea[name="intent"]')!, { target: { value: 'the intent, retyped' } })
    choose(container, 'theta-trigger', 'breadth')
    fireEvent.input(container.querySelector(COMPOSER)!, { target: { value: 'steer once more' } })

    const LINE = 'REFUSAL: REASON-REQUIRED: record why — the dial keeps who set it and why with the value'
    autorespond.fn = (_url, options) => {
      const visit = options as DoorVisit
      const last = posted[posted.length - 1] as [string, FormData]
      if (last[1].has('theta')) {
        visit.onHttpException({ status: 422, data: { errors: [LINE] } })
        visit.onFinish?.()
        return
      }
      resolveVisit(visit)
    }

    await act(async () => {
      fireEvent.submit(container.querySelector('[data-testid="send-turn"] form')!)
    })

    // two visits: the intent's save landed, the θ's was refused — the turn is
    // never posted
    const urls = posted.map((args) => (args as [string])[0])
    expect(urls).toEqual(['/quests/q1/briefing/edit', '/quests/q1/briefing/edit'])
    expect(urls).not.toContain('/quests/q1/briefing/turns')
    // the θ form shows the server's line verbatim, under the refused control
    expect(card().querySelector('[data-testid="chapter-theta-form"] [data-testid="door-refusal"]')!.textContent)
      .toBe(LINE)
    // the composer kept its draft; the pen is open again (the turn is still
    // the operator's); the intent saved before the refusal is no longer dirty
    expect((container.querySelector(COMPOSER) as HTMLTextAreaElement).value).toBe('steer once more')
    expect((card().querySelector('textarea[name="intent"]') as HTMLTextAreaElement).value).toBe('')
    expect((container.querySelector(TURN_TITLE) as HTMLInputElement).disabled).toBe(false)
  })
})
