import { act, fireEvent, render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type {
  Baseline,
  BoundOutline,
  GradeWord,
  Outline,
  OutlineSection,
  PromiseDelta,
  ReportView,
  SharedProps,
} from '@/types'

// THE FROZEN ARTIFACTS ON THE REPORT PAGE (I55 `frozen-artifact`; AC8, §S6,
// §S10): the promise line, the `outline as bound` link on every version row,
// the frozen Outline tab read FROM THE ARTIFACT, and the named difference
// between the promise and the live outline.
//
// THE FIXTURE IS NOT DERIVABLE FROM ITSELF, on purpose. `promise.appeared` names
// a chapter the live payload does not contain and `promise.retired` names one the
// promise does not; `bound_outline.outline` carries sections the live `outline`
// does not have, in an order no sort would produce, with a `totals.sections` that
// is not `sections.length + more`. A page that compared, counted, sorted or
// recomputed anything fails every assertion below — which is the property: the
// server says the words and the numbers, and the page renders them verbatim.
const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))
vi.mock('@/layouts/AppLayout', () => ({ default: ({ children }: { children?: ReactNode }) => <div>{children}</div> }))

import Show from './Show'

// The server's sentences, byte for byte (Kquest::Queries::ReportBaseline's and
// Kquest::Queries::FrozenOutline's frozen constants). The page must not
// paraphrase one of them.
const MISSING_OBJECT_SENTENCE =
  'the baseline record exists but its object is missing at reports/quest-abc/v000-baseline-xyz.md — a Finalize that lands without its artifact is corruption, not a pre-entry quest'
const PROMISE_SENTENCE =
  'compared by chapter TITLE: a chapter added since Finalize is scope the promise did not include; a chapter that is gone was retired — a renamed chapter reads as one retired and one appeared. The promise is frozen; the map is not.'

const branch = { position: 3, title: 'The branch the artifact named', state: 'active' as const }

const frozenSection: OutlineSection = {
  address: '9.4',
  level: 2,
  parent_address: '9',
  kind: 'question',
  title: 'A need no live outline has',
  chapter: branch,
  chain: [{ question_seq: 12, state: 'closed', depth: 2, expansion_kind: 'rival' }],
  section: 'settled',
  open: 0,
  closed: 1,
  theta: { value: 'breadth', set_by: 'model', reason: null, set_on: 'quest', inherited: true },
  warrant: null,
}

const frozenOutline: Outline = {
  quest_id: 'q1',
  cap: 200,
  sections: [frozenSection],
  more: 5,
  map: { open: 2 },
  totals: { sections: 11, settled: 4, partial: 3, fresh: 4, owed: 7, with_content: 7, out_of_scope: 0 },
  label: {
    sections: 'each surviving question is a section — the question tree with every unary chain contracted to its deepest question (BRIEF §6 L22)',
    coverage: 'a section\u2019s content is the closure state of its own questions on the graph',
    warrant: 'claim-level warrant rides at the CHAPTER',
    map: 'questions whose branch stands beside no chapter are the map (BRIEF \u00a73)',
  },
}

const liveOutline: Outline = {
  ...frozenOutline,
  sections: [{ ...frozenSection, address: '1', level: 1, kind: 'chapter', title: 'The live chapter', chain: [] }],
  more: 0,
  totals: { ...frozenOutline.totals, sections: 1 },
}

const bound: BoundOutline = {
  version_seq: 7,
  present: true,
  reason: null,
  sentence: null,
  outline: frozenOutline,
}

const promise: PromiseDelta = {
  // neither list is derivable from the two payloads above
  appeared: ['a chapter the promise never had'],
  retired: ['a chapter the live tree never had'],
  identical: false,
  sentence: PROMISE_SENTENCE,
}

const baseline: Baseline = {
  present: true,
  reason: null,
  sentence: null,
  id: 'baseline-GmAkZ77EVC',
  uri: 'kq:quest-HTEJb6Fo9a:baseline-GmAkZ77EVC',
  download_url: '/quests/q1/report/baseline',
  created_at: '2026-12-07 03:00:00 -0700',
}

