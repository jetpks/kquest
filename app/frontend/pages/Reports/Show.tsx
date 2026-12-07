import { Head, usePage } from '@inertiajs/react'
import { Badge } from '@/components/ui/badge'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import AppLayout from '@/layouts/AppLayout'
import TraceBackPane from '@/components/TraceBackPane'
import Outline from '@/components/Outline'
import { csrfToken } from '@/lib/csrf'
import ShowingOf from '@/components/ShowingOf'
import { CappedListing, GradeCounts, GradeWord, Outline as OutlineDocument, ReportView, SharedProps } from '@/types'

// The REPORT VIEW (I08 §4 row 5 / I16 Part 7): the version chain (capped),
// the standing body's citation map, the binding-pass manifest (read-only),
// the STALENESS BANNER (pinned ≠ live fingerprint — DETECTED, not prevented),
// and the arc's stop markers in synthesis provenance. ONE read action: the
// body download through the uploader seam. The I17 addition (additive — the
// landed read render is byte-preserved): the draft/bind forms, the per-version
// standing flip, and the EXPLICIT import mark (never silent) — session-bearing
// through the LANDED tools and OperatorWrite (I17 Part 5); the URLs are
// constructed from the quest id (no placeholder stubs).
//
// The VIEW (quest restructure stage 2, I22 `report-view`; the parent plan's
// §9 — the report is a view computed from the graph at any instant) rides
// BESIDE the prose report as a second tab on the vendored Tabs: the
// quest-wide grade distribution, the per-chapter grade counts, and the
// surprise sample with its trace-back panes (K36's confirmability check).
// The server declares the default tab — the prose report when a version
// exists, the view when none does — and every word of the vocabulary; the
// page detects nothing and words nothing. The prose report's sections are
// unchanged inside the first tab (ProseBody — the same render with or
// without the view).
//
// THE OUTLINE (I49 `contracted-outline`; BRIEF §3's skeleton bullet, §6 L22)
// rides as the THIRD tab: the quest's contracted outline — the question tree
// with every unary chain contracted to its deepest question, a chapter always
// a section, θ visible per section — rendered by the ONE
// `components/Outline.tsx` from the server's `outline` prop, verbatim. That
// same component is the Frontier page's outline panel, so the document the
// operator reads here and the surface they steer from there are one artefact
// and cannot drift. The tab lives INSIDE the Tabs block, so it is present
// exactly when the server declares tabs (`#props` always sends `view`), and
// the prose body, the view tab and the no-`view` fallback are untouched.
export type VersionRow = {
  id: string
  version_seq: number
  standing: boolean
  bound_at: string | null
  binding_pass: string | null
  model: string
  quest_fingerprint: string
  body_url: string
}

export type CitationRow = {
  id: string
  ordinal: number
  source_id: string | null
  imported_source_id: string | null
}

export type ReportProps = {
  versions: CappedListing<VersionRow>
  standing?: VersionRow | null
  citations: CitationRow[]
  binding_index: { id: string; urn: string; title: string; canonical_url: string }[]
  import_manifest: { ordinal: number; source_urn: string; from_quest: string }[]
  staleness: { stale: boolean; pinned_fingerprint: string | null; live_fingerprint: string | null }
  stop_markers: { rule_id: string; phase_no: number; phase_kind: string; reason: string; route: string }[]
  view?: ReportView
  // the contracted outline from the ONE reader (I49) — optional so a payload
  // without it renders the component's absent state rather than crashing the
  // render on `undefined`; the tab itself only exists when `view` does
  outline?: OutlineDocument
}

