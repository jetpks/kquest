import { useEffect, useState } from 'react'

// The shared event feed (I16 Part 9): one EventSource consumer rendering
// typed event lines. The wire frame is `id: <entry-id>\ndata: <envelope-json>`
// — the envelope is exactly `type` + payload (the I15 EventPublisher's frozen
// two-field shape). The browser EventSource reconnects with Last-Event-ID
// natively — the adopted resume semantics — so the feed renders the
// backlog-then-live stream with no extra code. Guarded for jsdom: node's
// jsdom has no EventSource, so the component renders a plain "unavailable"
// note instead of crashing (the tests install a mock).
export type FeedEvent = {
  id: string
  type: string
  payload: Record<string, unknown>
}

// The SSE entry id's publish clock ("<epoch-ms>-<seq>" — the redis
// stream's own time, stamped when the event OCCURRED, not when any client
// drew it). Null when the id doesn't carry a parseable epoch (legacy
// fixtures, synthetic ids) — callers fall back to their own clock.
export function entryIdMs(id: string): number | null {
  const ms = Number(id.split('-')[0])
  return Number.isFinite(ms) && ms > 0 ? ms : null
}

export function parseFeedEvent(raw: string, id: string): FeedEvent {
  try {
    const parsed = JSON.parse(raw) as Record<string, unknown>
    const { type, ...payload } = parsed
    return { id, type: typeof type === 'string' ? type : 'event', payload }
  } catch {
    return { id, type: 'event', payload: { raw } }
  }
}

export default function EventFeed({ url, limit = 30 }: { url: string; limit?: number }) {
  const [events, setEvents] = useState<FeedEvent[]>([])

  useEffect(() => {
    if (typeof window.EventSource === 'undefined') return
    const source = new window.EventSource(url)
    source.onmessage = (e: MessageEvent<string>) => {
      const event = parseFeedEvent(e.data, e.lastEventId)
      setEvents((prev) => [event, ...prev].slice(0, limit))
    }
    return () => source.close()
  }, [url, limit])

  if (typeof window.EventSource === 'undefined') {
    return (
      <div data-testid="event-feed" className="text-xs text-muted-foreground">
        live feed unavailable in this environment
      </div>
    )
  }

  // The event's publish time from the wire: the SSE `id:` line IS the
  // redis entry id ("<epoch-ms>-<seq>" — the stream's own clock), so no
  // extra field rides the envelope.
  const eventTime = (id: string): string => {
    const ms = entryIdMs(id)
    return ms !== null ? new Date(ms).toLocaleString() : ''
  }

  return (
    <div data-testid="event-feed" className="space-y-2 font-mono text-xs">
      {events.length === 0 && (
        <p className="text-muted-foreground">waiting for events…</p>
      )}
      {events.map((event) => (
        <div key={event.id || `${event.type}-${events.indexOf(event)}`} className="space-y-0.5">
          {/* The operator's line law (2026-11-27 ruling): time and event
              type on one muted line ABOVE the message — the message gets
              the full width, untruncated. */}
          <p className="text-muted-foreground/70">
            {eventTime(event.id) && `${eventTime(event.id)} — `}
            <span className="text-primary">{event.type}</span>
          </p>
          <p className="break-words">{message(event.type, event.payload)}</p>
        </div>
      ))}
    </div>
  )
}

// The line's message: the known types render their key fields (the quest
// view's feed law); every OTHER type renders its whole payload JSON,
// untruncated — the operator's 2026-11-27 ruling: never a mystery
// truncation, the message owns the full width.
function message(type: string, payload: Record<string, unknown>): string {
  switch (type) {
    case 'quest.state':
    case 'phase.state':
    case 'frontier.mass':
    case 'spend.tick':
    case 'assurance_alert':
      return summary(type, payload)
    default:
      return JSON.stringify(payload)
  }
}

// The typed line's key payload fields (quest.state / phase.state /
// frontier.mass / spend.tick / assurance_alert — the quest view's feed law).
function summary(type: string, payload: Record<string, unknown>): string {
  const parts: string[] = []
  const add = (key: string) => {
    if (payload[key] !== undefined) parts.push(`${key}=${String(payload[key])}`)
  }
  switch (type) {
    case 'quest.state':
      add('from_state')
      add('to_state')
      break
    case 'phase.state':
      add('kind')
      add('state')
      break
    case 'frontier.mass':
      add('open_entries')
      add('mass')
      break
    case 'spend.tick':
      add('spend_usd')
      add('tokens')
      break
    case 'assurance_alert':
      add('predicate')
      add('quest_id')
      break
    default:
      add('to_state')
      add('predicate')
      add('mass')
  }
  return parts.join(' ')
}
