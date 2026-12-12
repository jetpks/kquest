import { Head, usePage } from '@inertiajs/react'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { csrfToken } from '@/lib/csrf'
import AppLayout from '@/layouts/AppLayout'
import ShowingOf from '@/components/ShowingOf'
import Outline from '@/components/Outline'
import BlindSpotLine from '@/components/BlindSpotLine'
import { CappedListing, GradeCounts, Outline as OutlineDocument, OverhangRow, SectionState, SharedProps } from '@/types'
import type { BlindSpot } from '@/types'

// THE MAP (stage 1 step (3) of the quest restructure; space note
// notes/plan-20261202T021930Z-quest-restructure.md §12). The frontier is the
// MAP — stored, honest about the field's open questions, nothing on it owed.
// The queue is DERIVED from the skeleton. This page shows both halves:
//
//   the split   — N open needs: A on-path (filed beside a chapter) · B filed.
//   the skeleton— the chapters in order, each with its claim rollup over
//                 chapter_claims × v_path_status and its on-path needs.
//   the map     — the needs themselves, each with its CHAPTER FILING shown.
//
// U14 (2026-12-06, operator ruling): the inline file-beside control is
// RETIRED. It squeezed the need text to a word or two per line and its
// utility was dubious — filing is the model's act (frontier_file) and the
// useful half is the DISPLAY: which chapter a need sits beside, who filed
// it, and why. The claim↔chapter link's unlink door in the chapter card
// stays (it is a different, reviewed adjacency).
//
// The GRADES (stage 2, I22 `report-view`): each chapter's rollup gains a
// second line — the grade counts over its linked claims.
// THE TREE (I48 `question-tree`): every row carries the question's own alias
// (`question_seq` — the Q the tools address), its subject claim WHEN it has
// one (`claim_seq` is nullable now: a question may hang off a parent question
// or off nothing but its chapter), and its derived position — the parent's
// alias, the expansion stance, the depth and the branch's INHERITED root
// chapter. All of it is the SERVER's (v_question); the page never walks.
// THE OUTLINE (I49 `contracted-outline`): above the skeleton cards sits the
// quest's contracted outline — the same document the Report page's Outline tab
// renders, from the same prop through the same `components/Outline.tsx`, so
// the operator steers from the thing they read. It is READ-ONLY here: no
// control, no form, no "go deep here" — the steer write is arc 2/3's.
export type FrontierEntry = {
  entry_id: string
  question_seq: number
  claim_seq: number | null
  parent_seq?: number | null
  expansion_kind?: 'aspect' | 'refinement' | 'rival' | null
  depth?: number | null
  root_chapter_id?: string | null
  root_chapter_position?: number | null
  root_chapter_title?: string | null
  need: string
  uncertainty: number
  relevance: number
  mass: number
  opened_at: string
  chapter_id?: string | null
  chapter_set_by?: 'model' | 'operator' | null
  chapter_reason?: string | null
  closed_at?: string | null
  closure_type?: string | null
}

export type ChapterRollup = {
  id: string
  position: number
  title: string
  intent: string | null
  state: 'active' | 'further_work' | 'retired'
  source: string | null
  claims: number
  intended: number
  terminal: number
  path_closed: number
  open: number
  on_path_needs: Pick<FrontierEntry, 'entry_id' | 'question_seq' | 'claim_seq' | 'parent_seq' | 'expansion_kind' | 'depth' | 'need' | 'uncertainty' | 'relevance' | 'mass' | 'root_chapter_id' | 'root_chapter_position' | 'root_chapter_title' | 'chapter_set_by' | 'chapter_reason'>[]
  links?: ChapterLink[]
  grades?: GradeCounts
}

export type ChapterLink = {
  link_id: string
  claim_id: string
  claim_seq: number
  text: string
  role: 'intended' | 'supporting'
  set_by: 'model' | 'operator' | null
  reason: string | null
  cosine: number | null
  has_terminal: boolean | null
  path_closed: boolean | null
}

