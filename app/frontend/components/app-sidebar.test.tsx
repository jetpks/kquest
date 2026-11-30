import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { SharedProps, SidebarQuest } from '@/types'
import { SidebarProvider } from '@/components/ui/sidebar'
import { TooltipProvider } from '@/components/ui/tooltip'

// The Dashboard test's mock pattern is the house pattern: usePage returns
// this object by reference, so the per-test shared props are written into it
// before each render.
const props: SharedProps = { current_user: null, flash: {} }

vi.mock('@inertiajs/react', () => ({
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props, url: '/' }),
}))

vi.mock('@/components/nav-user', () => ({
  NavUser: () => <div>nav-user</div>,
}))

import { AppSidebar } from './app-sidebar'

// jsdom lacks matchMedia; the sidebar's useIsMobile hook reads it in an
// effect. The stub mirrors the frontend-setup.ts polyfill discipline
// (browser APIs Radix-referencing components need).
if (!window.matchMedia) {
  window.matchMedia = ((query: string) => ({
    matches: false,
    media: query,
    addEventListener: () => {},
    removeEventListener: () => {},
    addListener: () => {},
    removeListener: () => {},
    onchange: null,
    dispatchEvent: () => false,
  })) as unknown as typeof window.matchMedia
}
// The I11 standby marker: an ACTIVE quest parked behind the inference thread
// renders the byte-frozen "waiting for inference since X" line on the rail —
// a derived signal on an existing success surface (the four-states law needs
// no new states). The Quests rail itself is unchanged otherwise.
// The real shell chassis: AppSidebar mounts inside AppLayout's own
// TooltipProvider > SidebarProvider wiring — those providers are the test's
// stand-in for it.
function renderRail(quests: SidebarQuest[]) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  props.sidebar_quests = { quests, total: quests.length }
  return render(
    <TooltipProvider>
      <SidebarProvider>
        <AppSidebar collapsible="icon" />
      </SidebarProvider>
    </TooltipProvider>,
  )
}

describe('AppSidebar — the Quests rail', () => {
  it('renders the standby line for an active quest carrying the marker', () => {
    const { container } = renderRail([
      {
        id: 'q1',
        topic: 'the parked quest',
        state: 'active',
        awaiting_inference_since: '2026-11-30 12:00:00 +0000',
      },
    ])
    expect(container.textContent).toContain('the parked quest')
    expect(container.textContent).toContain('waiting for inference since')
  })

  it('renders no standby line for a quest without the marker', () => {
    const { container } = renderRail([{ id: 'q2', topic: 'the running quest', state: 'active' }])
    expect(container.textContent).toContain('the running quest')
    expect(container.textContent).not.toContain('waiting for inference since')
  })

  it('renders no standby line for a non-active quest even with the marker', () => {
    const { container } = renderRail([
      {
        id: 'q3',
        topic: 'the paused quest',
        state: 'paused',
        awaiting_inference_since: '2026-11-30 12:00:00 +0000',
      },
    ])
    expect(container.textContent).toContain('the paused quest')
    expect(container.textContent).not.toContain('waiting for inference since')
  })

  it('keeps the rail\u2019s empty state when no quests exist', () => {
    const { container } = renderRail([])
    expect(container.textContent).toContain('No quests yet')
  })
})
