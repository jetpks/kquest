import { act, fireEvent, render } from '@testing-library/react'
import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest'
import type { ReactNode } from 'react'
import type { BriefingProps, SharedProps } from '@/types'

// The house page-test pattern (the Home page's mocks + AppLayout stub), plus
// the TWO live wires the chat page owns: a mocked router (the Inertia reload
// the SSE frames trigger) and a mocked EventSource (the EventFeed guard
// pattern — jsdom has none, the tests install one).
const props: SharedProps = { current_user: null, flash: {} }
const pageProps: Record<string, unknown> = {}
// vi.mock factories are HOISTED above imports — the router mock must come
// from vi.hoisted to exist when the factory runs.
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

// jsdom has no EventSource — the EventFeed test's mock: it records the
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

const base: BriefingProps = {
  quest: { id: 'q1', topic: 'the briefed quest', state: 'active' },
  session: { id: 'sess-uuid-1234', model: 'operator', started_at: '', phase_id: 'p1' },
  agenda: { rows: [{ id: 's1', urn: 'kb:src:abc', title: 'the agenda doc', added_at: '' }],
            requested: 1, cap: 30, existed: 1 },
  agenda_staged: true,
  topic_questions: ['what is the scope?', 'how fast does it decay?'],
  topic: 'momentum decay',
  transcript: {
    lines: [
      { kind: 'operator', body: 'scope the decay question' },
      { kind: 'tool_call', tool: 'web_search', excerpt: '{"query":"decay"}' },
      { kind: 'tool_result', tool: 'web_search', excerpt: '3 results', is_error: false },
      { kind: 'final', body: 'Staged the primer — refine anything?' },
    ],
    omitted: 2,
  },
  queued: [{ id: 't9', seq: 1, body: 'and the second half?', created_at: '' }],
  unsent: [],
  binding_phase_id: 'p1',
  binding_phase: 'decompose(1/1)',
  stream_url: '/quests/q1/stream',
  console_url: '/quests/q1/console',
  view_url: '/quests/q1',
}

function renderPage(page: Partial<typeof base> = {}) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Briefing />)
}

