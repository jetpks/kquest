import { useRef, useState } from 'react'
import { ChevronDownIcon } from 'lucide-react'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Textarea } from '@/components/ui/textarea'
import Outline, { thetaCopy } from '@/components/Outline'
import BlindSpotLine from '@/components/BlindSpotLine'
import { THETAS, THETA_READINGS } from '@/components/QuestThetaSelect'
import { csrfToken } from '@/lib/csrf'
import { usePenDoor } from '@/lib/pen-door'
import type {
  BlindSpot,
  BriefingTerminus,
  Outline as OutlineDocument,
  OutlineSection,
  OutlineStagedRow,
} from '@/types'

// THE SKELETON AND THE PEN (I51 `briefing-pen`; BRIEF §6 L3/L15/L17/L20/L22,
// note §2.1/§2.4/§2.6/§2.8, Spec §S5.3). The briefing page's own surface: the
// skeleton, its staged rows, the operator's pen on it, and the terminus.
//
// ONE ARTEFACT, ONE READER (L17/L22, I49). The document is `p.skeleton` — the
// SAME `Queries::ContractedOutline` payload the Report tab and the frontier
// panel mount — rendered through the SAME `components/Outline.tsx`, with only a
// new `testId`. This file never sorts, filters, indexes, counts or re-words it:
// an address, a level, a section word, a label sentence and a θ cell (value /
// set_by / reason / set_on / inherited) are the prop's own cells, verbatim. The
// only selection here is the payload's own `kind` cell (`=== 'chapter'`), which
// is a membership test, not a projection; and the only arithmetic is the Move
// arrows' target (`position ± 1`), which is the arrow's own meaning and lands
// in a form field the server validates against `1..N` (`position-unknown` names
// the range it read).
//
// A STAGED ROW IS NOT SCOPE (§2.1/§2.8): `skeleton.staged` renders under its
// own heading, each row with its stance and its Accept/Reject — never among the
// sections, and never in a total (the reader already keeps them out). The count
// is a SIGNAL: `terminus.label.signal` says so, and no control here is disabled
// by a count. The one control with a disabled arm is Finalize, and it follows
// `terminus.can_finalize` — the server's own verdict, composed from the same
// four preconditions the door raises on. A TURN IS NOT A COUNT either (I58):
// off-turn the pen's controls close through the page's one turn derivation
// (`PenTurnContext`), which is whose move it is, never a number rendered here.
//
// THE FOUR STATES (AGENTS.md), on a surface that is an Inertia server prop and
// never fetches: success is the document + the pen below; empty is a skeleton
// with no chapters (Outline's own empty line) and no staged rows (the honest
// sentence below); error is `terminus.finalize_refusal` — the server's words
// beside the disabled Finalize — or a door's refusal, rendered under the
// control that was refused (§S3); loading is the submitting control's own
// disabled button while its visit is in flight, never a spinner over the pen.
//
// THE SUBMISSIONS (I54 `pen-liveness`). Every write here is a
// `<form method="post" action=…>` whose onSubmit goes through `usePenDoor`
// (`lib/pen-door.ts`): the attributes stay (a JS failure must still POST, never
// GET, and the page's form census counts them), the native submit is cancelled
// by the seam, and the visit carries `preserveScroll` so the operator's draft
// in every OTHER field survives the write. This file adds SUBMISSION, not
// derivation: no door, field, refusal text or cell is re-worded.
//
// THE TURN AND THE HAND-OFF (I58 `pen-turn-and-fold`). Every control reads
// `offTurn` off its own door and is disabled with it — the ten doors' submit
// buttons AND their text fields, selects and textareas; hidden inputs are
// NEVER disabled (a disabled field leaves the FormData). The five hand-off
// forms per card — title, intent, θ dial, stance dial — register
// `{order, dirty, data, save}` with the page's context, and the composer
// saves them through their own doors before it enqueues the turn. The move
// arrows, the lifecycle pair, the staged disposals, Finalize and the add form
// register nothing (D11): a half-typed proposal must not block a send.

