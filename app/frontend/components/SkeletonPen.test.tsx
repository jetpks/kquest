import { fireEvent, render } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import type { BriefingTerminus, Outline, OutlineSection } from '@/types'

import SkeletonPen from './SkeletonPen'

// THE SKELETON AND THE PEN (I51 `briefing-pen`; AC8's `surface-skeleton` gate,
// Spec §S5.3, BRIEF §6 L3/L15/L17/L20/L22). One component, props only — so this
// file needs no Inertia and no layout mock: it renders what the server sends.
//
// The fixture is deliberately NOT self-consistent in the ways a deriving page
// would assume, the landed outline fixtures' method:
//   - a question section at `address: "7.3"` whose branch chapter is at
//     position 2 (the address is not the chapter's),
//   - a question row claiming `inherited: false, set_on: "chapter"` and a
//     chapter row claiming `inherited: true` (the machine never produces
//     either) — so a page that recomputed θ fails here,
//   - `totals.sections: 9` over three rendered rows with `more: 3` (the cap's
//     own numbers, not `sections.length`),
//   - rows in no sortable order.
// Everything asserted below is therefore the PROP's cell, rendered verbatim.
const branch = { position: 2, title: 'The two proof structures', state: 'active' as const }

const sections: OutlineSection[] = [
  {
    address: '2', level: 1, parent_address: null, kind: 'chapter', title: 'The two proof structures',
    chapter: branch, chain: [], section: 'partial', open: 0, closed: 0,
    theta: { value: 'depth', set_by: 'operator', reason: 'the operator chose depth here', set_on: 'chapter', inherited: false },
    warrant: { claims: 3, terminal: 2, path_closed: 1, open: 0 },
  },
  {
    address: '7.3', level: 2, parent_address: '7', kind: 'question',
    title: 'Which transmission channels count', chapter: branch,
    chain: [{ question_seq: 4, state: 'open', depth: 1, expansion_kind: null }],
    section: 'fresh', open: 1, closed: 0,
    theta: { value: 'depth', set_by: 'model', reason: 'the descent is narrow', set_on: 'chapter', inherited: false },
    warrant: null,
  },
  {
    address: '2.2', level: 2, parent_address: '2', kind: 'question', title: 'The second branch',
    chapter: branch,
    chain: [{ question_seq: 11, state: 'open', depth: 2, expansion_kind: null }],
    section: 'partial', open: 0, closed: 1,
    theta: { value: 'balanced', set_by: 'operator', reason: null, set_on: 'quest', inherited: true },
    warrant: null,
  },
]

const labels = {
  sections: 'each surviving question is a section — the question tree with every unary chain contracted to its deepest question (BRIEF §6 L22)',
  coverage: "a section's content is the closure state of its own questions on the graph (frontier_entries.state): settled = every question closed, partial = some, fresh = none — a question-graph PROXY for per-section acceptance, which is V4's (BRIEF §6 L24), not a draft count",
  warrant: 'claim-level warrant rides at the CHAPTER: a claim attaches to a chapter (claims.built_for_chapter_id, chapter_claims), never to a question — a per-section claim count would be a fabrication until V4 gives sections their own state',
  map: 'questions whose branch stands beside no chapter are the map (BRIEF §3) — not owed, and not sections',
}

const skeleton: Outline = {
  quest_id: 'q1', cap: 200, sections, more: 3, map: { open: 4 },
  totals: { sections: 9, settled: 1, partial: 2, fresh: 6, owed: 5, with_content: 3, out_of_scope: 2 },
  label: labels,
  staged: [
    {
      position: 3, title: 'the staged proposal', intent: 'what the staged row asks', state: 'proposed',
      expansion: { kind: 'refinement', set_by: 'operator', reason: 'strictly narrower' },
    },
    { position: 5, title: 'an unstated rows', intent: null, state: 'proposed', expansion: null },
  ],
}

const terminus: BriefingTerminus = {
  finalized: false, finalized_at: null, finalized_session_id: null,
  open_session: { id: 'sess-1', purpose: 'briefing', started_at: '2026-12-07T00:00:00Z' },
  build_begun: false, awaiting: true,
  staged: 2, accepted: 1,
  budget: { web_calls: 16, tokens: 1_000_000, spend_usd: 1.5 },
  can_finalize: true, finalize_refusal: null,
  label: {
    terminus: 'the skeleton is ACCEPTED when you Finalize — that ends this briefing and releases the pen to the agent for the build; closing the session without Finalize leaves the quest in briefing and the build does not start (BRIEF §6 L3, note §2.6)',
    signal: "a STAGED row is not scope: nothing owes it and no total counts it — accept it (dispose disposition=accept) and it becomes scope. What bounds the build is the quest's budget (web calls, tokens, spend), never the number of staged or accepted chapters: nothing here refuses on a count (note §2.2, BRIEF §6 L15)",
  },
}

