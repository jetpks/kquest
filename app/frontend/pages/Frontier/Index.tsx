import { useState } from 'react'
import { Head, usePage } from '@inertiajs/react'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { csrfToken } from '@/lib/csrf'
import AppLayout from '@/layouts/AppLayout'
import ShowingOf from '@/components/ShowingOf'
import { CappedListing, GradeCounts, OverhangRow, SharedProps } from '@/types'

// THE MAP (stage 1 step (3) of the quest restructure; space note
// notes/plan-20261202T021930Z-quest-restructure.md §12). The frontier is the
// MAP — stored, honest about the field's open questions, nothing on it owed.
// The queue is DERIVED from the skeleton. This page shows both halves:
//
//   the split   — N open needs: A on-path (filed beside a chapter) · B filed.
//   the skeleton— the chapters in order, each with its claim rollup over
//                 chapter_claims × v_path_status and its on-path needs.
//   the map     — the needs themselves (the landed inspector listing, now
//                 carrying each entry's adjacency), with the ONE safe
//                 intervention: file an entry beside a chapter, or unfile it.
//
// The GRADES (stage 2, I22 `report-view`): each chapter's rollup gains a
// second line — the grade counts over its linked claims (the same scope as
// the rollup above; Kquest::Queries::ClaimGrade is the one reader), in the
// server's vocabulary. Additive: the rollup line above is unchanged.
//
// The landed inspector surfaces (mass fuse, hand-add, filters, aging, closure,
// CSV, OVERHANG BADGE) ride unchanged — additive. The I17 hand-add is
// session-bearing through the frontier_add tool; the file/unfile door is a
// direct operator edit of adjacency (reversible, owed nothing).
export type FrontierEntry = {
  entry_id: string
  claim_seq: number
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
  on_path_needs: Pick<FrontierEntry, 'entry_id' | 'claim_seq' | 'need' | 'uncertainty' | 'relevance' | 'mass' | 'chapter_set_by' | 'chapter_reason'>[]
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
        </header>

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
              No chapters yet. The briefing&apos;s topic questions seed the skeleton
              (<code className="font-mono">script/seed_chapters_from_topic_questions.rb</code>).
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
                            <li key={n.entry_id} className="flex items-baseline gap-2">
                              <span className="font-mono text-muted-foreground">K{n.claim_seq}</span>
                              <span className="flex-1">{n.need}</span>
                              <FileBeside questId={questId} entryId={n.entry_id} chapters={chapters} current={ch.id}
                                        setBy={n.chapter_set_by} reason={n.chapter_reason} />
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
                      <span className="font-mono text-muted-foreground">K{e.claim_seq}</span>
                      <span className="flex-1">{e.need}</span>
                      <span className="text-muted-foreground">u{e.uncertainty} r{e.relevance} · mass {e.mass}</span>
                      {e.closed_at && <span className="text-muted-foreground">closed ({e.closure_type})</span>}
                    </div>
                    {!e.closed_at && (
                      <FileBeside questId={questId} entryId={e.entry_id} chapters={chapters} current={e.chapter_id ?? null}
                                        setBy={e.chapter_set_by} reason={e.chapter_reason} />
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

// The chapters an entry may be filed beside — retired ones are not offered.
export function fileableChapters(chapters: ChapterRollup[]) {
  return chapters.filter((c) => c.state !== 'retired')
}

// The map's ONE intervention: file an entry beside a chapter (the Select
// names the chapter; the form POSTs chapter_id) or unfile it (a second door
// posting an empty chapter_id). `current` is the chapter it sits beside now,
// or null when filed. Two doors, not one button with two meanings — an
// unfile is its own act with its own confirmation in the flash.
// `setBy` is the filing's provenance: a MODEL proposal carries its reason and
// a "proposed" marker so review is a glance; an operator filing carries none
// (the override IS the reason).
function FileBeside({ questId, entryId, chapters, current, setBy, reason }: {
  questId: string
  entryId: string
  chapters: ChapterRollup[]
  current: string | null
  setBy?: FrontierEntry['chapter_set_by'] | null
  reason?: string | null
}) {
  const [value, setValue] = useState(current ?? '')
  const action = `/quests/${questId}/frontier/${entryId}/chapter`
  return (
    <div className="flex flex-wrap items-center gap-2" data-testid="file-beside" data-current={current ?? undefined}
         data-set-by={setBy ?? undefined}>
      <form method="post" action={action} className="inline-flex items-center gap-1">
        <input type="hidden" name="_csrf_token" value={csrfToken()} />
        <input type="hidden" name="chapter_id" value={value} data-testid="file-beside-value" />
        <Select value={value} onValueChange={setValue}>
          <SelectTrigger size="sm" className="max-w-[28rem]" aria-label="file beside chapter">
            <SelectValue placeholder="file beside…" />
          </SelectTrigger>
          <SelectContent>
            {fileableChapters(chapters).map((c) => (
              <SelectItem key={c.id} value={c.id}>{c.position}. {c.title}</SelectItem>
            ))}
          </SelectContent>
        </Select>
        <Button type="submit" size="xs" variant="outline" disabled={!value}>
          {current ? 'move' : 'file'}
        </Button>
      </form>
      {current && (
        <form method="post" action={action} className="inline" data-testid="unfile">
          <input type="hidden" name="_csrf_token" value={csrfToken()} />
          <input type="hidden" name="chapter_id" value="" />
          <Button type="submit" size="xs" variant="ghost">unfile</Button>
        </form>
      )}
      {current && setBy === 'model' && (
        <Badge variant="secondary" data-testid="proposed-badge">proposed</Badge>
      )}
      {current && reason && (
        <p className="w-full text-xs text-muted-foreground" data-testid="file-reason">{reason}</p>
      )}
    </div>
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