// THE HAND-OFF'S ORDER KEY (§S2.3, D9): the card's position (zero-padded, so
// the keys sort as numbers) and a rank — intent 1, θ 2, stance 3, and the
// title LAST in its card (4): the title's save re-keys the card
// (`address\0title`) and remounts it, so every other draft in the card must
// be saved before that happens.
function chapterOrder(position: number, rank: number, field: string): string {
  return `chapter:${String(position).padStart(4, '0')}:${rank}:${field}`
}
export default function SkeletonPen({ questId, skeleton, terminus, blindSpot }: {
  questId: string
  skeleton: OutlineDocument
  terminus: BriefingTerminus
  // the ONE blind-spot payload (I59 `rivals` §S2.2), read over this page's
  // one outline; the signal card renders it beside the counts — no payload,
  // no line and nothing invented
  blindSpot?: BlindSpot
}) {
  // The key is optional in the transcription (two landed fixtures outside this
  // lane's fence build `Outline` literals — see `types/index.ts`); the server
  // always sends the list, and an absent one means no staged rows to show.
  const staged = skeleton.staged ?? []
  const door = (name: string) => `/quests/${questId}/briefing/${name}`
  // The one door in the parent: the terminus. It holds a hook, so it is called
  // unconditionally here even in the arm where the form is not rendered.
  const finalizeDoor = usePenDoor(door('finalize'))

  return (
    <div className="space-y-4" data-testid="skeleton-pen">
      <Card>
        <CardContent className="pt-4">
          <Outline outline={skeleton} testId="briefing-outline" />
        </CardContent>
      </Card>

      {/* THE STAGED ROWS (§2.1/§2.8): beside the document, never inside it. */}
      <Card data-testid="staged-block">
        <CardHeader>
          <CardTitle className="text-sm">Staged — not scope yet</CardTitle>
          <CardDescription className="text-xs">
            the agent&apos;s proposals and your own — a staged row owes nothing and counts for
            nothing until you accept it (BRIEF §6 L3)
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-3">
          {staged.length === 0 ? (
            <p className="text-sm text-muted-foreground" data-testid="staged-empty">
              nothing staged — the agent proposes as you talk, and a chapter you add lands here too.
            </p>
          ) : (
            staged.map((row) => (
              // A staged row holds no draft, so its identity is its ADDRESS:
              // a question's alias rank (`q<n>`), a chapter's position — the
              // union's own narrowing, at the one place a key is picked.
              <StagedRow key={row.kind === 'question' ? `q${row.question_seq}` : row.position}
                         questId={questId} row={row} />
            ))
          )}
        </CardContent>
      </Card>

      {/* THE PEN ON THE CHAPTERS (§2.4, L20): one card per CHAPTER section —
          the payload's own `kind` cell decides, so a question section gets no
          card and the document above stays the only rendering of it. */}
      {/* THE CARD'S KEY IS ITS IDENTITY (§S5): an address is POSITIONAL, so
          `address` alone survives a renumber and would let this card keep one
          chapter's typed title while its `position` input points at the
          chapter that now answers that address — one more click writes the
          wrong row. `address` + `title` re-mounts exactly when a different
          chapter answers the address, and never on an unrelated props merge. */}
      {skeleton.sections.map((section) => (
        section.kind === 'chapter'
          ? (
            <ChapterPen key={`${section.address}\u0000${section.title}`} questId={questId}
                        section={section} />
          )
          : null
      ))}

      {/* ADD A CHAPTER (§S5.3): the operator's OWN proposal — it lands staged,
          and the same disposal accepts it as the agent's. `question` + `title`
          and no anchor is `propose`'s root-chapter shape (§S3.1). */}
      <AddChapter questId={questId} />

      {/* THE SIGNAL (§2.2, L15) — a signal, never a refusal: the numbers are the
          server's cells, and the frozen label says what they do and do not
          bound. Nothing below is disabled by any of them. */}
      <Card data-testid="briefing-signal-card">
        <CardContent className="space-y-1 pt-4 text-sm">
          <p data-testid="briefing-signal">
            <span className="font-medium">{terminus.staged ?? '—'} staged</span>
            {' · '}
            {terminus.accepted ?? '—'} accepted
            {' · '}
            {/* THE BLIND SPOT (I59 `rivals` §S2.2): the server's own line —
                N of M questions have no rival — beside the counts; it
                disables nothing and invents nothing. */}
            <BlindSpotLine blindSpot={blindSpot} />
            {' · '}
            budget {terminus.budget.web_calls ?? '—'} web calls · {terminus.budget.tokens ?? '—'} tokens
            {' · '}
            ${terminus.budget.spend_usd ?? '—'}
            <span className="mt-1 block text-xs text-muted-foreground">{terminus.label.signal}</span>
          </p>
        </CardContent>
      </Card>

      {/* THE TERMINUS (§2.6): Finalize is the ONE door that accepts the
          skeleton. Its disabled arm follows `can_finalize` and nothing else;
          the refusal beside it is the server's own sentence. */}
      <Card data-testid="briefing-terminus">
        <CardHeader>
          <CardTitle className="text-sm">The end of the briefing — Finalize</CardTitle>
          <CardDescription className="text-xs">{terminus.label.terminus}</CardDescription>
        </CardHeader>
        <CardContent className="space-y-2">
          {terminus.finalized ? (
            <p className="text-sm" data-testid="terminus-accepted">
              the skeleton is accepted — finalized at {terminus.finalized_at} (session{' '}
              {terminus.finalized_session_id}); edits from here are the pen at work, not a
              re-accept.
            </p>
          ) : (
            <form method="post" action={door('finalize')} data-testid="finalize-form"
                  className="space-y-1" onSubmit={finalizeDoor.submit}>
              <input type="hidden" name="_csrf_token" value={csrfToken()} />
              <Button type="submit" disabled={!terminus.can_finalize || finalizeDoor.offTurn || finalizeDoor.posting}
                      data-testid="finalize">
                Finalize — accept the skeleton and end the briefing
              </Button>
              {terminus.finalize_refusal && (
                <p className="text-xs text-muted-foreground" data-testid="finalize-refusal">
                  {terminus.finalize_refusal}
                </p>
              )}
              {finalizeDoor.refusal && (
                <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
                  {finalizeDoor.refusal}
                </p>
              )}
            </form>
          )}
        </CardContent>
      </Card>
    </div>
  )
}

