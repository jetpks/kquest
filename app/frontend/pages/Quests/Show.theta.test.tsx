import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { SharedProps } from '@/types'

// The quest page's θ line (I47 `theta-replaces-mode`; BRIEF §6 L5/L6): the
// header renders the quest's θ — the shape of attention — WITH who set it and
// its `stop`, the terminus axis, from the SERVER prop (quest_show sends
// theta / theta_set_by / stop), beside the state and the provenance. Never a
// client guess and never a client mapping: the page repeats what the server
// says and marks an absent value with the house em dash. The Show.test.tsx
// house pattern (usePage by reference, AppLayout stubbed).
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

vi.mock('@/components/EventFeed', () => ({
  default: ({ url }: { url: string }) => <div data-testid="event-feed">{url}</div>,
}))

import Show from './Show'

const quest = {
  id: 'q1', topic: 'the θ fixture', state: 'active', provenance_kind: 'fresh',
  theta: 'balanced', theta_set_by: 'operator', theta_reason: null, stop: 'scope-complete',
  process_config: {}, model_config: {},
}

const base = {
  quest,
  parity_line: 'quest_status: quest=active',
  lifecycle: { rows: [], requested: 0, cap: 50, existed: 0 },
  sessions: { rows: [{ id: 's1', mode: 'autonomous', driver: 'orchestrator', model: 'm', started_at: '', ended_at: null }], requested: 1, cap: 50, existed: 1 },
  phases: { rows: [], requested: 0, cap: 50, existed: 0 },
  counters: { unmined_citable: 0, frontier_open: 0, frontier_mass: 0 },
  fingerprint: 'a'.repeat(64),
  stream_url: '/quests/q1/stream',
  frontier_url: '/quests/q1/frontier',
  graph_url: '/quests/q1/graph',
  report_url: '/quests/q1/report',
}

function renderPage(over: Partial<typeof quest> = {}) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, { quest: { ...quest, ...over } })
  return render(<Show />)
}

function header(container: HTMLElement) {
  return container.querySelector('[data-testid="quest-header"]')!.textContent ?? ''
}

describe('Quests/Show — the θ line', () => {
  it('renders the server’s θ, who set it, and stop on the header line beside the state', () => {
    const { container } = renderPage()
    expect(header(container))
      .toContain('active · θ balanced (operator) · stop scope-complete · fresh · fingerprint')
    // the retired surface is gone: no mode word on the header
    expect(header(container)).not.toContain('· mode ')
  })

  it.each(['depth', 'balanced', 'breadth'])('renders the %s θ verbatim from the server', (theta) => {
    const { container } = renderPage({ theta })
    expect(header(container)).toContain(`θ ${theta}`)
  })

  it.each(['scope-complete', 'churn'])('renders the %s terminus verbatim from the server', (stop) => {
    const { container } = renderPage({ stop })
    expect(header(container)).toContain(`stop ${stop}`)
  })

  it('shows who set the θ — a model-set value is named as such, never repaired', () => {
    const { container } = renderPage({ theta_set_by: 'model' })
    expect(header(container)).toContain('θ balanced (model)')
  })

  it('marks an absent θ / stop with the house em dash rather than guessing one', () => {
    const { container } = renderPage({ theta: undefined, theta_set_by: undefined, stop: undefined })
    expect(header(container)).toContain('θ — (—) · stop —')
  })
})
