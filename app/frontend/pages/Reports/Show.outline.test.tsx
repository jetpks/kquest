import { act, fireEvent, render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { GradeWord, Outline, OutlineSection, ReportView, SharedProps } from '@/types'

// The Reports page's OUTLINE tab (I49 `contracted-outline`; BRIEF §3, §6 L22;
// §S9.3, §S9.6, AC9): the quest's contracted outline — the question tree with
// every unary chain contracted to its deepest question — rendered by the ONE
// `components/Outline.tsx` from the server's `outline` prop.
//
// THE FIXTURE IS DELIBERATELY NOT DERIVABLE FROM ITSELF, because the property
// under test is that the page derives NOTHING: a question section at
// `address: "7.3"` / `level: 2` whose own `parent_address` is "7" while its
// branch chapter is at position 2 (a tree cannot produce that pair), a
// `kind: "question"` row that claims its θ is `set_on: "chapter"`,
// `inherited: false` (the machine says every question section is inherited —
// the page must not "correct" it), rows in an order no address sort would
// yield, and `totals.sections` (9) that is not `sections.length + more` (7).
// A page that sorted, re-nested, re-derived the counts or recomputed θ fails
// every assertion below.
const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))
vi.mock('@/layouts/AppLayout', () => ({ default: ({ children }: { children?: ReactNode }) => <div>{children}</div> }))

import Show from './Show'

// §S5.5's frozen sentences, byte for byte — the server says the words and the
// page renders them; the tab must not paraphrase one of them.
const labels = {
  sections: 'each surviving question is a section — the question tree with every unary chain contracted to its deepest question (BRIEF §6 L22)',
  coverage: "a section's content is the closure state of its own questions on the graph (frontier_entries.state): settled = every question closed, partial = some, fresh = none — a question-graph PROXY for per-section acceptance, which is V4's (BRIEF §6 L24), not a draft count",
  warrant: 'claim-level warrant rides at the CHAPTER: a claim attaches to a chapter (claims.built_for_chapter_id, chapter_claims), never to a question — a per-section claim count would be a fabrication until V4 gives sections their own state',
  map: 'questions whose branch stands beside no chapter are the map (BRIEF §3) — not owed, and not sections',
}

const branch = { position: 2, title: 'The two proof structures', state: 'active' as const }

const sections: OutlineSection[] = [
  {
    address: '2', level: 1, parent_address: null, kind: 'chapter', title: 'The two proof structures',
    chapter: branch, chain: [], section: 'partial', open: 0, closed: 0,
    theta: { value: 'depth', set_by: 'operator', reason: 'the operator chose depth here', set_on: 'chapter', inherited: false },
    warrant: { claims: 3, terminal: 2, path_closed: 1, open: 0 },
  },
  {
    // not derivable: address 7.3 / level 2 under a chapter at position 2
    address: '7.3', level: 2, parent_address: '7', kind: 'question',
    title: 'Which transmission channels count', chapter: branch,
    chain: [
      { question_seq: 4, state: 'open', depth: 1, expansion_kind: null },
      { question_seq: 5, state: 'closed', depth: 2, expansion_kind: 'refinement' },
      { question_seq: 7, state: 'open', depth: 3, expansion_kind: 'aspect' },
    ],
    section: 'partial', open: 2, closed: 1,
    // not derivable EITHER: a question row owning its θ
    theta: { value: 'depth', set_by: 'model', reason: 'the descent is narrow', set_on: 'chapter', inherited: false },
    warrant: null,
  },
  {
    address: '2.1.1', level: 3, parent_address: '2.1', kind: 'question', title: 'The narrower form',
    chapter: branch,
    chain: [{ question_seq: 9, state: 'closed', depth: 4, expansion_kind: 'rival' }],
    section: 'settled', open: 0, closed: 1,
    theta: { value: 'breadth', set_by: 'model', reason: null, set_on: 'chapter', inherited: true },
    warrant: null,
  },
  {
    address: '2.2', level: 2, parent_address: '2', kind: 'question', title: 'The second branch',
    chapter: branch,
    chain: [{ question_seq: 11, state: 'open', depth: 2, expansion_kind: null }],
    section: 'fresh', open: 1, closed: 0,
    theta: { value: 'balanced', set_by: 'operator', reason: null, set_on: 'quest', inherited: true },
    warrant: null,
  },
]

