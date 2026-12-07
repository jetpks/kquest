import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { Outline, OutlineSection, SharedProps } from '@/types'

// The Frontier page's OUTLINE PANEL (I49 `contracted-outline`; BRIEF §3, §6
// L22; §S9.4, §S9.6, AC9): the SAME document the Report page's Outline tab
// renders, from the same prop through the same `components/Outline.tsx` — the
// surface the operator will steer from, above the chapters it derives from,
// and READ-ONLY (the steer write is arc 2/3's; §S10 forbids a control here).
//
// The fixture is the report test's twin, and deliberately NOT derivable from
// itself for the same reason: a question section at `address: "7.3"` /
// `level: 2` whose branch chapter is at position 2, a `kind: "question"` row
// claiming `inherited: false, set_on: "chapter"` (the machine never produces
// it), rows in no sortable order, and `totals.sections` that is not
// `sections.length + more` — so a page that derived anything fails here.
const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))
vi.mock('@/layouts/AppLayout', () => ({ default: ({ children }: { children?: ReactNode }) => <div>{children}</div> }))

import Index from './Index'

// §S5.5's frozen sentences, byte for byte.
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
    address: '7.3', level: 2, parent_address: '7', kind: 'question',
    title: 'Which transmission channels count', chapter: branch,
    chain: [
      { question_seq: 4, state: 'open', depth: 1, expansion_kind: null },
      { question_seq: 5, state: 'closed', depth: 2, expansion_kind: 'refinement' },
      { question_seq: 7, state: 'open', depth: 3, expansion_kind: 'aspect' },
    ],
    section: 'partial', open: 2, closed: 1,
    theta: { value: 'depth', set_by: 'model', reason: 'the descent is narrow', set_on: 'chapter', inherited: false },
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

const chapters = [
  { id: 'c2', position: 2, title: 'The two proof structures', intent: null, state: 'active', source: 'operator',
    claims: 0, intended: 0, terminal: 0, path_closed: 0, open: 0, on_path_needs: [] },
]
const base = {
  listing: { rows: [], requested: 0, cap: 50, existed: 0 },
  mass: { open_entries: 0, mass: 0 },
  closure_classes: [], aging_bands: {}, filters: {},
  split: { open: 4, on_path: 0, filed: 4 },
  chapters,
}

function renderPage(page: Record<string, unknown> = {}) {
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Index />)
}

function panel(container: HTMLElement) {
  return container.querySelector('[data-testid="outline-panel"]')!
}

describe('Frontier/Index — the outline panel (I49)', () => {
  it('sits above the chapters it derives from: header → outline → map → skeleton', () => {
    const { container } = renderPage({ outline })
    const skeleton = container.querySelector('[data-testid="skeleton"]')!
    const split = container.querySelector('[data-testid="map-split"]')!
    expect(panel(container)).not.toBeNull()
    // the panel precedes both, and the map split precedes the skeleton
    expect(panel(container).compareDocumentPosition(split) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(split.compareDocumentPosition(skeleton) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
  })

  it('mounts the one component: the same testid vocabulary as the report page, from the same prop shape', () => {
    const { container } = renderPage({ outline })
    for (const suffix of ['totals', 'map', 'section', 'theta', 'chain', 'warrant', 'more']) {
      expect(container.querySelectorAll(`[data-testid="outline-frontier-${suffix}"]`).length,
             `outline-frontier-${suffix}`).toBeGreaterThan(0)
    }
    expect(container.querySelector('[data-testid="outline-frontier"]')!.textContent).toContain(labels.sections)
  })

  it('renders the document in the server\'s array order with every cell verbatim — the page derives nothing', () => {
    const { container } = renderPage({ outline })
    const rows = Array.from(container.querySelectorAll<HTMLElement>('[data-testid="outline-frontier-section"]'))
    expect(rows.map((r) => r.getAttribute('data-address'))).toEqual(['2', '7.3', '2.2'])
    expect(rows.map((r) => r.getAttribute('data-level'))).toEqual(['1', '2', '2'])
    expect(rows.map((r) => r.getAttribute('data-kind'))).toEqual(['chapter', 'question', 'question'])
    expect(rows.map((r) => r.getAttribute('data-section'))).toEqual(['partial', 'partial', 'fresh'])
    expect(rows.map((r) => r.style.paddingLeft)).toEqual(['0px', '12px', '12px'])
    expect(rows[1].textContent).toContain('7.3')
    expect(rows[1].textContent).toContain('Which transmission channels count')
  })

  it('the θ badge is visually distinct for inherited vs set on this surface too', () => {
    const { container } = renderPage({ outline })
    const badges = Array.from(container.querySelectorAll('[data-testid="outline-frontier-theta"]'))
    expect(badges.map((b) => b.getAttribute('data-theta-inherited'))).toEqual(['false', 'false', 'true'])
    expect(badges.map((b) => b.getAttribute('data-theta-set-on'))).toEqual(['chapter', 'chapter', 'quest'])
    expect(badges[0].textContent).toBe('θ depth · set here by operator')
    expect(badges[2].textContent).toBe('θ balanced · inherited from the quest (operator)')
    expect(badges[0].getAttribute('data-variant')).toBe('outline')
    expect(badges[2].getAttribute('data-variant')).toBe('secondary')
  })

  it('renders the contracted chain, the chapter warrant and the honest overflow caption', () => {
    const { container } = renderPage({ outline })
    expect(container.querySelector('[data-testid="outline-frontier-chain"]')!.textContent)
      .toBe('3 questions contracted: Q4 → Q5 → Q7')
    expect(container.querySelector('[data-testid="outline-frontier-warrant"]')!.textContent)
      .toBe('3 claims · 2 warranted · 1 closed by derivation · 0 open paths' + labels.warrant)
    expect(container.querySelector('[data-testid="outline-frontier-more"]')!.textContent)
      .toBe('showing 3 of 9 sections')
    expect(container.querySelector('[data-testid="outline-frontier-map"]')!.textContent)
      .toContain('4 open on the map')
  })

  it('is READ-ONLY: no control, no form, no steer button in the panel', () => {
    const { container } = renderPage({ outline })
    expect(panel(container).querySelector('form, input, button, select, textarea, a')).toBeNull()
  })

  it('an empty payload renders the empty state; a payload with no outline renders the absent state', () => {
    const empty = renderPage({ outline: { ...outline, sections: [], more: 0, totals: { ...outline.totals, sections: 0 } } })
    expect(empty.container.querySelector('[data-testid="outline-frontier-empty"]')!.textContent)
      .toBe('no chapters yet — the skeleton is empty; the outline appears when the briefing stages chapters')
    expect(empty.container.querySelector('[data-testid="outline-frontier-absent"]')).toBeNull()
    empty.unmount()
    const absent = renderPage()
    expect(absent.container.querySelector('[data-testid="outline-frontier-absent"]')!.textContent)
      .toBe('the outline was not supplied by the server')
    expect(absent.container.querySelector('[data-testid="outline-frontier-empty"]')).toBeNull()
    // the page still renders under a payload that never carried the prop
    expect(absent.container.querySelector('[data-testid="skeleton"]')).not.toBeNull()
  })
})