function renderPen(over: { skeleton?: Partial<Outline>; terminus?: Partial<BriefingTerminus> } = {}) {
  return render(
    <SkeletonPen questId="q1" skeleton={{ ...skeleton, ...over.skeleton }}
                 terminus={{ ...terminus, ...over.terminus }} />
  )
}

describe('components/SkeletonPen', () => {
  // ── the skeleton: the same artefact, the same component ────────────────

  it('mounts the one artifact component and renders its cells verbatim', () => {
    const { container } = renderPen()
    const doc = container.querySelector('[data-testid="briefing-outline"]')!
    expect(doc).not.toBeNull()
    // the frozen label sentences are the server's words, rendered as sent
    expect(doc.textContent).toContain(labels.sections)
    expect(doc.textContent).toContain(labels.coverage)
    expect(doc.textContent).toContain(labels.map)
    // the document order is the payload's order, untouched
    const rows = Array.from(doc.querySelectorAll('[data-testid="briefing-outline-section"]'))
    expect(rows.map((r) => r.getAttribute('data-address'))).toEqual(['2', '7.3', '2.2'])
    expect(rows.map((r) => r.getAttribute('data-level'))).toEqual(['1', '2', '2'])
    expect(rows.map((r) => r.getAttribute('data-kind'))).toEqual(['chapter', 'question', 'question'])
    // the totals/more are the PROP's, never `sections.length` (9 ≠ 3, more: 3)
    const totals = doc.querySelector('[data-testid="briefing-outline-totals"]')!.textContent!
    expect(totals).toContain('9 sections')
    expect(totals).toContain('5 owed')
    expect(totals).toContain('3 with content')
    expect(totals).toContain('2 out of scope')
    expect(doc.querySelector('[data-testid="briefing-outline-more"]')!.textContent)
      .toContain('showing 3 of 9 sections')
  })

  it('renders the θ cells the payload carries — value, set_by, set_on and inherited, verbatim', () => {
    const { container } = renderPen()
    const doc = container.querySelector('[data-testid="briefing-outline"]')!
    const cells = Array.from(doc.querySelectorAll('[data-testid="briefing-outline-theta"]'))
    expect(cells).toHaveLength(3)
    // a CHAPTER row claiming an override of its own
    expect(cells[0].getAttribute('data-theta')).toBe('depth')
    expect(cells[0].getAttribute('data-theta-inherited')).toBe('false')
    expect(cells[0].getAttribute('data-theta-set-on')).toBe('chapter')
    expect(cells[0].textContent).toContain('θ depth · set here by operator')
    // a QUESTION row claiming `inherited: false, set_on: agent-never-produces` —
    // the component renders the claim, it does not correct it
    expect(cells[1].getAttribute('data-theta-inherited')).toBe('false')
    expect(cells[1].getAttribute('data-theta-set-on')).toBe('chapter')
    // an inherited one, naming the row it came from
    expect(cells[2].getAttribute('data-theta')).toBe('balanced')
    expect(cells[2].getAttribute('data-theta-inherited')).toBe('true')
    expect(cells[2].getAttribute('data-theta-set-on')).toBe('quest')
    expect(cells[2].textContent).toContain('inherited from the quest')
  })

  it('a staged row is NEVER among the rendered sections — it renders under its own heading', () => {
    const { container } = renderPen()
    const doc = container.querySelector('[data-testid="briefing-outline"]')!
    expect(doc.textContent).not.toContain('the staged proposal')
    expect(doc.textContent).not.toContain('an unstated rows')

    const block = container.querySelector('[data-testid="staged-block"]')!
    expect(block.textContent).toContain('Staged — not scope yet')
    const rows = Array.from(block.querySelectorAll('[data-testid="staged-row"]'))
    expect(rows.map((r) => r.getAttribute('data-position'))).toEqual(['3', '5'])
    expect(rows[0].textContent).toContain('the staged proposal')
    expect(rows[0].textContent).toContain('what the staged row asks')
    // the stance rides whole, with WHO said why
    expect(rows[0].querySelector('[data-testid="staged-stance"]')!.textContent)
      .toBe('stance refinement · set by operator — strictly narrower')
    // …and a row with none says so rather than inventing one
    expect(rows[1].querySelector('[data-testid="staged-stance"]')!.textContent)
      .toBe('no stance recorded')
    // every staged row carries its own disposal: accept | reject, one artefact
    for (const row of rows) {
      const forms = Array.from(row.querySelectorAll('form'))
      expect(forms.map((f) => f.getAttribute('action')))
        .toEqual(['/quests/q1/briefing/dispose', '/quests/q1/briefing/dispose'])
      expect(forms.map((f) => (f.querySelector('input[name="disposition"]') as HTMLInputElement).value))
        .toEqual(['accept', 'reject'])
      const at = row.getAttribute('data-position')
      expect(forms.map((f) => (f.querySelector('input[name="position"]') as HTMLInputElement).value))
        .toEqual([at, at])
      // the house csrf idiom on every door
      expect(row.querySelector('input[name="_csrf_token"]')).not.toBeNull()
    }
  })

  // ── the pen on the chapters ────────────────────────────────────────────

  it('gives one pen card per CHAPTER section and none for a question section', () => {
    const { container } = renderPen()
    const cards = Array.from(container.querySelectorAll('[data-testid="chapter-pen"]'))
    expect(cards).toHaveLength(1)
    expect(cards[0].getAttribute('data-position')).toBe('2')
    expect(cards[0].getAttribute('data-state')).toBe('active')
    expect(cards[0].textContent).toContain('The two proof structures')
    // the question sections are NOT given controls — they are the document's;
    // and every write in the card names its own address (one form, one position)
    const card = cards[0] as HTMLElement
    expect(card.querySelectorAll('input[name="position"]')).toHaveLength(card.querySelectorAll('form').length)
  })

  it('edits the title from the payload\'s own cell, and the intent as a write', () => {
    const { container } = renderPen()
    const title = container.querySelector('[data-testid="chapter-title-form"]') as HTMLFormElement
    expect(title.getAttribute('action')).toBe('/quests/q1/briefing/edit')
    expect((title.querySelector('input[name="position"]') as HTMLInputElement).value).toBe('2')
    const field = title.querySelector('input[name="title"]') as HTMLInputElement
    expect(field.value).toBe('The two proof structures')
    expect(field.hasAttribute('required')).toBe(true)
    expect(title.querySelector('input[name="_csrf_token"]')).not.toBeNull()

    const intent = container.querySelector('[data-testid="chapter-intent-form"]') as HTMLFormElement
    expect(intent.getAttribute('action')).toBe('/quests/q1/briefing/edit')
    expect((intent.querySelector('input[name="position"]') as HTMLInputElement).value).toBe('2')
    const area = intent.querySelector('textarea[name="intent"]') as HTMLTextAreaElement
    expect(area).not.toBeNull()
    expect(area.hasAttribute('required')).toBe(true)
  })

  it('carries θ and the stance each with their REQUIRED reason, so reason-required is never the first feedback', () => {
    const { container } = renderPen()
    // θ: prefilled with the payload's θ, and the reason is a required native field
    const theta = container.querySelector('[data-testid="chapter-theta-form"]') as HTMLFormElement
    expect(theta.getAttribute('action')).toBe('/quests/q1/briefing/edit')
    expect((theta.querySelector('[data-testid="theta-value"]') as HTMLInputElement).value).toBe('depth')
    const thetaReason = theta.querySelector('[data-testid="theta-reason"]') as HTMLInputElement
    expect(thetaReason.getAttribute('name')).toBe('reason')
    expect(thetaReason.hasAttribute('required')).toBe(true)
    expect(theta.querySelector('[data-testid="theta-trigger"]')).not.toBeNull()
    expect(theta.textContent).toContain('the reason is required')

    // the stance: the payload carries none for an accepted chapter, so the dial
    // starts unchosen and its save is inert until the operator picks one
    const stance = container.querySelector('[data-testid="chapter-expansion-form"]') as HTMLFormElement
    expect((stance.querySelector('[data-testid="expansion-value"]') as HTMLInputElement).value).toBe('')
    expect((stance.querySelector('[data-testid="expansion-reason"]') as HTMLInputElement)
      .hasAttribute('required')).toBe(true)
    const save = Array.from(stance.querySelectorAll('button')).find((b) => b.type === 'submit')!
    expect(save.hasAttribute('disabled')).toBe(true)
  })

  it('moves with the arrows: edit position=N move_to=N±1', () => {
    const { container } = renderPen()
    const move = container.querySelector('[data-testid="chapter-move"]') as HTMLFormElement
    expect(move.getAttribute('action')).toBe('/quests/q1/briefing/edit')
    expect((move.querySelector('input[name="position"]') as HTMLInputElement).value).toBe('2')
    const up = move.querySelector('[data-testid="move-up"]') as HTMLButtonElement
    const down = move.querySelector('[data-testid="move-down"]') as HTMLButtonElement
    expect(up.getAttribute('name')).toBe('move_to')
    expect(up.getAttribute('value')).toBe('1')
    expect(down.getAttribute('value')).toBe('3')
    expect(move.textContent).toContain('addresses are positional')
  })

  it('names the arc-4 limit where the operator retires', () => {
    const { container } = renderPen()
    const retire = container.querySelector('[data-testid="chapter-retire"]') as HTMLFormElement
    expect(retire.getAttribute('action')).toBe('/quests/q1/briefing/dispose')
    expect((retire.querySelector('input[name="disposition"]') as HTMLInputElement).value).toBe('retire')
    const limit = container.querySelector('[data-testid="retire-limit"]')!.textContent!
    expect(limit).toContain('keeps every question and claim under this chapter exactly where it is')
    expect(limit).toContain('the downward routing of a retired chapter is not built yet')
    expect(limit).toContain('Hazard 5')
    // an ACTIVE chapter offers no restore form
    expect(container.querySelector('[data-testid="chapter-restore"]')).toBeNull()
  })

  it('offers restore on a retired chapter, and no lifecycle door on a state the machine will not take', () => {
    const retired = renderPen({
      skeleton: { sections: [{ ...sections[0], chapter: { ...branch, state: 'retired' } }, ...sections.slice(1)] },
    })
    const card = retired.container.querySelector('[data-testid="chapter-pen"]')!
    expect(card.getAttribute('data-state')).toBe('retired')
    const restore = retired.container.querySelector('[data-testid="chapter-restore"]') as HTMLFormElement
    expect((restore.querySelector('input[name="disposition"]') as HTMLInputElement).value).toBe('restore')
    expect(retired.container.querySelector('[data-testid="chapter-retire"]')).toBeNull()

    const further = renderPen({
      skeleton: { sections: [{ ...sections[0], chapter: { ...branch, state: 'further_work' } }, ...sections.slice(1)] },
    })
    expect(further.container.querySelector('[data-testid="chapter-retire"]')).toBeNull()
    expect(further.container.querySelector('[data-testid="chapter-restore"]')).toBeNull()
    expect(further.container.querySelector('[data-testid="chapter-lifecycle-closed"]')!.textContent)
      .toContain('takes an active chapter (retire) or a retired one (restore)')
  })

  it('adds a chapter as the operator\'s own proposal — title, question, stance and a required why', () => {
    const { container } = renderPen()
    const add = container.querySelector('[data-testid="add-chapter"] form') as HTMLFormElement
    expect(add.getAttribute('action')).toBe('/quests/q1/briefing/propose')
    expect(add.querySelector('input[name="_csrf_token"]')).not.toBeNull()
    expect((add.querySelector('input[name="title"]') as HTMLInputElement).hasAttribute('required')).toBe(true)
    expect((add.querySelector('textarea[name="question"]') as HTMLTextAreaElement)
      .hasAttribute('required')).toBe(true)
    expect((add.querySelector('[data-testid="add-stance-value"]') as HTMLInputElement).value).toBe('')
    expect((add.querySelector('input[name="reason"]') as HTMLInputElement).hasAttribute('required')).toBe(true)
    // no stance chosen yet → the save cannot submit an empty `expansion=`
    const save = Array.from(add.querySelectorAll('button')).find((b) => b.type === 'submit')!
    expect(save.hasAttribute('disabled')).toBe(true)
  })

  // ── the signal and the terminus ────────────────────────────────────────

  it('renders the signal numbers verbatim, with the frozen sentence beside them', () => {
    const { container } = renderPen()
    const signal = container.querySelector('[data-testid="briefing-signal"]')!.textContent!
    expect(signal).toContain('2 staged')
    expect(signal).toContain('1 accepted')
    expect(signal).toContain('budget 16 web calls')
    expect(signal).toContain('1000000 tokens')
    expect(signal).toContain('$1.5')
    expect(signal).toContain(terminus.label.signal)
    expect(container.querySelector('[data-testid="briefing-terminus"]')!.textContent)
      .toContain(terminus.label.terminus)
  })

  it('the Finalize button follows can_finalize — both arms — and NEVER a count', () => {
    const ready = renderPen()
    const button = ready.container.querySelector('[data-testid="finalize"]') as HTMLButtonElement
    expect(button.hasAttribute('disabled')).toBe(false)
    expect(ready.container.querySelector('[data-testid="finalize-form"]')!.getAttribute('action'))
      .toBe('/quests/q1/briefing/finalize')
    expect(ready.container.querySelector('[data-testid="finalize-refusal"]')).toBeNull()

    const refusal = 'no chapter is accepted — a finalized skeleton with nothing accepted owes nothing ' +
      '(BRIEF §6 L3), so the build would start with no scope: accept at least one staged chapter ' +
      '(dispose disposition=accept) and finalize again'
    const blocked = renderPen({
      terminus: { can_finalize: false, finalize_refusal: refusal, accepted: 0 },
    })
    expect((blocked.container.querySelector('[data-testid="finalize"]') as HTMLButtonElement)
      .hasAttribute('disabled')).toBe(true)
    expect(blocked.container.querySelector('[data-testid="finalize-refusal"]')!.textContent).toBe(refusal)

    // SIXTY staged chapters, and nothing is refused: the count is a signal only
    const sixty = renderPen({ terminus: { staged: 60, accepted: 60 } })
    expect((sixty.container.querySelector('[data-testid="finalize"]') as HTMLButtonElement)
      .hasAttribute('disabled')).toBe(false)
    expect(sixty.container.querySelector('[data-testid="briefing-signal"]')!.textContent)
      .toContain('60 staged')
  })

  it('when the skeleton is accepted: no button, the accepted line instead', () => {
    const { container } = renderPen({
      terminus: {
        finalized: true, finalized_at: '2026-12-07T01:02:03Z', finalized_session_id: 'sess-abcdef01',
        open_session: null, can_finalize: false, finalize_refusal: 'no open briefing session',
      },
    })
    expect(container.querySelector('[data-testid="finalize"]')).toBeNull()
    expect(container.querySelector('[data-testid="finalize-form"]')).toBeNull()
    const accepted = container.querySelector('[data-testid="terminus-accepted"]')!.textContent!
    expect(accepted).toContain('2026-12-07T01:02:03Z')
    expect(accepted).toContain('sess-abcdef01')
    expect(accepted).toContain('the pen at work, not a re-accept')
  })

  // ── the four states (a server prop: loading is not reachable) ──────────

  it('renders the empty document and the empty staged list as sentences, never as a blank', () => {
    const { container } = renderPen({
      skeleton: {
        sections: [], staged: [],
        totals: { sections: 0, settled: 0, partial: 0, fresh: 0, owed: 0, with_content: 0, out_of_scope: 0 },
        more: 0,
      },
    })
    expect(container.querySelector('[data-testid="briefing-outline-empty"]')!.textContent)
      .toContain('no chapters yet')
    expect(container.querySelector('[data-testid="staged-empty"]')!.textContent)
      .toContain('nothing staged')
    expect(container.querySelectorAll('[data-testid="chapter-pen"]')).toHaveLength(0)
    // the terminus is still rendered — an empty skeleton still has a door and
    // the server's own reason it cannot be finalized
    expect(container.querySelector('[data-testid="finalize"]')).not.toBeNull()
  })
})