export default function Show() {
  usePage<SharedProps>().props
  const p = usePage<ReportProps>().props
  const questId = location.pathname.split('/')[2] || ''
  const view = p.view
  const labels: Record<string, string> = {}
  for (const w of view?.vocabulary ?? []) labels[w.grade] = w.label

  return (
    <AppLayout>
      <Head title="Report" />
      <div className="mx-auto max-w-4xl space-y-4 p-6">
        <h1 className="text-xl font-semibold">Report</h1>

        {view ? (
          <Tabs defaultValue={view.default_tab} data-testid="report-tabs">
            <TabsList>
              <TabsTrigger value="report" data-testid="tab-report">Prose report</TabsTrigger>
              <TabsTrigger value="view" data-testid="tab-view">Graph view</TabsTrigger>
              <TabsTrigger value="outline" data-testid="tab-outline">Outline</TabsTrigger>
            </TabsList>
            <TabsContent value="report" data-testid="tab-report-content">
              <ProseBody p={p} questId={questId} />
            </TabsContent>
            <TabsContent value="view" data-testid="tab-view-content">
              <section data-testid="report-view" className="space-y-4">
                <p className="text-sm text-muted-foreground" data-testid="view-voice">{view.voice}</p>
                <div data-testid="view-totals">
                  <h2 className="text-lg font-semibold">The grades — {view.claims} claim{view.claims === 1 ? '' : 's'}</h2>
                  {view.vocabulary.map((w) => (
                    <p key={w.grade} className="text-sm" data-testid="view-total" data-grade={w.grade}>
                      <Badge variant="secondary">{w.label}</Badge>{' '}
                      <span className="font-medium">{view.totals[w.grade] ?? 0}</span>
                      <span className="text-muted-foreground"> — {w.reading}</span>
                    </p>
                  ))}
                </div>
                <div data-testid="view-sample" className="space-y-3">
                  <h2 className="text-lg font-semibold">The surprise sample</h2>
                  <p className="text-sm text-muted-foreground">
                    sampled per chapter from the findings that read as warranted — contested first, then the fewest
                    channels at the highest grade, then the farthest from the chapter&apos;s intent — each traced to
                    its bytes. The same graph yields the same sample.
                  </p>
                  {view.chapters.length === 0 && (
                    <p className="text-sm text-muted-foreground" data-testid="view-chapters-empty">
                      No chapters yet — nothing is linked to sample from.
                    </p>
                  )}
                  {view.chapters.map((ch) => (
                    <div key={ch.id} className="space-y-2" data-testid="view-chapter" data-chapter-id={ch.id} data-state={ch.state}>
                      <h3 className="text-base font-medium">
                        <span className="font-mono text-muted-foreground">{ch.position}.</span> {ch.title}
                      </h3>
                      <p className="text-xs text-muted-foreground" data-testid="view-chapter-grades">
                        grades: {gradeLine(ch.grades, view.vocabulary)}
                      </p>
                      {ch.sampled === 0 ? (
                        <p className="text-sm text-muted-foreground" data-testid="view-sample-empty">
                          no warranted claims linked under this chapter yet — {ch.warranted} in the pool
                        </p>
                      ) : (
                        <>
                          <p className="text-xs text-muted-foreground" data-testid="view-showing">
                            sampled {ch.sampled} of {ch.warranted} warranted claim{ch.warranted === 1 ? '' : 's'}
                          </p>
                          {ch.rows.map((r) => (
                            <TraceBackPane key={r.claim_id} questId={questId} claim={r} labels={labels} />
                          ))}
                        </>
                      )}
                    </div>
                  ))}
                </div>
              </section>
            </TabsContent>
            <TabsContent value="outline" data-testid="tab-outline-content">
              <Outline outline={p.outline} testId="outline-report" />
            </TabsContent>
          </Tabs>
        ) : (
          <ProseBody p={p} questId={questId} />
        )}
      </div>
    </AppLayout>
  )
}

// A chapter's grade counts in the vocabulary's order, zero counts left out —
// honest zeros when nothing is linked.
export function gradeLine(counts: GradeCounts, vocabulary: GradeWord[]): string {
  const parts = vocabulary.filter((w) => (counts[w.grade] ?? 0) > 0).map((w) => `${counts[w.grade]} ${w.label}`)
  return parts.length > 0 ? parts.join(' · ') : 'no claims linked yet'
}

