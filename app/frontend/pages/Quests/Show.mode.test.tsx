import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { SharedProps } from '@/types'

// The quest page's mode line (quest restructure stage 2, I21
// `explore-survey`; I01 DR-26): the header renders the quest's MODE — the
// question it asks — from the SERVER prop (quest_show passes quests.mode),
// beside the state and the provenance; never a client guess. The
// Show.test.tsx house pattern (usePage by reference, AppLayout stubbed).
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

const base = {
  quest: {
    id: 'q1', topic: 'the mode fixture', state: 'active', provenance_kind: 'fresh', mode: 'report',
    process_config: {}, model_config: {},
  },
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

function renderPage(mode: string) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, { quest: { ...base.quest, mode } })
  return render(<Show />)
}

describe('Quests/Show — the mode line', () => {
  it('renders the server prop mode on the header line beside the state', () => {
    const { container } = renderPage('report')
    const header = container.querySelector('[data-testid="quest-header"]')!
    expect(header.textContent).toContain('active · mode report · fresh · fingerprint')
  })

  it.each(['depth', 'breadth', 'library'])('renders the %s mode verbatim from the server', (mode) => {
    const { container } = renderPage(mode)
    expect(container.querySelector('[data-testid="quest-header"]')!.textContent).toContain(`mode ${mode}`)
  })
})
