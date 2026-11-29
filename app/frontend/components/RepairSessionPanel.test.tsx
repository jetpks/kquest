import { act, fireEvent, render, waitFor } from '@testing-library/react'
import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest'
import type { RepairPreview } from '@/types'
import type { RepairSessionPanelProps } from '@/components/RepairSessionPanel'

// The panel's own tests (I06 Lane B): the four states (loading / error /
// empty / success), the send box (Inertia POST to the turns door — the
// briefing send-box pattern), the audit result rendered INLINE with its
// values, the red→disabled / green→enabled flip gate, and the SSE-driven
// audit refresh through the preview door.
const { posted } = vi.hoisted(() => ({ posted: [] as unknown[][] }))

vi.mock('@inertiajs/react', () => ({
  router: { post: (...args: unknown[]) => posted.push(args) },
}))

import RepairSessionPanel from './RepairSessionPanel'

const red: RepairPreview = {
  zeros: { bare_claims: 0, unreferenced: 0, dual_arm_claims: 2 },
  zeros_ok: false,
  crossed_rules: [],
  firing_rule: null,
  transition: null,
  verdict: 'red',
  failing: { check: 'three_zeros', values: 'bare=0 unreferenced=0 dual_arm=2' },
}

const green: RepairPreview = {
  zeros: { bare_claims: 0, unreferenced: 0, dual_arm_claims: 0 },
  zeros_ok: true,
  crossed_rules: [],
  firing_rule: null,
  transition: { ordinal: 1, to_phase: 'frontier-build' },
  verdict: 'green',
  failing: null,
}

const base: RepairSessionPanelProps = {
  questId: 'q1',
  session: { id: 'sess-uuid-1234', model: 'operator', started_at: '', phase_id: 'p1' },
  transcript: {
    lines: [
      { kind: 'operator', body: 'clear the terminal on K15' },
      { kind: 'final', body: 'Cleared — the three zeros hold.' },
    ],
    omitted: 0,
  },
  initialPreview: red,
}

function renderPanel(page: Partial<typeof base> = {}) {
  return render(<RepairSessionPanel {...base} {...page} />)
}

describe('RepairSessionPanel', () => {
  beforeEach(() => {
    posted.length = 0
  })
  afterEach(() => {
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
  })

  it('renders the loading state while the audit read is in flight (no result yet)', () => {
    // A never-resolving fetch — the read is in flight, the loading state renders.
    vi.stubGlobal('fetch', vi.fn(() => new Promise(() => undefined)))
    const { container } = renderPanel({ initialPreview: null })
    expect(container.querySelector('[data-testid="repair-loading"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="repair-audit"]')).toBeNull()
  })

  it('renders the error state with a retry when the audit read fails', async () => {
    vi.stubGlobal('fetch', vi.fn(() => Promise.reject(new Error('fetch returned 500'))))
    const { container } = renderPanel({ initialPreview: null })
    await waitFor(() => {
      expect(container.querySelector('[data-testid="repair-error"]')).not.toBeNull()
    })
    expect(container.querySelector('[data-testid="repair-error"]')?.textContent)
      .toContain('could not be read')
    expect(container.querySelector('[data-testid="repair-audit"]')).toBeNull()
  })

  it('renders the empty state when the session has no turns yet', () => {
    const { container } = renderPanel({ transcript: { lines: [], omitted: 0 } })
    expect(container.querySelector('[data-testid="repair-chat-empty"]')?.textContent)
      .toContain('no repair turns yet')
  })

  it('renders the audit result INLINE with its values and disables the flip while red', () => {
    const { container } = renderPanel()
    const audit = container.querySelector('[data-testid="repair-audit"]')!
    expect(audit.textContent).toContain('RED')
    expect(audit.textContent).toContain('three_zeros')
    expect(audit.textContent).toContain('bare=0 unreferenced=0 dual_arm=2')
    const form = container.querySelector('[data-testid="repair-end-resume"]')!
    expect(form.querySelector('button')!.hasAttribute('disabled')).toBe(true)
  })

  it('enables the end-and-resume flip when the audit is green', () => {
    const { container } = renderPanel({ initialPreview: green })
    expect(container.querySelector('[data-testid="repair-audit"]')!.textContent)
      .toContain('boundary audit green')
    const form = container.querySelector('[data-testid="repair-end-resume"]')!
    expect(form.querySelector('button')!.hasAttribute('disabled')).toBe(false)
    expect(form.getAttribute('action')).toBe('/quests/q1/console/repair-session/end-and-resume')
    expect(form.querySelector('input[name="_csrf_token"]')).not.toBeNull()
  })

  it('posts the send box to the turns door with csrf + body, scroll preserved', async () => {
    const { container } = renderPanel()
    const form = container.querySelector('[data-testid="repair-send"]')!
    expect(form.getAttribute('onSubmit') ?? '').toBeDefined()
    const textarea = form.querySelector('textarea')!
    await act(async () => {
      fireEvent.input(textarea, { target: { value: 'clear K17 too' } })
    })
    await act(async () => {
      fireEvent.submit(form)
    })
    expect(posted.length).toBe(1)
    const [url, data, options] = posted[0] as [string, FormData, Record<string, unknown>]
    expect(url).toBe('/quests/q1/console/repair-session/turns')
    expect(data.get('body')).toBe('clear K17 too')
    expect(data.has('_csrf_token')).toBe(true)
    expect(options.preserveScroll).toBe(true)
  })

  it('refetches the audit through the preview door when a repair turn streams in', async () => {
    const fetchMock = vi.fn(() =>
      Promise.resolve({ ok: true, json: () => Promise.resolve(green) })
    )
    vi.stubGlobal('fetch', fetchMock)
    const { container, rerender } = renderPanel()
    expect(fetchMock).not.toHaveBeenCalled()
    await act(async () => {
      rerender(<RepairSessionPanel {...base} lastAgentTurnId="1-9" />)
    })
    expect(fetchMock).toHaveBeenCalledTimes(1)
    expect((fetchMock.mock.calls as unknown[][])[0][0]).toBe(
      '/quests/q1/console/repair-session/preview'
    )
    // the streamed turn moved the audit: the inline result flips to green
    await waitFor(() => {
      expect(container.querySelector('[data-testid="repair-audit"]')!.textContent)
        .toContain('boundary audit green')
    })
  })
})
