import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { BriefingProps, BriefingTerminus, Outline, SharedProps } from '@/types'

// THE ADOPT DOOR AT THE SURFACE (I53 `creation-door`, Spec §S2/§S3.4; AC3).
// The measured stop: `const live = !!p.session` rendered the
// "Open the briefing session" form under `{!live && …}`, so ANY open session —
// including the inert `operator_write` one the creation door used to open —
// hid the only control that adopts it, and the operator typed `go` into a
// session no worker serves. The property this file pins is the page's half of
// the rule: the form renders EXACTLY when the briefing door would open or
// ADOPT (no session, or an `operator_write` one) and never for a live
// CONVERSATION (a `briefing` session needs no adopt; a `repair` session could
// only be refused by the door — a control that can only 422 must not render).
//
// Its own file, not two more `it`s in `Briefing.test.tsx`: a gate added to a
// landed file is green at base and measures nothing (I51's finding). The
// landed page test keeps owning the rest of the page and is not edited.
// A second page test file follows the `Show.theta.test.tsx` house pattern —
// local props + a stubbed `usePage`/`AppLayout`, fixtures transcribed.
const props: SharedProps = { current_user: null, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
  router: { reload: () => {}, post: () => {} },
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import Briefing from './Briefing'

// The lean fixture (measured to render — Grounds §G7): an EMPTY outline (this
// file is about the session card, so no chapter is needed) with the four frozen
// label strings present, a terminus that refuses (nothing accepted), and an
// empty transcript.
const skeleton: Outline = {
  quest_id: 'q1', cap: 200, sections: [], more: 0, map: { open: 0 },
  totals: { sections: 0, settled: 0, partial: 0, fresh: 0, owed: 0, with_content: 0, out_of_scope: 0 },
  label: {
    sections: 'each surviving question is a section — the question tree with every unary chain contracted to its deepest question (BRIEF §6 L22)',
    coverage: "a section's content is the closure state of its own questions on the graph (frontier_entries.state): settled = every question closed, partial = some, fresh = none — a question-graph PROXY for per-section acceptance, which is V4's (BRIEF §6 L24), not a draft count",
    warrant: 'claim-level warrant rides at the CHAPTER: a claim attaches to a chapter (claims.built_for_chapter_id, chapter_claims), never to a question — a per-section claim count would be a fabrication until V4 gives sections their own state',
    map: 'questions whose branch stands beside no chapter are the map (BRIEF §3) — not owed, and not sections',
  },
  staged: [],
}

const terminus: BriefingTerminus = {
  finalized: false, finalized_at: null, finalized_session_id: null,
  open_session: null, build_begun: false, awaiting: true,
  staged: 0, accepted: 0,
  budget: { web_calls: 16, tokens: 1_000_000, spend_usd: 1.0 },
  can_finalize: false, finalize_refusal: 'no chapter is accepted',
  label: {
    terminus: 'the skeleton is ACCEPTED when you Finalize — that ends this briefing and releases the pen to the agent for the build; closing the session without Finalize leaves the quest in briefing and the build does not start (BRIEF §6 L3, note §2.6)',
    signal: "a STAGED row is not scope: nothing owes it and no total counts it — accept it (dispose disposition=accept) and it becomes scope. What bounds the build is the quest's budget (web calls, tokens, spend), never the number of staged or accepted chapters: nothing here refuses on a count (note §2.2, BRIEF §6 L15)",
  },
}

const base: BriefingProps = {
  quest: { id: 'q1', topic: 'the creation door', state: 'active' },
  session: null,
  agenda: { rows: [], requested: 0, cap: 30, existed: 0 },
  agenda_staged: false,
  skeleton,
  terminus,
  topic: 'momentum decay',
  transcript: { lines: [], omitted: 0 },
  queued: [],
  unsent: [],
  binding_phase_id: 'p1',
  binding_phase: 'decompose(1/1)',
  stream_url: '/quests/q1/stream',
  console_url: '/quests/q1/console',
  view_url: '/quests/q1',
}

const inertSession: BriefingProps['session'] = {
  id: 'sess-inert-1234', model: 'operator', started_at: '', phase_id: 'p1',
  purpose: 'operator_write',
}

function renderPage(page: Partial<BriefingProps> = {}) {
  props.current_user = { id: 1, username: 'rooty', avatar_url: null }
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, base, page)
  return render(<Briefing />)
}

// The route under test, and the page's own form census (the landed file's
// idiom) — the adopt door is a full-page POST, so its FORM is the surface.
const ADOPT = '/quests/q1/briefing/session'
function formActions(container: HTMLElement) {
  return Array.from(container.querySelectorAll('form')).map((f) => f.getAttribute('action'))
}

describe('Quests/Briefing — the adopt door', () => {
  it('an inert operator_write session OFFERS the adopt form and says what it is', () => {
    const { container } = renderPage({ session: inertSession })
    // the control that was hidden while the write gate was held
    expect(formActions(container)).toContain(ADOPT)
    // …and the truth about the state: this session is inert, the adopt is the fix
    const inert = container.querySelector('[data-testid="session-inert"]')!
    expect(inert.textContent).toContain('operator_write')
    expect(inert.textContent).toContain('ADOPTS')
    // a session IS open — never the "absent" line, and the inert line is not
    // the repair warning (it used to call an inert row a repair)
    expect(container.querySelector('[data-testid="session-absent"]')).toBeNull()
    expect(container.querySelector('[data-testid="session-purpose"]')).toBeNull()
    expect(container.querySelector('[data-testid="session-live"]')).not.toBeNull()
  })

  it('an open briefing session renders NO adopt form (it needs none)', () => {
    const { container } = renderPage({
      session: { ...inertSession!, purpose: 'briefing' },
    })
    expect(formActions(container)).not.toContain(ADOPT)
    expect(container.querySelector('[data-testid="session-purpose"]')).toBeNull()
    expect(container.querySelector('[data-testid="session-inert"]')).toBeNull()
  })

  it('an open repair session renders NO adopt form (the door could only refuse it)', () => {
    const { container } = renderPage({
      session: { ...inertSession!, purpose: 'repair' },
    })
    expect(formActions(container)).not.toContain(ADOPT)
    // the repair warning is the repair case's own, and it still speaks
    expect(container.querySelector('[data-testid="session-purpose"]')!.textContent)
      .toContain('this is a repair session')
    expect(container.querySelector('[data-testid="session-inert"]')).toBeNull()
  })

  it('no session renders the adopt form and the absent line (the landed behaviour, restated)', () => {
    const { container } = renderPage({ session: null })
    expect(formActions(container)).toContain(ADOPT)
    expect(container.querySelector('[data-testid="session-absent"]')).not.toBeNull()
    expect(container.querySelector('[data-testid="session-inert"]')).toBeNull()
  })
})
