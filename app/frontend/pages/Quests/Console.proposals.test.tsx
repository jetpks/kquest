import { act, fireEvent, render } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { ConsoleProps, OutlineStagedRow, OutlineTheta, ProposalsPayload, SharedProps } from '@/types'

// THE CONSOLE'S PROPOSALS BLOCK (I59 `rivals` §S2.1; AC10 — the ENTRY 3
// amendment: "proposed questions need to be reviewable and acceptable on the
// console page while the quest is active"). The house page-test pattern (the
// Console suite's mocks + AppLayout stub) with a RECORDING `router.post` (the
// pen's liveness shape): every disposal is an Inertia visit, and the visits'
// own callbacks are driven by hand so a refusal can be observed reaching the
// row that was refused.
//
// The fixture is deliberately NOT derivable from what it renders (the landed
// outline fixtures' posture): the headline's total (5) is not the rows' count
// (3) and not `staged.length + more`; the rows are in no sortable order (a
// chapter at position 3, then Q7, then Q2); the quest's θ is `depth` while the
// row's θ cell is `breadth` — a page that computed any of these fails here.
const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

const { posted } = vi.hoisted(() => ({ posted: [] as unknown[][] }))

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
  router: { post: (...args: unknown[]) => posted.push(args) },
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import Console from './Console'

// annotated, or the literal's `set_by`/`value` widen to `string` and the rows
// below stop checking against the payload's own types
const theta: OutlineTheta = { value: 'breadth', set_by: 'operator', reason: null, set_on: 'quest', inherited: true }

// The rows in the SERVER's order — chapters by position, then questions by
// alias rank — and NOT in any order a page could re-derive.
const staged: OutlineStagedRow[] = [
  {
    kind: 'chapter', position: 3, title: 'the third chapter', intent: 'what three asks',
    state: 'proposed', expansion: null,
    theta: { ...theta, value: 'depth', set_on: 'chapter', inherited: false },
    staged: { phase: null, at: '2026-12-08 15:40:11 -0700' },
  },
  {
    kind: 'question', question_seq: 7, need: 'the rival of the survivor', state: 'proposed',
    on_map: false, parent: null, chapter: { position: 2, title: 'the second' },
    theta,
    expansion: { kind: 'rival', set_by: 'model', reason: 'an alternative reading of the same evidence' },
    staged: { phase: 'decompose r2', at: '2026-12-08 15:41:12 -0700' },
  },
  {
    kind: 'question', question_seq: 2, need: 'hangs under a question', state: 'proposed',
    on_map: false, parent: { question_seq: 5, need: 'the parent need' }, chapter: null,
    theta: { ...theta, inherited: false, set_on: 'chapter' },
    expansion: null,
    staged: { phase: 'decompose r1', at: '2026-12-08 15:39:10 -0700' },
  },
]

const proposals: ProposalsPayload = {
  staged,
  more: 0,
  total: 5, // NOT staged.length and NOT staged.length + more — the server's own count
  door: '/quests/q1/console/proposals/dispose',
}

const base: ConsoleProps = {
  quest: {
    id: 'q1', topic: 'the steered quest', state: 'active',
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
  proposals,
  stream_url: '/quests/q1/stream',
  view_url: '/quests/q1',
  briefing_url: '/quests/q1/briefing',
}

type DoorVisit = {
  preserveScroll?: boolean
  onFinish: () => void
  onSuccess: () => void
  onError: (errors: unknown) => void
  onHttpException: (response: { status: number; data: unknown }) => boolean
}

function renderPage(page: Partial<typeof base> = {}) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Console />)
}

function click(button: HTMLButtonElement): { url: string; data: FormData; options: DoorVisit } {
  const before = posted.length
  act(() => { fireEvent.click(button) })
  expect(posted.length, 'exactly one visit per click').toBe(before + 1)
  const [url, data, options] = posted[posted.length - 1] as [string, FormData, DoorVisit]
  return { url, data, options }
}

