import { Head, usePage, router } from '@inertiajs/react'
import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import { ChevronDownIcon } from 'lucide-react'
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card'
import {
  Collapsible,
  CollapsibleContent,
  CollapsibleTrigger,
} from '@/components/ui/collapsible'
import { InputGroup } from '@/components/ui/input-group'
import { InputGroupAddon } from '@/components/ui/input-group'
import { InputGroupButton } from '@/components/ui/input-group'
import { InputGroupTextarea } from '@/components/ui/input-group'
import { csrfToken } from '@/lib/csrf'
import { PenTurnContext, type PenHandoffEntry } from '@/lib/pen-door'
import AppLayout from '@/layouts/AppLayout'
import ShowingOf from '@/components/ShowingOf'
import SkeletonPen from '@/components/SkeletonPen'
import TranscriptChat, { MarkdownText } from '@/components/TranscriptChat'
import { AgendaRow, BriefingProps, SharedProps } from '@/types'

// THE CHAT (I06 §8 + the §8 amendment / I18 Spec Part 2.5): ONE chat surface
// — the conversation replays from the ledger blob (the transcript list), the
// operator's send box ENQUEUEs a turn (POST to the turns door with the
// `_csrf_token` wire name — NO LLM in the web process; the worker executes
// the agent half), still-enqueued turns render as queued, and the agenda
// list + the agenda_staged gate state + the topic render AS TRANSCRIPT
// CONTEXT — never as forms (no staging inputs, no question inputs, no
// topic-freeze box anywhere in this tree). The open-session button (absent
// session) carries the honest gate line. ONE EventSource on the frozen
// stream URL; EVERY event reloads the page props (the transcript + queued +
// gate context refetch).
//
// I51 `briefing-pen` gives the page the PEN and a TERMINUS (Spec §S5.3, note
// §2.4/§2.6): the skeleton arrives as the ONE `p.skeleton` payload — the same
// artefact the Report tab and the frontier panel mount, through the same
// `components/Outline.tsx` — with its staged rows, the operator's controls on
// each chapter, the add form, the staged/accepted/budget signal and the
// `Finalize` button, all composed by `components/SkeletonPen.tsx`. The flat
// `Topic questions` list is GONE (it was the chapter texts' stand-in; the
// artefact itself is here now — BRIEF §6 L17/L22), and so is the console
// sign-off form this page used to offer: Finalize is the terminus, and the
// sign-off door stays reachable from the console (§2.6). The two `sign-off`
// sentences are rewritten with it: staging an agenda is still a conjunct of
// the build's own transition, but it no longer hands autonomy off — the
// Finalize does (D4).
//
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
          {content !== null && <MarkdownText body={content} />}
        </div>
      </CollapsibleContent>
    </Collapsible>
  )
}

// One tool line — collapsed to the excerpt by default; when the server
// clamped the payload (`body` present), a Collapsible expands to the full
// text (the blob keeps the verbatim bytes; the 16k clamp notes itself).
// The line rendering lives in the SHARED TranscriptChat component (I06
// Lane B's extraction) — this page composes it unchanged.

