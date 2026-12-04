import { useEffect, useState, type FormEvent } from 'react'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { InputGroup } from '@/components/ui/input-group'
import { InputGroupAddon } from '@/components/ui/input-group'
import { InputGroupButton } from '@/components/ui/input-group'
import { InputGroupTextarea } from '@/components/ui/input-group'
import { router } from '@inertiajs/react'
import { csrfToken } from '@/lib/csrf'
import TranscriptChat from '@/components/TranscriptChat'
import type { OperatorSessionRow, RepairPreview, TranscriptLine } from '@/types'

// THE REPAIR-SESSION CONSOLE PANEL (I06 operator-repair-session, Lane B):
// the operator's directed-repair path for a quest that has left the rails.
// Rendered under the console WHEN AN OPERATOR SESSION IS OPEN — the live
// transcript box REUSED (the shared TranscriptChat — the briefing chat's own
// component, never a second copy), the textarea + submit underneath (the
// briefing send-box pattern: Inertia POST to the turns door with the
// `_csrf_token` + `body` wire names — the row IS the turn, the WORKER
// consumes it), and the end-and-resume door with the AUDIT RESULT INLINE:
// Lane A's boundary preview rides the page props (the load state) and
// REFRESHES through the JSON preview door as the repair turns land (the
// agent.turn stream events trigger the refetch — SSE first, never polling).
// A red audit renders its failing check WITH ITS VALUES and disables the
// flip (the audit is a guard: red = zero writes); a green audit enables it.
//
// The FOUR STATES (the AGENTS.md law — each rendered, never implied):
//   loading — the audit read in flight (no result yet)
//   error   — the audit read failed (retry offered; nothing is disabled
//             silently)
//   empty   — the session is open but nothing has been said yet
//   success — the transcript + the send box + the audited flip door
export type RepairSessionPanelProps = {
  questId: string
  session: OperatorSessionRow
  transcript: { lines: TranscriptLine[]; omitted: number }
  initialPreview: RepairPreview | null
  // The id of the latest agent.turn stream event — a NEW one means a repair
  // exchange landed, so the boundary audit may have moved: refetch it. Null
  // (no streamed turn yet) never triggers.
  lastAgentTurnId?: string | null
}