// ONE staged row and its two disposals (§2.1/§2.8), lifted out of the map so
// each door can hold its own hook (the rules of hooks). The DOM is identical to
// the inline row it replaced — same wrapper, same testids, same two forms, same
// hidden fields — and the key is the ADDRESS at the call site.
//
// I59 `rivals` §S2.2: the staged block lists QUESTIONS too. A staged question
// (`data-kind="question" data-question="Q<n>"`) renders the alias, the need
// and its parent edge, and its two forms post `question=Q<n>`; a chapter row
// keeps `position=`. Both stay PEN CONTROLS — disabled off-turn exactly as
// every pen control (I58): the block is a listing, the console is the door
// that is open while the agent works (D16).
function StagedRow({ questId, row }: { questId: string; row: OutlineStagedRow }) {
  // Narrow on BOTH sides — `position`/`title` exist only on a chapter row,
  // `question_seq`/`need`/the parent edge only on a question row.
  const question = row.kind === 'question' ? row : null
  const chapter = row.kind === 'question' ? null : row
  const alias = question ? `Q${question.question_seq}` : String(chapter?.position ?? '')
  // One hook per form, never one shared: two doors, two refusals, and the
  // refusal belongs to the control that was refused.
  const acceptDoor = usePenDoor(`/quests/${questId}/briefing/dispose`)
  const rejectDoor = usePenDoor(`/quests/${questId}/briefing/dispose`)

  return (
    <div data-testid="staged-row" data-position={chapter?.position}
         data-kind={question ? 'question' : undefined}
         data-question={question ? alias : undefined}
         className="space-y-1 border-b border-border/40 pb-2 last:border-0 last:pb-0">
      <div className="flex flex-wrap items-baseline gap-2 text-sm">
        <span className="font-mono text-muted-foreground">{alias}</span>
        <span className="font-medium">{question ? question.need : chapter?.title}</span>
        <Badge variant="secondary" data-testid="staged-state">{row.state}</Badge>
        {chapter?.intent && <span className="w-full text-muted-foreground">{chapter.intent}</span>}
      </div>
      {/* the question row's parent edge — the filing it hangs beside, the
          question it hangs under, or the map — the row's own cells, in the
          same words the console's block uses for the same edge */}
      {question && (
        <p className="text-xs text-muted-foreground" data-testid="staged-parent">
          {question.parent
            ? `under Q${question.parent.question_seq} — ${question.parent.need}`
            : question.chapter
              ? `beside ch.${question.chapter.position} “${question.chapter.title}”`
              : 'map root — beside no chapter'}
        </p>
      )}
      {/* the stance, whole: how it stands and WHO said why — the row's own
          triple, or the fact that none was recorded */}
      <p className="text-xs text-muted-foreground" data-testid="staged-stance">
        {row.expansion
          ? `stance ${row.expansion.kind} · set by ${row.expansion.set_by} — ${row.expansion.reason}`
          : 'no stance recorded'}
      </p>
      <div className="flex gap-2">
        <form method="post" action={`/quests/${questId}/briefing/dispose`} data-testid="staged-accept"
              onSubmit={acceptDoor.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          {question
            ? <input type="hidden" name="question" value={alias} />
            : <input type="hidden" name="position" value={String(chapter?.position ?? '')} />}
          <input type="hidden" name="disposition" value="accept" />
          <Button type="submit" size="sm" disabled={acceptDoor.offTurn || acceptDoor.posting}>Accept</Button>
          {acceptDoor.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {acceptDoor.refusal}
            </p>
          )}
        </form>
        <form method="post" action={`/quests/${questId}/briefing/dispose`} data-testid="staged-reject"
              onSubmit={rejectDoor.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          {question
            ? <input type="hidden" name="question" value={alias} />
            : <input type="hidden" name="position" value={String(chapter?.position ?? '')} />}
          <input type="hidden" name="disposition" value="reject" />
          <Button type="submit" size="sm" variant="outline"
                  disabled={rejectDoor.offTurn || rejectDoor.posting}>Reject</Button>
          {rejectDoor.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {rejectDoor.refusal}
            </p>
          )}
        </form>
      </div>
    </div>
  )
}

