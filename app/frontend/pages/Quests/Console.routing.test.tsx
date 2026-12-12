import { render, fireEvent } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { ConsoleProps, SharedProps, StopRuleRow } from '@/types'

// I68 `router-cutover` AC15 — the page-test for the console's TWO routing
// listings: the printed table (the SAME bytes `rake routing:table` prints —
// the page renders it, never re-derives) and the stop rules with their
// constant defaults AND the quest's EFFECTIVE value/threshold/mode. Both are
// listing surfaces with an ordering and a cap (BRIEF §6 L17): the cap says
// "showing N of M" and expands — never silent truncation.
const props: SharedProps = { current_user: null, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import Console from './Console'

// The printed table AS THE RENDERER PRINTS IT: one title line, one
// column-header line, then three lines per rule (row, sentence, evidence).
function printedTable(rules: { ordinal: number; name: string; exit: string }[]): string {
  const lines = [
    `@ Kquest::Routing — the routing rules (${rules.length} rules, 3 families, 3 exit labels)`,
    '# ordinal  act        target            exit                    from                 event                   name',
  ]
  for (const r of rules) {
    lines.push(
      `${r.ordinal}         mint       settle            ${r.exit.padEnd(24)}  settle                phase_complete          ${r.name}`,
    )
    lines.push(`#          the rule's sentence for ${r.name}`)
    lines.push(`#          evidence: the frozen record`)
  }
  return lines.join('\n')
}

function stopRule(id: number, overrides: Partial<StopRuleRow> = {}): StopRuleRow {
  const nn = String(id).padStart(2, '0')
  return {
    rule_id: `SR-${nn}`,
    scope: 'quest',
    metric: `metric ${nn} (the rule's own line)`,
    default: `${id * 100}.0`,
    operator: '>=',
    action: 'route-to-synthesis',
    config_key: `quest.metric_${nn}`,
    value: String(id * 10),
    threshold: `${id * 100}.0`,
    mode: 'advisory',
    ...overrides,
  }
}

const TABLE_RULES = Array.from({ length: 10 }, (_, i) => ({
  ordinal: i + 1,
  name: i === 0 ? 'budget-pause@briefing-init' : `rule-${i + 1}`,
  exit: i === 0 ? 'pause-and-present' : 'settle-repeat',
}))

const STOP_RULES: StopRuleRow[] = Array.from({ length: 15 }, (_, i) => stopRule(i + 1))

const base: ConsoleProps = {
  quest: {
    id: 'q1', topic: 'the routed quest', state: 'paused',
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
  routing_table: printedTable(TABLE_RULES),
  stop_rules: STOP_RULES,
  reopen: { theta: 'balanced', kind: 'settle' },
  lifecycle: { rows: [], requested: 0, cap: 50, existed: 0 },
  mutes: { rows: [], requested: 0, cap: 50, existed: 0 },
  session: null,
  stream_url: '/quests/q1/stream',
  view_url: '/quests/q1',
  briefing_url: '/quests/q1/briefing',
}

function renderPage(page: Partial<typeof base> = {}) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Console />)
}

describe('Quests/Console routing listings (I68 AC15)', () => {
  it('renders the printed routing table as served — the law as code, ordinal order', () => {
    const { container } = renderPage()
    const pre = container.querySelector('[data-testid="routing-table"]')
    expect(pre).not.toBeNull()
    const text = pre?.textContent ?? ''
    // The table is the SERVED string's head, printed as printed: the title
    // line and the first rule's row ride verbatim.
    expect(text).toContain('the routing rules (10 rules, 3 families, 3 exit labels)')
    expect(text).toContain('budget-pause@briefing-init')
    expect(text).toContain('pause-and-present')
    // The ORDERING (L17): the rendered rows ascend by ordinal — the first
    // rule's name before the second's.
    expect(text.indexOf('budget-pause@briefing-init')).toBeLessThan(text.indexOf('rule-2'))
  })

  it('caps the printed table with a showing line and expands on demand', () => {
    const { container } = renderPage()
    const pre = container.querySelector('[data-testid="routing-table"]')
    const shown = pre?.textContent ?? ''
    expect(shown).not.toContain('rule-9') // the head shows the cap, not the whole table
    const cap = container.querySelector('[data-testid="routing-table-card"] [data-testid="listing-cap"]')
    expect(cap?.textContent).toContain('showing 8 of 10')
    fireEvent.click(container.querySelector('[data-testid="listing-cap"] button')!)
    expect(pre?.textContent).toContain('rule-10')
  })

  it('renders the stop rules with their constant defaults AND the quest effective values', () => {
    const { container } = renderPage()
    const table = container.querySelector('[data-testid="stop-rules-listing"]')
    expect(table).not.toBeNull()
    const text = table?.textContent ?? ''
    // The constant default AND the quest's EFFECTIVE value/threshold/mode,
    // side by side (the landed precedence, computed server-side by the ONE
    // builder's State — the page derives nothing).
    expect(text).toContain('SR-01')
    expect(text).toContain('100.0')
    expect(text).toContain('10')
    expect(text).toContain('advisory')
    expect(text).toContain('route-to-synthesis')
    // The 0 = OFF budget line renders the honest dash, never a fake zero.
    const { container: off } = renderPage({
      stop_rules: [stopRule(1, { value: null, threshold: null, mode: null })],
    })
    expect(off.querySelector('[data-testid="stop-rules-listing"]')?.textContent).toContain('—')
  })

  it('orders the stop rules by rule_id (the sweep order) and caps the listing with a showing line', () => {
    const { container } = renderPage()
    const text = container.querySelector('[data-testid="stop-rules-listing"]')?.textContent ?? ''
    expect(text.indexOf('SR-01')).toBeGreaterThan(-1)
    expect(text.indexOf('SR-01')).toBeLessThan(text.indexOf('SR-02'))
    expect(text).not.toContain('SR-13') // the head shows the cap, not the whole set
    const cap = container.querySelector('[data-testid="stop-rules-card"] [data-testid="listing-cap"]')
    expect(cap?.textContent).toContain('showing 12 of 15')
    fireEvent.click(cap!.querySelector('button')!)
    const expanded = container.querySelector('[data-testid="stop-rules-listing"]')?.textContent ?? ''
    expect(expanded).toContain('SR-15')
  })
})
