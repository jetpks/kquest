import { useState } from 'react'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { csrfToken } from '@/lib/csrf'
import { usePenDoor } from '@/lib/pen-door'
import type { OutlineStagedRow, ProposalsPayload } from '@/types'

// THE CONSOLE'S PROPOSALS BLOCK (I59 `rivals` §S2.1; the ENTRY 3 amendment —
// "proposed questions need to be reviewable and acceptable on the console page
// while the quest is active"). ONE payload (`p.proposals` — the staged rows
// from the ONE read, the count from the ONE count reader, the door the
// carve-out's audited arm sits behind), every cell the SERVER's: the page
// never sorts (the rows arrive chapters by position, then questions by alias),
// never counts (the headline is `proposals.total`), never re-words. The fold
// beyond eight rows is component state (D15): a row behind the fold still
// renders its two doors once shown, so only the SERVER's cap can hide one —
// and `more` says so, with the honest "dispose some and reload".
//
// NOT A STEERING CONTROL: the block renders in every quest state (active,
// paused, stopped) and `Console.tsx`'s structural "disabled while active" law
// does not reach it. The console mounts no `PenTurnContext` — the seam's
// default IS the operator's turn — so a disposal button waits only on its own
// visit (`posting`), never on a count and never on whose turn it is.
//
// THE SUBMISSIONS ride the pen's ONE seam (`usePenDoor`): a real form POST
// through Inertia (never a JSON side-channel), `preventDefault` first, the
// submitter in the FormData, preserveScroll, and a 422 is the server's own
// line under the row that was refused — the seam's `false` keeps Inertia's
// dialog off the operator's screen.
const FOLD_AT = 8

export default function ProposalsBlock({ proposals }: { proposals?: ProposalsPayload }) {
  // An absent payload is an EMPTY one, not a missing block: the console
  // renders "0 proposed" in every quest state.
  const p = proposals ?? { staged: [], more: 0, total: 0, door: '' }
  // The fold (D15): the first eight rows, then the operator's own click —
  // nothing is persisted (a per-browser preference is a product call not
  // made).
  const [showAll, setShowAll] = useState(false)
  const rows = showAll ? p.staged : p.staged.slice(0, FOLD_AT)

  return (
    <section data-testid="proposals" id="proposals" className="space-y-2">
      <Card>
        <CardHeader>
          <CardTitle className="text-sm" data-testid="proposals-headline">
            {p.total} proposed — review and dispose
          </CardTitle>
          <CardDescription className="text-xs" data-testid="proposals-note">
            accepted → open — owed now · rejected → deleted, it never became anything · nothing
            here is disabled by a count or by whose turn it is: disposing is the operator&apos;s half
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-3">
          {p.total === 0 ? (
            <p className="text-sm text-muted-foreground" data-testid="proposals-empty">
              nothing is waiting — the agent proposes one to three questions per turn and each
              lands here for your accept or reject.
            </p>
          ) : (
            <>
              <ul className="space-y-3">
                {rows.map((row) => (
                  <ProposalRow key={row.kind === 'question' ? `q${row.question_seq}` : `ch${row.position}`}
                               door={p.door} row={row} />
                ))}
              </ul>
              {p.staged.length > FOLD_AT && !showAll && (
                <Button type="button" variant="outline" size="sm" data-testid="proposals-show-all"
                        onClick={() => setShowAll(true)}>
                  show all {p.staged.length}
                </Button>
              )}
              {p.more > 0 && (
                <p className="text-xs text-muted-foreground" data-testid="proposals-more">
                  showing {p.staged.length} of {p.total} — the server caps the list; dispose some
                  and reload
                </p>
              )}
            </>
          )}
        </CardContent>
      </Card>
    </section>
  )
}

// ONE proposal and its two doors (the StagedRow shape): each form holds its
// own hook, so a refusal lands under the row that was refused. The address is
// the verb's own — `question=Q<n>` for a staged question, `position=<n>` for a
// staged chapter — and every cell is the row's own.
function ProposalRow({ door, row }: { door: string; row: OutlineStagedRow }) {
  // Narrow on BOTH sides — the chapter cells and the question cells share no
  // key except `state`/`expansion`/`theta`/`staged`.
  const question = row.kind === 'question' ? row : null
  const chapter = row.kind === 'question' ? null : row
  const alias = question ? `Q${question.question_seq}` : `ch.${chapter?.position}`
  const acceptDoor = usePenDoor(door)
  const rejectDoor = usePenDoor(door)
  // The parent edge in the same words the pen's staged rows use: the question
  // it hangs under, the filing it hangs beside, the map — or, for a chapter,
  // the proposal's own intent.
  const parent = question
    ? question.parent
      ? `under Q${question.parent.question_seq} — ${question.parent.need}`
      : question.chapter
        ? `beside ch.${question.chapter.position} “${question.chapter.title}”`
        : 'map root — beside no chapter'
    : chapter?.intent ?? null

  return (
    <li data-testid="proposal-row" data-kind={question ? 'question' : 'chapter'} data-alias={alias}
        className="space-y-1 border-b border-border/40 pb-2 last:border-0 last:pb-0">
      <div className="flex flex-wrap items-baseline gap-2 text-sm">
        <span className="font-mono text-muted-foreground" data-testid="proposal-alias">{alias}</span>
        <span className="font-medium" data-testid="proposal-text">
          {question ? question.need : chapter?.title}
        </span>
        <Badge variant="secondary" data-testid="proposal-state">{row.state}</Badge>
      </div>
      {parent && <p className="text-xs text-muted-foreground" data-testid="proposal-parent">{parent}</p>}
      {/* the stance, then the θ cell, then the staging cell — every segment
          the row's own, nothing derived */}
      <p className="text-xs text-muted-foreground" data-testid="proposal-stance">
        {row.expansion
          ? `stance ${row.expansion.kind} · set by ${row.expansion.set_by} — ${row.expansion.reason}`
          : 'no stance recorded'}
        {row.theta && (
          <span data-testid="proposal-theta" data-theta={row.theta.value}>
            {' · '}θ {row.theta.value}{row.theta.inherited ? ' (inherited)' : ''}
          </span>
        )}
        {row.staged?.at && (
          <span data-testid="proposal-staged-at">
            {' · '}staged{row.staged.phase ? ` ${row.staged.phase}` : ''} · {row.staged.at}
          </span>
        )}
      </p>
      <div className="flex gap-2">
        <form method="post" action={door} data-testid="proposal-accept" onSubmit={acceptDoor.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          {question
            ? <input type="hidden" name="question" value={alias} />
            : <input type="hidden" name="position" value={String(chapter?.position ?? '')} />}
          <input type="hidden" name="disposition" value="accept" />
          <Button type="submit" size="sm" disabled={acceptDoor.posting}>Accept</Button>
          {acceptDoor.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {acceptDoor.refusal}
            </p>
          )}
        </form>
        <form method="post" action={door} data-testid="proposal-reject" onSubmit={rejectDoor.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          {question
            ? <input type="hidden" name="question" value={alias} />
            : <input type="hidden" name="position" value={String(chapter?.position ?? '')} />}
          <input type="hidden" name="disposition" value="reject" />
          <Button type="submit" size="sm" variant="outline" disabled={rejectDoor.posting}>Reject</Button>
          {rejectDoor.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {rejectDoor.refusal}
            </p>
          )}
        </form>
      </div>
    </li>
  )
}
