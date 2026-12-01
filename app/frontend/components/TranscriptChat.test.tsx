import { act, fireEvent, render, waitFor, type RenderResult } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import TranscriptChat, { AgentTranscript } from './TranscriptChat'
import type { TranscriptLine } from '@/types'

// The shared box's own behavior tests (I16): ruling (a) — tool payloads and
// thinking text render expanded, nothing ever collapses — and ruling (b) —
// the live-edge anchor law (stick / float / re-anchor / button catch-up) —
// plus the outside-the-scroller states. The scroll law is exercised through
// a jsdom geometry rig (the primitive's edge math is rect-based while its
// scroll target is scrollHeight − clientHeight — BOTH mocked consistently;
// jsdom has no Element.prototype.scrollTo, so the rig's scrollTo IS the
// polyfill, defined on the rigged viewport element only).
//
// Rig model: every item is ROW_H tall (rects scroll-aware: top = i·ROW_H −
// scrollTop, as a browser lays out), the viewport is CLIENT_H tall, and
// scrollHeight = items × ROW_H — so the rect extent and the scroll target
// always agree.

const ROW_H = 100
const CLIENT_H = 300
const rig = { scrollTop: 0 }

const maxScroll = (container: HTMLElement) =>
  container.querySelectorAll('[data-slot="message-scroller-item"]').length * ROW_H - CLIENT_H

// (Re)assign scroll-aware rects to every item element — called after every
// (re)render so appended items carry rects too.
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
  const viewport = container.querySelector<HTMLElement>('[data-slot="message-scroller-viewport"]')
  if (!viewport) throw new Error('geometry rig: no scroller viewport rendered')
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

// The primitive holds data-autoscrolling for 180 ms after each programmatic
// scroll and IGNORES a scroll-up inside that window — wait it out before
// simulating the operator's scroll.
function pastAutoscrollWindow() {
  return act(async () => {
    await new Promise((r) => setTimeout(r, 220))
  })
}

function chat(container: HTMLElement) {
  return container.querySelector('[data-testid="chat-transcript-box"]')
}

const baseLines: TranscriptLine[] = [
  { kind: 'operator', body: 'scope the decay question' },
  { kind: 'tool_call', tool: 'web_search', excerpt: '{"query":"decay"}' },
  { kind: 'tool_result', tool: 'web_search', excerpt: '3 results', is_error: false },
  { kind: 'final', body: 'Staged the primer — refine anything?' },
]

function mount(lines: TranscriptLine[], testId = 'chat') {
  return render(<TranscriptChat lines={lines} omitted={0} emptyText="nothing said yet" testId={testId} />)
}

// The rigged mount: render WITH content (the mount-time default position
// runs against jsdom's zero geometry — a harmless direct assignment, no
// scrollTo call), install the rig, and let each test engage the live-edge
// stick through an APPEND (the MutationObserver path, which reads the
// rigged geometry).
function mountRigged(lines: TranscriptLine[], testId = 'chat') {
  const view = render(<TranscriptChat lines={lines} omitted={0} emptyText="nothing said yet" testId={testId} />)
  installRig(view.container)
  return view
}

// One append (rerender inside act — the mutation observer is asynchronous),
// then wait for the view to stick at the new live edge.
async function stickTo(view: RenderResult, lines: TranscriptLine[]) {
  const viewport = view.container.querySelector('[data-slot="message-scroller-viewport"]')!
  await act(async () => {
    view.rerender(<TranscriptChat lines={lines} omitted={0} emptyText="nothing said yet" testId="chat" />)
  })
  rigItems(view.container)
  await waitFor(() => expect(viewport.scrollTop).toBe(maxScroll(view.container)))
  return viewport
}

