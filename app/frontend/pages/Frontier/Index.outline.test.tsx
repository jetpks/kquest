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

// ── THE SECTION-STATE BADGES (I65 `ladder-assembly` §S2.9; AC15) ──────────
// The outline rows gain ONE badge each from the `section_states` prop (the
// ONE coverage payload's rows as {address => {state, escalated}}) — the
// payload's own word, `escalated` where the flag stands, never re-worded —
// and a payload without the map renders the landed badge-less rows
// byte-for-byte. The map covers QUESTION addresses only: a chapter row (the
// grouping) never carries a badge. Loading is not reachable (a server prop);
// the absent map is the error/empty arm's input, said by rendering nothing.
describe('Frontier/Index — the section-state badges (I65)', () => {
  it('a drafted row’s badge is the payload’s word, beside the θ badge, deriving nothing', () => {
    const { container } = renderPage({ outline, section_states: { '7.3': { state: 'drafted', escalated: false } } })
    const rows = Array.from(container.querySelectorAll('[data-testid="outline-frontier-section"]'))
    const badge = rows[1].querySelector('[data-testid="outline-frontier-state"]')!
    expect(badge.textContent).toBe('drafted')
    expect(badge.getAttribute('data-state')).toBe('drafted')
    expect(badge.getAttribute('data-escalated')).toBe('false')
    expect(badge.getAttribute('data-variant')).toBe('outline')
    // the row still carries its landed cells, badge inside it
    expect(rows[1].textContent).toContain('7.3')
    expect(rows[1].querySelector('[data-testid="outline-frontier-theta"]')).not.toBeNull()
  })

  it('an accepted row’s badge reads accepted — and an undrafted row’s word rides verbatim, never re-worded', () => {
    const { container } = renderPage({
      outline,
      section_states: { '2.2': { state: 'accepted', escalated: false }, '7.3': { state: 'undrafted', escalated: false } },
    })
    const rows = Array.from(container.querySelectorAll('[data-testid="outline-frontier-section"]'))
    const accepted = rows[2].querySelector('[data-testid="outline-frontier-state"]')!
    expect(accepted.textContent).toBe('accepted')
    expect(accepted.getAttribute('data-state')).toBe('accepted')
    expect(accepted.getAttribute('data-variant')).toBe('secondary')
    const undrafted = rows[1].querySelector('[data-testid="outline-frontier-state"]')!
    expect(undrafted.textContent).toBe('undrafted')
    expect(undrafted.getAttribute('data-state')).toBe('undrafted')
  })

  it('an escalated row’s badge reads escalated — the flag rides beside the state, never folded into it', () => {
    const { container } = renderPage({ outline, section_states: { '7.3': { state: 'drafted', escalated: true } } })
    const rows = Array.from(container.querySelectorAll('[data-testid="outline-frontier-section"]'))
    const badge = rows[1].querySelector('[data-testid="outline-frontier-state"]')!
    expect(badge.textContent).toBe('escalated')
    expect(badge.getAttribute('data-state')).toBe('drafted')
    expect(badge.getAttribute('data-escalated')).toBe('true')
    expect(badge.getAttribute('data-variant')).toBe('destructive')
  })

  it('a chapter row never carries a badge (the grouping is not a state), and rows outside the map ride bare', () => {
    const { container } = renderPage({
      outline,
      section_states: { '7.3': { state: 'drafted', escalated: false }, '2.2': { state: 'accepted', escalated: false } },
    })
    const rows = Array.from(container.querySelectorAll('[data-testid="outline-frontier-section"]'))
    // row 0 is the CHAPTER '2' — section_states covers questions only
    expect(rows[0].getAttribute('data-kind')).toBe('chapter')
    expect(rows[0].querySelector('[data-testid="outline-frontier-state"]')).toBeNull()
  })

  it('no section_states → no badge anywhere: the landed rendering is byte-identical', () => {
    const absent = renderPage({ outline })
    expect(absent.container.querySelector('[data-testid="outline-frontier-state"]')).toBeNull()
    // the rows themselves are the landed render — address, title, θ, section word
    const rows = Array.from(absent.container.querySelectorAll('[data-testid="outline-frontier-section"]'))
    expect(rows).toHaveLength(3)
    expect(rows[1].textContent).toContain('Which transmission channels count')
    absent.unmount()
    // the page still renders under a payload that never carried the prop
    const bare = renderPage()
    expect(bare.container.querySelector('[data-testid="outline-panel"]')).not.toBeNull()
    expect(bare.container.querySelector('[data-testid="outline-frontier-state"]')).toBeNull()
  })
})