const outline: Outline = {
  quest_id: 'q1', cap: 200, sections, more: 3, map: { open: 4 },
  totals: { sections: 9, settled: 1, partial: 2, fresh: 6, owed: 5, with_content: 3, out_of_scope: 2 },
  label: labels,
}

const vocabulary: GradeWord[] = [{ grade: 'established', label: 'established', reading: 'terminal, anchored once' }]
const zero = { established: 0, 'independent-attested': 0, 'single-source': 0, circular: 0, synthesis: 0, residual: 0, open: 0 }
const view: ReportView = {
  vocabulary, voice: 'a warranted view of the graph', totals: { ...zero, established: 1 }, claims: 1,
  chapters: [], default_tab: 'report',
}
const base = {
  versions: { rows: [], requested: 0, cap: 50, existed: 0 },
  standing: null as unknown,
  citations: [], binding_index: [], import_manifest: [],
  staleness: { stale: false, pinned_fingerprint: null, live_fingerprint: 'b' },
  stop_markers: [],
  view,
}

function renderPage(page: Record<string, unknown> = {}) {
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Show />)
}

// Radix's tabs switch on mousedown (left button) or on focus — jsdom has no
// pointer events; the landed Show.view.test.tsx helper.
function switchTo(container: HTMLElement, tab: string) {
  const trigger = container.querySelector(`[data-testid="tab-${tab}"]`) as HTMLElement
  act(() => {
    fireEvent.mouseDown(trigger, { button: 0 })
    trigger.focus()
  })
}

function rows(container: HTMLElement) {
  return Array.from(container.querySelectorAll<HTMLElement>('[data-testid="outline-report-section"]'))
}

