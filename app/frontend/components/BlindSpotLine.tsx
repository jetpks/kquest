import type { BlindSpot } from '@/types'

// THE ONE BLIND-SPOT PRESENTATION (I59 `rivals` §S2.2–§S2.3; BRIEF §6 L23 as
// amended — counted, never owed). Mounted twice — the briefing's signal card
// and the Frontier's outline panel — it renders the payload's own cells and
// computes nothing: the headline is the server's two numbers, the `title` is
// the server's label sentence, and (with `sections`) the per-section rows
// ride in the payload's OWN order, the map's row after them exactly as the
// payload carries it. No payload → no line and nothing invented.
export default function BlindSpotLine({ blindSpot, sections }: {
  blindSpot?: BlindSpot
  // the panel arm: the per-section rows (the payload's order) and the map's
  // row; the signal card mounts without them — the headline only
  sections?: boolean
}) {
  if (!blindSpot) return null
  const { quest } = blindSpot
  return (
    <span className="inline-flex flex-wrap items-baseline gap-x-2 text-xs text-muted-foreground"
          data-testid="blind-spot"
          data-without-rival={quest.without_rival} data-questions={quest.questions}
          title={blindSpot.label}>
      <span data-testid="blind-spot-headline" className="font-medium">
        {quest.without_rival} of {quest.questions} questions have no rival
      </span>
      {sections && (
        <ul className="mt-1 w-full space-y-0.5 border-l border-border pl-3" data-testid="blind-spot-sections">
          {blindSpot.sections.map((s) => (
            <li key={s.address} data-testid="blind-spot-section"
                data-address={s.address} data-kind={s.kind}
                data-without-rival={s.without_rival} data-questions={s.questions}>
              §{s.address} — {s.without_rival} of {s.questions} questions have no rival
            </li>
          ))}
          <li data-testid="blind-spot-section" data-address="map"
              data-without-rival={blindSpot.map.without_rival} data-questions={blindSpot.map.questions}>
            §map — {blindSpot.map.without_rival} of {blindSpot.map.questions} questions have no rival
          </li>
        </ul>
      )}
    </span>
  )
}
