import { useState } from 'react'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Textarea } from '@/components/ui/textarea'
import Outline from '@/components/Outline'
import { THETAS, THETA_READINGS } from '@/components/QuestThetaSelect'
import { csrfToken } from '@/lib/csrf'
import type { BriefingTerminus, Outline as OutlineDocument, OutlineSection } from '@/types'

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
// four preconditions the door raises on.
//
// THE FOUR STATES (AGENTS.md), on a surface that is an Inertia server prop and
// never fetches: success is the document + the pen below; empty is a skeleton
// with no chapters (Outline's own empty line) and no staged rows (the honest
// sentence below); error is `terminus.finalize_refusal` — the server's words
// beside the disabled Finalize, and a refused write comes back as the flash
// toast `AppLayout` renders; loading is NOT REACHABLE — there is no request to
// wait for, so this component draws no spinner and pretends none exists.
export default function SkeletonPen({ questId, skeleton, terminus }: {
  questId: string
  skeleton: OutlineDocument
  terminus: BriefingTerminus
}) {
  // The key is optional in the transcription (two landed fixtures outside this
  // lane's fence build `Outline` literals — see `types/index.ts`); the server
  // always sends the list, and an absent one means no staged rows to show.
  const staged = skeleton.staged ?? []
  const door = (name: string) => `/quests/${questId}/briefing/${name}`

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
              <div key={row.position} data-testid="staged-row" data-position={row.position}
                   className="space-y-1 border-b border-border/40 pb-2 last:border-0 last:pb-0">
                <div className="flex flex-wrap items-baseline gap-2 text-sm">
                  <span className="font-mono text-muted-foreground">{row.position}</span>
                  <span className="font-medium">{row.title}</span>
                  <Badge variant="secondary" data-testid="staged-state">{row.state}</Badge>
                  {row.intent && <span className="w-full text-muted-foreground">{row.intent}</span>}
                </div>
                {/* the stance, whole: how it stands and WHO said why — the row's
                    own triple, or the fact that none was recorded */}
                <p className="text-xs text-muted-foreground" data-testid="staged-stance">
                  {row.expansion
                    ? `stance ${row.expansion.kind} · set by ${row.expansion.set_by} — ${row.expansion.reason}`
                    : 'no stance recorded'}
                </p>
                <div className="flex gap-2">
                  <form method="post" action={door('dispose')} data-testid="staged-accept">
                    <input type="hidden" name="_csrf_token" value={csrfToken()} />
                    <input type="hidden" name="position" value={row.position} />
                    <input type="hidden" name="disposition" value="accept" />
                    <Button type="submit" size="sm">Accept</Button>
                  </form>
                  <form method="post" action={door('dispose')} data-testid="staged-reject">
                    <input type="hidden" name="_csrf_token" value={csrfToken()} />
                    <input type="hidden" name="position" value={row.position} />
                    <input type="hidden" name="disposition" value="reject" />
                    <Button type="submit" size="sm" variant="outline">Reject</Button>
                  </form>
                </div>
              </div>
            ))
          )}
        </CardContent>
      </Card>

      {/* THE PEN ON THE CHAPTERS (§2.4, L20): one card per CHAPTER section —
          the payload's own `kind` cell decides, so a question section gets no
          card and the document above stays the only rendering of it. */}
      {skeleton.sections.map((section) => (
        section.kind === 'chapter'
          ? <ChapterPen key={section.address} questId={questId} section={section} />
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
            <form method="post" action={door('finalize')} data-testid="finalize-form" className="space-y-1">
              <input type="hidden" name="_csrf_token" value={csrfToken()} />
              <Button type="submit" disabled={!terminus.can_finalize} data-testid="finalize">
                Finalize — accept the skeleton and end the briefing
              </Button>
              {terminus.finalize_refusal && (
                <p className="text-xs text-muted-foreground" data-testid="finalize-refusal">
                  {terminus.finalize_refusal}
                </p>
              )}
            </form>
          )}
        </CardContent>
      </Card>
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

  return (
    <Card data-testid="chapter-pen" data-position={position} data-state={state}>
      <CardHeader>
        <CardTitle className="flex flex-wrap items-baseline gap-2 text-sm">
          <span className="font-mono font-normal text-muted-foreground">{section.address}</span>
          {section.title}
          <Badge variant="outline" data-testid="chapter-state">{state}</Badge>
        </CardTitle>
      </CardHeader>
      <CardContent className="space-y-3">
        {/* the title: prefilled with the payload's own cell */}
        <form method="post" action={action} data-testid="chapter-title-form"
              className="flex flex-wrap items-end gap-2">
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <input type="hidden" name="position" value={position} />
          <div className="min-w-48 flex-1 space-y-1">
            <Label htmlFor={`title-${position}`} className="text-xs text-muted-foreground">
              title — the scope&apos;s own name
            </Label>
            <Input id={`title-${position}`} name="title" defaultValue={section.title} required />
          </div>
          <Button type="submit" size="sm" variant="outline">Save the title</Button>
        </form>

        {/* the intent: the whole question. The outline prop carries a chapter's
            TITLE, not its intent (the artefact is a document), so this field is
            write-only — the row keeps its intent unless this names a new one. */}
        <form method="post" action={action} data-testid="chapter-intent-form" className="space-y-1">
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <input type="hidden" name="position" value={position} />
          <Label htmlFor={`intent-${position}`} className="text-xs text-muted-foreground">
            intent — the whole question this chapter answers
          </Label>
          <Textarea id={`intent-${position}`} name="intent" rows={2} required
                    placeholder="write the intent as the row should carry it" />
          <Button type="submit" size="sm" variant="outline">Write the intent</Button>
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
        <form method="post" action={action} data-testid="chapter-move" className="flex flex-wrap items-center gap-2">
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <input type="hidden" name="position" value={position} />
          <Button type="submit" size="sm" variant="outline" name="move_to" value={position - 1}
                  data-testid="move-up">
            Move ↑
          </Button>
          <Button type="submit" size="sm" variant="outline" name="move_to" value={position + 1}
                  data-testid="move-down">
            Move ↓
          </Button>
          <span className="text-xs text-muted-foreground">
            the outline&apos;s addresses are positional — the sections at and after the move renumber
          </span>
        </form>

        {/* the lifecycle (§S4.1). `retire` takes an active chapter; `restore`
            takes it back. The copy names what retirement does NOT do: the rows
            under it keep their state, and their downward routing is arc 4's. */}
        {state === 'retired' ? (
          <form method="post" action={`/quests/${questId}/briefing/dispose`} data-testid="chapter-restore"
                className="space-y-1">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <input type="hidden" name="position" value={position} />
            <input type="hidden" name="disposition" value="restore" />
            <Button type="submit" size="sm" variant="outline">Restore</Button>
            <p className="text-xs text-muted-foreground">
              restored, it is scope and it is owed exactly as it was — the rows under it never moved.
            </p>
          </form>
        ) : state === 'active' ? (
          <form method="post" action={`/quests/${questId}/briefing/dispose`} data-testid="chapter-retire"
                className="space-y-1">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <input type="hidden" name="position" value={position} />
            <input type="hidden" name="disposition" value="retire" />
            <Button type="submit" size="sm" variant="outline">Retire</Button>
            <p className="text-xs text-muted-foreground" data-testid="retire-limit">
              retiring keeps every question and claim under this chapter exactly where it is —
              nothing moves them, and the downward routing of a retired chapter is not built yet
              (note §2.7 Hazard 5; arc 4).
            </p>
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
  const id = `${field}-${position}`

  return (
    <form method="post" action={`/quests/${questId}/briefing/edit`}
          data-testid={`chapter-${field}-form`} className="space-y-1">
      <input type="hidden" name="_csrf_token" value={csrfToken()} />
      <input type="hidden" name="position" value={position} />
      <input type="hidden" name={field} value={value ?? ''} data-testid={`${field}-value`} />
      <Label htmlFor={id} className="text-xs text-muted-foreground">{legend}</Label>
      <div className="flex flex-wrap items-center gap-2">
        <Select value={value ?? undefined} onValueChange={setValue}>
          <SelectTrigger id={id} className="min-w-40" aria-label={legend}
                         data-testid={`${field}-trigger`}>
            <SelectValue placeholder="choose…" />
          </SelectTrigger>
          <SelectContent>
            {values.map((v) => (
              <SelectItem key={v} value={v}>{readings?.[v] ?? v}</SelectItem>
            ))}
          </SelectContent>
        </Select>
        <Input name="reason" required placeholder="why — required" aria-label={`${legend} — why`}
               data-testid={`${field}-reason`} className="min-w-48 flex-1" />
        <Button type="submit" size="sm" variant="outline" disabled={value === null}>{save}</Button>
      </div>
      <p className="text-xs text-muted-foreground">
        the reason is required: the row records who set this and why (an override is a visible
        disposition, never an invisible column).
      </p>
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

  return (
    <Card data-testid="add-chapter">
      <CardHeader>
        <CardTitle className="text-sm">Add a chapter</CardTitle>
        <CardDescription className="text-xs">
          your own proposal — it lands staged, like the agent&apos;s, and you accept it above.
        </CardDescription>
      </CardHeader>
      <CardContent>
        <form method="post" action={`/quests/${questId}/briefing/propose`} className="space-y-2">
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <div className="space-y-1">
            <Label htmlFor="add-title" className="text-xs text-muted-foreground">
              title — the scope&apos;s own name
            </Label>
            <Input id="add-title" name="title" required placeholder="a chapter title" />
          </div>
          <div className="space-y-1">
            <Label htmlFor="add-question" className="text-xs text-muted-foreground">
              question — the whole question this chapter answers
            </Label>
            <Textarea id="add-question" name="question" rows={2} required
                      placeholder="what should be answered, in full" />
          </div>
          <input type="hidden" name="expansion" value={stance ?? ''} data-testid="add-stance-value" />
          <div className="space-y-1">
            <Label htmlFor="add-stance" className="text-xs text-muted-foreground">
              stance — how it stands to what it is cut from
            </Label>
            <Select value={stance ?? undefined} onValueChange={setStance}>
              <SelectTrigger id="add-stance" className="min-w-40" aria-label="stance"
                             data-testid="add-stance-trigger">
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
            <Input id="add-reason" name="reason" required placeholder="why this chapter, and why this stance" />
          </div>
          <Button type="submit" size="sm" disabled={stance === null}>Stage the chapter</Button>
        </form>
      </CardContent>
    </Card>
  )
}
