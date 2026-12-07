import { act, fireEvent, render, waitFor, type RenderResult } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import TranscriptChat, { AgentTranscript } from './TranscriptChat'
import type { TranscriptLine } from '@/types'

// The shared box's own behavior tests (I16, corrected 2026-12-01): ruling
// (a) — tool payloads and thinking text render on the shadcn trace family,
// open, and nothing ever collapses on resolve — and ruling (b) — the
// live-edge follow law owned by the box (stick / float on ANY upward scroll
// / re-anchor / button catch-up; no 180 ms window, no 80 px band) — plus
// the outside-the-scroller states. The scroll law is exercised through a
// jsdom geometry rig (the primitive's edge math is rect-based while its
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
  it('renders a tool_call line as an open tool row — input as a code block, and the result lands in the same row, still open', () => {
    // Ruling (a): the payload bound is the server's (the 16k clamp notes
    // itself) — the input renders in full in an open tool row, with no
    // collapsed region in the DOM, before AND after the result lands; the
    // result joins the SAME row as its output block (the pairing law).
    const withBody: TranscriptLine[] = [
      { kind: 'tool_call', tool: 'node_get', excerpt: '{"node":"E1"}', body: 'THE FULL PAYLOAD BYTES' },
    ]
    const view = mount(withBody)
    expect(view.container.textContent).toContain('Ran node_get')
    // the title is the tool NAME only — the input block carries the arguments
    expect(view.container.querySelector('[data-slot="trace-title"]')?.textContent?.trim()).toBe('Ran node_get')
    // line-height 1.16 on the code blocks, like the markdown
    expect(view.container.querySelector('[data-slot="code-block-content"]')?.className).toContain('leading-[1.16]')
    expect(view.container.querySelector('[data-slot="code-block-content"]')?.className).not.toContain('leading-relaxed')
    expect(view.container.textContent).toContain('THE FULL PAYLOAD BYTES')
    expect(view.container.textContent).not.toContain('[expand]')
    expect(view.container.querySelector('[data-slot="trace-collapsible-trigger"]')?.getAttribute('aria-expanded')).toBe('true')
    expect(view.container.querySelector('[data-slot="code-block"] pre')?.textContent).toContain('THE FULL PAYLOAD BYTES')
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
    expect(view.container.textContent).toContain('ok')
    expect(view.container.querySelectorAll('[data-slot="code-block"]')).toHaveLength(2)
    expect(view.container.querySelector('[data-slot="trace-collapsible-trigger"]')?.getAttribute('aria-expanded')).toBe('true')
    expect(view.container.querySelectorAll('[data-slot="trace-collapsible"]')).toHaveLength(1)
  })

  it('renders a tool call without a body as its excerpt in the input block — highlighted as JSON', () => {
    const view = mount([{ kind: 'tool_call', tool: 'web_search', excerpt: '{"query":"decay"}' }])
    expect(view.container.textContent).toContain('Ran web_search')
    const input = view.container.querySelector('pre')!
    expect(input.textContent).toContain('{"query":"decay"}')
    expect(view.container.querySelectorAll('[data-slot="code-block"]')).toHaveLength(1)
    // an input IS JSON by construction (the call's arguments): keys on the
    // ring tone, values plain, punctuation dim
    expect(input.querySelector('[data-json="key"]')?.textContent).toBe('"query"')
    expect(input.querySelector('[data-json="str"]')?.textContent).toBe('"decay"')
    expect(input.querySelector('[data-json="punct"]')?.textContent).toBe('{')
    // ONE child of the grid-laid `<code>` — loose token spans would each
    // take a row (every token on its own line)
    expect(input.querySelector('code')?.children).toHaveLength(1)
    expect(input.querySelector('code > [data-json="root"]')?.textContent).toBe('{"query":"decay"}')
  })

  it('renders an error result as "Failed …" on the destructive variant', () => {
    const view = mount([
      { kind: 'tool_call', tool: 'node_get', excerpt: '{"node":"E1"}' },
      { kind: 'tool_result', tool: 'node_get', excerpt: 'REFUSAL: UNKNOWN-NODE: E1 does not exist', is_error: true },
    ])
    expect(view.container.textContent).toContain('Failed node_get')
    expect(view.container.querySelector('[data-slot="trace-line"][data-status="error"]')).not.toBeNull()
    expect(view.container.querySelector('[data-slot="code-block"][data-variant="destructive"]')?.textContent).toContain('REFUSAL: UNKNOWN-NODE')
    // a prose OUTPUT stays plain — only JSON outputs highlight
    expect(view.container.querySelector('[data-slot="code-block"][data-variant="destructive"] [data-json]')).toBeNull()
  })

  it('renders thinking as an open reasoning row — "Thinking" while live, "Thought" once persisted — and the live edge carries the testid', () => {
    // The agent vocabulary through AgentTranscript on the shadcn trace
    // family: a persisted thinking line is a "Thought" row, open; the
    // in-flight turn's thinking block is a "Thinking" row (status running),
    // open — nothing collapses; the live edge (the last live block) carries
    // the live-tail testid.
    const view = render(
      <AgentTranscript
        lines={[
          { kind: 'thinking', body: 'weighing the sweep', seq: 1 },
          { kind: 'assistant', body: 'The sweep is clean.', seq: 2 },
        ]}
        live={{ kind: 'live', blocks: [{ type: 'thinking', text: 'mid-decode…' }] }}
        testId="agent"
      />
    )
    const titles = Array.from(view.container.querySelectorAll('[data-slot="trace-title"]')).map((t) => t.textContent)
    expect(titles).toEqual(['Thought', 'Thinking'])
    expect(view.container.textContent).toContain('weighing the sweep')
    expect(view.container.textContent).toContain('The sweep is clean.')
    const tail = view.container.querySelector('[data-testid="live-tail"]')
    expect(tail?.textContent).toBe('mid-decode…')
    // thinking renders as MARKDOWN like the reply (one law) — never dimmed
    // monospace — and the prose's line-height is tightened (1.5, not 1.75)
    expect(view.container.querySelectorAll('[data-slot="trace-collapsible-content"] .prose')).toHaveLength(2)
    expect(view.container.querySelector('.prose')?.className).toContain('prose-p:leading-[1.16]')
    expect(view.container.querySelector('[data-slot="bubble"] .prose')).not.toBeNull()
    expect(view.container.querySelector('[data-slot="trace-line"][data-status="running"]')).not.toBeNull()
    expect(view.container.querySelectorAll('[data-slot="trace-collapsible-trigger"][aria-expanded="true"]')).toHaveLength(2)
    expect(view.container.querySelector('[data-slot="bubble"][data-variant="muted"]')).not.toBeNull()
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

  it('streams a live tool call as a running tool row with its arguments, and a live text block as the bubble in progress', () => {
    const view = render(
      <AgentTranscript
        lines={[]}
        live={{
          kind: 'live',
          blocks: [
            { type: 'tool_call', tool: 'source_read', arguments: '{"src":"C1"}' },
            { type: 'text', text: 'reading it' },
          ],
        }}
        testId="agent"
      />
    )
    expect(view.container.textContent).toContain('Running source_read')
    expect(view.container.querySelector('pre')?.textContent).toContain('{"src":"C1"}')
    expect(view.container.textContent).toContain('reading it')
    // the LAST live block is the edge: the text block carries the testid
    expect(view.container.querySelector('[data-testid="live-tail"]')?.textContent).toContain('reading it')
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

  it('floats after ANY scroll-up — even a small one near the edge, with no window to wait out — and an appended operator turn and final leave the position unchanged', async () => {
    const view = mountRigged(baseLines)
    const viewport = await stickTo(view, [...baseLines, { kind: 'operator', body: 'again' }, { kind: 'final', body: 'first reply' }])
    // the operator scrolls up a LITTLE (30 px — inside the old 80 px band,
    // and immediately after a follow scroll, inside the old 180 ms window):
    // the view floats right away
    const floated = maxScroll(view.container) - 30
    act(() => {
      viewport.scrollTop = floated
      fireEvent.scroll(viewport)
    })
    // floated: end is scrollable on root AND viewport at once; the
    // catch-up button appears only after a sustained second away from the
    // edge (the operator's delay — no flash on every append while pinned)
    const root = view.container.querySelector('[data-slot="message-scroller"]')!
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).toContain('end'))
    expect(root.getAttribute('data-scrollable')).toContain('end')
    const button = view.container.querySelector('[data-slot="message-scroller-button"]')!
    expect(button.getAttribute('data-active')).toBe('false')
    expect(button.hasAttribute('inert')).toBe(true)
    await waitFor(() => expect(button.getAttribute('data-active')).toBe('true'), { timeout: 2000 })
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
    expect(viewport.scrollTop).toBe(floated)
  })

  it('follows content growth inside an item (the resize path) only while following', async () => {
    // A growing live block resizes the content without appending an item:
    // the box's own observer follows the edge while following, and does
    // nothing while floated. jsdom has no ResizeObserver — the rig captures
    // the box's callback and fires it by hand.
    let resize: (() => void) | undefined
    vi.stubGlobal(
      'ResizeObserver',
      class {
        constructor(cb: () => void) {
          resize = cb
        }
        observe() {}
        unobserve() {}
        disconnect() {}
      }
    )
    try {
      const view = mountRigged(baseLines)
      const viewport = view.container.querySelector('[data-slot="message-scroller-viewport"]')!
      await stickTo(view, [...baseLines, { kind: 'final', body: 'grown' }])
      expect(resize).toBeDefined()
      // floated: the growth callback must not scroll
      act(() => {
        viewport.scrollTop = 100
        fireEvent.scroll(viewport)
      })
      act(() => {
        resize!()
      })
      expect(viewport.scrollTop).toBe(100)
      // back at the edge: the growth callback follows
      act(() => {
        viewport.scrollTop = maxScroll(view.container)
        fireEvent.scroll(viewport)
      })
      rig.scrollTop = maxScroll(view.container) - 20 // the content grew under the view
      act(() => {
        resize!()
      })
      expect(viewport.scrollTop).toBe(maxScroll(view.container))
    } finally {
      vi.unstubAllGlobals()
    }
  })

  it('re-anchors on catch-up — the next append sticks and the button goes inert again', async () => {
    const view = mountRigged(baseLines)
    const viewport = await stickTo(view, [...baseLines, { kind: 'operator', body: 'again' }, { kind: 'final', body: 'again again' }])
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
    act(() => {
      viewport.scrollTop = 100
      fireEvent.scroll(viewport)
    })
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).toContain('end'))
    const button = view.container.querySelector('[data-slot="message-scroller-button"]')!
    await waitFor(() => expect(button.getAttribute('data-active')).toBe('true'), { timeout: 2000 })
    act(() => {
      fireEvent.click(button)
    })
    await waitFor(() => expect(viewport.scrollTop).toBe(maxScroll(view.container)))
    // (the rig's scrollTo never dispatches a scroll event — the primitive's
    // edge state commits on the next frame; await it rather than read it)
    await waitFor(() => expect(viewport.getAttribute('data-scrollable')).not.toContain('end'))
  })

  it('never flashes the catch-up button while pinned — appends keep it inert', async () => {
    // The primitive's edge state flickers "end scrollable" for a frame on
    // every append while pinned; the button must not appear for a frame
    // (the operator: "it flashes the scroll to bottom button").
    const view = mountRigged(baseLines)
    const button = view.container.querySelector('[data-slot="message-scroller-button"]')!
    await stickTo(view, [...baseLines, { kind: 'final', body: 'one' }])
    await stickTo(view, [...baseLines, { kind: 'final', body: 'one' }, { kind: 'final', body: 'two' }])
    await stickTo(view, [...baseLines, { kind: 'final', body: 'one' }, { kind: 'final', body: 'two' }, { kind: 'final', body: 'three' }])
    await act(async () => {
      await new Promise((r) => setTimeout(r, 300))
    })
    expect(button.getAttribute('data-active')).toBe('false')
    expect(button.hasAttribute('inert')).toBe(true)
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