const rows = [
  {
    id: 'report-BMDJRyJBF1',
    version_seq: 7,
    standing: true,
    bound_at: '2026-12-07',
    binding_pass: 'i02-9/i14',
    model: 'test-model',
    quest_fingerprint: 'a'.repeat(64),
    body_url: '/quests/q1/report/versions/7/body',
    uri: 'kq:quest-HTEJb6Fo9a:report-BMDJRyJBF1',
    outline_url: '/quests/q1/report?version=7',
  },
]

// The server declares the tabs (the landed page renders them only when `view`
// comes with it); the view's own cells are the landed fixture's shape and are
// not what this file is about.
const vocabulary: GradeWord[] = [{ grade: 'established', label: 'established', reading: 'terminal, anchored once' }]
const zero = { established: 0, 'independent-attested': 0, 'single-source': 0, circular: 0, synthesis: 0, residual: 0, open: 0 }
const view: ReportView = {
  vocabulary,
  voice: 'a warranted view of the graph',
  totals: { ...zero, established: 1 },
  claims: 1,
  chapters: [],
  default_tab: 'report',
}

const base = {
  versions: { rows, requested: 1, cap: 50, existed: 1 },
  standing: rows[0],
  citations: [],
  binding_index: [],
  import_manifest: [],
  staleness: { stale: false, pinned_fingerprint: null, live_fingerprint: 'b' },
  stop_markers: [],
  view,
  outline: liveOutline,
}

function renderPage(page: Record<string, unknown> = {}) {
  // The page reads the quest id off `location.pathname` (the landed pattern); on a
  // real report URL that is the quest's uuid, so the fixture stands on one too.
  window.history.replaceState({}, '', '/quests/q1/report')
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Show />)
}

// Radix's tabs switch on mousedown (left button) or on focus — jsdom has no
// pointer events; the landed Show.outline.test.tsx helper, verbatim.
function switchTo(container: HTMLElement, tab: string) {
  const trigger = container.querySelector(`[data-testid="tab-${tab}"]`) as HTMLElement
  act(() => {
    fireEvent.mouseDown(trigger, { button: 0 })
    trigger.focus()
  })
}