// ── THE FOLD (I58 `pen-turn-and-fold`) ────────────────────────────────────
// Every chapter card is collapsed by default; the header is the toggle; the
// body stays MOUNTED under `hidden` (D7 — Radix's Collapsible unmounts its
// content even with forceMount, which would discard every unsaved draft and
// move every form census). This file mounts the pen WITHOUT the page: the
// provider-less default of `PenTurnContext` reads as the operator's turn
// (D13), so the disabled arms below are the guards' own.
describe('components/SkeletonPen — the fold (I58)', () => {
  it('a chapter card is collapsed by default — the header carries address, title, state and theta, and the toggle opens the pen', () => {
    const { container } = renderPen()
    const card = container.querySelector('[data-testid="chapter-pen"]')!
    const toggle = card.querySelector('[data-testid="chapter-toggle"]') as HTMLButtonElement
    expect(toggle).not.toBeNull()
    expect(toggle.getAttribute('aria-expanded')).toBe('false')
    expect(toggle.getAttribute('data-state')).toBe('closed')
    // the header is the row: address, title, the state badge and the θ cell
    expect(toggle.textContent).toContain('The two proof structures')
    expect(toggle.querySelector('[data-testid="chapter-state"]')!.textContent).toBe('active')
    const theta = toggle.querySelector('[data-testid="chapter-theta"]')!
    expect(theta.getAttribute('data-theta')).toBe('depth')
    expect(theta.getAttribute('data-theta-inherited')).toBe('false')
    // ONE wording: the header's θ copy equals the document's own badge
    const doc = container.querySelector('[data-testid="briefing-outline"]')!
    const docTheta = doc.querySelector('[data-testid="briefing-outline-theta"]')!
    expect(theta.textContent).toBe(docTheta.textContent)

    // the body is hidden AND mounted — its forms are in the DOM
    const body = card.querySelector('[data-testid="chapter-body"]') as HTMLElement
    expect(body.hasAttribute('hidden')).toBe(true)
    expect(body.querySelector('[data-testid="chapter-title-form"]')).not.toBeNull()
    expect(body.querySelectorAll('form').length).toBeGreaterThan(0)

    // the toggle flips both
    fireEvent.click(toggle)
    const reopened = container.querySelector('[data-testid="chapter-toggle"]') as HTMLButtonElement
    expect(reopened.getAttribute('aria-expanded')).toBe('true')
    expect(reopened.getAttribute('data-state')).toBe('open')
    expect((card.querySelector('[data-testid="chapter-body"]') as HTMLElement).hasAttribute('hidden'))
      .toBe(false)
  })

  it('staged rows are never collapsed — they are the workspace', () => {
    const { container } = renderPen()
    const rows = container.querySelectorAll('[data-testid="staged-row"]')
    expect(rows).toHaveLength(2)
    for (const row of Array.from(rows)) {
      expect(row.querySelector('[data-testid="chapter-toggle"]')).toBeNull()
      // no hidden ancestor: the workspace stays open and readable
      let node: HTMLElement | null = row as HTMLElement
      while (node && node !== container) {
        expect(node.hasAttribute('hidden'), 'no hidden ancestor').toBe(false)
        node = node.parentElement
      }
    }

    // a retired card folds exactly like an active one and carries its θ
    const retired = renderPen({
      skeleton: { sections: [{ ...sections[0], chapter: { ...branch, state: 'retired' } }, ...sections.slice(1)] },
    })
    const card = retired.container.querySelector('[data-testid="chapter-pen"]')!
    expect(card.getAttribute('data-state')).toBe('retired')
    expect((card.querySelector('[data-testid="chapter-toggle"]') as HTMLButtonElement).getAttribute('aria-expanded'))
      .toBe('false')
    expect(card.querySelector('[data-testid="chapter-body"]')!.hasAttribute('hidden')).toBe(true)
    expect(card.querySelector('[data-testid="chapter-theta"]')).not.toBeNull()
  })

  it('no pen control is disabled by a count — on the operator turn only the choice guards and can_finalize disable', () => {
    // SIXTY staged and SIXTY accepted — and on the operator's turn (this file
    // mounts the pen without the page: the provider-less default, D13) the
    // only disabled submit buttons are the two choice guards' kinds
    const sixty = Array.from({ length: 60 }, (_, i) => ({
      ...sections[0],
      address: String(i + 1),
      title: `chapter ${i + 1}`,
      chapter: { position: i + 1, title: `chapter ${i + 1}`, state: 'active' as const },
    }))
    const { container } = renderPen({
      skeleton: { sections: sixty },
      terminus: { staged: 60, accepted: 60 },
    })
    const buttons = Array.from(container.querySelectorAll('button[type="submit"]')) as HTMLButtonElement[]
    expect(buttons.length).toBeGreaterThan(60)
    const disabled = buttons.filter((b) => b.disabled)
    expect(disabled.length).toBeGreaterThan(0)
    for (const b of disabled) {
      expect(['Set the stance', 'Stage the chapter']).toContain((b.textContent ?? '').trim())
    }
    // every θ save holds the payload's own choice — none of them is disabled
    const thetaSaves = buttons.filter((b) => (b.textContent ?? '').trim() === 'Set the θ')
    expect(thetaSaves).toHaveLength(60)
    expect(thetaSaves.every((b) => !b.disabled)).toBe(true)
    // Finalize follows can_finalize — never the 60
    expect(container.querySelector('[data-testid="finalize"]')!.hasAttribute('disabled')).toBe(false)
    expect(container.querySelector('[data-testid="briefing-signal"]')!.textContent).toContain('60 staged')
  })
})
