import { useState } from 'react'
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import type { EvidenceSpan, SampledClaim, WarrantSpan } from '@/types'

// THE TRACE-BACK PANE (quest restructure stage 2, I22 `report-view`; the
// parent plan's §9 audit pane): K36's confirmability check as a UI — a
// sampled finding, its warrant spans with their byte coordinates, and the
// source snapshot's BYTES behind each span, read through the EXISTING serve
// route (GET /quests/:quest_id/graph/evidence/:evidence_id/span — the
// byte-pinned slice; nothing is re-derived here). Nothing is fetched until
// the operator traces a span (a read on demand — never a poll).
//
// The FOUR STATES (the AGENTS.md law — each rendered, never implied):
//   empty   — the claim has no span: nothing to trace to bytes yet;
//   loading — the slice is being read;
//   error   — the serve door refused (the 422 pin-broken message or the 404,
//             verbatim) with the next step and a retry — never a silent
//             blank, never a class name;
//   success — the cited bytes, with their coordinates and the pin.
// A pane with spans and nothing traced yet sits `idle` (the spans listed).
export type TraceState = 'empty' | 'idle' | 'loading' | 'success' | 'error'

type Trace =
  | { status: 'loading'; span: WarrantSpan }
  | { status: 'success'; span: WarrantSpan; data: EvidenceSpan }
  | { status: 'error'; span: WarrantSpan; message: string }

export default function TraceBackPane({ questId, claim, labels }: {
  questId: string
  claim: SampledClaim
  labels: Record<string, string>
}) {
  const [trace, setTrace] = useState<Trace | null>(null)
  const state: TraceState = claim.spans.length === 0 ? 'empty' : (trace?.status ?? 'idle')

  const spanUrl = (evidenceId: string) => `/quests/${questId}/graph/evidence/${evidenceId}/span`

  const traceSpan = (span: WarrantSpan) => {
    setTrace({ status: 'loading', span })
    fetch(spanUrl(span.evidence_id))
      .then(async (r) => {
        const body = (await r.json().catch(() => null)) as unknown
        if (!r.ok) throw new Error(readRefusal(r.status, body))
        setTrace({ status: 'success', span, data: body as EvidenceSpan })
      })
      .catch((e: unknown) => {
        setTrace({ status: 'error', span, message: e instanceof Error ? e.message : 'the span could not be read' })
      })
  }

  const traced = (span: WarrantSpan) => (trace?.span.evidence_id === span.evidence_id ? trace : null)

  return (
    <Card data-testid="trace-back" data-state={state} data-claim-seq={claim.quest_seq}>
      <CardContent className="space-y-2 pt-4 text-sm">
        <div className="flex flex-wrap items-baseline gap-2">
          <span className="font-mono text-muted-foreground">K{claim.quest_seq}</span>
          <Badge variant="secondary" data-testid="trace-grade">{labels[claim.grade] ?? claim.grade}</Badge>
          <span className="text-xs text-muted-foreground" data-testid="trace-why">{claim.why}</span>
        </div>
        <p className="whitespace-pre-wrap">{claim.text}</p>
        <p className="text-xs text-muted-foreground" data-testid="trace-warrant">
          {claim.channels} channel{claim.channels === 1 ? '' : 's'} · {claim.sources} source{claim.sources === 1 ? '' : 's'}
          {claim.derived_arm && ` · leaves ${claim.leaf_channels} · own anchors ${claim.own_channels}`}
        </p>
        {claim.rival_set.length > 0 && (
          <div className="text-xs" data-testid="trace-rivals">
            the rival set:
            <ul className="ml-3 list-disc">
              {claim.rival_set.map((r) => (
                <li key={r.evidence_id} data-testid="trace-rival">
                  <span className="text-muted-foreground">{r.relation}</span> — {r.reading}
                </li>
              ))}
            </ul>
          </div>
        )}
        {state === 'empty' && (
          <p className="text-muted-foreground" data-testid="trace-empty">no anchor yet — nothing to trace to bytes</p>
        )}
        {claim.spans.length > 0 && (
          <ol className="space-y-1 border-l border-border pl-3" data-testid="trace-spans">
            {claim.spans.map((sp) => {
              const t = traced(sp)
              return (
                <li key={sp.evidence_id} className="space-y-1" data-testid="trace-span" data-state={t?.status ?? 'idle'}>
                  <div className="flex flex-wrap items-baseline gap-2">
                    <span className="font-mono text-muted-foreground">{sp.via}</span>
                    <span className="flex-1">{sp.reading}</span>
                    <span className="font-mono text-xs text-muted-foreground">
                      bytes {sp.byte_start}–{sp.byte_end} of {sp.snapshot_byte_count} · {sp.source_urn}
                    </span>
                    <Button size="xs" variant="outline" data-testid="trace-button" className="cursor-pointer"
                            disabled={t?.status === 'loading'} onClick={() => traceSpan(sp)}>
                      trace to bytes
                    </Button>
                  </div>
                  {t?.status === 'loading' && (
                    <p className="text-xs text-muted-foreground" data-testid="trace-loading">reading the snapshot…</p>
                  )}
                  {t?.status === 'success' && (
                    <>
                      <blockquote data-testid="trace-bytes"
                                  className="whitespace-pre-wrap rounded bg-muted p-2 font-mono text-xs">
                        {t.data.cited_text}
                      </blockquote>
                      <p className="font-mono text-xs text-muted-foreground" data-testid="trace-verified">
                        byte-pinned · bytes {t.data.byte_start}–{t.data.byte_end} of {t.data.snapshot_byte_count}
                        {t.data.verified ? ' · verified' : ''}
                      </p>
                    </>
                  )}
                </li>
              )
            })}
          </ol>
        )}
        {claim.spans_more > 0 && (
          <p className="text-xs text-muted-foreground" data-testid="trace-spans-more">
            showing {claim.spans.length} of {claim.spans_total} spans
          </p>
        )}
        {trace?.status === 'error' && (
          <Alert variant="destructive" data-testid="trace-error">
            <AlertTitle>the serve door refused the slice</AlertTitle>
            <AlertDescription>
              <span data-testid="trace-error-message">{trace.message}</span>
              {' '}— the bytes are pinned to the evidence&apos;s byte count; re-fetch the source or inspect the store, then{' '}
              <Button size="xs" variant="outline" data-testid="trace-retry" className="cursor-pointer"
                      onClick={() => traceSpan(trace.span)}>try again</Button>
            </AlertDescription>
          </Alert>
        )}
      </CardContent>
    </Card>
  )
}

// The door's refusal in its own words: the 422's `errors` array, the 404's
// `error`, else the status — never a class name.
export function readRefusal(status: number, body: unknown): string {
  const b = body as { errors?: unknown; error?: unknown } | null
  if (Array.isArray(b?.errors) && b.errors.length > 0) return b.errors.map(String).join('; ')
  if (typeof b?.error === 'string') return b.error
  return `the span route answered ${status}`
}
