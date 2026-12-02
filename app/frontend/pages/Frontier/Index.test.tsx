import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { SharedProps } from '@/types'

const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import Index, { fileableChapters } from './Index'

const base = {
  listing: {
    rows: [{ entry_id: 'e1', claim_seq: 1, need: 'a primary on X', uncertainty: 4, relevance: 5, mass: 20, opened_at: '' }],
    requested: 80, cap: 50, existed: 80,
  },
  mass: { open_entries: 7, mass: 21 },
  closure_classes: [{ state: 'closed', closure_type: 'fetch', n: 3 }],
  aging_bands: { under_1d: 1, '1d_to_7d': 2, '7d_to_30d': 3, over_30d: 1 },
  overhang: { surface: 'frontier', overhang: 40, capped_requests: 2 },
  filters: {},
}

function renderPage(page: Record<string, unknown> = {}) {
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Index />)
}

describe('Frontier/Index', () => {
  it('renders the mass fuse, the overhang badge, and the entries', () => {
    const { container } = renderPage()
    const text = container.textContent ?? ''
    expect(text).toContain('open 7 · mass 21')
    expect(text).toContain('overhang: 40')
    expect(text).toContain('K1')
    expect(text).toContain('a primary on X')
  })

  it('renders the hand-add form posting the I17 route with the csrf idiom', () => {
    const { container } = renderPage()
    const form = container.querySelector('[data-testid="hand-add-form"] form')!
    expect(form.getAttribute('action')).toBe('/quests//frontier/add')
    expect(form.querySelector('input[name="_csrf_token"]')).not.toBeNull()
    for (const name of ['claim', 'need', 'uncertainty', 'relevance']) {
      expect(form.querySelector(`input[name="${name}"]`)).not.toBeNull()
    }
  })

  it('surfaces "showing N of M" (never silent truncation)', () => {
    const { container } = renderPage()
    expect(container.textContent).toContain('showing 1 of 80')
  })

  it('links the CSV export and the server-side filters', () => {
    const { container } = renderPage()
    const hrefs = Array.from(container.querySelectorAll('a')).map((a) => a.getAttribute('href'))
    expect(hrefs).toContain('/quests//frontier.csv')
    expect(hrefs.some((h) => h?.includes('sort=age'))).toBe(true)
  })
})

