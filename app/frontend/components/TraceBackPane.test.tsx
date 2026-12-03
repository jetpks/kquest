import { act, fireEvent, render, waitFor } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import TraceBackPane, { readRefusal } from './TraceBackPane'
import type { SampledClaim } from '@/types'

// The trace-back pane's tests (quest restructure stage 2, I22 `report-view`;
// K36's confirmability check as a UI): the FOUR STATES each rendered, never
// implied — empty (a claim with no span: nothing to trace), loading (the
// slice is being read — the button disabled, says so), error (the serve
// door's refusal VERBATIM — the 422's pin-broken message or the 404 — with
// the next step and a working retry), success (the cited bytes at their
// coordinates, the pin) — and the WIRED path pinned: GET
// /quests/<id>/graph/evidence/<evidence_id>/span (the EXISTING serve route,
// never re-derived), one read per traced span, nothing fetched on mount.
const claim: SampledClaim = {
  claim_id: 'k1', quest_seq: 41, text: 'COMPARATIVE, NOT ABSOLUTE, VALIDITY', grade: 'independent-attested',
  terminal_type: null, kind: 'restatement', channels: 2, sources: 2, leaf_channels: 1, own_channels: 1,
  rivals: 0, rival_set: [], path_closed: true, derived_arm: true, cosine: 0.42,
  why: 'independent-attested on 2 channels',
  spans: [
    { evidence_id: 'e1', relation: 'supports', reading: 'the anchor of the root', source_id: 's1', source_urn: 'kb:src:AAAAAAAAA',
      byte_start: 16, byte_end: 24, snapshot_byte_count: 3584, via: 'own' },
    { evidence_id: 'e2', relation: 'supports', reading: 'the leaf anchor', source_id: 's2', source_urn: 'kb:src:BBBBBBBBB',
      byte_start: 32, byte_end: 40, snapshot_byte_count: 3584, via: 'K19' },
  ],
  spans_total: 2, spans_more: 0,
}
const labels = { 'independent-attested': 'independent-attested', established: 'established' }

function renderPane(c: Partial<SampledClaim> = {}) {
  return render(<TraceBackPane questId="q1" claim={{ ...claim, ...c }} labels={labels} />)
}

function trace(container: HTMLElement, index = 0) {
  const button = container.querySelectorAll('[data-testid="trace-button"]')[index] as HTMLButtonElement
  fireEvent.click(button)
}

