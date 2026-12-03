import { act, fireEvent, render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { GradeWord, ReportView, SharedProps } from '@/types'

// The Reports page's VIEW tab (quest restructure stage 2, I22 `report-view`):
// the view rides BESIDE the prose report on the vendored Tabs — the server
// declares the default tab (the prose report when a version exists; the view
// when none does — the page detects nothing), the tab is WIRED (the operator
// switches and the view's content appears while the prose report's leaves
// it), the grade totals render the server's words in the server's order, the
// per-chapter line and the sample say "sampled N of M" (never silent
// truncation), a chapter with nothing warranted is an honest empty, and the
// trace-back pane is mounted for each sampled row. Without the `view` prop
// (no view from the server) the page is the landed render — no tabs at all.
const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))
vi.mock('@/layouts/AppLayout', () => ({ default: ({ children }: { children?: ReactNode }) => <div>{children}</div> }))

import Show, { gradeLine } from './Show'

const vocabulary: GradeWord[] = [
  { grade: 'established', label: 'established', reading: 'terminal, anchored once — a report of what the anchor says; read the anchor' },
  { grade: 'independent-attested', label: 'independent-attested', reading: 'two or more independent channels — the burden shifts to the denier' },
  { grade: 'single-source', label: 'single-source', reading: 'closed · one witness — withhold' },
  { grade: 'circular', label: 'circular', reading: 'the witnesses collapse to one — a declared dependence, not corroboration' },
  { grade: 'synthesis', label: 'synthesis', reading: 'coherence-warranted — comparative only; the rival set is named where one exists' },
  { grade: 'residual', label: 'residual', reading: 'recorded, not solved' },
  { grade: 'open', label: 'open', reading: 'not closed — on the queue' },
]
const zero = { established: 0, 'independent-attested': 0, 'single-source': 0, circular: 0, synthesis: 0, residual: 0, open: 0 }
const sampled = (seq: number) => ({
  claim_id: `k${seq}`, quest_seq: seq, text: `claim ${seq}`, grade: 'established' as const, terminal_type: 'primary-empirical',
  kind: null, channels: 1, sources: 1, leaf_channels: 0, own_channels: 1, rivals: 0, rival_set: [], path_closed: false,
  derived_arm: false, cosine: 0.5, why: 'established on 1 channel',
  spans: [{ evidence_id: `e${seq}`, relation: 'supports', reading: 'the span', source_id: 's1', source_urn: 'kb:src:AAAAAAAAA',
            byte_start: 16, byte_end: 24, snapshot_byte_count: 3584, via: 'own' }],
  spans_total: 1, spans_more: 0,
})
const view: ReportView = {
  vocabulary,
  voice: 'a warranted view of the graph, not a demonstration',
  totals: { ...zero, established: 224, 'independent-attested': 77, synthesis: 35, residual: 7 },
  claims: 343,
  chapters: [
    { id: 'c1', position: 1, title: 'Which fields study text-as-evidence', state: 'active', warranted: 20, sampled: 5,
      rows: [1, 2, 3, 4, 5].map(sampled), grades: { ...zero, established: 15, 'independent-attested': 6 } },
    { id: 'c2', position: 2, title: 'The empty one', state: 'further_work', warranted: 0, sampled: 0, rows: [], grades: zero },
  ],
  default_tab: 'report',
}
const base = {
  versions: { rows: [{ id: 'v1', version_seq: 2, standing: true, bound_at: '2026-11-24', binding_pass: 'pass-1', model: 'm',
                       quest_fingerprint: 'a', body_url: '/quests/q1/report/versions/2/body' }], requested: 1, cap: 50, existed: 1 },
  standing: null as unknown,
  citations: [], binding_index: [], import_manifest: [],
  staleness: { stale: false, pinned_fingerprint: null, live_fingerprint: 'b' },
  stop_markers: [],
}

function renderPage(page: Record<string, unknown> = {}) {
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  const merged = { ...base, ...page }
  merged.standing = merged.versions.rows[0]
  Object.assign(pageProps, merged)
  return render(<Show />)
}

// Radix's tabs switch on mousedown (left button) or on focus (automatic
// activation) — the keyboard/touch user's paths; jsdom has no pointer events.
function switchTo(container: HTMLElement, tab: 'view' | 'report') {
  const trigger = container.querySelector(`[data-testid="tab-${tab}"]`) as HTMLElement
  act(() => {
    fireEvent.mouseDown(trigger, { button: 0 })
    trigger.focus()
  })
}

// The vendored TabsContent keeps an inactive panel mounted and hides it by
// data-state (the I16 note in ui/tabs.tsx) — "shown" is data-state=active.
function shown(container: HTMLElement, testid: string) {
  const el = container.querySelector(`[data-testid="${testid}"]`)
  return el !== null && el.getAttribute('data-state') === 'active'
}