describe('Frontier/Index — the map (stage 1 step 3)', () => {
  const chapters = [
    { id: 'c1', position: 1, title: 'Which fields study text-as-evidence', intent: 'the whole question', state: 'active', source: 'topic_questions[0]',
      claims: 3, intended: 1, terminal: 2, path_closed: 1, open: 0,
      on_path_needs: [{ entry_id: 'e9', claim_seq: 9, need: 'an adjacent question', uncertainty: 3, relevance: 4, mass: 12 }] },
    { id: 'c2', position: 2, title: 'The two proof structures', intent: null, state: 'further_work', source: 'operator',
      claims: 0, intended: 0, terminal: 0, path_closed: 0, open: 0, on_path_needs: [] },
    { id: 'c3', position: 3, title: 'A retired one', intent: null, state: 'retired', source: 'operator',
      claims: 2, intended: 2, terminal: 0, path_closed: 0, open: 2, on_path_needs: [] },
  ]
  const split = { open: 56, on_path: 1, filed: 55 }
  const listing = (row: Record<string, unknown>) => ({ rows: [row], requested: 1, cap: 50, existed: 1 })
  const beside = (c: HTMLDivElement) => ({
    trigger: c.querySelector('[role="combobox"]')!.textContent ?? '',
    value: (c.querySelector('[data-testid="file-beside-value"]') as HTMLInputElement).value,
    submit: c.querySelector('button[type="submit"]') as HTMLButtonElement,
    unfile: c.querySelector('[data-testid="unfile"]'),
  })

  it('renders the split: open · on-path · filed', () => {
    const { container } = renderPage({ split, chapters })
    const t = container.querySelector('[data-testid="map-split"]')!.textContent ?? ''
    expect(t).toContain('56 open')
    expect(t).toContain('1 on-path')
    expect(t).toContain('55 filed')
  })

  it('shows the empty-queue hint only while nothing is on-path', () => {
    const withHint = renderPage({ split: { open: 56, on_path: 0, filed: 56 }, chapters })
    expect(withHint.container.querySelector('[data-testid="split-hint"]')).not.toBeNull()
    withHint.unmount()
    const without = renderPage({ split, chapters })
    expect(without.container.querySelector('[data-testid="split-hint"]')).toBeNull()
  })

  it('renders the skeleton in order with each rollup, honest zeros, and state badges', () => {
    const { container } = renderPage({ split, chapters })
    const cards = container.querySelectorAll('[data-testid="chapter"]')
    expect(cards.length).toBe(3)
    expect(cards[0].textContent).toContain('1.')
    expect(cards[0].textContent).toContain('Which fields study text-as-evidence')
    expect(cards[0].querySelector('[data-testid="chapter-rollup"]')!.textContent)
      .toContain('3 linked · 1 intended · 2 terminal · 1 closed by derivation · 0 open · 1 on-path')
    expect(cards[0].getAttribute('data-state')).toBe('active')
    expect(cards[0].querySelector('[data-testid="chapter-state"]')).toBeNull()
    expect(cards[1].querySelector('[data-testid="chapter-rollup"]')!.textContent).toContain('no claims linked yet')
    expect(cards[1].querySelector('[data-testid="chapter-state"]')!.textContent).toBe('further work')
    expect(cards[0].textContent).toContain('the whole question')
  })

  it("lists a chapter's on-path needs beside it, each with a move/unfile control on that chapter", () => {
    const { container } = renderPage({ split, chapters })
    const needs = container.querySelector('[data-testid="chapter"] [data-testid="chapter-needs"]')!
    expect(needs.textContent).toContain('K9')
    expect(needs.textContent).toContain('an adjacent question')
    const fb = needs.querySelector('[data-testid="file-beside"]') as HTMLDivElement
    const b = beside(fb)
    expect(fb.getAttribute('data-current')).toBe('c1')
    expect(b.trigger).toContain('1. Which fields study text-as-evidence')
    expect(b.value).toBe('c1')
    expect(b.submit.textContent).toBe('move')
    expect(b.submit.disabled).toBe(false)
    expect(b.unfile).not.toBeNull()
  })

  it("lists a chapter's linked claims with provenance, closure, reason, and an unlink door", () => {
    const links = [
      { link_id: 'L1', claim_id: 'k1', claim_seq: 4, text: 'the chain figure is legitimate only where…', role: 'supporting', set_by: 'model',
        reason: 'report §2 footnote cites K4', cosine: 0.266, has_terminal: true, path_closed: false },
      { link_id: 'L2', claim_id: 'k2', claim_seq: 9, text: 'testimony vs argument asymmetry', role: 'supporting', set_by: 'model',
        reason: 'report §3', cosine: 0.31, has_terminal: false, path_closed: false },
      { link_id: 'L3', claim_id: 'k3', claim_seq: 11, text: 'transmission vs generation', role: 'intended', set_by: 'operator',
        reason: null, cosine: null, has_terminal: false, path_closed: true },
    ]
    const ch = [{ ...chapters[0], claims: 3, intended: 1, terminal: 1, path_closed: 1, open: 1, on_path_needs: [], links }]
    const { container } = renderPage({ split, chapters: ch })
    const list = container.querySelector('[data-testid="chapter-links"]')!
    expect(list.textContent).toContain('3 linked claims — review')
    const rows = list.querySelectorAll('[data-testid="chapter-link"]')
    expect(rows.length).toBe(3)
    expect(rows[0].textContent).toContain('K4')
    expect(rows[0].textContent).toContain('cos 0.27')
    expect(rows[0].textContent).toContain('terminal')
    expect(rows[0].textContent).toContain('proposed')
    expect(rows[0].querySelector('[data-testid="link-reason"]')!.textContent).toBe('report §2 footnote cites K4')
    expect(rows[0].getAttribute('data-set-by')).toBe('model')
    expect(rows[0].querySelector('[data-testid="unlink"] form, form[data-testid="unlink"]')!.getAttribute('action')).toBe('/quests//chapter_claims/L1/unlink')
    expect(rows[1].querySelector('[data-testid="link-open"]')).not.toBeNull()
    expect(rows[2].textContent).toContain('closed by derivation')
    expect(rows[2].textContent).not.toContain('proposed')
    expect(rows[2].textContent).not.toContain('cos')
  })

  it('renders the skeleton empty state when there are no chapters', () => {
    const { container } = renderPage({ chapters: [], split: { open: 3, on_path: 0, filed: 3 } })
    expect(container.querySelector('[data-testid="skeleton-empty"]')!.textContent).toContain('No chapters yet')
  })

  it('a filed entry: the Select is at its placeholder, nothing to submit, no unfile', () => {
    const { container } = renderPage({ split, chapters, listing: listing(
      { entry_id: 'e1', claim_seq: 1, need: 'a filed need', uncertainty: 4, relevance: 5, mass: 20, opened_at: '', chapter_id: null }) })
    const entry = container.querySelector('[data-testid="entry"]')!
    expect(entry.getAttribute('data-chapter-id')).toBeNull()
    const fb = entry.querySelector('[data-testid="file-beside"]') as HTMLDivElement
    const b = beside(fb)
    expect(b.trigger).toContain('file beside…')
    expect(b.value).toBe('')
    expect(b.submit.textContent).toBe('file')
    expect(b.submit.disabled).toBe(true)
    expect(b.unfile).toBeNull()
    expect(fb.querySelector('form')!.getAttribute('action')).toBe('/quests//frontier/e1/chapter')
    expect(fb.querySelector('input[name="_csrf_token"]')).not.toBeNull()
  })

  it('an entry beside a chapter: the Select names it, move is enabled, unfile posts an empty chapter_id', () => {
    const { container } = renderPage({ split, chapters, listing: listing(
      { entry_id: 'e1', claim_seq: 1, need: 'an adjacent need', uncertainty: 4, relevance: 5, mass: 20, opened_at: '', chapter_id: 'c1' }) })
    const entry = container.querySelector('[data-testid="entry"]')!
    expect(entry.getAttribute('data-chapter-id')).toBe('c1')
    const fb = entry.querySelector('[data-testid="file-beside"]') as HTMLDivElement
    expect(fb.getAttribute('data-current')).toBe('c1')
    const b = beside(fb)
    expect(b.trigger).toContain('1. Which fields study text-as-evidence')
    expect(b.value).toBe('c1')
    expect(b.submit.textContent).toBe('move')
    expect(b.submit.disabled).toBe(false)
    const unfile = b.unfile as HTMLFormElement
    expect(unfile.getAttribute('action')).toBe('/quests//frontier/e1/chapter')
    expect((unfile.querySelector('input[name="chapter_id"]') as HTMLInputElement).value).toBe('')
    expect(unfile.querySelector('input[name="_csrf_token"]')).not.toBeNull()
  })

  it('a MODEL filing shows its reason and a proposed badge; an OPERATOR filing shows neither', () => {
    const mk = (setBy: string | null, reason: string | null) => renderPage({ split, chapters, listing: listing(
      { entry_id: 'e1', claim_seq: 1, need: 'a filed need', uncertainty: 4, relevance: 5, mass: 20, opened_at: '',
        chapter_id: 'c1', chapter_set_by: setBy, chapter_reason: reason }) })
    const m = mk('model', "ch. 1's answer hinges on this")
    const fb = m.container.querySelector('[data-testid="entry"] [data-testid="file-beside"]') as HTMLDivElement
    expect(fb.getAttribute('data-set-by')).toBe('model')
    expect(fb.querySelector('[data-testid="proposed-badge"]')!.textContent).toBe('proposed')
    expect(fb.querySelector('[data-testid="file-reason"]')!.textContent).toBe("ch. 1's answer hinges on this")
    m.unmount()
    const o = mk('operator', null)
    const fbo = o.container.querySelector('[data-testid="entry"] [data-testid="file-beside"]') as HTMLDivElement
    expect(fbo.getAttribute('data-set-by')).toBe('operator')
    expect(fbo.querySelector('[data-testid="proposed-badge"]')).toBeNull()
    expect(fbo.querySelector('[data-testid="file-reason"]')).toBeNull()
  })

  it('offers only non-retired chapters to file beside', () => {
    expect(fileableChapters(chapters as never).map((c) => c.id)).toEqual(['c1', 'c2'])
  })

  it('renders the entries empty state under a filter', () => {
    const { container } = renderPage({ split, chapters, listing: { rows: [], requested: 0, cap: 50, existed: 0 } })
    expect(container.querySelector('[data-testid="entries-empty"]')!.textContent).toContain('Nothing here')
  })

  it('keeps the where filter on the sort links', () => {
    const { container } = renderPage({ split, chapters, filters: { where: 'filed' } })
    const hrefs = Array.from(container.querySelectorAll('a')).map((a) => a.getAttribute('href'))
    expect(hrefs).toContain('/quests//frontier?sort=age&where=filed')
    expect(hrefs).toContain('/quests//frontier?where=onpath')
  })
})