export type FrontierProps = {
  listing: CappedListing<FrontierEntry>
  mass: { open_entries: number; mass: number }
  closure_classes: { state: string; closure_type: string | null; n: number }[]
  aging_bands: Record<string, number>
  overhang?: OverhangRow
  filters: { sort?: string; state?: string; where?: string; mass_decile?: string; age_days?: string }
  chapters?: ChapterRollup[]
  split?: { open: number; on_path: number; filed: number }
  grade_labels?: Record<string, string>
  // the contracted outline from the ONE reader (I49) — optional so a payload
  // without it renders the component's absent state rather than crashing on
  // `undefined`
  outline?: OutlineDocument
  // I59 `rivals` §S2.3: the ONE blind-spot payload (over the same outline)
  // and the badge's count — both from the server, both optional, neither
  // derived here; a payload without them renders neither
  blind_spot?: BlindSpot
  staged_total?: number
  // THE SECTION STATES (I65 `ladder-assembly` §S2.9/D11): the ONE coverage
  // payload's rows as {address => {state, escalated}} — question addresses
  // only; the outline rows render one badge each and derive nothing. Optional
  // so a payload without it renders the landed badge-less rows byte-for-byte.
  section_states?: Record<string, SectionState>
}

export default function Index() {
  usePage<SharedProps>().props
  const p = usePage<FrontierProps>().props
  const questId = location.pathname.split('/')[2] || ''
  const chapters = p.chapters ?? []
  const split = p.split ?? { open: 0, on_path: 0, filed: 0 }

  return (
    <AppLayout>
      <Head title="Frontier" />
      <div className="mx-auto max-w-4xl space-y-5 p-6">
        <header className="space-y-1">
          <p className="text-xs uppercase tracking-wide text-muted-foreground">the map</p>
          <h1 className="font-heading text-2xl">Frontier</h1>
          <p className="text-sm text-muted-foreground">
            the field&apos;s open questions. Nothing here is owed — the queue is derived from the skeleton below.
          </p>
          {/* THE STAGED-PROPOSALS BADGE (I59 `rivals` §S2.3, D18): the
              server's count, one link to the console's block (#proposals).
              It sits in the HEADER, OUTSIDE the read-only outline panel —
              I49's law is pinned on `a` inside the panel. Not the `proposed`
              FILING badge: that one (`FilingProvenance`, below) marks a
              model filing of an OPEN row and is untouched. */}
          {(p.staged_total ?? 0) > 0 && (
            <a href={`/quests/${questId}/console#proposals`} data-testid="staged-proposals-badge"
               data-total={p.staged_total}
               className="inline-flex w-fit items-center rounded bg-muted px-2 py-0.5 text-xs text-muted-foreground hover:underline">
              {p.staged_total} proposed — review and dispose on the console
            </a>
          )}
        </header>

        {/* THE OUTLINE (I49 `contracted-outline`; BRIEF §3, §6 L22): the
            document, above the map it derives from. The one component the
            Report page also mounts, verbatim from the server's `outline` prop
            — read-only, because the steer write does not exist yet (§S10). */}
        <section data-testid="outline-panel" className="space-y-2">
          <h2 className="text-lg font-semibold">Outline</h2>
          {/* THE BLIND SPOT (I59 `rivals` §S2.3): the payload's own line —
              headline, per-section rows in the server's order, the map —
              above the document; span/ul/li only, so the panel stays
              read-only. No payload → no line. */}
          <BlindSpotLine blindSpot={p.blind_spot} sections />
          <Card>
            <CardContent className="pt-4">
              <Outline outline={p.outline} states={p.section_states} testId="outline-frontier" />
            </CardContent>
          </Card>
        </section>

        <section data-testid="map-split" className="flex flex-wrap items-baseline gap-3 text-sm">
          <span className="font-medium">{split.open} open</span>
          <span className="text-muted-foreground">·</span>
          <span data-testid="split-on-path"><span className="font-medium">{split.on_path}</span> on-path</span>
          <span className="text-muted-foreground">·</span>
          <span data-testid="split-filed"><span className="font-medium">{split.filed}</span> filed</span>
          {split.open > 0 && split.on_path === 0 && (
            <span className="rounded bg-muted px-2 py-0.5 text-xs text-muted-foreground" data-testid="split-hint">
              nothing filed beside a chapter yet — the queue is empty until triage
            </span>
          )}
        </section>

        <section data-testid="skeleton" className="space-y-2">
          <h2 className="text-lg font-semibold">The skeleton</h2>
          {chapters.length === 0 ? (
            <p className="text-sm text-muted-foreground" data-testid="skeleton-empty">
              No chapters yet. The briefing&apos;s proposals seed the skeleton — propose there, and
              accept the ones that are scope: a staged row is not a section and nothing owes it
              until you accept it.
            </p>
          ) : (
            <ol className="space-y-2">
              {chapters.map((ch) => (
                <li key={ch.id} data-testid="chapter" data-chapter-id={ch.id} data-state={ch.state}>
                  <Card>
                    <CardContent className="space-y-2 pt-4 text-sm">
                      <div className="flex items-baseline gap-2">
                        <span className="font-mono text-muted-foreground">{ch.position}.</span>
                        <span className="font-medium">{ch.title}</span>
                        <ChapterStateBadge state={ch.state} />
                      </div>
                      <p className="text-xs text-muted-foreground" data-testid="chapter-rollup">
                        {ch.claims === 0
                          ? 'no claims linked yet'
                          : `${ch.claims} linked · ${ch.intended} intended · ${ch.terminal} terminal · ${ch.path_closed} closed by derivation · ${ch.open} open`}
                        {' · '}
                        {ch.on_path_needs.length} on-path
                      </p>
                      {ch.grades && (
                        <p className="text-xs text-muted-foreground" data-testid="chapter-grades">
                          grades: {gradeLine(ch.grades, p.grade_labels ?? {})}
                        </p>
                      )}
                      {(ch.links ?? []).length > 0 && (
                        <details className="text-xs" data-testid="chapter-links">
                          <summary className="cursor-pointer select-none text-muted-foreground">
                            {ch.links!.length} linked claim{ch.links!.length === 1 ? '' : 's'} — review
                          </summary>
                          <ul className="mt-1 space-y-1 border-l border-border pl-3">
                            {ch.links!.map((l) => (
                              <li key={l.link_id} className="flex flex-wrap items-baseline gap-2" data-testid="chapter-link" data-set-by={l.set_by ?? undefined}>
                                <span className="font-mono text-muted-foreground">K{l.claim_seq}</span>
                                <span className="flex-1">{l.text}</span>
                                {l.cosine !== null && <span className="font-mono text-muted-foreground" title="cosine distance to the chapter's intent">cos {l.cosine.toFixed(2)}</span>}
                                {l.has_terminal ? <span className="text-muted-foreground">terminal</span>
                                  : l.path_closed ? <span className="text-muted-foreground">closed by derivation</span>
                                  : <Badge variant="secondary" data-testid="link-open">open</Badge>}
                                {l.set_by === 'model' && <Badge variant="secondary">proposed</Badge>}
                                {l.reason && <span className="w-full text-muted-foreground" data-testid="link-reason">{l.reason}</span>}
                                <form method="post" action={`/quests/${questId}/chapter_claims/${l.link_id}/unlink`} className="inline" data-testid="unlink">
                                  <input type="hidden" name="_csrf_token" value={csrfToken()} />
                                  <Button type="submit" size="xs" variant="ghost">unlink</Button>
                                </form>
                              </li>
                            ))}
                          </ul>
                        </details>
                      )}
                      {ch.intent && (
                        <details className="text-xs text-muted-foreground">
                          <summary className="cursor-pointer select-none">intent</summary>
                          <p className="mt-1 whitespace-pre-wrap">{ch.intent}</p>
                        </details>
                      )}
                      {ch.on_path_needs.length > 0 && (
                        <ul className="space-y-1 border-l border-border pl-3" data-testid="chapter-needs">
                          {ch.on_path_needs.map((n) => (
                            <li key={n.entry_id} className="flex flex-wrap items-baseline gap-2">
                              <span className="font-mono text-muted-foreground">{questionAlias(n)}</span>
                              <span className="flex-1">{n.need}</span>
                              <span className="text-xs text-muted-foreground" data-testid="chapter-need-tree">
                                {positionLabel(n)}
                              </span>
                              <FilingProvenance setBy={n.chapter_set_by} reason={n.chapter_reason} />
                            </li>
                          ))}
                        </ul>
                      )}
                    </CardContent>
                  </Card>
                </li>
              ))}
            </ol>
          )}
        </section>

        <section data-testid="mass-fuse" className="text-sm text-muted-foreground">
          open {p.mass.open_entries} · mass {p.mass.mass}
          {p.overhang && (
            <span data-testid="overhang-badge" className="ml-2 rounded bg-muted px-2 py-0.5">
              overhang: {p.overhang.overhang} ({p.overhang.capped_requests} capped request(s))
            </span>
          )}
        </section>

        <section data-testid="hand-add-form" className="space-y-2">
          <h2 className="text-lg font-semibold">Hand-add a frontier entry</h2>
          <form method="post" action={`/quests/${questId}/frontier/add`} className="space-y-2 text-sm">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <input name="claim" placeholder="the claim (K-alias or urn)" className="rounded border px-2 py-1 text-sm" />
            <input name="need" placeholder="the need — names the underlying study (authors, year, venue)"
                   className="w-96 rounded border px-2 py-1 text-sm" />
            <input name="uncertainty" type="number" min="1" max="5" placeholder="uncertainty 1–5"
                   className="rounded border px-2 py-1 text-sm" />
            <input name="relevance" type="number" min="1" max="5" placeholder="relevance 1–5"
                   className="rounded border px-2 py-1 text-sm" />
            <button type="submit" className="rounded border px-2 py-1 text-sm">Hand-add</button>
          </form>
        </section>

        <section data-testid="filters" className="space-x-2 text-sm">
          <span className="text-muted-foreground">show:</span>
          <FilterLink questId={questId} label="all" params={{}} active={!p.filters.where} />
          <FilterLink questId={questId} label="filed" params={{ where: 'filed' }} active={p.filters.where === 'filed'} />
          <FilterLink questId={questId} label="on-path" params={{ where: 'onpath' }} active={p.filters.where === 'onpath'} />
          <span className="text-muted-foreground">· sort:</span>
          <FilterLink questId={questId} label="mass" params={keepWhere(p.filters, {})} active={!p.filters.sort} />
          <FilterLink questId={questId} label="age" params={keepWhere(p.filters, { sort: 'age' })} active={p.filters.sort === 'age'} />
          <FilterLink questId={questId} label="uncertainty" params={keepWhere(p.filters, { sort: 'uncertainty' })} active={p.filters.sort === 'uncertainty'} />
          <FilterLink questId={questId} label="closed" params={{ state: 'closed' }} active={p.filters.state === 'closed'} />
          <a href={`/quests/${questId}/frontier.csv`} className="underline">CSV</a>
        </section>

        <section data-testid="aging-bands" className="text-sm text-muted-foreground">
          aging bands: {Object.entries(p.aging_bands).map(([band, n]) => `${band}=${n}`).join(' · ')}
        </section>

        <section data-testid="closure-classes" className="text-sm text-muted-foreground">
          closure: {p.closure_classes.map((c) => `${c.state}/${c.closure_type ?? 'open'}=${c.n}`).join(' · ')}
        </section>

        <div className="space-y-1" data-testid="entries">
          {p.listing.rows.length === 0 ? (
            <p className="text-sm text-muted-foreground" data-testid="entries-empty">
              Nothing here under this filter.
            </p>
          ) : (
            p.listing.rows.map((e) => {
              return (
                <Card key={e.entry_id} data-testid="entry" data-chapter-id={e.chapter_id ?? undefined}>
                  <CardContent className="space-y-2 pt-4 text-sm">
                    <div className="flex items-baseline gap-3">
                      <span className="font-mono text-muted-foreground">{questionAlias(e)}</span>
                      <span className="flex-1">{e.need}</span>
                      <span className="text-muted-foreground">u{e.uncertainty} r{e.relevance} · mass {e.mass}</span>
                      {e.closed_at && <span className="text-muted-foreground">closed ({e.closure_type})</span>}
                    </div>
                    <p className="text-xs text-muted-foreground" data-testid="entry-tree"
                       data-depth={e.depth ?? undefined}
                       data-parent={e.parent_seq ?? undefined}
                       data-expansion={e.expansion_kind ?? undefined}>
                      {positionLabel(e)}
                    </p>
                    {!e.closed_at && (
                      <p className="text-xs text-muted-foreground" data-testid="entry-filing"
                         data-chapter-id={e.chapter_id ?? undefined}>
                        {e.chapter_id
                          ? <>filed beside {chapterLabel(chapters, e.chapter_id)}</>
                          : 'unfiled — no chapter beside this need yet'}
                        <FilingProvenance setBy={e.chapter_set_by} reason={e.chapter_reason} />
                      </p>
                    )}
                  </CardContent>
                </Card>
              )
            })
          )}
          <ShowingOf listing={p.listing} />
        </div>
      </div>
    </AppLayout>
  )
}