export default function RepairSessionPanel({
  questId,
  session,
  transcript,
  initialPreview,
  lastAgentTurnId = null,
}: RepairSessionPanelProps) {
  // The three door URLs (the panel's own wires — derived from the quest id,
  // the Briefing page's own idiom).
  const previewUrl = `/quests/${questId}/console/repair-session/preview`
  const turnsUrl = `/quests/${questId}/console/repair-session/turns`
  const endAndResumeUrl = `/quests/${questId}/console/repair-session/end-and-resume`

  const [preview, setPreview] = useState<RepairPreview | null>(initialPreview)
  const [auditLoading, setAuditLoading] = useState(initialPreview === null)
  const [auditError, setAuditError] = useState<string | null>(null)

  const refreshAudit = () => {
    setAuditLoading(true)
    setAuditError(null)
    fetch(previewUrl)
      .then((r) => (r.ok ? r.json() : Promise.reject(new Error(`fetch returned ${r.status}`))))
      .then((data: RepairPreview) => {
        setPreview(data)
        setAuditLoading(false)
      })
      .catch((e: unknown) => {
        setAuditError(e instanceof Error ? e.message : 'the boundary audit could not be read')
        setAuditLoading(false)
      })
  }

  // SSE-first refresh: a streamed repair turn may have changed the graph —
  // the audit re-reads through the preview door (server truth; the stream is
  // the live view, the door read is the truth layer). A mount WITHOUT a
  // server-provided preview reads the door once itself — the loading state is
  // transient by construction, never a permanent blank.
  useEffect(() => {
    if (initialPreview === null) refreshAudit()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  useEffect(() => {
    if (lastAgentTurnId) refreshAudit()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [lastAgentTurnId])

  // The send box (the briefing chat's own pattern): Inertia POST, scroll
  // preserved, the empty draft never submits.
  const [draft, setDraft] = useState('')
  const [sending, setSending] = useState(false)

  function send(e: FormEvent) {
    e.preventDefault()
    if (!draft.trim() || sending) return
    setSending(true)
    const data = new FormData()
    data.append('_csrf_token', csrfToken())
    data.append('body', draft)
    router.post(turnsUrl, data, {
      preserveScroll: true,
      onSuccess: () => {
        setDraft('')
        setSending(false)
      },
      onError: () => setSending(false),
    })
  }

  const green = preview?.verdict === 'green'
  const red = preview?.verdict === 'red'

  return (
    <Card data-testid="repair-session-panel">
      <CardHeader>
        <div className="flex items-center justify-between gap-2">
          <CardTitle className="text-base">RepairSession</CardTitle>
          <span className="font-mono text-xs text-muted-foreground">
            session {session.id.slice(0, 8)} ({session.model})
          </span>
        </div>
        <CardDescription className="text-xs">
          the operator's directed-repair path — execute the repair directive, not phase work;
          end each turn with a repair summary and a resumeability opinion
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-3 text-sm">
        {/* The audit result, inline (the guard's readout). */}
        {auditLoading && !preview && (
          <p data-testid="repair-loading" className="text-muted-foreground">
            reading the boundary audit…
          </p>
        )}
        {auditError && !preview && (
          <div data-testid="repair-error" className="space-y-1">
            <p className="text-destructive">the boundary audit could not be read: {auditError}</p>
            <Button type="button" size="sm" variant="outline" onClick={refreshAudit}>
              Retry the audit read
            </Button>
          </div>
        )}
        {preview && (
          <p data-testid="repair-audit" className={red ? 'text-destructive' : 'text-chart-2'}>
            {green && 'boundary audit green — the resume flip is allowed.'}
            {red && (
              <>
                boundary audit RED — {preview.failing?.check}: {preview.failing?.values} — the
                quest cannot resume until the boundary is clean; the RepairSession stays open.
              </>
            )}
          </p>
        )}

        {/* The shared transcript box — the briefing chat's own component. */}
        <TranscriptChat
          lines={transcript.lines}
          omitted={transcript.omitted}
          emptyText="no repair turns yet — direct the repair below; the worker executes each turn."
          className="max-h-[28rem]"
          testId="repair-chat"
        />

        {/* The send box: textarea + submit underneath the transcript (the
            vendored input-group shape — the Inertia POST is untouched). */}
        <form onSubmit={send} className="space-y-2" data-testid="repair-send">
          <InputGroup>
            <InputGroupTextarea
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder="direct the repair — the agent executes it through the full audited tool surface"
              rows={3}
            />
            <InputGroupAddon align="inline-end">
              <InputGroupButton type="submit" disabled={!draft.trim() || sending}>
                Send repair turn (enqueues it — the repair worker replies in the transcript)
              </InputGroupButton>
            </InputGroupAddon>
          </InputGroup>
        </form>

        {/* The end-and-resume door: the audit result inline above gates the
            flip. The only-raise budget fields ride the door's own param law
            (a budget_exhausted stop needs a raise to resume); the note is
            required with any override. */}
        <form method="post" action={endAndResumeUrl} className="space-y-2" data-testid="repair-end-resume">
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <div className="grid gap-3 sm:grid-cols-3">
            <div className="space-y-1">
              <Label htmlFor="repair-web" className="text-xs">web_call_budget (only-raise)</Label>
              <Input id="repair-web" name="web_call_budget" type="number" min={0} max="2147483647" />
            </div>
            <div className="space-y-1">
              <Label htmlFor="repair-tokens" className="text-xs">token_budget (only-raise)</Label>
              <Input id="repair-tokens" name="token_budget" type="number" min={0} max="9223372036854775807" />
            </div>
            <div className="space-y-1">
              <Label htmlFor="repair-spend" className="text-xs">spend_budget_usd (only-raise)</Label>
              <Input id="repair-spend" name="spend_budget_usd" />
            </div>
          </div>
          <div className="space-y-1">
            <Label htmlFor="repair-note" className="text-xs">why (required with any override)</Label>
            <Input id="repair-note" name="note" />
          </div>
          <Button type="submit" size="sm" disabled={!green}>
            End the RepairSession and resume the quest
          </Button>
          {!green && (
            <span className="ml-2 text-xs text-muted-foreground">
              the flip unlocks only when the boundary audit is green.
            </span>
          )}
        </form>
      </CardContent>
    </Card>
  )
}