export default function Briefing() {
  const { current_user } = usePage<SharedProps>().props
  const p = usePage<BriefingProps>().props
  // `live` means an open CONVERSATION, never merely "a session row exists"
  // (I53 `creation-door`, Spec §S2): the runner serves a session BY ITS PURPOSE
  // and the launcher summons a worker only for the two conversations
  // (`Queries::BriefingState::CONVERSATIONS` — briefing | repair). An
  // `operator_write` session holds the write gate for its own tool calls and
  // has nothing for a worker to serve. Keying this on `!!p.session` hid the one
  // control that would ADOPT such a row while it held the gate — the stop the
  // creation door produced (the operator: "there's no open briefing button").
  // That Ruby list is the ONE copy; this is its two-value transcription (the
  // page cannot import Ruby). A session with no purpose is NOT a conversation.
  const open = p.session
  const live = !!open && (open.purpose === 'briefing' || open.purpose === 'repair')
  // The inert state: a session is open and no conversation serves it. The
  // briefing door ADOPTS such a row (one column, `OperatorWrite.reuse!`), so the
  // page names that door instead of pretending nothing is open.
  const inert = !!open && !live

  // THE TURN (I58 §S2.1): ONE derivation from the three signals the page
  // already reads — `open`/`inert`, `p.queued`, the last transcript line — and
  // the status line and every pen control read this one value. A queued turn
  // reads `turn queued` WHATEVER the last line says (the base derivation
  // ignored `p.queued` and let a just-enqueued turn read `reply in`); a
  // line-less session reads `your move` — nothing said yet, the pen is yours;
  // steer the agent when you want a reply.
  const lastLine = p.transcript.lines[p.transcript.lines.length - 1]
  const turn: 'none' | 'inert' | 'queued' | 'operator' | 'working' = (() => {
    if (!open) return 'none'
    if (inert) return 'inert'
    if (p.queued.length > 0 || lastLine?.kind === 'operator') return 'queued'
    if (!lastLine || lastLine.kind === 'final') return 'operator'
    return 'working'
  })()

  // The draft + the Inertia send: preserveScroll keeps the page where it
  // was (the old native full-page POST landed at the top — the 2026-11-27
  // complaint); the shared box owns the show-me-the-newest half now (the
  // scroller's live-edge anchor — the pane ref and the stick effect are
  // the box's, not the page's). Inertia carries the XSRF cookie as the
  // CSRF header.
  const [draft, setDraft] = useState('')
  const [sending, setSending] = useState(false)
  // THE HAND-OFF (I58 §S2.4): the pen closes while it is in flight — the dirty
  // forms' bytes were read in the synchronous block in `send` (a disabled
  // field is EXCLUDED from FormData, so nothing is read from the DOM after
  // that block), the saves go out one at a time, and the turn is enqueued only
  // after the last save lands. A refused save stops the hand-off and the pen
  // re-opens: the turn is still the operator's.
  const [handoff, setHandoff] = useState(false)
  const registry = useRef(new Map<string, PenHandoffEntry>())
  const register = useCallback((entry: PenHandoffEntry) => {
    registry.current.set(entry.order, entry)
    return () => {
      if (registry.current.get(entry.order) === entry) registry.current.delete(entry.order)
    }
  }, [])
  // THE PEN IS THE OPERATOR'S (I58 §S2.1) iff the open conversation is a
  // BRIEFING (under `repair` the doors refuse `no open briefing session`
  // server-side, and the page already says why at the session card), the turn
  // is `operator`, and no hand-off is in flight. The composer is NOT a pen
  // control: it stays enabled whenever a conversation is live.
  const operatorsTurn = !!open && open.purpose === 'briefing' && turn === 'operator' && !handoff
  const turnContext = useMemo(() => ({ operatorsTurn, register }), [operatorsTurn, register])

  function send(e: FormEvent) {
    e.preventDefault()
    if (!live || !draft.trim() || sending) return
    // THE HAND-OFF'S SYNCHRONOUS BLOCK (I58 §S2.4): everything below happens
    // before the FIRST await — React renders nothing inside a handler, so the
    // flip cannot disable a field before its bytes are read, and nothing is
    // read from the DOM after the block.
    const body = draft
    const turnData = new FormData()
    turnData.append('_csrf_token', csrfToken())
    turnData.append('body', body)
    setSending(true)
    setHandoff(true)
    const saves = [...registry.current.values()]
      .filter((entry) => entry.dirty())
      .sort((a, b) => (a.order < b.order ? -1 : a.order > b.order ? 1 : 0))
      .map((entry) => ({ entry, data: entry.data() }))
    void (async () => {
      // One at a time, each awaited to its end — Inertia's sync visit stream
      // is `maxConcurrent: 1, interruptible: true`, so a second `router.post`
      // would CANCEL the one in flight. The first refused save stops the
      // hand-off: the door's own line is already rendered under the refused
      // form, the saves that landed stay landed, the composer keeps its draft,
      // the pen re-opens.
      for (const { entry, data } of saves) {
        const landed = await entry.save(data)
        if (!landed) {
          setHandoff(false)
          setSending(false)
          return
        }
      }
      // The last save has landed — and only then — the turn is posted exactly
      // as before; on its success the composer's draft clears. A refused turn
      // post leaves the saves landed and the pen re-open.
      router.post(`/quests/${p.quest.id}/briefing/turns`, turnData, {
        preserveScroll: true,
        onFinish: () => setHandoff(false),
        onSuccess: () => {
          setDraft('')
          setSending(false)
        },
        onError: () => setSending(false),
      })
    })()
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
  const age = lastEventAt === null ? null : now - lastEventAt
  const status: { label: string; detail: string; dot: string } = (() => {
    if (turn === 'none') return { label: 'no session', detail: 'open a briefing session to steer the agent', dot: 'bg-muted-foreground/40' }
    // A session IS open here — never say "no session" over one (an inert row is
    // the stop, not an absence: the adopt door below is the next step).
    if (turn === 'inert') return { label: 'session inert', detail: 'no conversation to serve — open the briefing session to adopt it and the queued turns run', dot: 'bg-chart-5' }
    if (turn === 'queued')
      return { label: 'turn queued', detail: 'the worker picks it up on its next tick', dot: 'bg-chart-3' }
    if (turn === 'operator' && lastLine)
      return { label: 'reply in', detail: 'the agent is done — your move', dot: 'bg-chart-2' }
    if (turn === 'operator')
      return { label: 'your move', detail: 'nothing said yet — the pen is yours; steer the agent when you want a reply', dot: 'bg-chart-2' }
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
              {/* "a session is open" — keyed on `open`, NOT on `live`: an inert
                  session holds the write gate and is not absent (§S2.2). */}
              {open ? (
                <p data-testid="session-live">
                  live session {open.id.slice(0, 8)} ({open.model}) — the operator holds
                  the write gate
                  {open.purpose && <> · purpose {open.purpose}</>}
                </p>
              ) : (
                <p data-testid="session-absent" className="text-muted-foreground">
                  no open briefing session.
                </p>
              )}
              {/* A session's PURPOSE is the contract that serves it (§S1.5): a
                  repair session is not a briefing, and the pen writes through a
                  briefing one. The server's word, never a guess. The warning is
                  the REPAIR case only — printing it over an `operator_write`
                  session would call an inert row a repair (§S2.3). */}
              {open?.purpose === 'repair' && (
                <p data-testid="session-purpose" className="text-xs text-muted-foreground">
                  this is a repair session — a repair session stewards the graph and
                  cannot accept a skeleton; the pen writes through a briefing session.
                </p>
              )}
              {/* …and the INERT case says its own truth: the gate is held, no
                  worker has anything to serve, and the form below is the adopt. */}
              {inert && (
                <p data-testid="session-inert" className="text-xs text-muted-foreground">
                  {open!.purpose ? `this is a ${open!.purpose} session` : 'this session names no purpose'} — it
                  holds the write gate, but no conversation is queued for a worker to serve.
                  “Open the briefing session” below ADOPTS this same session (one column) and the
                  turns already queued are then served.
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
              {/* The TERMINUS (I51 §S5.3, note §2.6): this page used to offer
                  the console sign-off as its end. It does not any more —
                  Finalize accepts the skeleton and releases the build, and
                  signing a session off without it leaves the quest in briefing.
                  The console door stays reachable (the links below). */}
              <span className="text-xs text-muted-foreground" data-testid="gate-honesty">
                Finalize (below) is the terminus — it accepts the skeleton and releases the build.
                Closing this session without it leaves the quest in briefing; the sign-off door is
                still on the console.
              </span>
            </CardContent>
          </Card>
        </section>

        {/* The agenda_staged STATE is still the build's own conjunct
            (`briefing-init phase_complete agenda_staged AND quest_theta=…`) — but
            it no longer hands autonomy off, so the sentence says what it is now: a
            conjunct of the build's transition, not the hand-off. I51 §D4. */}
        <section data-testid="agenda-gate" className="text-sm">
          <span className="font-medium">agenda_staged gate: </span>
          <span data-testid="agenda-staged-state" className={p.agenda_staged ? '' : 'text-muted-foreground'}>
            {p.agenda_staged
              ? 'STAGED — the decompose transition still needs a readable corpus; Finalize is what hands the build off (until it, the worker holds awaiting_briefing).'
              : 'not staged — the decompose transition needs a readable corpus; until you Finalize, the worker holds awaiting_briefing.'}
          </span>
        </section>

        <section data-testid="chat-transcript" className="space-y-2">
          <h2 className="text-lg font-semibold">Conversation</h2>
          <TranscriptChat
            lines={p.transcript.lines}
            omitted={p.transcript.omitted}
            emptyText="nothing said yet — say what the quest should answer."
          />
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
            <InputGroup>
              <InputGroupTextarea
                value={draft}
                onChange={(e) => setDraft(e.target.value)}
                placeholder={
                  live
                    ? 'steer the agent — it searches, stages, and writes the questions'
                    : inert
                      ? 'this session is inert — open the briefing session above to adopt it, then steer the agent'
                      : 'open a briefing session first'
                }
                disabled={!live}
                rows={3}
              />
              <InputGroupAddon align="inline-end">
                <InputGroupButton type="submit" disabled={!live || !draft.trim() || sending}>
                  Send (enqueues the turn — the worker replies in the transcript)
                </InputGroupButton>
              </InputGroupAddon>
            </InputGroup>
          </form>
        </section>

        {/* THE SKELETON AND THE PEN (I51 §S5.3): the one artefact, its staged
            rows, the operator's controls on each chapter, the add form, the
            signal and the Finalize terminus — all from `p.skeleton` /
            `p.terminus`, rendered by ONE component that derives nothing. It sits
            between the conversation and the context: the operator reads, then
            writes the skeleton, then checks what it stands on. */}
        <section data-testid="briefing-skeleton" className="space-y-2">
          <header className="space-y-1">
            <h2 className="text-lg font-semibold">The skeleton</h2>
            <p className="text-sm text-muted-foreground">
              the briefing&apos;s product — the same document the report and the frontier show.
            </p>
          </header>
          <PenTurnContext.Provider value={turnContext}>
            <SkeletonPen questId={p.quest.id} skeleton={p.skeleton} terminus={p.terminus}
                         blindSpot={p.blind_spot} />
          </PenTurnContext.Provider>
        </section>

        {/* The lower area's own sections: Context heads it (an h2 peer
            of Conversation), and Topic and Agenda each carry their own
            labeled block. The `Topic questions` block that used to sit between
            them is GONE (I51): it was the chapter texts flattened into a list,
            and the skeleton above is the artefact itself (BRIEF §6 L17/L22). */}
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