// A chapter's grade counts in the vocabulary's order (the server's labels;
// zero counts left out) — honest zeros when nothing is linked.
export function gradeLine(counts: GradeCounts, labels: Record<string, string>): string {
  const parts = Object.entries(counts)
    .filter(([, n]) => n > 0)
    .map(([g, n]) => `${n} ${labels[g] ?? g}`)
  return parts.length > 0 ? parts.join(' · ') : 'no claims linked yet'
}

// THE QUESTION'S ADDRESS (I48 `question-tree`): its own alias, with the
// subject claim's K beside it WHEN it has one — never a bare `K` with no
// number and never `Knull`.
function questionAlias(e: Pick<FrontierEntry, 'question_seq' | 'claim_seq'>): string {
  return e.claim_seq ? `Q${e.question_seq} (K${e.claim_seq})` : `Q${e.question_seq}`
}

// THE POSITION LINE, derived on the SERVER (v_question): `root ch.3 "…"` /
// `descent from Q7 (refinement, depth 2)` / `map root` /
// `map · descent from Q11 (aspect)`. The page renders, it never walks.
function positionLabel(e: Pick<FrontierEntry, 'parent_seq' | 'expansion_kind' | 'depth' |
  'root_chapter_position' | 'root_chapter_title' | 'root_chapter_id'>): string {
  const root = e.root_chapter_id
    ? `ch.${e.root_chapter_position} "${e.root_chapter_title}"`
    : null
  if (e.parent_seq) {
    const stance = [e.expansion_kind, e.depth ? `depth ${e.depth}` : null].filter(Boolean).join(', ')
    return `descent from Q${e.parent_seq}${stance ? ` (${stance})` : ''}${root ? ` · ${root}` : ' · map'}`
  }
  return root ? `root ${root}` : 'map root'
}