describe('Reports/Show — the view tab (I22)', () => {
  it('opens on the server-declared default tab: the prose report when a version exists', () => {
    const { container } = renderPage({ view })
    expect(container.querySelector('[data-testid="report-tabs"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="tab-report"]')!.getAttribute('data-state')).toBe('active')
    expect(container.querySelector('[data-testid="tab-report-content"]')!.textContent).toContain('download body')
    expect(shown(container, 'tab-report-content')).toBe(true)
    expect(shown(container, 'tab-view-content')).toBe(false)
  })

  it('opens on the view when the server declares it (a quest with no report) — detected by the server, not the page', () => {
    const { container } = renderPage({ view: { ...view, default_tab: 'view' },
                                       versions: { rows: [], requested: 0, cap: 50, existed: 0 } })
    expect(container.querySelector('[data-testid="tab-view"]')!.getAttribute('data-state')).toBe('active')
    expect(shown(container, 'tab-view-content')).toBe(true)
    expect(shown(container, 'tab-report-content')).toBe(false)
  })

  it('the tab is wired: switching to the view mounts it and unmounts the prose report', () => {
    const { container } = renderPage({ view })
    switchTo(container, 'view')
    expect(container.querySelector('[data-testid="tab-view"]')!.getAttribute('data-state')).toBe('active')
    expect(shown(container, 'tab-view-content')).toBe(true)
    expect(shown(container, 'tab-report-content')).toBe(false)
    switchTo(container, 'report')
    expect(shown(container, 'tab-view-content')).toBe(false)
    expect(shown(container, 'tab-report-content')).toBe(true)
    expect(container.querySelector('[data-testid="tab-report-content"]')!.textContent).toContain('Version chain')
  })

  it('renders the grade totals in the vocabulary order with the server words and the voice', () => {
    const { container } = renderPage({ view: { ...view, default_tab: 'view' }, versions: { rows: [], requested: 0, cap: 50, existed: 0 } })
    expect(container.querySelector('[data-testid="view-voice"]')!.textContent).toBe('a warranted view of the graph, not a demonstration')
    expect(container.querySelector('[data-testid="view-totals"]')!.textContent).toContain('The grades — 343 claims')
    const totals = Array.from(container.querySelectorAll('[data-testid="view-total"]'))
    expect(totals.map((t) => t.getAttribute('data-grade'))).toEqual(vocabulary.map((w) => w.grade))
    const established = totals.find((t) => t.getAttribute('data-grade') === 'established')!
    expect(established.textContent).toContain('established')
    expect(established.textContent).toContain('224')
    expect(established.textContent).toContain('read the anchor')
    const single = totals.find((t) => t.getAttribute('data-grade') === 'single-source')!
    expect(single.textContent).toContain('closed · one witness — withhold')
    expect(single.textContent).toContain('0')
  })

  it('renders each chapter with its grade line, "sampled N of M", and a trace-back pane per sampled row', () => {
    const { container } = renderPage({ view: { ...view, default_tab: 'view' }, versions: { rows: [], requested: 0, cap: 50, existed: 0 } })
    const chapters = container.querySelectorAll('[data-testid="view-chapter"]')
    expect(chapters.length).toBe(2)
    expect(chapters[0].textContent).toContain('1. Which fields study text-as-evidence')
    expect(chapters[0].querySelector('[data-testid="view-chapter-grades"]')!.textContent).toBe('grades: 15 established · 6 independent-attested')
    expect(chapters[0].querySelector('[data-testid="view-showing"]')!.textContent).toBe('sampled 5 of 20 warranted claims')
    expect(chapters[0].querySelectorAll('[data-testid="trace-back"]').length).toBe(5)
    expect(chapters[0].querySelectorAll('[data-testid="trace-span"]').length).toBe(5)
    expect(chapters[0].querySelector('[data-testid="trace-back"]')!.getAttribute('data-claim-seq')).toBe('1')
    expect(chapters[1].querySelector('[data-testid="view-sample-empty"]')!.textContent).toContain('no warranted claims linked under this chapter yet — 0 in the pool')
    expect(chapters[1].querySelector('[data-testid="view-chapter-grades"]')!.textContent).toBe('grades: no claims linked yet')
    expect(chapters[1].getAttribute('data-state')).toBe('further_work')
  })

  it('renders the chapters empty state when the quest has no chapters', () => {
    const { container } = renderPage({ view: { ...view, chapters: [], default_tab: 'view' }, versions: { rows: [], requested: 0, cap: 50, existed: 0 } })
    expect(container.querySelector('[data-testid="view-chapters-empty"]')!.textContent).toContain('No chapters yet')
  })

  it('without a view prop the page is the landed render — no tabs', () => {
    const { container } = renderPage()
    expect(container.querySelector('[data-testid="report-tabs"]')).toBeNull()
    expect(container.textContent).toContain('Version chain')
  })

  it('gradeLine keeps the vocabulary order and drops zero counts', () => {
    expect(gradeLine({ ...zero, synthesis: 2, established: 3 }, vocabulary)).toBe('3 established · 2 synthesis')
    expect(gradeLine(zero, vocabulary)).toBe('no claims linked yet')
  })
})
