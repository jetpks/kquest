import { act, fireEvent, render } from '@testing-library/react'
import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest'
import type { ReactNode } from 'react'
import type { BriefingProps, BriefingTerminus, Outline, OutlineSection, SharedProps } from '@/types'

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

// THE SKELETON (I51): the ONE outline payload the page renders through
// `components/Outline.tsx`, with a chapter, a question beside it and one
// STAGED row — so "staged is not a section" is asserted in the page's own DOM.
const chapterFacts = { position: 1, title: 'The first chapter', state: 'active' as const }
const sections: OutlineSection[] = [
  {
    address: '1', level: 1, parent_address: null, kind: 'chapter', title: 'The first chapter',
    chapter: chapterFacts, chain: [], section: 'fresh', open: 0, closed: 0,
    theta: { value: 'depth', set_by: 'operator', reason: 'warrant first', set_on: 'chapter', inherited: false },
    warrant: { claims: 0, terminal: 0, path_closed: 0, open: 0 },
  },
  {
    address: '1.1', level: 2, parent_address: '1', kind: 'question', title: 'what is the scope?',
    chapter: chapterFacts,
    chain: [{ question_seq: 3, state: 'open', depth: 1, expansion_kind: null }],
    section: 'fresh', open: 1, closed: 0,
    theta: { value: 'balanced', set_by: 'model', reason: null, set_on: 'quest', inherited: true },
    warrant: null,
  },
]

const skeleton: Outline = {
  quest_id: 'q1', cap: 200, sections, more: 0, map: { open: 0 },
  totals: { sections: 2, settled: 0, partial: 0, fresh: 2, owed: 2, with_content: 0, out_of_scope: 0 },
  // the FROZEN sentences, byte for byte (the server says the words)
  label: {
    sections: 'each surviving question is a section — the question tree with every unary chain contracted to its deepest question (BRIEF §6 L22)',
    coverage: "a section's content is the closure state of its own questions on the graph (frontier_entries.state): settled = every question closed, partial = some, fresh = none — a question-graph PROXY for per-section acceptance, which is V4's (BRIEF §6 L24), not a draft count",
    warrant: 'claim-level warrant rides at the CHAPTER: a claim attaches to a chapter (claims.built_for_chapter_id, chapter_claims), never to a question — a per-section claim count would be a fabrication until V4 gives sections their own state',
    map: 'questions whose branch stands beside no chapter are the map (BRIEF §3) — not owed, and not sections',
  },
  staged: [
    {
      position: 2, title: 'how fast does it decay?', intent: 'the decay question', state: 'proposed',
      expansion: { kind: 'aspect', set_by: 'model', reason: 'another face of the topic' },
    },
  ],
}

const terminus: BriefingTerminus = {
  finalized: false, finalized_at: null, finalized_session_id: null,
  open_session: { id: 'sess-uuid-1234', purpose: 'briefing', started_at: '' },
  build_begun: false, awaiting: true,
  staged: 1, accepted: 1,
  budget: { web_calls: 16, tokens: 1_000_000, spend_usd: 1.0 },
  can_finalize: true, finalize_refusal: null,
  label: {
    terminus: 'the skeleton is ACCEPTED when you Finalize — that ends this briefing and releases the pen to the agent for the build; closing the session without Finalize leaves the quest in briefing and the build does not start (BRIEF §6 L3, note §2.6)',
    signal: 'a STAGED row is not scope: nothing owes it and no total counts it — accept it (dispose disposition=accept) and it becomes scope. What bounds the build is the quest\'s budget (web calls, tokens, spend), never the number of staged or accepted chapters: nothing here refuses on a count (note §2.2, BRIEF §6 L15)',
  },
}