describe('TranscriptChat', () => {
  it('renders a tool_call line with a server body expanded — it stays expanded, and an appended tool_result changes nothing about it', () => {
    // Ruling (a): the payload bound is the server's (the 16k clamp notes
    // itself) — the body renders in full, with no toggle and no collapsed
    // region in the DOM, before AND after a result lands.
    const withBody: TranscriptLine[] = [
      { kind: 'tool_call', tool: 'node_get', excerpt: '{"node":"E1"}', body: 'THE FULL PAYLOAD BYTES' },
    ]
    const view = mount(withBody)
    expect(view.container.textContent).toContain('THE FULL PAYLOAD BYTES')
    expect(view.container.textContent).toContain('→ node_get({"node":"E1"})')
    expect(view.container.textContent).not.toContain('[expand]')
    expect(view.container.querySelector('[aria-expanded]')).toBeNull()
    expect(view.container.querySelector('[data-slot="collapsible-content"]')).toBeNull()
    act(() => {
      view.rerender(
        <TranscriptChat
          lines={[...withBody, { kind: 'tool_result', tool: 'node_get', excerpt: 'ok', is_error: false }]}
          omitted={0}
          emptyText="nothing said yet"
        />
      )
    })
    expect(view.container.textContent).toContain('THE FULL PAYLOAD BYTES')
    expect(view.container.querySelector('[aria-expanded]')).toBeNull()
    expect(view.container.querySelector('[data-slot="collapsible-content"]')).toBeNull()
  })

  it('renders a tool line without a body as the excerpt only', () => {
    const view = mount([{ kind: 'tool_call', tool: 'web_search', excerpt: '{"query":"decay"}' }])
    expect(view.container.textContent).toContain('→ web_search({"query":"decay"})')
    expect(view.container.querySelector('pre')).toBeNull()
  })

  it('renders thinking and the live tail expanded and distinct from final/assistant text', () => {
    // The agent vocabulary through AgentTranscript: the thinking bubble is
    // neither the operator's default nor the agent's muted variant, and the
    // in-flight tail is the pulsing live line — all expanded, no toggle.
    const view = render(
      <AgentTranscript
        lines={[
          { kind: 'thinking', body: 'weighing the sweep', seq: 1 },
          { kind: 'assistant', body: 'The sweep is clean.', seq: 2 },
        ]}
        live={{ kind: 'live', body: 'mid-decode…' }}
        testId="agent"
      />
    )
    expect(view.container.textContent).toContain('weighing the sweep')
    expect(view.container.textContent).toContain('The sweep is clean.')
    expect(view.container.textContent).toContain('mid-decode…')
    expect(view.container.querySelector('[data-testid="live-tail"]')).not.toBeNull()
    expect(view.container.querySelector('[data-slot="bubble"][data-variant="tinted"]')).not.toBeNull()
    expect(view.container.querySelector('[data-slot="bubble"][data-variant="muted"]')).not.toBeNull()
    expect(view.container.querySelector('[aria-expanded]')).toBeNull()
    // The transcript side of the same law: operator right on the default
    // bubble, final left on the muted one.
    const brief = mount([
      { kind: 'operator', body: 'go' },
      { kind: 'final', body: 'done' },
    ])
    expect(
      brief.container.querySelector(
        '[data-slot="message"][data-align="end"] [data-slot="bubble"][data-variant="default"]'
      )
    ).not.toBeNull()
    expect(
      brief.container.querySelector(
        '[data-slot="message"][data-align="start"] [data-slot="bubble"][data-variant="muted"]'
      )
    ).not.toBeNull()
  })

  it('sticks to the live bottom under appended content', async () => {
    const view = mountRigged(baseLines)
    const viewport = view.container.querySelector('[data-slot="message-scroller-viewport"]')!
    expect(viewport.getAttribute('data-testid')).toBe('chat-viewport')
    // the append path (a MutationObserver callback) is asynchronous — drive
    // it with rerender inside act; each append sticks at the new live edge
    await stickTo(view, [...baseLines, { kind: 'tool_result', tool: 'web_search', excerpt: '5 results', is_error: false }])
    await stickTo(view, [
      ...baseLines,
      { kind: 'tool_result', tool: 'web_search', excerpt: '5 results', is_error: false },
      { kind: 'final', body: 'done' },
    ])
  })

  it('floats after a scroll-up — an appended operator turn and final leave the scroll position unchanged', async () => {
    const view = mountRigged(baseLines)
    const viewport = await stickTo(view, [...baseLines, { kind: 'operator', body: 'again' }, { kind: 'final', body: 'first reply' }])
    await pastAutoscrollWindow()
    // the operator scrolls up (outside the 180 ms autoscrolling window)
    act(() => {
      viewport.scrollTop = 100
      fireEvent.scroll(viewport)
    })
    // floated: end is scrollable on root AND viewport, the button is active
    const root = view.container.querySelector('[data-slot="message-scroller"]')!
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).toContain('end'))
    expect(root.getAttribute('data-scrollable')).toContain('end')
    const button = view.container.querySelector('[data-slot="message-scroller-button"]')!
    expect(button.getAttribute('data-active')).toBe('true')
    expect(button.hasAttribute('inert')).toBe(false)
    // an append — including the operator's own turn — never yanks a floated view
    act(() => {
      view.rerender(
        <TranscriptChat
          lines={[
            ...baseLines,
            { kind: 'operator', body: 'again' },
            { kind: 'final', body: 'first reply' },
            { kind: 'operator', body: 'and one more steer' },
            { kind: 'final', body: 'second reply' },
          ]}
          omitted={0}
          emptyText="nothing said yet"
        />
      )
    })
    rigItems(view.container)
    await act(async () => {
      await new Promise((r) => setTimeout(r, 30))
    })
    expect(viewport.scrollTop).toBe(100)
  })

  it('re-anchors on catch-up — the next append sticks and the button goes inert again', async () => {
    const view = mountRigged(baseLines)
    const viewport = await stickTo(view, [...baseLines, { kind: 'operator', body: 'again' }, { kind: 'final', body: 'again again' }])
    await pastAutoscrollWindow()
    act(() => {
      viewport.scrollTop = 100
      fireEvent.scroll(viewport)
    })
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).toContain('end'))
    // the operator scrolls back to the live edge — the view re-anchors
    act(() => {
      viewport.scrollTop = maxScroll(view.container)
      fireEvent.scroll(viewport)
    })
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).not.toContain('end'))
    const button = view.container.querySelector('[data-slot="message-scroller-button"]')!
    expect(button.getAttribute('data-active')).toBe('false')
    expect(button.hasAttribute('inert')).toBe(true)
    // the next append sticks again
    act(() => {
      view.rerender(
        <TranscriptChat
          lines={[...baseLines, { kind: 'operator', body: 'again' }, { kind: 'final', body: 'again again' }, { kind: 'final', body: 'third' }]}
          omitted={0}
          emptyText="nothing said yet"
        />
      )
    })
    rigItems(view.container)
    await waitFor(() => expect(viewport.scrollTop).toBe(maxScroll(view.container)))
  })

  it('catches the view up through the scroll-to-end button click', async () => {
    const view = mountRigged(baseLines)
    const viewport = await stickTo(view, [...baseLines, { kind: 'operator', body: 'again' }, { kind: 'final', body: 'again again' }])
    await pastAutoscrollWindow()
    act(() => {
      viewport.scrollTop = 100
      fireEvent.scroll(viewport)
    })
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).toContain('end'))
    const button = view.container.querySelector('[data-slot="message-scroller-button"]')!
    act(() => {
      fireEvent.click(button)
    })
    await waitFor(() => expect(viewport.scrollTop).toBe(maxScroll(view.container)))
    expect(viewport.getAttribute('data-scrollable')).not.toContain('end')
  })

  it('renders the empty state outside the scroller under the -empty testid', () => {
    const view = mount([], 'chat')
    const empty = view.container.querySelector('[data-testid="chat-empty"]')
    expect(empty).not.toBeNull()
    expect(empty!.textContent).toBe('nothing said yet')
    // outside the scroller: no scroller is rendered at all while empty
    expect(view.container.querySelector('[data-slot="message-scroller-viewport"]')).toBeNull()
    expect(chat(view.container)).toBeNull()
  })

  it('renders the omitted line with its literal — never silent truncation', () => {
    const view = render(
      <TranscriptChat lines={baseLines.slice(0, 2)} omitted={2} emptyText="nothing said yet" testId="chat" />
    )
    expect(view.container.textContent).toContain('showing the last 2 of 4 lines.')
  })
})
