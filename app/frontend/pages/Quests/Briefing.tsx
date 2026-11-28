import { Head, usePage, router } from '@inertiajs/react'
import { useEffect, useRef, useState, type FormEvent } from 'react'
import { ChevronDownIcon } from 'lucide-react'
import Markdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import {
  Collapsible,
  CollapsibleContent,
  CollapsibleTrigger,
} from '@/components/ui/collapsible'
import { Textarea } from '@/components/ui/textarea'
import { csrfToken } from '@/lib/csrf'
import AppLayout from '@/layouts/AppLayout'
import ShowingOf from '@/components/ShowingOf'
import { AgendaRow, BriefingProps, SharedProps, TranscriptLine } from '@/types'

// THE CHAT (I06 §8 + the §8 amendment / I18 Spec Part 2.5): ONE chat surface
// — the conversation replays from the ledger blob (the transcript list), the
// operator's send box ENQUEUEs a turn (POST to the turns door with the
// `_csrf_token` wire name — NO LLM in the web process; the worker executes
// the agent half), still-enqueued turns render as queued, and the agenda
// list + the agenda_staged gate state + the topic questions + the topic
// render AS TRANSCRIPT CONTEXT — never as forms (no staging inputs, no
// question inputs, no topic-freeze box anywhere in this tree). The
// open-session button (absent session) and the sign-off button (the console
// door, disabled without a session) carry the honest gate line: sign-off
// without staged agenda leaves the worker awaiting_briefing — presented,
// never blocked. ONE EventSource on the frozen stream URL; EVERY event
// reloads the page props (the transcript + queued + gate context refetch).
// ONE agenda row — expand-under, lazily fetched: the snapshot text rides
// its own GET (briefing_agenda_source), fetched on FIRST open only, so a
// thirty-page agenda never bloats the page props. The briefing stays the
// operator's context — a peek, never a page navigation.
function AgendaDoc({ questId, doc }: { questId: string; doc: AgendaRow }) {
  const [content, setContent] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)

  const load = () => {
    if (content !== null || error !== null) return
    fetch(`/quests/${questId}/briefing/agenda/${doc.id}`)
      .then((r) => {
        if (!r.ok) throw new Error(`fetch returned ${r.status}`)
        return r.json()
      })
      .then((data: { snapshot_text?: string }) =>
        setContent(data.snapshot_text ?? ''))
      .catch((e: unknown) =>
        setError(e instanceof Error ? e.message : 'the snapshot could not be read'))
  }

  return (
    <Collapsible onOpenChange={(open) => open && load()}>
      {/* Hover tint DIFFERS from the pane's (bg-muted/40 vs bg-muted/60):
          right after clicking, the row highlight and the opening pane must
          read as two surfaces, not one merged blob. */}
      <CollapsibleTrigger className="group flex w-full gap-2 rounded-md py-1 text-left text-sm hover:bg-muted/40">
        <span className="shrink-0 font-mono text-xs leading-5 text-muted-foreground">
          {doc.urn}
        </span>
        <span className="min-w-0 flex-1">{doc.title}</span>
        <ChevronDownIcon className="mt-1 size-3.5 shrink-0 text-muted-foreground transition-transform group-data-[state=open]:rotate-180" />
      </CollapsibleTrigger>
      <CollapsibleContent>
        {/* Staged pages are markdown (wikis, docs, READMEs) — rendered, same
            as the agent's replies: prose through the typography plugin. */}
        <div className="max-h-[28rem] overflow-y-auto rounded-lg border border-border/40 bg-muted/60 p-3 text-sm">
          {content === null && error === null && <p className="text-muted-foreground">reading the snapshot…</p>}
          {error && <p className="text-destructive">{error}</p>}
          {content !== null && (
            <div className="prose prose-sm dark:prose-invert max-w-none">
              <Markdown remarkPlugins={[remarkGfm]}>{content}</Markdown>
            </div>
          )}
        </div>
      </CollapsibleContent>
    </Collapsible>
  )
}

// One tool line — collapsed to the excerpt by default; when the server
// clamped the payload (`body` present), a Collapsible expands to the full
// text (the blob keeps the verbatim bytes; the 16k clamp notes itself).
function ToolLine({
  arrow,
  label,
  line,
  className,
}: {
  arrow: string
  label: string
  line: { excerpt: string; body?: string }
  className: string
}) {
  const head = (
    <span className="break-all">
      {arrow} {label}
    </span>
  )
  if (!line.body) {
    return <p className={`font-mono text-xs ${className}`}>{head}</p>
  }
  return (
    <Collapsible>
      <CollapsibleTrigger className={`w-full text-left font-mono text-xs ${className}`}>
        {head} <span className="text-muted-foreground/60">[expand]</span>
      </CollapsibleTrigger>
      <CollapsibleContent>
        <pre className="mt-1 overflow-x-auto rounded-lg bg-muted/60 p-2 font-mono text-xs break-words whitespace-pre-wrap">
          {line.body}
        </pre>
      </CollapsibleContent>
    </Collapsible>
  )
}