const base: BriefingProps = {
  quest: { id: 'q1', topic: 'the briefed quest', state: 'active' },
  session: { id: 'sess-uuid-1234', model: 'operator', started_at: '', phase_id: 'p1', purpose: 'briefing' },
  agenda: { rows: [{ id: 's1', urn: 'kb:src:abc', title: 'the agenda doc', added_at: '' }],
            requested: 1, cap: 30, existed: 1 },
  agenda_staged: true,
  skeleton,
  terminus,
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
    // I58 re-aim: the ONE turn derivation reads the base fixture (a final last
    // line AND a queued turn) as `turn queued` — the reply-in arm renders
    // { queued: [] } so the derivation has a reply and nothing enqueued.
    const replied = renderPage({ queued: [] })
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

  // I51 RE-POINT: the strip used to carry the flat `Topic questions` list (the
  // chapter texts flattened into one prop). That list is gone and the question
  // is now a SECTION of the skeleton above — so the strip keeps its agenda +
  // topic and its "context, never forms" law, and the question text is asserted
  // where the artefact renders it.
  it('renders the context strip: agenda list, gate state, topic — NOT forms', () => {
    const { container } = renderPage()
    const strip = container.querySelector('[data-testid="context-strip"]')!
    expect(strip.textContent).toContain('the agenda doc')
    expect(strip.textContent).toContain('kb:src:abc')
    expect(strip.textContent).toContain('momentum decay')
    // the flat list is GONE — no heading, and no counting of questions here
    expect(strip.textContent).not.toContain('Topic questions')
    // context, never forms: NO input/textarea/select anywhere in the strip
    expect(strip.querySelectorAll('input, textarea, select')).toHaveLength(0)
    expect(container.querySelector('[data-testid="agenda-staged-state"]')!.textContent)
      .toContain('STAGED')
    // …and the question renders as the skeleton's own section
    const doc = container.querySelector('[data-testid="briefing-outline"]')!
    expect(doc.textContent).toContain('what is the scope?')
  })

  it('renders the gate honestly both ways', () => {
    const staged = renderPage()
    expect(staged.container.querySelector('[data-testid="agenda-staged-state"]')!.textContent)
      .toContain('STAGED')
    // I51: staging is a conjunct of the build's transition, NOT the hand-off
    expect(staged.container.querySelector('[data-testid="gate-honesty"]')!.textContent)
      .toContain('Finalize')

    const unstaged = renderPage({
      agenda: { rows: [], requested: 0, cap: 30, existed: 0 },
      agenda_staged: false,
    })
    expect(unstaged.container.querySelector('[data-testid="agenda-staged-state"]')!.textContent)
      .toContain('not staged')
    expect(unstaged.container.textContent).toContain('awaiting_briefing')
  })

  // I51 (Spec §S5.3, note §2.6): the page STOPS offering the console sign-off.
  // Finalize replaces it; the console door stays reachable through the links.
  it('offers the launch gate and the Finalize terminus, never the console sign-off', () => {
    const { container } = renderPage()
    const actions = Array.from(container.querySelectorAll('form')).map((f) => f.getAttribute('action'))
    // live: the open-session form is gone (the session IS open)
    expect(actions).not.toContain('/quests/q1/briefing/session')
    // the sign-off this page used to render is GONE, in every arm
    expect(actions).not.toContain('/quests/q1/console/session/end')
    expect(container.textContent).not.toContain('Sign-off (ends the session)')
    // the terminus is the page's own end now
    expect(actions).toContain('/quests/q1/briefing/finalize')
    // …and the console stays one link away (the door moved, it did not vanish)
    const hrefs = Array.from(container.querySelectorAll('a')).map((a) => a.getAttribute('href'))
    expect(hrefs).toContain('/quests/q1/console')

    const sessionless = renderPage({ session: null })
    const sActions = Array.from(sessionless.container.querySelectorAll('form')).map((f) =>
      f.getAttribute('action')
    )
    expect(sActions).toContain('/quests/q1/briefing/session')
    expect(sActions).not.toContain('/quests/q1/console/session/end')
    expect(sessionless.container.querySelector('[data-testid="session-absent"]')).not.toBeNull()
  })

  // I17's staging vocabulary stays dead (the §8 amendment), and I51 adds no
  // route back to it: the pen's doors are the briefing's own
  // (`propose`/`dispose`/`edit`/`finalize`), never an agenda or question form.
  // The landed `input[name="title"]`/form-count arms moved (I51 §S5.3 asks for
  // an inline title edit and an "Add a chapter" form — a `title` input is now
  // the pen's own control, not the retired staging form), so this asserts the
  // ROUTES and the retired WIRE NAMES instead of a control census.
  it('the staging forms are GONE: no staging vocabulary anywhere in the tree', () => {
    const { container } = renderPage()
    const actions = Array.from(container.querySelectorAll('form')).map((f) => f.getAttribute('action'))
    expect(actions).not.toContain('/quests/q1/briefing/agenda')
    expect(actions).not.toContain('/quests/q1/briefing/questions')
    // exactly ONE form carries no `action`: the Inertia send box (it posts
    // through the router, never a full-page POST — the landed send contract)
    expect(actions.filter((a) => a === null)).toHaveLength(1)
    expect(container.querySelector('[data-testid="send-turn"] form')!.getAttribute('action')).toBeNull()
    const html = container.innerHTML
    expect(html).not.toContain('briefing/agenda')
    expect(html).not.toContain('briefing/questions')
    // no url/document-text inputs, no questions[] inputs, no topic-freeze box
    expect(container.querySelector('input[name="url"]')).toBeNull()
    expect(container.querySelector('textarea[name="text"]')).toBeNull()
    expect(container.querySelector('input[name="questions[]"]')).toBeNull()
    expect(container.querySelector('input[name="topic"]')).toBeNull()
    // every form on the page posts to a briefing door, the turns door or the
    // session door — the enumerated set, so a new route cannot appear unnoticed
    const allowed = [
      '/quests/q1/briefing/turns',
      '/quests/q1/briefing/session',
      '/quests/q1/briefing/finalize',
      '/quests/q1/briefing/propose',
      '/quests/q1/briefing/dispose',
      '/quests/q1/briefing/edit',
    ]
    for (const action of actions) {
      if (action === null) continue
      expect(allowed, action).toContain(action)
    }
  })

  // ── I51 `briefing-pen`: the page IS the pen (Spec §S5.3, AC8) ───────────

  it('renders the skeleton through the one artifact component, staged rows as staged and never among the sections', () => {
    const { container } = renderPage()
    // the same component the Report tab and the frontier panel mount
    const doc = container.querySelector('[data-testid="briefing-outline"]')!
    expect(doc).not.toBeNull()
    const renderedSections = Array.from(doc.querySelectorAll('[data-testid="briefing-outline-section"]'))
      .map((s) => s.getAttribute('data-address'))
    expect(renderedSections).toEqual(['1', '1.1'])
    // the staged row is NOT among the document's sections…
    expect(doc.textContent).not.toContain('how fast does it decay?')
    // …it renders under the staged heading, with its stance and its disposal
    const staged = container.querySelector('[data-testid="staged-row"]')!
    expect(staged.textContent).toContain('how fast does it decay?')
    expect(staged.querySelector('[data-testid="staged-stance"]')!.textContent)
      .toContain('stance aspect · set by model — another face of the topic')
    const actions = Array.from(staged.querySelectorAll('form')).map((f) => f.getAttribute('action'))
    expect(actions).toEqual(['/quests/q1/briefing/dispose', '/quests/q1/briefing/dispose'])
    expect(Array.from(staged.querySelectorAll('input[name="disposition"]')).map(
      (i) => (i as HTMLInputElement).value
    )).toEqual(['accept', 'reject'])
  })

  it("renders the θ cells the payload carries — value, inherited and set_on, verbatim", () => {
    const { container } = renderPage()
    const doc = container.querySelector('[data-testid="briefing-outline"]')!
    const cells = Array.from(doc.querySelectorAll('[data-testid="briefing-outline-theta"]'))
    expect(cells).toHaveLength(2)
    expect(cells[0].getAttribute('data-theta')).toBe('depth')
    expect(cells[0].getAttribute('data-theta-inherited')).toBe('false')
    expect(cells[0].getAttribute('data-theta-set-on')).toBe('chapter')
    expect(cells[0].textContent).toContain('θ depth · set here by operator')
    expect(cells[1].getAttribute('data-theta')).toBe('balanced')
    expect(cells[1].getAttribute('data-theta-inherited')).toBe('true')
    expect(cells[1].getAttribute('data-theta-set-on')).toBe('quest')
    expect(cells[1].textContent).toContain('inherited from the quest')
  })

  it('the Finalize button follows can_finalize, never a staged count', () => {
    // I58 re-aim: the count law is asserted on the OPERATOR'S TURN — the arms
    // render { queued: [] }, because a queued turn now closes the pen for a
    // reason that is not can_finalize's.
    const ready = renderPage({ queued: [] })
    expect((ready.container.querySelector('[data-testid="finalize"]') as HTMLButtonElement)
      .hasAttribute('disabled')).toBe(false)
    expect(ready.container.querySelector('[data-testid="finalize-refusal"]')).toBeNull()

    const refusal = 'no chapter is accepted — a finalized skeleton with nothing accepted owes nothing'
    const blocked = renderPage({
      queued: [],
      terminus: { ...terminus, can_finalize: false, finalize_refusal: refusal, accepted: 0 },
    })
    const button = blocked.container.querySelector('[data-testid="finalize"]') as HTMLButtonElement
    expect(button.hasAttribute('disabled')).toBe(true)
    expect(blocked.container.querySelector('[data-testid="finalize-refusal"]')!.textContent)
      .toBe(refusal)

    // a huge staged count changes NOTHING: the count is a signal, never a refusal
    const sixty = renderPage({ queued: [], terminus: { ...terminus, staged: 60 } })
    expect((sixty.container.querySelector('[data-testid="finalize"]') as HTMLButtonElement)
      .hasAttribute('disabled')).toBe(false)
    expect(sixty.container.querySelector('[data-testid="briefing-signal"]')!.textContent)
      .toContain('60 staged')
  })

  it('when finalized: no button, the accepted line instead', () => {
    const { container } = renderPage({
      terminus: {
        ...terminus, finalized: true, finalized_at: '2026-12-07T00:00:00Z',
        finalized_session_id: 'sess-uuid-1234', open_session: null, can_finalize: false,
        finalize_refusal: 'no open briefing session',
      },
    })
    expect(container.querySelector('[data-testid="finalize"]')).toBeNull()
    expect(container.querySelector('[data-testid="terminus-accepted"]')!.textContent)
      .toContain('2026-12-07T00:00:00Z')
  })

  it('says which contract is live — a repair session is not a briefing', () => {
    const briefing = renderPage()
    expect(briefing.container.querySelector('[data-testid="session-purpose"]')).toBeNull()
    expect(briefing.container.querySelector('[data-testid="session-live"]')!.textContent)
      .toContain('purpose briefing')
    const repair = renderPage({
      session: { ...base.session!, purpose: 'repair' },
    })
    expect(repair.container.querySelector('[data-testid="session-purpose"]')!.textContent)
      .toContain('this is a repair session')
  })

  it('the signal is the server\'s: staged, accepted and the quest\'s three budget lines, with the frozen label', () => {
    const { container } = renderPage()
    const signal = container.querySelector('[data-testid="briefing-signal"]')!
    expect(signal.textContent).toContain('1 staged')
    expect(signal.textContent).toContain('1 accepted')
    expect(signal.textContent).toContain('16 web calls')
    expect(signal.textContent).toContain('1000000 tokens')
    expect(signal.textContent).toContain('$1')
    // the frozen sentence says what a staged count can never mean — verbatim
    expect(signal.textContent).toContain(terminus.label.signal)
    expect(container.querySelector('[data-testid="briefing-terminus"]')!.textContent)
      .toContain(terminus.label.terminus)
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