// A chapter's display label (position + title), or an honest fallback when
// the filing names a chapter the page's rollup did not carry.
function chapterLabel(chapters: ChapterRollup[], id: string): string {
  const ch = chapters.find((c) => c.id === id)
  return ch ? `${ch.position}. ${ch.title}` : 'a chapter no longer on the map'
}

// The filing's PROVENANCE (U14): a MODEL filing carries its reason and a
// "proposed" badge so review is a glance; an operator filing carries none
// (the override IS the reason). The control that made the filing is retired —
// this is the display half only.
function FilingProvenance({ setBy, reason }: {
  setBy?: FrontierEntry['chapter_set_by'] | null
  reason?: string | null
}) {
  if (setBy !== 'model' && !reason) return null
  return (
    <span className="inline-flex flex-wrap items-baseline gap-2" data-testid="filing-provenance"
          data-set-by={setBy ?? undefined}>
      {setBy === 'model' && (
        <Badge variant="secondary" data-testid="proposed-badge">proposed</Badge>
      )}
      {reason && (
        <span className="text-xs text-muted-foreground" data-testid="file-reason">{reason}</span>
      )}
    </span>
  )
}

function ChapterStateBadge({ state }: { state: ChapterRollup['state'] }) {
  if (state === 'active') return null
  return <Badge variant="secondary" data-testid="chapter-state">{state.replace('_', ' ')}</Badge>
}

function keepWhere(filters: FrontierProps['filters'], extra: Record<string, string>) {
  return filters.where ? { ...extra, where: filters.where } : extra
}

function FilterLink({ questId, label, params, active }: {
  questId: string
  label: string
  params: Record<string, string>
  active?: boolean
}) {
  const qs = new URLSearchParams(params).toString()
  return (
    <a href={`/quests/${questId}/frontier${qs ? `?${qs}` : ''}`}
       className={active ? 'font-semibold underline' : 'underline'}>
      {label}
    </a>
  )
}
