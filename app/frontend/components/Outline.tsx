import { Badge } from '@/components/ui/badge'
import type { Outline as OutlineDocument, OutlineTheta, SectionState } from '@/types'

// THE CONTRACTED OUTLINE (I49 `contracted-outline`; BRIEF §3's skeleton bullet
// and §6 L22; note-20261207T0018Z §1.5/§2.8). ONE component for the ONE
// artefact note §2.8 describes at three moments (the briefing, the build's
// steer, the report). It is mounted TWICE today — the Report page's `Outline`
// tab (the document as written) and the Frontier page's `Outline` panel (the
// same document as the surface the operator will steer from) — and both mount
// it with the same props shape and only a different `testId`, so the two
// surfaces cannot drift apart. The briefing surface is arc 2's, the steer write
// is arc 2/3's (which is why the panel carries no control).
//
// The law this component serves: it renders the SERVER's artifact and derives
// nothing. Array order IS document order (pre-order, the reader's); the
// indentation comes from `level` only; the `label` sentences, the address, the
// θ, the section word, the chain, the warrant and every count are the prop's,
// rendered verbatim. Nothing here sorts, re-ranks, re-nests, re-words or
// recounts — a projection computed in this file would be a second reader, and
// the whole point of I49 is that there is exactly one
// (Kquest::Queries::ContractedOutline).
//
// The four states (AGENTS.md: loading, empty, error, success), on a surface
// that is an Inertia server prop and never fetches: success is the document
// below; empty is a server that answered with no sections; error is the prop
// the server did not supply, said out loud instead of thrown on `undefined`;
// and loading is NOT REACHABLE — there is no request to wait for, so this
// component draws no spinner and pretends none exists.
//
// THE STATE BADGES (I65 `ladder-assembly` §S2.9): the OPTIONAL `states` map
// (the Frontier's `section_states` — the ONE coverage payload's rows as
// {address => {state, escalated}}) renders ONE badge per row — the payload's
// own word, `escalated` where the flag stands (the binder's frontier-line
// vocabulary), never re-worded — and rows the map does not cover (chapters:
// the grouping is never a badge) carry none. ABSENT MAP → byte-identical
// rendering: the Report page's Outline tab passes nothing, so its landed
// render is untouched. The badge derives nothing: the word and the flag are
// the payload's.
export default function Outline({ outline, states, testId }: { outline?: OutlineDocument; states?: Record<string, SectionState>; testId: string }) {
  // error: the server sent no outline at all — no lede, no totals, no numbers
  // to attach a limit to, just the fact.
  if (!outline) {
    return (
      <p className="text-sm text-muted-foreground" data-testid={`${testId}-absent`}>
        the outline was not supplied by the server
      </p>
    )
  }

  const { sections, totals, map, label, more } = outline

  return (
    <div className="space-y-2" data-testid={testId}>
      <p className="text-sm text-muted-foreground">{label.sections}</p>

      <p className="text-sm" data-testid={`${testId}-totals`}>
        <span className="font-medium">{totals.sections} sections</span>
        {' · '}
        {totals.owed} owed
        {' · '}
        {totals.with_content} with content
        {totals.out_of_scope > 0 && <> · {totals.out_of_scope} out of scope</>}
        <span className="mt-1 block text-xs text-muted-foreground">{label.coverage}</span>
      </p>

      <p className="text-sm" data-testid={`${testId}-map`}>
        {map.open} open on the map
        <span className="mt-1 block text-xs text-muted-foreground">{label.map}</span>
      </p>

      <div className="space-y-1">
        {sections.map((s) => {
          const state = states?.[s.address]
          return (
          <div
            key={s.address}
            data-testid={`${testId}-section`}
            data-address={s.address}
            data-level={s.level}
            data-kind={s.kind}
            data-section={s.section}
            style={{ paddingLeft: (s.level - 1) * 12 }}
            className="space-y-1 text-sm"
          >
            <div className="flex flex-wrap items-baseline gap-2">
              <span className="font-mono text-muted-foreground">{s.address}</span>
              <span className={s.kind === 'chapter' ? 'font-medium' : 'flex-1'}>{s.title}</span>
              <Badge
                variant={s.theta.inherited ? 'secondary' : 'outline'}
                data-testid={`${testId}-theta`}
                data-theta={s.theta.value}
                data-theta-inherited={String(s.theta.inherited)}
                data-theta-set-on={s.theta.set_on}
              >
                {thetaCopy(s.theta)}
              </Badge>
              {state && (
                <Badge
                  variant={state.escalated ? 'destructive' : state.state === 'accepted' ? 'secondary' : 'outline'}
                  data-testid={`${testId}-state`}
                  data-state={state.state}
                  data-escalated={String(state.escalated)}
                >
                  {state.escalated ? 'escalated' : state.state}
                </Badge>
              )}
              <span className="text-xs text-muted-foreground">{s.section}</span>
            </div>

            {s.chain.length > 1 && (
              <p className="text-xs text-muted-foreground" data-testid={`${testId}-chain`}>
                {s.chain.length} questions contracted: {s.chain.map((c) => `Q${c.question_seq}`).join(' → ')}
              </p>
            )}

            {s.warrant && (
              <p className="text-xs text-muted-foreground" data-testid={`${testId}-warrant`}>
                {s.warrant.claims} claims · {s.warrant.terminal} warranted ·{' '}
                {s.warrant.path_closed} closed by derivation · {s.warrant.open} open paths
                <span className="mt-1 block">{label.warrant}</span>
              </p>
            )}
          </div>
          )
        })}
      </div>

      {/* L15 — never silent truncation. The total is the server's
          `totals.sections` (the whole document), not an addition performed
          here: `sections.length + more` is that same number by construction,
          so the caption cannot disagree with `more`. */}
      {more > 0 && (
        <p className="text-xs text-muted-foreground" data-testid={`${testId}-more`}>
          showing {sections.length} of {totals.sections} sections
        </p>
      )}

      {/* empty: the server answered, and the answer is an empty document. */}
      {sections.length === 0 && (
        <p className="text-sm text-muted-foreground" data-testid={`${testId}-empty`}>
          no chapters yet — the skeleton is empty; the outline appears when the briefing stages chapters
        </p>
      )}
    </div>
  )
}

// The θ badge's copy — the two forms §S9.1.4 freezes, and the only thing this
// file decides about a θ: WHOSE row holds the value it was handed. A value
// stored on this section's own row says so; an inherited one names the row it
// came from (`set_on` — the chapter's override or the quest's default) and who
// set that. The value itself, and who set it, are the server's. Exported since
// I58: the chapter card's folded header renders THE SAME wording — one
// sentence, never a second copy.
export function thetaCopy(t: OutlineTheta): string {
  const whose = t.set_on === 'chapter' ? 'the chapter' : 'the quest'
  return t.inherited
    ? `θ ${t.value} · inherited from ${whose} (${t.set_by})`
    : `θ ${t.value} · set here by ${t.set_by}`
}