// The prose report's sections — the landed render, unchanged (the staleness
// banner, the version chain with the I17 write forms, the citations, the
// binding manifest, the stop markers).
function ProseBody({ p, questId }: { p: ReportProps; questId: string }) {
  return (
    <>
        {p.staleness.stale && (
          <Card data-testid="staleness-banner" className="border-destructive">
            <CardHeader>
              <CardTitle className="text-sm text-destructive">
                Stale: the report is pinned to an older graph fingerprint (DETECTED, not prevented)
              </CardTitle>
            </CardHeader>
            <CardContent className="font-mono text-xs text-muted-foreground">
              pinned {p.staleness.pinned_fingerprint} · live {p.staleness.live_fingerprint}
            </CardContent>
          </Card>
        )}

        <section data-testid="version-chain">
          <h2 className="text-lg font-semibold">Version chain</h2>
          {p.versions.rows.map((v) => (
            <p key={v.id} className="text-sm">
              v{v.version_seq} · {v.standing ? 'standing' : 'archived version'} · {v.model}
              {v.bound_at ? ` · bound (${v.binding_pass})` : ' · unbound'} ·{' '}
              <a href={v.body_url} className="underline">download body</a>
              {!v.standing && v.bound_at && (
                <form method="post"
                      action={`/quests/${questId}/report/versions/${v.version_seq}/flip`}
                      className="ml-2 inline">
                  <input type="hidden" name="_csrf_token" value={csrfToken()} />
                  <button type="submit" className="rounded border px-1 py-0.5 text-xs">
                    flip standing here
                  </button>
                </form>
              )}
            </p>
          ))}
          <ShowingOf listing={p.versions} />
          <form data-testid="draft-form" method="post" action={`/quests/${questId}/report/draft`}
                className="mt-2 space-y-2 rounded border p-3 text-sm">
            <div className="font-medium">Draft a section (the session's draft version)</div>
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <input name="section" placeholder="the section key" className="rounded border px-2 py-1 text-sm" />
            <input name="version" placeholder="target version_seq (optional — the draft accumulates)"
                   className="w-80 rounded border px-2 py-1 text-sm" />
            <textarea name="body" rows={4} placeholder="the body — inline citation ordinals [^n] only"
                      className="w-full rounded border px-2 py-1 text-sm" />
            <button type="submit" className="rounded border px-2 py-1 text-sm">Draft</button>
          </form>
          <form data-testid="bind-form" method="post" action={`/quests/${questId}/report/bind`}
                className="mt-2 text-sm">
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <button type="submit" className="rounded border px-2 py-1 text-sm">
              Bind (the deterministic pass: citations → ordinals → standing flip)
            </button>
          </form>
        </section>

        <section data-testid="citations">
          <h2 className="text-lg font-semibold">Citations</h2>
          {p.citations.length === 0 && <p className="text-sm text-muted-foreground">none</p>}
          {p.citations.map((c) => (
            <p key={c.id} className="text-sm">
              [^{c.ordinal}] → {c.source_id ?? `imported ${c.imported_source_id}`}
            </p>
          ))}
        </section>

        <section data-testid="binding-manifest" className="text-sm text-muted-foreground">
          binding index: {p.binding_index.length} corpus source(s) · imports:{' '}
          {p.import_manifest.map((m) => `[^${m.ordinal}] ${m.source_urn}`).join(' · ') || 'none'}
          <form data-testid="import-mark-form" method="post"
                action={`/quests/${questId}/report/versions/1/citations/1/import`}
                className="mt-2 space-y-2 rounded border p-3 text-sm text-foreground">
            <div className="font-medium">
              Mark an import explicitly (never silent — the same-user origin posture)
            </div>
            <input type="hidden" name="_csrf_token" value={csrfToken()} />
            <input name="version_seq" placeholder="version_seq" className="rounded border px-2 py-1 text-sm" />
            <input name="ordinal" placeholder="ordinal" className="rounded border px-2 py-1 text-sm" />
            <input name="source_urn" placeholder="the import source urn" className="w-80 rounded border px-2 py-1 text-sm" />
            <input name="origin_quest_id" placeholder="the origin quest id" className="w-80 rounded border px-2 py-1 text-sm" />
            <button type="submit" className="rounded border px-2 py-1 text-sm">Mark import</button>
          </form>
        </section>

        <section data-testid="stop-markers">
          <h2 className="text-lg font-semibold">Arc stop markers</h2>
          {p.stop_markers.length === 0 && (
            <p className="text-sm text-muted-foreground">no stop markers — a run-to-completion arc</p>
          )}
          {p.stop_markers.map((m, i) => (
            <p key={i} className="text-sm">
              {m.rule_id} at phase {m.phase_no} ({m.phase_kind}) — {m.reason} — route: {m.route}
            </p>
          ))}
        </section>
    </>
  )
}