function ChatLine({ line }: { line: TranscriptLine }) {
  if (line.kind === 'operator') {
    return (
      <div className="flex justify-end">
        <p className="max-w-[80%] rounded-lg bg-primary px-3 py-2 text-sm text-primary-foreground whitespace-pre-wrap">
          {line.body}
        </p>
      </div>
    )
  }
  if (line.kind === 'final') {
    // The agent's markdown, rendered (2026-11-27): prose through the
    // typography plugin (dark-aware), GFM for tables/strikethrough.
    return (
      <div className="flex justify-start">
        <div className="max-w-[85%] rounded-lg bg-muted px-4 py-3">
          <div className="prose prose-sm dark:prose-invert max-w-none">
            <Markdown remarkPlugins={[remarkGfm]}>{line.body}</Markdown>
          </div>
        </div>
      </div>
    )
  }
  if (line.kind === 'tool_call') {
    return (
      <ToolLine
        arrow="→"
        label={`${line.tool}(${line.excerpt})`}
        line={line}
        className="text-muted-foreground"
      />
    )
  }
  if (line.kind === 'tool_result') {
    return (
      <ToolLine
        arrow="←"
        label={`${line.tool}${line.is_error ? ' (error)' : ''}: ${line.excerpt}`}
        line={line}
        className={line.is_error ? 'text-destructive' : 'text-muted-foreground'}
      />
    )
  }
  return (
    <p className="rounded border border-dashed px-2 py-1 font-mono text-xs text-muted-foreground">
      [salvaged partial — audit only] {line.body}
    </p>
  )
}

