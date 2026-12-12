import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { ConsoleProps, Coverage, SharedProps } from '@/types'

// THE CONSOLE'S COVERAGE GROUP (I65 `ladder-assembly` §S2.9; AC15): accepted
// coverage in the knowledge block, from the ONE payload — the four states
// (loading / empty / error / success, AGENTS.md) each proven through the
// render, the per-chapter line, the escalated sections' addresses NAMED, θ
// with its provenance exactly as the payload states it.
//
// THE FIXTURE IS DELIBERATELY NOT DERIVABLE FROM ITSELF (the landed page
// fixtures' posture): the headline pair (4 of 7, 57 %) is neither the
// chapters' own sum (2+1 of 3+2) nor round(4/7) — a page that summed,
// divided or rounded anything fails here — and the chapters ride in no
// sortable order with provenance only one of them carries.
const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))
vi.mock('@/layouts/AppLayout', () => ({ default: ({ children }: { children?: ReactNode }) => <div>{children}</div> }))

import Console from './Console'

const chapters: Coverage['chapters'] = [
  {
    address: '1', position: 1, title: 'chapter one', theta: 'breadth', set_by: 'model',
    reason: 'the descent is narrow', inherited: false,
    promised: 3, accepted: 2, escalated: ['1.2'],
    sections: [
      { address: '1.1', chapter: '1', title: 'the first', state: 'accepted', escalated: false, revision: 3, open_defects: 0 },
      { address: '1.2', chapter: '1', title: 'the escalated one', state: 'drafted', escalated: true, revision: 2, open_defects: 1 },
      { address: '1.3', chapter: '1', title: 'the gap', state: 'undrafted', escalated: false, revision: null, open_defects: 0 },
    ],
  },
  {
    address: '2', position: 2, title: 'chapter two', theta: 'depth', set_by: 'operator',
    reason: null, inherited: true,
    promised: 2, accepted: 1, escalated: [],
    sections: [
      { address: '2.1', chapter: '2', title: 'the accepted one', state: 'accepted', escalated: false, revision: 5, open_defects: 0 },
      { address: '2.2', chapter: '2', title: 'the retired one', state: 'retired', escalated: false, revision: null, open_defects: 0 },
    ],
  },
]

// the quest-wide numbers are the SERVER's own — 4 of 7 at 57 % names neither
// of the chapter pairs above
const coverage: Coverage = {
  quest_id: 'q1',
  denominator: 'baseline',
  baseline: { id: 'baseline-GmAkZ77EVC', sha256: 'a'.repeat(64) },
  promised: 7,
  promised_chapters: 2,
  accepted: 4,
  coverage: 0.571,
  percent: 57,
  drafted: 1,
  bound: 0,
  undrafted: 1,
  retired: 1,
  escalated: 1,
  appeared: ['3.1'],
  unplaced: 2,
  unplaced_keys: ['stray prose', 'another stray'],
  unplaced_more: 0,
  chapter_drafts: { accepted: 1, drafted: 0 },
  map: { open: 3 },
  open_questions: [{ address: '1.2', title: 'the escalated one', open: 2, questions: ['Q4', 'Q7'] }],
  open_questions_more: 4,
  chapters,
  cap: 200,
}

const base: ConsoleProps = {
  quest: {
    id: 'q1', topic: 'the steered quest', state: 'paused',
    web_call_budget: 16, token_budget: 1000000, spend_budget_usd: '1.00',
    process_config: { keep: 1 }, model_config: { decompose: 'planner-x' },
    theta: 'depth',
  } as ConsoleProps['quest'],
  snapshot: {
    web_calls_used: 3, web_call_budget: 16,
    tokens_used: 12000, token_budget: 1000000,
    spend_used_usd: '0.10', spend_budget_usd: '1.00',
    token_legs: {
      input_tokens: 9000, output_tokens: 2000, cache_read_tokens: 1000,
      cache_write_tokens: 0, reasoning_tokens: 0, cost_usd: '0.10',
    },
    caps: { turns: 128, phases: 200, phases_used: 43 },
    claims: 5, evidence: 6, bare_claims: 1, unreferenced: 2, dual_arm_claims: 0,
    frontier_open: 35, frontier_mass: 12.4, decompose_remaining: 3,
    phase: null,
  },
  menus: [],
  alert_param: null,
  ladder_passes: { rows: [], requested: 0, cap: 50, existed: 0 },
  // I68 AC15: the printed table rides as served (the page renders it, never re-derives).
  routing_table: `@ Kquest::Routing — the routing rules (2 rules, 2 families, 2 exit labels)
1         pause      paused            pause-and-present       briefing-init         budget_exhausted        budget-pause@briefing-init
2         mint       settle            settle-repeat           settle                 phase_complete          repeat@settle`,
  stop_rules: [],
  reopen: { theta: 'balanced', kind: 'settle' },
  lifecycle: { rows: [], requested: 0, cap: 50, existed: 0 },
  mutes: { rows: [], requested: 0, cap: 50, existed: 0 },
  session: null,
  coverage,
  stream_url: '/quests/q1/stream',
  view_url: '/quests/q1',
  briefing_url: '/quests/q1/briefing',
}

