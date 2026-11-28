import { useEffect, useState } from 'react'
import { entryIdMs, parseFeedEvent, type FeedEvent } from '@/components/EventFeed'

// The console's live-stream consumer (2026-11-27 UI revamp): one hook
// owning the EventSource and the received-time bookkeeping the derived
// signals need. The envelope law is the I15 catalog (type + payload, string
// keys); EventSource's native Last-Event-ID reconnect carries the resume
// semantics (backlog then live). Guarded for jsdom like EventFeed: no
// EventSource, no crash — the console renders its unavailable state.
export type ConsoleEvent = FeedEvent & { at: number }

export type QuestConnection =
  | 'unavailable'
  | 'connecting'
  | 'live'
  | 'reconnecting'

export type QuestStream = {
  connection: QuestConnection
  events: ConsoleEvent[]
  now: number
}

const EVENT_CAP = 300

export function useQuestStream(
  url: string,
  { pollMs = 15_000 }: { pollMs?: number } = {}
): QuestStream {
  const hasEventSource =
    typeof window !== 'undefined' && typeof window.EventSource !== 'undefined'
  const [events, setEvents] = useState<ConsoleEvent[]>([])
  const [connection, setConnection] = useState<QuestConnection>(
    hasEventSource ? 'connecting' : 'unavailable'
  )
  // now-tick: the derived signals (transcript silence, streak age) must age
  // even when the stream itself is quiet — a re-render every pollMs keeps
  // the displayed numbers honest without a second timer per signal.
  const [now, setNow] = useState(Date.now())

  useEffect(() => {
    if (!hasEventSource) return
    const source = new window.EventSource(url)
    source.onopen = () => setConnection('live')
    source.onerror = () => setConnection('reconnecting')
    source.onmessage = (e: MessageEvent<string>) => {
      // `at` is when the event OCCURRED (the redis entry id's publish
      // clock), never when this client drew it — the operator's
      // 2026-11-28 ruling: the ops feed's timestamps must survive
      // reconnects and backlog replays (a replayed backlog drawn at
      // 03:00 still reads as the 02:41 event it was). The receipt
      // clock is only the unparseable-id fallback.
      const event: ConsoleEvent = {
        ...parseFeedEvent(e.data, e.lastEventId),
        at: entryIdMs(e.lastEventId) ?? Date.now(),
      }
      setEvents((prev) => [event, ...prev].slice(0, EVENT_CAP))
    }
    return () => source.close()
  }, [url, hasEventSource])

  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), pollMs)
    return () => clearInterval(t)
  }, [pollMs])

  return { connection, events, now }
}

// The wire payload accessors (string keys, JSON-wire shapes — never trust
// the wire: every read falls back).
export const num = (v: unknown, fallback = 0): number =>
  typeof v === 'number' && Number.isFinite(v)
    ? v
    : typeof v === 'string' && v !== '' && Number.isFinite(Number(v))
      ? Number(v)
      : fallback

export const str = (v: unknown): string | null =>
  typeof v === 'string' && v !== '' ? v : null
