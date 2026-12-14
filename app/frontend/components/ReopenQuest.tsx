import { useState } from 'react'
import { router } from '@inertiajs/react'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert'
import { Button } from '@/components/ui/button'
import { csrfToken } from '@/lib/csrf'

// THE RE-OPEN CONTROL (quest restructure stage 2, I19 `settle` — the console
// half of the I18 re-open door, I02 DR-18; re-pointed at θ by I47
// `theta-replaces-mode`). Rendered ONLY on a complete quest's console. ONE
// action, no kind picker: it posts the ledgered door `POST /quests/:id/reopen`
// with the work kind the quest's θ BAND mints — named by the server in the
// `reopen` prop (`OperatorWrite.reopen_kind_for` reads
// `Kquest::Queries::Theta`, the one place a θ becomes a band); a θ that names
// no band says so and offers nothing (never a picker, never a guess).
// The FOUR STATES (the AGENTS.md law — each rendered, never implied):
//   empty   — the θ names no band: nothing to re-open onto
//   loading — the POST is in flight (the button is disabled and says so)
//   error   — the door's refusal rendered verbatim (the server's never-raw
//             line names the thing and the next step); the retry is offered
//   success — the door's redirect re-renders the console from the server:
//             the quest is active and the minted phase stands in the phase
//             list (the success state IS the re-rendered page — no local
//             copy of server truth is ever rendered)
export type ReopenQuestProps = {
  questId: string
  theta: string
  reopenKind: string | null
}

type VisitCallbacks = {
  onStart?: () => void
  onSuccess?: () => void
  onError?: (errors: unknown) => void
}

export default function ReopenQuest({ questId, theta, reopenKind }: ReopenQuestProps) {
  const [posting, setPosting] = useState(false)
  const [refusal, setRefusal] = useState<string | null>(null)

  if (reopenKind === null) {
    return (
      <Card data-testid="reopen-quest" data-state="empty">
        <CardHeader>
          <CardTitle className="text-sm">Re-open (complete → active)</CardTitle>
          <CardDescription className="text-xs" data-testid="reopen-empty">
            θ &ldquo;{theta}&rdquo; names no band, so there is no work kind to
            re-open onto — the server never picks one.
          </CardDescription>
        </CardHeader>
      </Card>
    )
  }

  const submit = () => {
    setPosting(true)
    setRefusal(null)
    const data = new FormData()
    data.append('_csrf_token', csrfToken())
    data.append('kind', reopenKind)
    const callbacks: VisitCallbacks = {
      onStart: () => setPosting(true),
      onError: (errors) => {
        // The door's 422 carries its never-raw refusal in `errors` (an
        // array of lines, or the Inertia errors object) — rendered as the
        // server wrote it; a 422 that carries nothing readable still names
        // the door and the next step (never a blank, never a raw status).
        const lines = Array.isArray(errors)
          ? errors
          : Object.values((errors ?? {}) as Record<string, unknown>).flat()
        const text = lines.map(String).filter((s) => s.trim() !== '').join(' ')
        setRefusal(text !== ''
          ? text
          : 'the re-open door refused the request without a reason — reload the console, check the quest\'s state and its live sessions, then try again')
        setPosting(false)
      },
      onSuccess: () => setPosting(false),
    }
    router.post(`/quests/${questId}/reopen`, data, callbacks)
  }

  const state = posting ? 'loading' : refusal ? 'error' : 'idle'
  return (
    <Card data-testid="reopen-quest" data-state={state}>
      <CardHeader>
        <CardTitle className="text-sm">Re-open (complete → active)</CardTitle>
        <CardDescription className="text-xs">
          the ledgered complete → active pair: the quest re-opens at θ {theta} onto a new{' '}
          {reopenKind} round and the launcher picks it up on its next tick. The
          standing report is never touched.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-2">
        <Button type="button" onClick={submit} disabled={posting} data-testid="reopen-submit">
          {posting ? 'Re-opening…' : `Re-open onto ${reopenKind}`}
        </Button>
        {refusal && (
          <Alert variant="destructive" data-testid="reopen-error">
            <AlertTitle>the re-open door refused</AlertTitle>
            <AlertDescription>{refusal}</AlertDescription>
          </Alert>
        )}
      </CardContent>
    </Card>
  )
}