describe('Reports/Show — the promise and the frozen outline (I55)', () => {
  it('the version chain leads with the promise: its handle, its date and its download door', () => {
    const { container } = renderPage({ baseline })
    const line = container.querySelector('[data-testid="baseline-row"]')!
    expect(line.textContent).toContain('v000')
    expect(line.textContent).toContain('the promise')
    expect(line.textContent).toContain('kq:quest-HTEJb6Fo9a:baseline-GmAkZ77EVC')
    expect(line.textContent).toContain('2026-12-07 03:00:00 -0700')
    expect(line.getAttribute('data-baseline-id')).toBe('baseline-GmAkZ77EVC')
    const download = Array.from(line.querySelectorAll('a')).map((a) => a.getAttribute('href'))
    expect(download).toContain('/quests/q1/report/baseline')
    // the promise line stands BEFORE the version rows
    const chain = container.querySelector('[data-testid="version-chain"]')!
    expect(chain.textContent!.indexOf('the promise')).toBeLessThan(chain.textContent!.indexOf('v7'))
  })

  it('a missing promise renders the server\'s sentence, never an empty row', () => {
    const { container } = renderPage({
      baseline: { ...baseline, present: false, reason: 'missing_object', sentence: MISSING_OBJECT_SENTENCE, id: null, uri: null, download_url: null, created_at: null },
    })
    const absent = container.querySelector('[data-testid="baseline-absent"]')!
    expect(absent.textContent).toBe(MISSING_OBJECT_SENTENCE)
    expect(absent.getAttribute('data-reason')).toBe('missing_object')
    expect(container.querySelector('[data-testid="baseline-row"]')).toBeNull()
  })

  it('every version row carries its `outline as bound` link, from the server\'s url', () => {
    const { container } = renderPage()
    const links = Array.from(container.querySelectorAll('[data-testid="outline-as-bound-link"]'))
    expect(links.map((a) => a.getAttribute('href'))).toEqual(['/quests/q1/report?version=7'])
    expect(links[0].textContent).toBe('outline as bound')
    // a landed-shaped row without the url adds no link (the base render, untouched)
    const bare = renderPage({
      versions: { rows: [{ ...rows[0], outline_url: undefined }], requested: 1, cap: 50, existed: 1 },
    })
    expect(bare.container.querySelector('[data-testid="outline-as-bound-link"]')).toBeNull()
  })

  it('`?version=N` renders the ARTIFACT\'s outline under the server\'s own line', () => {
    const { container } = renderPage({ bound_outline: bound })
    switchTo(container, 'outline')
    expect(container.querySelector('[data-testid="outline-frozen-line"]')!.textContent)
      .toBe('as bound at v7 — read from the artifact, not the tree')
    expect(container.querySelector('[data-testid="outline-live-link"]')!.getAttribute('href'))
      .toBe('/quests/q1/report')
    const section = container.querySelector('[data-testid="outline-report-section"]')!
    expect(section.getAttribute('data-address')).toBe('9.4')
    expect(section.textContent).toContain('A need no live outline has')
    // the SERVER's numbers, not the section count
    expect(container.querySelector('[data-testid="outline-report-totals"]')!.textContent)
      .toContain('11 sections')
    expect(container.querySelector('[data-testid="outline-report-more"]')!.textContent)
      .toBe('showing 1 of 11 sections')
    expect(container.querySelector('[data-testid="outline-frozen"]')).not.toBeNull()
    // the live tab is still there beside it — the frozen tab is a VIEW, not a replacement
    expect(container.querySelector('[data-testid="tab-report"]')).not.toBeNull()
  })

  it('a version with no region says so and NEVER falls back to the live outline', () => {
    const { container } = renderPage({
      bound_outline: { version_seq: 3, present: false, reason: 'pre_artifact', sentence: 'no outline in version 3 — it was bound before the artifact carried one', outline: null },
    })
    switchTo(container, 'outline')
    const absent = container.querySelector('[data-testid="outline-frozen-absent"]')!
    expect(absent.textContent).toContain('no outline in version 3 — it was bound before the artifact carried one')
    expect(absent.getAttribute('data-reason')).toBe('pre_artifact')
    // the lie this guards against: a frozen tab rendering the tree
    expect(container.querySelector('[data-testid="outline-report"]')).toBeNull()
    expect(container.querySelector('[data-testid="outline-report-section"]')).toBeNull()
    expect(container.querySelector('[data-testid="outline-live-link"]')).not.toBeNull()
  })

  it('the promise\'s difference is named under the live outline, in the server\'s words', () => {
    const { container } = renderPage({ promise })
    switchTo(container, 'outline')
    const delta = container.querySelector('[data-testid="promise-delta"]')!
    expect(delta.querySelector('[data-testid="promise-sentence"]')!.textContent).toBe(PROMISE_SENTENCE)
    expect(delta.querySelector('[data-testid="promise-appeared"]')!.textContent)
      .toBe('appeared: a chapter the promise never had')
    expect(delta.querySelector('[data-testid="promise-retired"]')!.textContent)
      .toBe('retired: a chapter the live tree never had')
    expect(delta.querySelector('[data-testid="promise-identical"]')).toBeNull()
    // the live outline itself is still the live payload
    expect(container.querySelector('[data-testid="outline-report-section"]')!.getAttribute('data-address'))
      .toBe('1')
  })

  it('an unchanged tree reads identical, and no promise reads nothing extra', () => {
    const unchanged = renderPage({
      promise: { appeared: [], retired: [], identical: true, sentence: PROMISE_SENTENCE },
    })
    switchTo(unchanged.container, 'outline')
    expect(unchanged.container.querySelector('[data-testid="promise-identical"]')).not.toBeNull()
    expect(unchanged.container.querySelector('[data-testid="promise-appeared"]')).toBeNull()
    expect(unchanged.container.querySelector('[data-testid="promise-retired"]')).toBeNull()
    expect(unchanged.container.querySelector('[data-testid="promise-sentence"]')!.textContent)
      .toBe(PROMISE_SENTENCE)

    const bare = renderPage()
    switchTo(bare.container, 'outline')
    expect(bare.container.querySelector('[data-testid="promise-delta"]')).toBeNull()
    expect(bare.container.querySelector('[data-testid="outline-report"]')).not.toBeNull()
  })
})