// ONE chapter's pen: its identity, its title, its intent, θ, its stance, its
// place in the order and its lifecycle. Each write is its OWN form (one door
// per transition, §S4): a field the call does not name is untouched, so a form
// that posted every field would make an empty intent a `text-blank` refusal on
// a title edit. The θ and stance forms each carry their `reason` as a REQUIRED
// field, so the tool's `reason-required` refusal is never the operator's first
// feedback.
function ChapterPen({ questId, section }: { questId: string; section: OutlineSection }) {
  const position = section.chapter.position
  const state = section.chapter.state
  const action = `/quests/${questId}/briefing/edit`
  // THE FOLD (I58 §S2.5): the card is COLLAPSED BY DEFAULT — the header is the
  // toggle and the body stays MOUNTED under `hidden` (D7: a draft typed before
  // a collapse is still there when the card reopens, and the page's form
  // census does not move). The collapse is component state — nothing is
  // persisted across visits. A title save re-keys the card, so a saved card
  // folds again.
  const [open, setOpen] = useState(false)
  // Five doors in one card, five hooks, all called unconditionally: the
  // lifecycle pair is rendered on mutually exclusive arms but a hook may never
  // depend on one. The title and the intent register for the hand-off (D9
  // ranks the title LAST in its card); the move arrows and the lifecycle pair
  // register nothing (D11). The dirty arms are handed the door's own form
  // element — the title against the payload's cell, the intent when non-blank.
  const titleDoor = usePenDoor(action, {
    handoff: {
      order: chapterOrder(position, 4, 'title'),
      dirty: (form) =>
        (form.querySelector('input[name="title"]') as HTMLInputElement).value !== section.title,
    },
  })
  const intentDoor = usePenDoor(action, {
    // the intent resets on a landed save (the add form's I54 precedent), so
    // nothing dirty remains when the turn is enqueued
    resetOnSuccess: true,
    handoff: {
      order: chapterOrder(position, 1, 'intent'),
      dirty: (form) =>
        (form.querySelector('textarea[name="intent"]') as HTMLTextAreaElement).value.trim() !== '',
    },
  })
  const moveDoor = usePenDoor(action)
  const restoreDoor = usePenDoor(`/quests/${questId}/briefing/dispose`)
  const retireDoor = usePenDoor(`/quests/${questId}/briefing/dispose`)

  return (
    <Card data-testid="chapter-pen" data-position={position} data-state={state}>
      {/* THE FOLD's header IS the row: the address, the title, the state badge
          and the θ cell — whose copy is the DOCUMENT's own `thetaCopy` (one
          wording, exported from Outline.tsx), never a second sentence. The
          toggle is reading, not writing: it carries no offTurn arm. */}
      <CardHeader>
        <button type="button" data-testid="chapter-toggle" aria-expanded={open}
                data-state={open ? 'open' : 'closed'} onClick={() => setOpen((o) => !o)}
                className="group flex w-full flex-wrap items-baseline gap-2 rounded-md text-left text-sm hover:bg-muted/40">
          <span className="font-mono font-normal text-muted-foreground">{section.address}</span>
          <span className="font-medium">{section.title}</span>
          <Badge variant="outline" data-testid="chapter-state">{state}</Badge>
          <Badge
            variant={section.theta.inherited ? 'secondary' : 'outline'}
            data-testid="chapter-theta"
            data-theta={section.theta.value}
            data-theta-inherited={String(section.theta.inherited)}
          >
            {thetaCopy(section.theta)}
          </Badge>
          <ChevronDownIcon className="ml-auto size-3.5 shrink-0 self-center text-muted-foreground transition-transform group-data-[state=open]:rotate-180" />
        </button>
      </CardHeader>
      {/* THE BODY STAYS MOUNTED (D7): `hidden` when collapsed — Radix's
          Collapsible unmounts its content even with forceMount (measured), and
          an unmount would discard every unsaved draft in the card. */}
      <CardContent data-testid="chapter-body" data-state={open ? 'open' : 'closed'}
                   hidden={!open} className="space-y-3">
        {/* the title: prefilled with the payload's own cell */}
        <form ref={titleDoor.ref} method="post" action={action} data-testid="chapter-title-form"
              className="flex flex-wrap items-end gap-2" onSubmit={titleDoor.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <input type="hidden" name="position" value={position} />
          <div className="min-w-48 flex-1 space-y-1">
            <Label htmlFor={`title-${position}`} className="text-xs text-muted-foreground">
              title — the scope&apos;s own name
            </Label>
            <Input id={`title-${position}`} name="title" defaultValue={section.title} required
                   disabled={titleDoor.offTurn} />
          </div>
          <Button type="submit" size="sm" variant="outline"
                  disabled={titleDoor.offTurn || titleDoor.posting}>
            Save the title
          </Button>
          {titleDoor.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {titleDoor.refusal}
            </p>
          )}
        </form>

        {/* the intent: the whole question. The outline prop carries a chapter's
            TITLE, not its intent (the artefact is a document), so this field is
            write-only — the row keeps its intent unless this names a new one. */}
        <form ref={intentDoor.ref} method="post" action={action} data-testid="chapter-intent-form" className="space-y-1"
              onSubmit={intentDoor.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <input type="hidden" name="position" value={position} />
          <Label htmlFor={`intent-${position}`} className="text-xs text-muted-foreground">
            intent — the whole question this chapter answers
          </Label>
          <Textarea id={`intent-${position}`} name="intent" rows={2} required
                    disabled={intentDoor.offTurn}
                    placeholder="write the intent as the row should carry it" />
          <Button type="submit" size="sm" variant="outline"
                  disabled={intentDoor.offTurn || intentDoor.posting}>
            Write the intent
          </Button>
          {intentDoor.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {intentDoor.refusal}
            </p>
          )}
        </form>

        {/* θ — the shape of attention, with its why (§S4.1, L21) */}
        <DialForm questId={questId} position={position} field="theta" legend="θ — the shape of attention"
                  values={THETAS} readings={THETA_READINGS} initial={section.theta.value}
                  save="Set the θ" />

        {/* the stance — how the chapter stands to what it was cut from. The
            outline payload carries no stance for an accepted chapter, so the
            dial starts unchosen and its save is inert until one is picked. */}
        <DialForm questId={questId} position={position} field="expansion" legend="stance — how this chapter stands to what it was cut from"
                  values={STANCES} initial={null} save="Set the stance" />

        {/* the order (§S4.2): `move_to` is the target index over the quest's
            chapters, and the arrows name the two neighbours. Out of range is
            the server's `position-unknown`, whose line names the range. */}
        <form method="post" action={action} data-testid="chapter-move"
              className="flex flex-wrap items-center gap-2" onSubmit={moveDoor.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <input type="hidden" name="position" value={position} />
          {/* TWO submit buttons, ONE hook: `move_to` rides the clicked button
              into the FormData (`SubmitEvent.submitter`) — dropping it would
              turn both arrows into a `no-fields` refusal, a control that looks
              dead. */}
          <Button type="submit" size="sm" variant="outline" name="move_to" value={position - 1}
                  data-testid="move-up" disabled={moveDoor.offTurn || moveDoor.posting}>
            Move ↑
          </Button>
          <Button type="submit" size="sm" variant="outline" name="move_to" value={position + 1}
                  data-testid="move-down" disabled={moveDoor.offTurn || moveDoor.posting}>
            Move ↓
          </Button>
          <span className="text-xs text-muted-foreground">
            the outline&apos;s addresses are positional — the sections at and after the move renumber
          </span>
          {moveDoor.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {moveDoor.refusal}
            </p>
          )}
        </form>

        {/* the lifecycle (§S4.1). `retire` takes an active chapter; `restore`
            takes it back. The copy names what retirement does NOT do: the rows
            under it keep their state, and their downward routing is arc 4's. */}
        {state === 'retired' ? (
          <form method="post" action={`/quests/${questId}/briefing/dispose`} data-testid="chapter-restore"
                className="space-y-1" onSubmit={restoreDoor.submit}>
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <input type="hidden" name="position" value={position} />
            <input type="hidden" name="disposition" value="restore" />
            <Button type="submit" size="sm" variant="outline"
                    disabled={restoreDoor.offTurn || restoreDoor.posting}>
              Restore
            </Button>
            <p className="text-xs text-muted-foreground">
              restored, it is scope and it is owed exactly as it was — the rows under it never moved.
            </p>
            {restoreDoor.refusal && (
              <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
                {restoreDoor.refusal}
              </p>
            )}
          </form>
        ) : state === 'active' ? (
          <form method="post" action={`/quests/${questId}/briefing/dispose`} data-testid="chapter-retire"
                className="space-y-1" onSubmit={retireDoor.submit}>
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <input type="hidden" name="position" value={position} />
            <input type="hidden" name="disposition" value="retire" />
            <Button type="submit" size="sm" variant="outline"
                    disabled={retireDoor.offTurn || retireDoor.posting}>
              Retire
            </Button>
            <p className="text-xs text-muted-foreground" data-testid="retire-limit">
              retiring keeps every question and claim under this chapter exactly where it is —
              nothing moves them, and the downward routing of a retired chapter is not built yet
              (note §2.7 Hazard 5; arc 4).
            </p>
            {retireDoor.refusal && (
              <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
                {retireDoor.refusal}
              </p>
            )}
          </form>
        ) : (
          <p className="text-xs text-muted-foreground" data-testid="chapter-lifecycle-closed">
            state {state}: the lifecycle door takes an active chapter (retire) or a retired one
            (restore) — this chapter is neither, so it is shown here and not moved.
          </p>
        )}
      </CardContent>
    </Card>
  )
}