// ── STAGED PROPOSALS AND THE BLIND SPOT (I59 `rivals` §S2.3) ──────────────
// The page GAINS a staged-proposals badge in the header (the server's count,
// one link to the console's #proposals anchor) and the blind-spot line inside
// the outline panel — the payload's own cells in the payload's own order,
// never a sum the page takes. The badge sits OUTSIDE the panel: the landed
// read-only case above pins `a` absent inside it, and it must stay green.
describe('Frontier/Index — staged proposals and the blind spot (I59)', () => {
  // the page reads its quest id from location.pathname (trap measured at the
  // base: an unset path reads '/quests//console#proposals')
  const setQuestPath = () => window.history.replaceState({}, '', '/quests/q1/frontier')

  // deliberately NOT derivable (this file's own posture): the quest's pair
  // (4 of 11) is NOT the sections' sum (5 questions, 3 without) nor the map's;
  // the rows are in no sortable order; the badge's total (7) matches nothing
  // else on the page
  const blindSpot = {
    quest_id: 'q1',
    quest: { questions: 11, without_rival: 4, considered: 7 },
    sections: [
      { address: '2.2', kind: 'question', questions: 2, without_rival: 2 },
      { address: '2', kind: 'chapter', questions: 1, without_rival: 0 },
      { address: '7.3', kind: 'question', questions: 2, without_rival: 1 },
    ],
    map: { questions: 1, without_rival: 1 },
    whole_document: true,
    label: 'a question has a rival when a rival child of it is in scope (open or closed)',
  }

  it('the staged-proposals badge carries the server’s total and links to the console’s Proposals block', () => {
    setQuestPath()
    const { container } = renderPage({ staged_total: 7, blind_spot: blindSpot })
    const badge = container.querySelector('[data-testid="staged-proposals-badge"]') as HTMLAnchorElement
    expect(badge).not.toBeNull()
    expect(badge.getAttribute('href')).toBe('/quests/q1/console#proposals')
    expect(badge.getAttribute('data-total')).toBe('7')
    expect(badge.textContent).toBe('7 proposed — review and dispose on the console')
    // OUTSIDE the read-only outline panel — the panel still carries no anchor
    expect(panel(container).querySelector('a')).toBeNull()
    expect(panel(container).contains(badge)).toBe(false)
    // and the landed read-only pin re-reads green with the line mounted
    expect(panel(container).querySelector('form, input, button, select, textarea, a')).toBeNull()
  })

  it('no badge when nothing is staged, and no number is invented when the prop is absent', () => {
    setQuestPath()
    const nothing = renderPage({ staged_total: 0, blind_spot: blindSpot })
    expect(nothing.container.querySelector('[data-testid="staged-proposals-badge"]')).toBeNull()
    nothing.unmount()
    // BOTH props absent (an older payload): no badge, no blind-spot line, no
    // invented number — the page renders neither
    const absent = renderPage()
    expect(absent.container.querySelector('[data-testid="staged-proposals-badge"]')).toBeNull()
    expect(absent.container.querySelector('[data-testid="blind-spot"]')).toBeNull()
    expect(absent.container.querySelector('[data-testid="blind-spot-headline"]')).toBeNull()
    expect(absent.container.textContent).not.toContain('questions have no rival')
    expect(absent.container.textContent).not.toContain('proposed — review and dispose')
  })

  it('the blind spot is the payload’s — the headline, the per-section rows in the server’s order, the map — never a sum the page takes', () => {
    setQuestPath()
    const { container } = renderPage({ blind_spot: blindSpot })
    const line = container.querySelector('[data-testid="blind-spot"]')!
    expect(line).not.toBeNull()
    expect(line.getAttribute('data-without-rival')).toBe('4')
    expect(line.getAttribute('data-questions')).toBe('11')
    // THE HEADLINE IS THE PAYLOAD'S PAIR — 4 of 11, not the rows' sum
    // (3 of 5) and not the map's
    expect(line.querySelector('[data-testid="blind-spot-headline"]')!.textContent)
      .toBe('4 of 11 questions have no rival')
    // the per-section rows ride in the SERVER's order, then the map's row —
    // every cell the payload's own
    const rows = Array.from(line.querySelectorAll('[data-testid="blind-spot-section"]'))
    expect(rows.map((r) => r.getAttribute('data-address'))).toEqual(['2.2', '2', '7.3', 'map'])
    expect(rows.map((r) => r.getAttribute('data-without-rival'))).toEqual(['2', '0', '1', '1'])
    expect(rows.map((r) => r.getAttribute('data-questions'))).toEqual(['2', '1', '2', '1'])
    expect(rows[0].getAttribute('data-kind')).toBe('question')
    expect(rows[1].getAttribute('data-kind')).toBe('chapter')
    expect(rows[3].getAttribute('data-kind')).toBeNull()
    expect(rows[0].textContent).toBe('§2.2 — 2 of 2 questions have no rival')
    expect(rows[3].textContent).toBe('§map — 1 of 1 questions have no rival')
    // the line lives INSIDE the outline panel, above the document
    expect(panel(container).querySelector('[data-testid="blind-spot"]')).not.toBeNull()
  })
})