describe('Quests/Briefing', () => {
  beforeEach(() => {
    ;(window as unknown as { EventSource: unknown }).EventSource = MockEventSource
  })
  afterEach(() => {
    window.EventSource = OriginalEventSource
    MockEventSource.instances = []
    reload.mockClear()
    vi.restoreAllMocks()
  })

  it('renders the transcript lines from the fixture props (operator right, agent left, tools between)', () => {
    const { container } = renderPage()
    const chat = container.querySelector('[data-testid="chat-transcript"]')!
    expect(chat.textContent).toContain('scope the decay question')
    expect(chat.textContent).toContain('Staged the primer — refine anything?')
    expect(chat.textContent).toContain('web_search')
    expect(chat.textContent).toContain('3 results')
    // the honest omitted count (L15 — never silent truncation)
    expect(chat.textContent).toContain('showing the last 4 of 6 lines')
    // the operator turns are visually distinct (the right-aligned primary bubble)
    expect(chat.querySelectorAll('[data-slot="message"][data-align="end"]')).not.toHaveLength(0)
    expect(chat.querySelectorAll('[data-slot="message"][data-align="start"]')).not.toHaveLength(0)
  })

  it('pins the send: Inertia-posts the body to the turns door, scroll preserved, csrf carried', async () => {
    // The 2026-11-27 send rebuild: the native full-page POST (which landed
    // the operator at the top of the page after every turn) became an
    // Inertia visit with preserveScroll; the pane's bottom-anchor handles
    // the show-me-the-newest half.
    const { container } = renderPage()
    const send = container.querySelector('[data-testid="send-turn"]')!
    const form = send.querySelector('form')!
    const textarea = form.querySelector('textarea')!
    await act(async () => {
      fireEvent.input(textarea, { target: { value: 'and the second half?' } })
    })
    await act(async () => {
      fireEvent.submit(form)
    })
    expect(posted.length).toBe(1)
    const [url, data, options] = posted[0] as [string, FormData, Record<string, unknown>]
    expect(url).toBe('/quests/q1/briefing/turns')
    expect(data.get('body')).toBe('and the second half?')
    // the csrf FIELD is carried; its value rides the cookie in a real
    // browser (jsdom has none — Inertia's X-XSRF-TOKEN header is the
    // transport that actually satisfies the door)
    expect(data.has('_csrf_token')).toBe(true)
    expect(options.preserveScroll).toBe(true)
  })

  it('expands an agenda row by lazily fetching its snapshot once', async () => {
    // The 2026-11-27 expand-under contract: opening a row fetches the
    // snapshot from its own GET; a second open reuses the cached content
    // (one fetch per doc, never on page load).
    const fetchMock = vi.fn(() =>
      Promise.resolve({ ok: true, json: () => Promise.resolve({ snapshot_text: 'THE STAGED BODY' }) })
    )
    vi.stubGlobal('fetch', fetchMock)
    const { container } = renderPage()
    const row = Array.from(container.querySelectorAll('button')).find((b) =>
      b.textContent?.includes('kb:src:abc')
    )!
    await act(async () => { fireEvent.click(row) })
    expect(fetchMock).toHaveBeenCalledTimes(1)
    expect((fetchMock.mock.calls as unknown[][])[0][0]).toBe('/quests/q1/briefing/agenda/s1')
    expect(container.textContent).toContain('THE STAGED BODY')
    await act(async () => { fireEvent.click(row) })
    await act(async () => { fireEvent.click(row) })
    expect(fetchMock).toHaveBeenCalledTimes(1), 'the snapshot is cached after the first open'
    vi.unstubAllGlobals()
  })

  it('renders the turn-status line: the tending answer, always visible', () => {
    // reply-in: the transcript's last line is a final
    const replied = renderPage()
    const status = replied.container.querySelector('[data-testid="turn-status"]')!
    expect(status.textContent).toContain('reply in')
    expect(status.textContent).toContain('your move')

    // turn queued: the last line is the operator's own message
    const queuedPage = {
      transcript: { lines: [{ kind: 'operator' as const, body: 'steer once more' }], omitted: 0 },
    }
    const queued = renderPage(queuedPage)
    const qs = queued.container.querySelector('[data-testid="turn-status"]')!
    expect(qs.textContent).toContain('turn queued')
  })

  it('renders a still-enqueued turn as queued', () => {
    const { container } = renderPage()
    const queued = container.querySelector('[data-testid="queued-turns"]')!
    expect(queued.textContent).toContain('#1')
    expect(queued.textContent).toContain('and the second half?')
  })

  // I20 Part 7 (the banked residue): a CLOSED operator session's still-
  // enqueued turns render as unsent — the honest header, muted, never queued;
  // absent when empty.
  it('renders banked leftovers as unsent with the honest header, never as queued', () => {
    const { container } = renderPage({
      session: null,
      queued: [],
      unsent: [{ id: 'u1', seq: 1, body: 'the banked leftover', created_at: '' }],
    })
    expect(container.querySelector('[data-testid="queued-turns"]')).toBeNull()
    const unsent = container.querySelector('[data-testid="unsent-turns"]')!
    expect(unsent.textContent).toContain(
      'Unsent — a closed session never consumes these; the next sign-off dead-letters them'
    )
    expect(unsent.textContent).toContain('#1')
    expect(unsent.textContent).toContain('the banked leftover')

    const empty = renderPage()
    expect(empty.container.querySelector('[data-testid="unsent-turns"]')).toBeNull()
  })

  it('renders the context strip: agenda list, gate state, topic questions, topic — NOT forms', () => {
    const { container } = renderPage()
    const strip = container.querySelector('[data-testid="context-strip"]')!
    expect(strip.textContent).toContain('the agenda doc')
    expect(strip.textContent).toContain('kb:src:abc')
    expect(strip.textContent).toContain('what is the scope?')
    expect(strip.textContent).toContain('momentum decay')
    // context, never forms: NO input/textarea/select anywhere in the strip
    expect(strip.querySelectorAll('input, textarea, select')).toHaveLength(0)
    expect(container.querySelector('[data-testid="agenda-staged-state"]')!.textContent)
      .toContain('STAGED')
  })

  it('renders the gate honestly both ways', () => {
    const staged = renderPage()
    expect(staged.container.querySelector('[data-testid="agenda-staged-state"]')!.textContent)
      .toContain('STAGED')
    expect(staged.container.querySelector('[data-testid="gate-honesty"]')!.textContent)
      .toContain('the orchestrator resumes')

    const unstaged = renderPage({
      agenda: { rows: [], requested: 0, cap: 30, existed: 0 },
      agenda_staged: false,
    })
    expect(unstaged.container.querySelector('[data-testid="agenda-staged-state"]')!.textContent)
      .toContain('not staged')
    expect(unstaged.container.textContent).toContain('awaiting_briefing')
    expect(unstaged.container.querySelector('[data-testid="gate-honesty"]')!.textContent)
      .toContain('awaiting_briefing')
  })

  it('opens through the launch gate and signs off through the console door, disabled without a session', () => {
    const { container } = renderPage()
    const actions = Array.from(container.querySelectorAll('form')).map((f) => f.getAttribute('action'))
    // live: the open-session form is gone (the session IS open), the sign-off form is present + enabled
    expect(actions).not.toContain('/quests/q1/briefing/session')
    const signOff = Array.from(container.querySelectorAll('form')).find(
      (f) => f.getAttribute('action') === '/quests/q1/console/session/end'
    )
    expect(signOff).not.toBeNull()
    expect(signOff!.querySelector('input[name="_csrf_token"]')).not.toBeNull()
    expect(signOff!.querySelector('button')!.hasAttribute('disabled')).toBe(false)

    const sessionless = renderPage({ session: null })
    const sActions = Array.from(sessionless.container.querySelectorAll('form')).map((f) =>
      f.getAttribute('action')
    )
    expect(sActions).toContain('/quests/q1/briefing/session')
    const sSignOff = Array.from(sessionless.container.querySelectorAll('form')).find(
      (f) => f.getAttribute('action') === '/quests/q1/console/session/end'
    )!
    expect(sSignOff.querySelector('button')!.hasAttribute('disabled')).toBe(true)
    expect(sessionless.container.querySelector('[data-testid="session-absent"]')).not.toBeNull()
  })

  it('the staging forms are GONE: no staging vocabulary anywhere in the tree', () => {
    const { container } = renderPage()
    const actions = Array.from(container.querySelectorAll('form')).map((f) => f.getAttribute('action'))
    expect(actions).not.toContain('/quests/q1/briefing/agenda')
    expect(actions).not.toContain('/quests/q1/briefing/questions')
    const html = container.innerHTML
    expect(html).not.toContain('briefing/agenda')
    expect(html).not.toContain('briefing/questions')
    // no url/title/document-text inputs, no questions[] inputs, no topic-freeze box
    expect(container.querySelector('input[name="url"]')).toBeNull()
    expect(container.querySelector('input[name="title"]')).toBeNull()
    expect(container.querySelector('textarea[name="text"]')).toBeNull()
    expect(container.querySelector('input[name="questions[]"]')).toBeNull()
    expect(container.querySelector('input[name="topic"]')).toBeNull()
    // live: the sign-off + send forms only (the open-session form is gone while live)
    expect(container.querySelectorAll('form')).toHaveLength(2)
    // sessionless: the open-session + sign-off + send forms
    const sessionlessForms = renderPage({ session: null }).container.querySelectorAll('form')
    expect(sessionlessForms).toHaveLength(3)
  })

  it('subscribes ONE EventSource to the frozen stream URL and reloads the props on EVERY event', () => {
    const { unmount } = renderPage()
    expect(MockEventSource.instances).toHaveLength(1)
    expect(MockEventSource.lastUrl).toBe('/quests/q1/stream')
    const source = MockEventSource.instances[0]
    act(() => { source.push('1-1', JSON.stringify({ type: 'tool.event' })) })
    expect(reload).toHaveBeenCalledTimes(1)
    act(() => { source.push('1-2', JSON.stringify({ type: 'session.state' })) })
    expect(reload).toHaveBeenCalledTimes(2)
    unmount()
    expect(source.closed).toBe(true)
  })
})