describe('TraceBackPane', () => {
  afterEach(() => vi.unstubAllGlobals())

  it('fetches nothing on mount and lists the warrant spans with their coordinates (idle)', () => {
    const fetchMock = vi.fn()
    vi.stubGlobal('fetch', fetchMock)
    const { container } = renderPane()
    expect(container.querySelector('[data-testid="trace-back"]')!.getAttribute('data-state')).toBe('idle')
    expect(fetchMock).not.toHaveBeenCalled()
    const spans = container.querySelectorAll('[data-testid="trace-span"]')
    expect(spans.length).toBe(2)
    expect(spans[0].textContent).toContain('own')
    expect(spans[0].textContent).toContain('bytes 16–24 of 3584 · kb:src:AAAAAAAAA')
    expect(spans[1].textContent).toContain('K19')
    expect(container.querySelector('[data-testid="trace-grade"]')!.textContent).toBe('independent-attested')
    expect(container.querySelector('[data-testid="trace-why"]')!.textContent).toBe('independent-attested on 2 channels')
    expect(container.querySelector('[data-testid="trace-warrant"]')!.textContent).toContain('leaves 1 · own anchors 1')
    expect(container.querySelector('[data-testid="trace-spans-more"]')).toBeNull()
  })

  it('renders the empty state: a claim with no anchor yet has nothing to trace', () => {
    const { container } = renderPane({ spans: [], spans_total: 0, grade: 'open', rivals: 0 })
    expect(container.querySelector('[data-testid="trace-back"]')!.getAttribute('data-state')).toBe('empty')
    expect(container.querySelector('[data-testid="trace-empty"]')!.textContent).toContain('no anchor yet')
    expect(container.querySelector('[data-testid="trace-button"]')).toBeNull()
  })

  it('renders the loading state while the slice is read, then success with the bytes and the pin — through the existing serve route', async () => {
    let resolve!: (r: unknown) => void
    const fetchMock = vi.fn((_url: string) => new Promise((r) => { resolve = r }))
    vi.stubGlobal('fetch', fetchMock)
    const { container } = renderPane()
    trace(container, 1)
    expect(fetchMock).toHaveBeenCalledTimes(1)
    expect(fetchMock.mock.calls[0][0]).toBe('/quests/q1/graph/evidence/e2/span')
    expect(container.querySelector('[data-testid="trace-back"]')!.getAttribute('data-state')).toBe('loading')
    expect(container.querySelector('[data-testid="trace-loading"]')!.textContent).toContain('reading the snapshot')
    expect((container.querySelectorAll('[data-testid="trace-button"]')[1] as HTMLButtonElement).disabled).toBe(true)
    await act(async () => {
      resolve({ ok: true, status: 200, json: async () => ({
        evidence_id: 'e2', source_urn: 'kb:src:BBBBBBBBB', byte_start: 32, byte_end: 40, reading: 'the leaf anchor',
        snapshot_byte_count: 3584, cited_text: 'independent testimony', verified: true,
      }) })
    })
    expect(container.querySelector('[data-testid="trace-back"]')!.getAttribute('data-state')).toBe('success')
    expect(container.querySelector('[data-testid="trace-bytes"]')!.textContent).toBe('independent testimony')
    expect(container.querySelector('[data-testid="trace-verified"]')!.textContent).toBe('byte-pinned · bytes 32–40 of 3584 · verified')
    // the other span is untouched: nothing traced for it
    expect(container.querySelectorAll('[data-testid="trace-span"]')[0].getAttribute('data-state')).toBe('idle')
  })

  it('renders the error state with the door refusal verbatim, the next step, and a retry that reads again', async () => {
    const fetchMock = vi.fn()
      .mockResolvedValueOnce({ ok: false, status: 422, json: async () => ({ errors: ['snapshot pin broken: evidence e1 pins 3584 bytes but the store\'s snapshot for kb:src:AAAAAAAAA is 6'] }) })
      .mockResolvedValueOnce({ ok: true, status: 200, json: async () => ({
        evidence_id: 'e1', source_urn: 'kb:src:AAAAAAAAA', byte_start: 16, byte_end: 24, reading: 'the anchor of the root',
        snapshot_byte_count: 3584, cited_text: 'the anchor', verified: true,
      }) })
    vi.stubGlobal('fetch', fetchMock)
    const { container } = renderPane()
    trace(container, 0)
    await waitFor(() => expect(container.querySelector('[data-testid="trace-error"]')).not.toBeNull())
    expect(container.querySelector('[data-testid="trace-back"]')!.getAttribute('data-state')).toBe('error')
    const alert = container.querySelector('[data-testid="trace-error"]')!
    expect(alert.textContent).toContain('the serve door refused the slice')
    expect(alert.querySelector('[data-testid="trace-error-message"]')!.textContent)
      .toContain("snapshot pin broken: evidence e1 pins 3584 bytes but the store's snapshot for kb:src:AAAAAAAAA is 6")
    expect(alert.textContent).toContain('re-fetch the source or inspect the store')
    fireEvent.click(container.querySelector('[data-testid="trace-retry"]')!)
    await waitFor(() => expect(container.querySelector('[data-testid="trace-bytes"]')!.textContent).toBe('the anchor'))
    expect(fetchMock).toHaveBeenCalledTimes(2)
    expect(fetchMock.mock.calls[1][0]).toBe('/quests/q1/graph/evidence/e1/span')
    expect(container.querySelector('[data-testid="trace-error"]')).toBeNull()
  })

  it('names a 404 and an unreadable body without a class name', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValueOnce({ ok: false, status: 404, json: async () => ({ error: 'Not found' }) }))
    const first = renderPane()
    trace(first.container, 0)
    await waitFor(() => expect(first.container.querySelector('[data-testid="trace-error-message"]')!.textContent).toBe('Not found'))
    first.unmount()
    vi.stubGlobal('fetch', vi.fn().mockRejectedValueOnce(new Error('boom')))
    const second = renderPane()
    trace(second.container, 0)
    await waitFor(() => expect(second.container.querySelector('[data-testid="trace-error-message"]')!.textContent).toBe('boom'))
    expect(readRefusal(503, null)).toBe('the span route answered 503')
  })

  it('names the rival set on a contested claim and says "showing N of M" over the span cap', () => {
    const { container } = renderPane({
      rivals: 1, why: 'contested — 1 rival span',
      rival_set: [{ relation: 'undercuts', evidence_id: 'e9', reading: 'a counter-reading', source_id: 's3', byte_start: 64, byte_end: 72 }],
      spans_more: 3, spans_total: 5,
    })
    expect(container.querySelector('[data-testid="trace-rival"]')!.textContent).toContain('undercuts — a counter-reading')
    expect(container.querySelector('[data-testid="trace-spans-more"]')!.textContent).toBe('showing 2 of 5 spans')
  })
})