function renderPage(page: Partial<typeof base> = {}) {
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Console />)
}

describe('Quests/Console — the coverage group (I65)', () => {
  it('the headline is the payload’s own numbers — not a sum the page takes', () => {
    const { container } = renderPage()
    const group = container.querySelector('[data-testid="coverage-group"]')!
    const headline = group.querySelector('[data-testid="coverage-headline"]')!
    // 4 of 7 at 57 % — the payload's pair and its own percent, never the
    // chapters' 2+1 of 3+2 and never a recomputed ratio
    expect(headline.textContent).toContain('4 of 7')
    expect(headline.textContent).toContain('(57 %)')
    expect(headline.textContent).not.toContain('3 of 5')
    // the group states which promise the numbers are read against
    expect(container.querySelector('[data-testid="knowledge-card"]')!.textContent)
      .toContain("promised = the baseline's question sections")
  })

  it('ONE line per chapter in the payload’s order — its pair, the escalated addresses NAMED, θ with its provenance', () => {
    const { container } = renderPage()
    const rows = Array.from(container.querySelectorAll('[data-testid="coverage-chapter"]'))
    expect(rows.map((r) => r.getAttribute('data-address'))).toEqual(['1', '2'])
    expect(rows.map((r) => r.getAttribute('data-promised'))).toEqual(['3', '2'])
    expect(rows.map((r) => r.getAttribute('data-accepted'))).toEqual(['2', '1'])
    // chapter one: the pair, the escalated section NAMED by its address, θ
    // with its own reason
    expect(rows[0].textContent)
      .toBe('“chapter one” 2 of 3 · (1 escalated: 1.2) · θ breadth, set by model: the descent is narrow')
    // chapter two: nothing escalated, a null reason renders no colon, the
    // inherited θ says whose it is — exactly as the payload states them
    expect(rows[1].textContent)
      .toBe('“chapter two” 1 of 2 · θ depth, set by operator (inherited from the quest)')
  })

  it('empty is a sentence, never a blank: nothing promised yet, the live denominator named', () => {
    const empty = renderPage({
      coverage: {
        ...coverage, denominator: 'live', baseline: null,
        promised: 0, promised_chapters: 0, accepted: 0, coverage: 0, percent: 0,
        chapters: [],
      },
    })
    const card = empty.container.querySelector('[data-testid="knowledge-card"]')!
    expect(card.querySelector('[data-testid="coverage-empty"]')!.textContent)
      .toBe('nothing promised yet — the outline appears when the briefing stages chapters')
    // the denominator's own note rides the empty state too — never a silent zero
    expect(card.textContent).toContain('no baseline yet — the live outline stands as the promise')
    expect(card.querySelector('[data-testid="coverage-chapter"]')).toBeNull()
    empty.unmount()
    // an explicit zero rides the same sentence
    const zero = renderPage({ coverage: { ...coverage, promised: 0, chapters: [] } })
    expect(zero.container.querySelector('[data-testid="coverage-empty"]')).not.toBeNull()
  })

  it('a payload that never carried the coverage renders the absent state — no invented numbers', () => {
    const absent = renderPage({ coverage: undefined })
    const card = absent.container.querySelector('[data-testid="knowledge-card"]')!
    expect(card.querySelector('[data-testid="coverage-absent"]')!.textContent)
      .toBe('the coverage was not supplied by the server')
    expect(card.querySelector('[data-testid="coverage-headline"]')).toBeNull()
    expect(card.querySelector('[data-testid="coverage-empty"]')).toBeNull()
    // the rest of the knowledge card is untouched by the missing payload
    expect(card.textContent).toContain('the three zeros')
  })

  it('loading is not reachable — a server prop draws no placeholder in any state', () => {
    // the group is an Inertia server prop: there is no request to wait for,
    // so no state ever renders a spinner or a skeleton — the absent payload
    // renders its sentence, the payload renders its numbers, and neither
    // carries a placeholder
    const absent = renderPage({ coverage: undefined })
    expect(absent.container.querySelector('[data-testid="coverage-loading"]')).toBeNull()
    expect(absent.container.querySelector('.animate-pulse')).toBeNull()
    absent.unmount()
    const success = renderPage()
    expect(success.container.querySelector('[data-testid="coverage-loading"]')).toBeNull()
    expect(success.container.querySelector('.animate-pulse')).toBeNull()
  })
})
