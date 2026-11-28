import { act, render } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { entryIdMs } from '@/components/EventFeed'
import { useQuestStream } from './use-quest-stream'

// The ops-feed clock law (the operator's 2026-11-28 ruling): an event's
// timestamp is when it OCCURRED — the redis entry id's publish clock —
// never when this client drew it. A replayed backlog drawn minutes later
// must still read as the moment it was published.

describe('entryIdMs', () => {
  it('reads the publish clock from a redis entry id', () => {
    expect(entryIdMs('1795858860000-0')).toBe(1795858860000)
    expect(entryIdMs('1795858860000-17')).toBe(1795858860000)
  })

  it('falls back to null for unparseable ids', () => {
    expect(entryIdMs('')).toBeNull()
    expect(entryIdMs('abc-1')).toBeNull()
    expect(entryIdMs('0-0')).toBeNull()
  })
})

describe('useQuestStream event clock', () => {
  afterEach(() => {
    vi.restoreAllMocks()
    // @ts-expect-error test teardown of the global stub
    delete globalThis.window.EventSource
  })

  it('stamps events with the publish clock from the wire, not the receipt clock', async () => {
    const OCCURRED = 1795858860000 // 2026-11-28T02:41:00-0700 on the wire
    const instances: EventSourceStub[] = []
    class EventSourceStub {
      onmessage: ((e: unknown) => void) | null = null
      onopen: (() => void) | null = null
      onerror: (() => void) | null = null
      close = () => {}
      constructor() {
        instances.push(this)
      }
    }
    vi.stubGlobal('EventSource', EventSourceStub)

    let seen: number | undefined
    const Probe = () => {
      const stream = useQuestStream('/stream')
      seen = stream.events[0]?.at
      return null
    }
    render(<Probe />)

    const source = instances[0]
    expect(source?.onmessage).toBeTruthy()
    act(() => {
      source!.onmessage!({
        data: JSON.stringify({ type: 'phase.state', kind: 'decompose', state: 'running' }),
        lastEventId: `${OCCURRED}-3`,
      })
    })

    expect(seen).toBe(OCCURRED)
  })
})