describe('Quests/Console — the Proposals block (I59)', () => {
  beforeEach(() => { posted.length = 0 })

  it('renders on the console from the one payload while the quest is active, with every review cell', () => {
    const { container } = renderPage()
    const block = container.querySelector('[data-testid="proposals"]')!
    // the block is the badge's anchor target and sits ABOVE the repair session
    expect(block.id).toBe('proposals')
    // THE HEADLINE IS THE SERVER'S COUNT — 5, not the rows' 3
    expect(block.querySelector('[data-testid="proposals-headline"]')!.textContent)
      .toBe('5 proposed — review and dispose')
    // the note says what an accept owes and that no count or turn closes it
    expect(block.querySelector('[data-testid="proposals-note"]')!.textContent)
      .toContain('accepted → open — owed now')
    expect(block.querySelector('[data-testid="proposals-note"]')!.textContent)
      .toContain('rejected → deleted, it never became anything')
    // the rows ride the SERVER's order: ch.3, then Q7, then Q2
    const rows = Array.from(block.querySelectorAll('[data-testid="proposal-row"]'))
    expect(rows.map((r) => r.getAttribute('data-alias'))).toEqual(['ch.3', 'Q7', 'Q2'])
    expect(rows.map((r) => r.getAttribute('data-kind'))).toEqual(['chapter', 'question', 'question'])
    // every review cell, per row — alias, text, state, parent, θ with its
    // value, the stance with its setter, the phase and time
    expect(rows[0].querySelector('[data-testid="proposal-text"]')!.textContent).toBe('the third chapter')
    expect(rows[0].querySelector('[data-testid="proposal-state"]')!.textContent).toBe('proposed')
    expect(rows[0].querySelector('[data-testid="proposal-parent"]')!.textContent).toBe('what three asks')
    expect(rows[0].querySelector('[data-testid="proposal-stance"]')!.textContent).toContain('no stance recorded')
    const chTheta = rows[0].querySelector('[data-testid="proposal-theta"]')!
    expect(chTheta.getAttribute('data-theta')).toBe('depth')
    expect(chTheta.textContent).toBe(' · θ depth')
    expect(rows[0].querySelector('[data-testid="proposal-staged-at"]')!.textContent)
      .toBe(' · staged · 2026-12-08 15:40:11 -0700')
    expect(rows[1].querySelector('[data-testid="proposal-text"]')!.textContent).toBe('the rival of the survivor')
    expect(rows[1].querySelector('[data-testid="proposal-parent"]')!.textContent)
      .toBe('beside ch.2 “the second”')
    expect(rows[1].querySelector('[data-testid="proposal-stance"]')!.textContent)
      .toContain('stance rival · set by model — an alternative reading of the same evidence')
    const qTheta = rows[1].querySelector('[data-testid="proposal-theta"]')!
    expect(qTheta.getAttribute('data-theta')).toBe('breadth')
    expect(qTheta.textContent).toBe(' · θ breadth (inherited)')
    expect(rows[1].querySelector('[data-testid="proposal-staged-at"]')!.textContent)
      .toBe(' · staged decompose r2 · 2026-12-08 15:41:12 -0700')
    expect(rows[2].querySelector('[data-testid="proposal-parent"]')!.textContent)
      .toBe('under Q5 — the parent need')
    // THE QUEST IS ACTIVE and the Accept button is ENABLED — the block is not
    // a steering control, so the disablement law does not reach it
    expect(container.querySelector('[data-testid="quest-state-pill"]')!.textContent).toBe('active')
    for (const row of rows) {
      const accept = row.querySelector('[data-testid="proposal-accept"] button[type="submit"]') as HTMLButtonElement
      expect(accept.hasAttribute('disabled')).toBe(false)
    }
  })

  it('accept and reject post through Inertia to the block’s one door with the verb’s own address', () => {
    const { container } = renderPage()
    const rows = Array.from(container.querySelectorAll('[data-testid="proposal-row"]'))
    // THREE visits recorded — the doors' own Inertia visits, never a side channel
    const acceptQ7 = click(rows[1].querySelector('[data-testid="proposal-accept"] button[type="submit"]') as HTMLButtonElement)
    expect(acceptQ7.url).toBe('/quests/q1/console/proposals/dispose')
    expect(acceptQ7.data.get('question')).toBe('Q7')
    expect(acceptQ7.data.get('disposition')).toBe('accept')
    expect(acceptQ7.options.preserveScroll).toBe(true)
    expect(acceptQ7.data.has('_csrf_token')).toBe(true)
    const rejectCh3 = click(rows[0].querySelector('[data-testid="proposal-reject"] button[type="submit"]') as HTMLButtonElement)
    expect(rejectCh3.url).toBe('/quests/q1/console/proposals/dispose')
    expect(rejectCh3.data.get('position')).toBe('3')
    expect(rejectCh3.data.get('disposition')).toBe('reject')
    const acceptQ2 = click(rows[2].querySelector('[data-testid="proposal-accept"] button[type="submit"]') as HTMLButtonElement)
    expect(acceptQ2.data.get('question')).toBe('Q2')
    expect(acceptQ2.data.get('disposition')).toBe('accept')
    expect(posted).toHaveLength(3)
    // the wire payload names exactly the verb's fields
    expect(Array.from(acceptQ7.data.keys()).sort()).toEqual(['_csrf_token', 'disposition', 'question'])
    expect(Array.from(rejectCh3.data.keys()).sort()).toEqual(['_csrf_token', 'disposition', 'position'])
  })

  it('a refusal is the server’s own line under the row that was refused', () => {
    const { container } = renderPage()
    expect(container.querySelector('[data-testid="door-refusal"]')).toBeNull()
    const rows = Array.from(container.querySelectorAll('[data-testid="proposal-row"]'))
    const post = click(rows[1].querySelector('[data-testid="proposal-reject"] button[type="submit"]') as HTMLButtonElement)
    const line = 'REFUSAL: PROPOSAL-REFERENCED: Q7 has a descent that landed under it in the same instant (fk_frontier_parent)'
    let suppressed: boolean | void = undefined
    act(() => { suppressed = post.options.onHttpException({ status: 422, data: { errors: [line] } }) })
    // false is what keeps Inertia's own dialog (the raw JSON body) off screen
    expect(suppressed).toBe(false)
    const slots = rows[1].querySelectorAll('[data-testid="door-refusal"]')
    expect(slots).toHaveLength(1)
    expect(slots[0].textContent).toBe(line)
    expect(slots[0].getAttribute('role')).toBe('alert')
    // one refusal, on the row that was refused, nowhere else
    expect(container.querySelectorAll('[data-testid="door-refusal"]')).toHaveLength(1)
  })

  it('folds beyond eight rows behind show all — every row stays disposable, and says so when the server capped', () => {
    const ten = Array.from({ length: 10 }, (_, i) => ({
      kind: 'question', question_seq: i + 20, need: `staged need ${i + 1}`, state: 'proposed',
      on_map: true, parent: null, chapter: null, theta: { ...theta },
      expansion: null, staged: { phase: 'decompose r1', at: `2026-12-08 15:0${i}:00 -0700` },
    })) as OutlineStagedRow[]
    // the server capped the list: ten rows ride, `more` says two were left behind
    const { container } = renderPage({
      proposals: { ...proposals, staged: ten, more: 2, total: 12 },
    })
    const block = container.querySelector('[data-testid="proposals"]')!
    // the fold: eight rows, then the block's own "show all" — component state
    expect(block.querySelectorAll('[data-testid="proposal-row"]')).toHaveLength(8)
    const showAll = block.querySelector('[data-testid="proposals-show-all"]') as HTMLButtonElement
    expect(showAll.textContent).toBe('show all 10')
    // the server's cap says so — the block's numbers are the payload's
    expect(block.querySelector('[data-testid="proposals-more"]')!.textContent)
      .toBe('showing 10 of 12 — the server caps the list; dispose some and reload')
    // every shown row carries its two doors; the hidden ones are one click away
    fireEvent.click(showAll)
    const all = block.querySelectorAll('[data-testid="proposal-row"]')
    expect(all).toHaveLength(10)
    for (const row of Array.from(all)) {
      expect(row.querySelectorAll('form')).toHaveLength(2)
      expect(row.querySelector('[data-testid="proposal-accept"] button[type="submit"]'))
        .not.toBeNull()
    }
    // the fold's button is gone once shown
    expect(block.querySelector('[data-testid="proposals-show-all"]')).toBeNull()
  })

  it('with nothing staged the block says so and disables nothing', () => {
    // the ABSENT payload renders the same honest empty state (measured at the
    // base posture: the block renders from an absent prop as "0 proposed")
    const absent = renderPage({ proposals: undefined })
    const block = absent.container.querySelector('[data-testid="proposals"]')!
    expect(block.querySelector('[data-testid="proposals-headline"]')!.textContent)
      .toBe('0 proposed — review and dispose')
    expect(block.querySelector('[data-testid="proposals-empty"]')!.textContent)
      .toContain('nothing is waiting')
    expect(block.querySelector('[data-testid="proposal-row"]')).toBeNull()
    expect(block.querySelector('button[disabled]')).toBeNull()
    absent.unmount()
    // an explicit zero says the same
    const zero = renderPage({ proposals: { ...proposals, staged: [], more: 0, total: 0 } })
    expect(zero.container.querySelector('[data-testid="proposals-empty"]')!.textContent)
      .toContain('nothing is waiting')
    expect(zero.container.querySelector('[data-testid="proposals-more"]')).toBeNull()
  })
})