// THE THREE STANCES the machine admits (ProposalCommon::STANCES ←
// Queries::QuestionTree::EXPANSIONS). The options render the machine's own
// words — no reading, no paraphrase — because the server validates every value
// against this same three and refuses anything else with `stance-unknown`.
const STANCES = ['aspect', 'refinement', 'rival'] as const

// ONE dial (θ or the stance) and its required why, as its own form. The
// vendored `components/ui/select` is a Radix select — NOT a form control — so
// the chosen value rides a hidden input to the POST (the `QuestThetaSelect`
// precedent, stated there for the create-quest dials); the `reason` is a native
// `required` field, so the browser refuses an empty why before the POST and the
// tool's `reason-required` line is never the first feedback. A dial with no
// starting value (the stance, which the outline payload does not carry) keeps
// its save inert until the operator picks one — the choice, never a count,
// decides that.
function DialForm({ questId, position, field, legend, values, readings, initial, save }: {
  questId: string
  position: number
  field: 'theta' | 'expansion'
  legend: string
  values: readonly string[]
  readings?: Record<string, string>
  initial: string | null
  save: string
}) {
  const [value, setValue] = useState<string | null>(initial)
  // THE LAST VALUE THE SERVER CONFIRMED (D10): the dial is dirty only when the
  // choice differs from it — a typed reason alone records nothing. On a landed
  // save it moves to the saved choice, and the door's `resetOnSuccess` clears
  // the why (the add form's precedent), so nothing dirty remains when the turn
  // is enqueued. Both live in refs: the hand-off reads them at send time.
  const confirmedRef = useRef(initial)
  const valueRef = useRef(value)
  valueRef.current = value
  const id = `${field}-${position}`
  // The hook lives INSIDE the dial (a component, so it is legal): θ and the
  // stance are two instances of one control with two doors of their own. The
  // dial registers for the hand-off — the θ ranked 2 in its card, the stance 3.
  const door = usePenDoor(`/quests/${questId}/briefing/edit`, {
    resetOnSuccess: true,
    onSuccess: () => { confirmedRef.current = valueRef.current },
    handoff: {
      order: chapterOrder(position, field === 'theta' ? 2 : 3, field),
      dirty: () => valueRef.current !== confirmedRef.current,
    },
  })

  return (
    <form ref={door.ref} method="post" action={`/quests/${questId}/briefing/edit`}
          data-testid={`chapter-${field}-form`} className="space-y-1" onSubmit={door.submit}>
      <input type="hidden" name="_csrf_token" value={csrfToken()} />
      <input type="hidden" name="position" value={position} />
      <input type="hidden" name={field} value={value ?? ''} data-testid={`${field}-value`} />
      <Label htmlFor={id} className="text-xs text-muted-foreground">{legend}</Label>
      <div className="flex flex-wrap items-center gap-2">
        <Select value={value ?? undefined} onValueChange={setValue}>
          <SelectTrigger id={id} className="min-w-40" aria-label={legend}
                         data-testid={`${field}-trigger`} disabled={door.offTurn}>
            <SelectValue placeholder="choose…" />
          </SelectTrigger>
          <SelectContent>
            {values.map((v) => (
              <SelectItem key={v} value={v}>{readings?.[v] ?? v}</SelectItem>
            ))}
          </SelectContent>
        </Select>
        <Input name="reason" required placeholder="why — required" aria-label={`${legend} — why`}
               data-testid={`${field}-reason`} className="min-w-48 flex-1" disabled={door.offTurn} />
        <Button type="submit" size="sm" variant="outline"
                disabled={door.offTurn || value === null || door.posting}>
          {save}
        </Button>
      </div>
      <p className="text-xs text-muted-foreground">
        the reason is required: the row records who set this and why (an override is a visible
        disposition, never an invisible column).
      </p>
      {door.refusal && (
        <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
          {door.refusal}
        </p>
      )}
    </form>
  )
}