export default function Briefing() {
  const { current_user } = usePage<SharedProps>().props
  const p = usePage<BriefingProps>().props
  const live = !!p.session

  // The chat pane: bottom-anchored. A new batch of lines (the SSE reload,
  // the send) scrolls to the newest ONLY when the operator is already at
  // (or near) the bottom — never yanks someone reading older turns. Mount
  // always lands at the newest.
  const paneRef = useRef<HTMLDivElement>(null)
  const stickRef = useRef(true)
  const lineCount = p.transcript.lines.length
  useEffect(() => {
    const el = paneRef.current
    if (el && stickRef.current) el.scrollTop = el.scrollHeight
  }, [lineCount])

  // The draft + the Inertia send: preserveScroll keeps the page where it
  // was (the old native full-page POST landed at the top — the 2026-11-27
  // complaint), the pane's own bottom-anchor handles the "show me the new
  // messages" half. Inertia carries the XSRF cookie as the CSRF header.
  const [draft, setDraft] = useState('')
  const [sending, setSending] = useState(false)

  function send(e: FormEvent) {
    e.preventDefault()
    if (!live || !draft.trim() || sending) return
    setSending(true)
    const data = new FormData()
    data.append('_csrf_token', csrfToken())
    data.append('body', draft)
    router.post(`/quests/${p.quest.id}/briefing/turns`, data, {
      preserveScroll: true,
      onSuccess: () => {
        setDraft('')
        setSending(false)
      },
      onError: () => setSending(false),
    })
  }

  useEffect(() => {
    // jsdom has no EventSource — the EventFeed guard pattern; the tests
    // install a mock. ONE subscription, owned by the page (no new files).
    if (typeof window.EventSource === 'undefined') return
    const source = new window.EventSource(p.stream_url)
    source.onopen = () => setStreamLive(true)
    source.onerror = () => setStreamLive(false)
    source.onmessage = () => {
      setLastEventAt(Date.now())
      router.reload()
    }
    return () => source.close()
  }, [p.stream_url])

  // The activity status (2026-11-27: "is it hung or just working?" — the
  // operator's tending question): the last transcript line carries the
  // turn's shape, the SSE cadence carries the liveness.
  //   operator-last   → the turn is queued, the worker hasn't picked it up
  //   final-last      → the reply is in — awaiting the operator's steer
  //   mid-turn lines  → working while events flow; quiet past two minutes
  //                     is the check-the-console cue
  const [streamLive, setStreamLive] = useState(false)
  const [lastEventAt, setLastEventAt] = useState<number | null>(null)
  const [now, setNow] = useState(Date.now())
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 5_000)
    return () => clearInterval(t)
  }, [])
  const lastLine = p.transcript.lines[p.transcript.lines.length - 1]
  const age = lastEventAt === null ? null : now - lastEventAt
  const status: { label: string; detail: string; dot: string } = (() => {
    if (!live) return { label: 'no session', detail: 'open a briefing session to steer the agent', dot: 'bg-muted-foreground/40' }
    if (!lastLine || lastLine.kind === 'operator')
      return { label: 'turn queued', detail: 'the worker picks it up on its next tick', dot: 'bg-chart-3' }
    if (lastLine.kind === 'final')
      return { label: 'reply in', detail: 'the agent is done — your move', dot: 'bg-chart-2' }
    if (age === null)
      return { label: 'working', detail: 'mid-turn — waiting for the first event', dot: 'bg-chart-3' }
    if (age < 120_000)
      return { label: 'working', detail: `mid-turn — last event ${Math.max(1, Math.round(age / 1000))}s ago`, dot: 'bg-chart-3' }
    return { label: `quiet ${Math.round(age / 60_000)}m`,
             detail: 'no events for a while — check the console if this persists', dot: 'bg-chart-5' }
  })()

  return (
    <AppLayout>
      <Head title={`Briefing — ${p.quest.topic}`} />
      <div className="mx-auto max-w-4xl space-y-4 p-6">
        <section data-testid="briefing-header">
          <h1 className="text-xl font-semibold">{p.quest.topic}</h1>
          <p className="text-sm text-muted-foreground">
            state {p.quest.state}
            {p.binding_phase && ` · binding phase ${p.binding_phase}`}
          </p>
        </section>

        <section data-testid="session-state" className="space-y-2">
          <Card>
            <CardHeader>
              <CardTitle className="text-sm">Briefing session</CardTitle>
              <CardDescription className="text-xs">
                the launch gate: mode interactive, driver operator — one active writer per quest
              </CardDescription>
            </CardHeader>
            <CardContent className="space-y-2 text-sm">
              {live ? (
                <p data-testid="session-live">
                  live session {p.session!.id.slice(0, 8)} ({p.session!.model}) — the operator holds
                  the write gate
                </p>
              ) : (
                <p data-testid="session-absent" className="text-muted-foreground">
                  no open briefing session.
                </p>
              )}
              {!live && (
                <form method="post" action={`/quests/${p.quest.id}/briefing/session`}>
                  <input type="hidden" name="_csrf_token" value={csrfToken()} />
                  <button type="submit" className="rounded border px-2 py-1 text-sm">
                    Open the briefing session
                  </button>
                </form>
              )}
              <form method="post" action={`/quests/${p.quest.id}/console/session/end`}>
                <input type="hidden" name="_csrf_token" value={csrfToken()} />
                <button type="submit" disabled={!live}
                        className="rounded border px-2 py-1 text-sm disabled:opacity-40">
                  Sign-off (ends the session)
                </button>
                <span className="ml-2 text-xs text-muted-foreground" data-testid="gate-honesty">
                  {p.agenda_staged
                    ? 'the sign-off is the autonomy threshold — the orchestrator resumes at its next tick'
                    : 'sign-off without staged agenda leaves the worker awaiting_briefing (presented, never blocked)'}
                </span>
              </form>
            </CardContent>
          </Card>
        </section>

        <section data-testid="agenda-gate" className="text-sm">
          <span className="font-medium">agenda_staged gate: </span>
          <span data-testid="agenda-staged-state" className={p.agenda_staged ? '' : 'text-muted-foreground'}>
            {p.agenda_staged
              ? 'STAGED — the briefing-init phase_complete → decompose transition hands autonomy.'
              : 'not staged — sign-off without staged agenda leaves the worker awaiting_briefing (presented, never blocked).'}
          </span>
        </section>

        <section data-testid="chat-transcript" className="space-y-2">
          <h2 className="text-lg font-semibold">Conversation</h2>
          {p.transcript.lines.length === 0 && (
            <p className="text-sm text-muted-foreground">
              nothing said yet — say what the quest should answer.
            </p>
          )}
          {/* The bounded chat pane — bottom-anchored (see paneRef). */}
          <div
            ref={paneRef}
            onScroll={() => {
              const el = paneRef.current
              if (el) {
                stickRef.current =
                  el.scrollHeight - el.scrollTop - el.clientHeight < 80
              }
            }}
            className="max-h-[32rem] space-y-2 overflow-y-auto rounded-lg p-1"
          >
            {p.transcript.lines.map((line, i) => (
              <ChatLine key={i} line={line} />
            ))}
          </div>
          {p.transcript.omitted > 0 && (
            <p className="text-xs text-muted-foreground">
              showing the last {p.transcript.lines.length} of{' '}
              {p.transcript.lines.length + p.transcript.omitted} lines.
            </p>
          )}
        </section>

        {p.queued.length > 0 && (
          <section data-testid="queued-turns" className="space-y-1">
            <h2 className="text-sm font-semibold">Queued (the worker will serve these)</h2>
            {p.queued.map((turn) => (
              <p key={turn.id} className="text-sm text-muted-foreground">
                #{turn.seq} · {turn.body}
              </p>
            ))}
          </section>
        )}

        {p.unsent.length > 0 && (
          <section data-testid="unsent-turns" className="space-y-1">
            <h2 className="text-sm font-semibold text-muted-foreground">
              Unsent — a closed session never consumes these; the next sign-off dead-letters
              them
            </h2>
            {p.unsent.map((turn) => (
              <p key={turn.id} className="text-sm text-muted-foreground">
                #{turn.seq} · {turn.body}
              </p>
            ))}
          </section>
        )}

        {/* The activity status line — the tending answer, always visible. */}
        <section data-testid="turn-status" className="flex items-center gap-2 text-sm">
          <span className={`size-2 shrink-0 rounded-full ${status.dot}`} />
          <span className="font-medium">{status.label}</span>
          <span className="text-muted-foreground">{status.detail}</span>
          {!streamLive && live && (
            <span className="text-destructive">· stream reconnecting</span>
          )}
        </section>

        <section data-testid="send-turn" className="space-y-2">
          <form onSubmit={send} className="space-y-2">
            <Textarea
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder={live ? 'steer the agent — it searches, stages, and writes the questions' : 'open a briefing session first'}
              disabled={!live}
              rows={3}
            />
            <Button type="submit" size="sm" disabled={!live || !draft.trim() || sending}>
              Send (enqueues the turn — the worker replies in the transcript)
            </Button>
          </form>
        </section>

        {/* The lower area's own sections: Context heads it (an h2 peer
            of Conversation), then Topic, Topic questions, and Agenda each
            carry their own labeled block — three subsections, not one
            strip. */}
        <section data-testid="context-strip" className="space-y-5">
          <header className="space-y-1">
            <h2 className="text-lg font-semibold">Context</h2>
            <p className="text-sm text-muted-foreground">
              emerging from the conversation
            </p>
          </header>

          <div className="space-y-1">
            <h3 className="text-xs font-semibold tracking-widest text-muted-foreground uppercase">
              Topic
            </h3>
            <p className="text-base leading-relaxed">{p.topic}</p>
          </div>
          <div className="space-y-2">
            <h3 className="text-sm font-semibold">
              Topic questions ({p.topic_questions.length})
            </h3>
            {/* The briefing's product: each question is its own scannable
                row — a number chip, breathing room, readable leading —
                never a wall of text. */}
            {p.topic_questions.length > 0 ? (
              <ol className="mt-2 space-y-3">
                {p.topic_questions.map((q, i) => (
                  <li key={`${i}-${q}`} className="flex gap-3">
                    <span className="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full bg-muted font-mono text-xs text-muted-foreground">
                      {i + 1}
                    </span>
                    <p className="text-sm leading-relaxed">{q}</p>
                  </li>
                ))}
              </ol>
            ) : (
              <p className="text-sm text-muted-foreground">
                none recorded yet — the agent writes them.
              </p>
            )}
          </div>
          <div className="space-y-2">
            <h3 className="text-sm font-semibold">Agenda ({p.agenda.rows.length})</h3>
            {/* URN first: it is the fixed-width identity token — the titles
                align into a scannable column against it. */}
            {p.agenda.rows.length > 0 ? (
              <div className="mt-2 space-y-1.5">
                {p.agenda.rows.map((doc) => (
                  <AgendaDoc key={doc.id} questId={p.quest.id} doc={doc} />
                ))}
              </div>
            ) : (
              <p className="text-sm text-muted-foreground">
                nothing staged yet — the agent searches and stages.
              </p>
            )}
            <ShowingOf listing={p.agenda} />
          </div>
        </section>

        <section data-testid="surface-links" className="space-x-4 text-sm">
          <a href={p.console_url} className="underline">Console</a>
          <a href={p.view_url} className="underline">Quest view</a>
          {current_user && <span className="text-muted-foreground">signed in as {current_user.username}</span>}
        </section>
      </div>
    </AppLayout>
  )
}