describe('Reports/Show — the outline tab (I49)', () => {
  it('the third tab exists and carries the one component, mounted with the report testId', () => {
    const { container } = renderPage({ outline })
    const triggers = Array.from(container.querySelectorAll('[data-testid^="tab-"]'))
      .map((t) => t.getAttribute('data-testid'))
      .filter((id) => !id!.endsWith('-content'))
    expect(triggers).toEqual(['tab-report', 'tab-view', 'tab-outline'])
    switchTo(container, 'outline')
    const content = container.querySelector('[data-testid="tab-outline-content"]')!
    expect(content.getAttribute('data-state')).toBe('active')
    // the shared testid contract: the component's whole vocabulary, prefixed
    expect(content.querySelector('[data-testid="outline-report"]')).not.toBeNull()
    for (const suffix of ['totals', 'map', 'section', 'theta', 'chain', 'warrant', 'more']) {
      expect(content.querySelectorAll(`[data-testid="outline-report-${suffix}"]`).length,
             `outline-report-${suffix}`).toBeGreaterThan(0)
    }
  })

  it('renders the document in the server\'s array order, with every cell verbatim', () => {
    const { container } = renderPage({ outline })
    switchTo(container, 'outline')
    const all = rows(container)
    expect(all.map((r) => r.getAttribute('data-address'))).toEqual(['2', '7.3', '2.1.1', '2.2'])
    expect(all.map((r) => r.getAttribute('data-level'))).toEqual(['1', '2', '3', '2'])
    expect(all.map((r) => r.getAttribute('data-kind'))).toEqual(['chapter', 'question', 'question', 'question'])
    expect(all.map((r) => r.getAttribute('data-section'))).toEqual(['partial', 'partial', 'settled', 'fresh'])
    // indentation comes from `level` ALONE — never from the address's length
    expect(all.map((r) => r.style.paddingLeft)).toEqual(['0px', '12px', '24px', '12px'])
    // the titles and the section words are the server's, in the server's order
    expect(all[1].textContent).toContain('7.3')
    expect(all[1].textContent).toContain('Which transmission channels count')
    expect(all[2].textContent).toContain('settled')
    expect(all[3].textContent).toContain('fresh')
  })

  it('the θ badge is visibly distinct for inherited vs set — in the copy and in the data-* it carries', () => {
    const { container } = renderPage({ outline })
    switchTo(container, 'outline')
    const badges = Array.from(container.querySelectorAll('[data-testid="outline-report-theta"]'))
    expect(badges.map((b) => b.getAttribute('data-theta'))).toEqual(['depth', 'depth', 'breadth', 'balanced'])
    expect(badges.map((b) => b.getAttribute('data-theta-inherited'))).toEqual(['false', 'false', 'true', 'true'])
    expect(badges.map((b) => b.getAttribute('data-theta-set-on'))).toEqual(['chapter', 'chapter', 'chapter', 'quest'])
    // the two copy forms, and the second variant that keeps the distinction
    // from resting on colour alone
    expect(badges[0].textContent).toBe('θ depth · set here by operator')
    expect(badges[1].textContent).toBe('θ depth · set here by model')
    expect(badges[2].textContent).toBe('θ breadth · inherited from the chapter (model)')
    expect(badges[3].textContent).toBe('θ balanced · inherited from the quest (operator)')
    expect(badges[0].getAttribute('data-variant')).toBe('outline')
    expect(badges[2].getAttribute('data-variant')).toBe('secondary')
  })

  it('a contracted chain renders its summary; a one-step chain renders none', () => {
    const { container } = renderPage({ outline })
    switchTo(container, 'outline')
    const chains = Array.from(container.querySelectorAll('[data-testid="outline-report-chain"]'))
    expect(chains.length).toBe(1)
    expect(chains[0].textContent).toBe('3 questions contracted: Q4 → Q5 → Q7')
  })

  it("a chapter's warrant renders its four numbers with the limit on the surface", () => {
    const { container } = renderPage({ outline })
    switchTo(container, 'outline')
    const warrants = Array.from(container.querySelectorAll('[data-testid="outline-report-warrant"]'))
    expect(warrants.length).toBe(1)
    expect(warrants[0].textContent).toBe(
      '3 claims · 2 warranted · 1 closed by derivation · 0 open paths' + labels.warrant)
    // a question section carries none (a claim attaches to a chapter, never to a question)
    expect(rows(container)[1].querySelector('[data-testid="outline-report-warrant"]')).toBeNull()
  })

  it('the totals and map lines render the server\'s numbers and the server\'s words', () => {
    const { container } = renderPage({ outline })
    switchTo(container, 'outline')
    const totals = container.querySelector('[data-testid="outline-report-totals"]')!
    expect(totals.textContent).toContain('9 sections · 5 owed · 3 with content · 2 out of scope')
    expect(totals.textContent).toContain(labels.coverage)
    const map = container.querySelector('[data-testid="outline-report-map"]')!
    expect(map.textContent).toContain('4 open on the map')
    expect(map.textContent).toContain(labels.map)
    expect(container.querySelector('[data-testid="outline-report"]')!.textContent).toContain(labels.sections)
    // "out of scope" appears only when the server counts some
    const none = renderPage({ outline: { ...outline, totals: { ...outline.totals, out_of_scope: 0 } } })
    switchTo(none.container, 'outline')
    expect(none.container.querySelector('[data-testid="outline-report-totals"]')!.textContent)
      .not.toContain('out of scope')
  })

  it('more > 0 shows the honest caption, and the caption is the server\'s total — not arithmetic done here', () => {
    const { container } = renderPage({ outline })
    switchTo(container, 'outline')
    expect(container.querySelector('[data-testid="outline-report-more"]')!.textContent)
      .toBe('showing 4 of 9 sections')
    const uncapped = renderPage({ outline: { ...outline, more: 0 } })
    switchTo(uncapped.container, 'outline')
    expect(uncapped.container.querySelector('[data-testid="outline-report-more"]')).toBeNull()
  })

  it('an empty payload renders the empty state — a different fact from an absent prop', () => {
    const { container } = renderPage({ outline: { ...outline, sections: [], more: 0, totals: { ...outline.totals, sections: 0 } } })
    switchTo(container, 'outline')
    expect(container.querySelector('[data-testid="outline-report-empty"]')!.textContent)
      .toBe('no chapters yet — the skeleton is empty; the outline appears when the briefing stages chapters')
    expect(container.querySelector('[data-testid="outline-report-absent"]')).toBeNull()
    expect(rows(container).length).toBe(0)
  })

  it('a payload with no outline renders the absent state instead of throwing', () => {
    const { container } = renderPage()
    switchTo(container, 'outline')
    expect(container.querySelector('[data-testid="outline-report-absent"]')!.textContent)
      .toBe('the outline was not supplied by the server')
    expect(container.querySelector('[data-testid="outline-report-empty"]')).toBeNull()
    expect(container.querySelector('[data-testid="outline-report-totals"]')).toBeNull()
  })
})