// ADD A CHAPTER — the operator's own proposal (§S5.3, §S4.3): `propose` with
// `question` + `title` and no anchor is its root-chapter shape, and the door
// carries `actor: "operator"` so the row records the hand that minted it. The
// row lands STAGED and is accepted by the same disposal as the agent's — one
// artefact, one disposal, never a second write shape.
function AddChapter({ questId }: { questId: string }) {
  const [stance, setStance] = useState<string | null>(null)
  // The ONE control that resets on success (§S4): the hard reload this lane
  // removes was clearing this form, and a preserved state would leave the last
  // proposal's title/question/reason one click away from a duplicate row. The
  // stance is `useState` behind a hidden input, so `reset()` cannot clear it.
  const door = usePenDoor(`/quests/${questId}/briefing/propose`, {
    resetOnSuccess: true,
    onSuccess: () => setStance(null),
  })

  return (
    <Card data-testid="add-chapter">
      <CardHeader>
        <CardTitle className="text-sm">Add a chapter</CardTitle>
        <CardDescription className="text-xs">
          your own proposal — it lands staged, like the agent&apos;s, and you accept it above.
        </CardDescription>
      </CardHeader>
      <CardContent>
        <form method="post" action={`/quests/${questId}/briefing/propose`} className="space-y-2"
              onSubmit={door.submit}>
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <div className="space-y-1">
            <Label htmlFor="add-title" className="text-xs text-muted-foreground">
              title — the scope&apos;s own name
            </Label>
            <Input id="add-title" name="title" required placeholder="a chapter title" disabled={door.offTurn} />
          </div>
          <div className="space-y-1">
            <Label htmlFor="add-question" className="text-xs text-muted-foreground">
              question — the whole question this chapter answers
            </Label>
            <Textarea id="add-question" name="question" rows={2} required
                      placeholder="what should be answered, in full" disabled={door.offTurn} />
          </div>
          <input type="hidden" name="expansion" value={stance ?? ''} data-testid="add-stance-value" />
          <div className="space-y-1">
            <Label htmlFor="add-stance" className="text-xs text-muted-foreground">
              stance — how it stands to what it is cut from
            </Label>
            <Select value={stance ?? undefined} onValueChange={setStance}>
              <SelectTrigger id="add-stance" className="min-w-40" aria-label="stance"
                             data-testid="add-stance-trigger" disabled={door.offTurn}>
                <SelectValue placeholder="choose…" />
              </SelectTrigger>
              <SelectContent>
                {STANCES.map((v) => (
                  <SelectItem key={v} value={v}>{v}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-1">
            <Label htmlFor="add-reason" className="text-xs text-muted-foreground">
              why — required
            </Label>
            <Input id="add-reason" name="reason" required placeholder="why this chapter, and why this stance"
                   disabled={door.offTurn} />
          </div>
          <Button type="submit" size="sm" disabled={door.offTurn || stance === null || door.posting}>
            Stage the chapter
          </Button>
          {door.refusal && (
            <p role="alert" data-testid="door-refusal" className="text-xs text-destructive">
              {door.refusal}
            </p>
          )}
        </form>
      </CardContent>
    </Card>
  )
}
