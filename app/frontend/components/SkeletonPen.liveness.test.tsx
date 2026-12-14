import { act, fireEvent, render } from '@testing-library/react'
import { beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'
import type { BriefingTerminus, Outline, OutlineSection, OutlineStagedRow } from '@/types'

// THE PEN'S LIVENESS (I54 `pen-liveness`; AC1/AC2/AC3/AC5). The operator,
// working the briefing live: "every button refreshes the entire page which
// makes filling out the form a nightmare." This file is the behavioural proof
// that no pen control navigates, that the wire payload did not move, that a
// refusal still reaches them as the server's own sentence, and that a stale
// field can never be written to a renumbered chapter.
//
// The house mock (the `ReopenQuest.test.tsx` shape): the Inertia module is
// replaced, `router.post` is recorded, and the visit's OWN callbacks are
// driven by hand — which is the only way to observe "it cancelled the submit"
// and "it suppressed the dialog". A grep for `method="post"` is deliberately
// never the arm: it is green on a form that JS intercepts.
const { posted } = vi.hoisted(() => ({ posted: [] as unknown[][] }))

vi.mock('@inertiajs/react', () => ({
  router: { post: (...args: unknown[]) => posted.push(args) },
}))

import SkeletonPen from './SkeletonPen'
import { DOOR_REFUSAL_FALLBACK, PenTurnContext } from '@/lib/pen-door'

// Radix's select touches browser APIs jsdom lacks (the repo's own stubs, as in
// `QuestThetaSelect.test.tsx:37`–`:45`): the stance dial and the add form's
// stance are inert until a value is chosen, so their arms need a real choice.
beforeAll(() => {
  Element.prototype.hasPointerCapture ||= (() => false) as Element['hasPointerCapture']
  Element.prototype.releasePointerCapture ||= (() => {}) as Element['releasePointerCapture']
  Element.prototype.scrollIntoView ||= (() => {}) as Element['scrollIntoView']
})

type DoorVisit = {
  preserveScroll?: boolean
  onFinish: () => void
  onSuccess: () => void
  onError: (errors: unknown) => void
  onHttpException: (response: { status: number; data: unknown }) => boolean
}
type Post = { url: string; data: FormData; options: DoorVisit }

// ── the fixture (the landed `SkeletonPen.test.tsx` shape, built here) ──────
const chapter: OutlineSection = {
  address: '2', level: 1, parent_address: null, kind: 'chapter', title: 'The two proof structures',
  chapter: { position: 2, title: 'The two proof structures', state: 'active' },
  chain: [], section: 'partial', open: 0, closed: 0,
  theta: { value: 'depth', set_by: 'operator', reason: 'the operator chose depth here', set_on: 'chapter', inherited: false },
  warrant: { claims: 3, terminal: 2, path_closed: 1, open: 0 },
}

const stagedRows: OutlineStagedRow[] = [
  {
    position: 3, title: 'the staged proposal', intent: 'what the staged row asks', state: 'proposed',
    expansion: { kind: 'refinement', set_by: 'operator', reason: 'strictly narrower' },
  },
  { position: 5, title: 'an unstated rows', intent: null, state: 'proposed', expansion: null },
]

// The copy here is filler on purpose: this file asserts BEHAVIOUR, so it must
// never assert a label sentence (the server says the words, the landed suite
// pins them).
const labels = { sections: 's', coverage: 'c', warrant: 'w', map: 'm' }

function outline(over: Partial<Outline> = {}): Outline {
  return {
    quest_id: 'q1', cap: 200, sections: [chapter], more: 0, map: { open: 0 },
    totals: { sections: 1, settled: 0, partial: 1, fresh: 0, owed: 1, with_content: 1, out_of_scope: 0 },
    label: labels,
    staged: stagedRows,
    ...over,
  }
}

function terminusOf(over: Partial<BriefingTerminus> = {}): BriefingTerminus {
  return {
    finalized: false, finalized_at: null, finalized_session_id: null,
    open_session: { id: 'sess-1', purpose: 'briefing', started_at: '' },
    build_begun: false, awaiting: true,
    staged: 2, accepted: 1,
    budget: { web_calls: 16, tokens: 1_000_000, spend_usd: 1.5 },
    can_finalize: true, finalize_refusal: null,
    label: { terminus: 't', signal: 'g' },
    ...over,
  }
}

function pen(over: { skeleton?: Partial<Outline>; terminus?: Partial<BriefingTerminus> } = {}) {
  return (
    <SkeletonPen questId="q1" skeleton={outline(over.skeleton)}
                 terminus={terminusOf(over.terminus)} />
  )
}

// ── the drivers ───────────────────────────────────────────────────────────
function formBy(container: HTMLElement, selector: string, index = 0): HTMLFormElement {
  const found = container.querySelectorAll(selector)
  expect(found.length, `${selector} #${index}`).toBeGreaterThan(index)
  return found[index] as HTMLFormElement
}

function submits(form: HTMLFormElement): HTMLButtonElement[] {
  return Array.from(form.querySelectorAll('button'))
    .filter((button) => button.type === 'submit') as HTMLButtonElement[]
}

// jsdom honours native constraint validation (`§G10`): an empty `required`
// field means the click fires nothing at all — the browser's behaviour too, so
// every arm types first.
function fillRequired(scope: HTMLElement, value = 'because the operator said so') {
  for (const field of Array.from(scope.querySelectorAll('[required]'))) {
    const el = field as HTMLInputElement | HTMLTextAreaElement
    if (el.value === '') fireEvent.input(el, { target: { value } })
  }
}

// A Radix select is not a form control: click the trigger, then the option
// (the repo's own way of driving it under jsdom). The trigger is scoped to the
// pen under test — the listbox itself is a portal on `document.body`, and only
// one dial is open at a time.
function choose(container: HTMLElement, triggerTestId: string, label: string) {
  const trigger = container.querySelector(`[data-testid="${triggerTestId}"]`) as HTMLElement
  expect(trigger, triggerTestId).not.toBeNull()
  act(() => { fireEvent.click(trigger) })
  const option = Array.from(document.querySelectorAll('[role="option"]'))
    .find((o) => (o.textContent ?? '').startsWith(label))
  expect(option, `the ${label} option`).toBeDefined()
  act(() => { fireEvent.click(option!) })
}

function click(button: HTMLButtonElement): Post {
  const before = posted.length
  act(() => { fireEvent.click(button) })
  expect(posted.length, 'exactly one visit per click').toBe(before + 1)
  const [url, data, options] = posted[posted.length - 1] as [string, FormData, DoorVisit]
  return { url, data, options }
}

// On a successful visit the client calls onFinish (the seams' `posting` flag
// drops); the mock never does, so each arm finishes its own visit.
function finish(post: Post) {
  act(() => { post.options.onFinish() })
}

type Drive = {
  index?: number
  button?: number
  choose?: [string, string]
  skeleton?: Partial<Outline>
  terminus?: Partial<BriefingTerminus>
}

// One control, one fresh pen, one visit — the arms below never share state, and
// each pen is unmounted before the next is mounted (two mounted pens would put
// two identical `data-testid`s in one document).
function drive(selector: string, options: Drive = {}): Post {
  const { container, unmount } = render(pen({ skeleton: options.skeleton, terminus: options.terminus }))
  const form = formBy(container, selector, options.index ?? 0)
  if (options.choose) choose(container, options.choose[0], options.choose[1])
  fillRequired(form)
  const post = click(submits(form)[options.button ?? 0])
  expect(post.url, 'the door the form names').toBe(form.getAttribute('action'))
  unmount()
  return post
}

const keysOf = (data: FormData) => Array.from(data.keys()).sort()

const ADDS = '[data-testid="add-chapter"] form'
const TITLE = '[data-testid="chapter-title-form"]'
const INTENT = '[data-testid="chapter-intent-form"]'
const MOVE = '[data-testid="chapter-move"]'
const THETA = '[data-testid="chapter-theta-form"]'
const STANCE = '[data-testid="chapter-expansion-form"]'
const RETIRE = '[data-testid="chapter-retire"]'
const RESTORE = '[data-testid="chapter-restore"]'
const ACCEPT = '[data-testid="staged-accept"]'
const REJECT = '[data-testid="staged-reject"]'
const FINALIZE = '[data-testid="finalize-form"]'

describe('the pen never performs a native submit (AC1)', () => {
  beforeEach(() => { posted.length = 0 })

  it('cancels the submit event on every form the pen renders', () => {
    const { container } = render(pen())
    const forms = Array.from(container.querySelectorAll('form'))
    // 2 staged rows × 2 disposals + one card's 6 + the terminus + the add form
    expect(forms).toHaveLength(12)
    for (const form of forms) {
      // the only observable witness that the handler intercepted: a false
      // return means preventDefault ran (§G10 — a non-intercepted submit in
      // jsdom is invisible, so "nothing navigated" proves nothing)
      expect(fireEvent.submit(form), form.getAttribute('data-testid') ?? 'form').toBe(false)
    }
    // …and the retired arm's form cancels too
    const retired = render(pen({ skeleton: { sections: [{ ...chapter, chapter: { ...chapter.chapter, state: 'retired' } }] } }))
    for (const form of Array.from(retired.container.querySelectorAll('form'))) {
      expect(fireEvent.submit(form)).toBe(false)
    }
  })

  it('posts each control exactly once, to the door its own action names', () => {
    for (const [selector, index] of [[ACCEPT, 0], [ACCEPT, 1], [REJECT, 0], [REJECT, 1], [FINALIZE, 0]] as const) {
      drive(selector, { index })
    }
    drive(TITLE)
    drive(INTENT)
    drive(RETIRE)
    drive(RESTORE, { skeleton: { sections: [{ ...chapter, chapter: { ...chapter.chapter, state: 'retired' } }] } })
    drive(THETA)
    drive(STANCE, { choose: ['expansion-trigger', 'aspect'] })
    drive(ADDS, { choose: ['add-stance-trigger', 'aspect'] })
  })

  it('posts BOTH move arrows — the second argument of FormData is what carries the target', () => {
    const { container } = render(pen())
    const move = formBy(container, MOVE)
    const [up, down] = submits(move)
    const first = click(up)
    expect(first.url).toBe('/quests/q1/briefing/edit')
    expect(first.data.get('move_to'), 'the up arrow').toBe('1')
    finish(first)
    const second = click(down)
    expect(second.url).toBe('/quests/q1/briefing/edit')
    expect(second.data.get('move_to'), 'the down arrow').toBe('3')
  })

  it('passes preserveScroll on every visit — the visit default resets the scroll', () => {
    expect(drive(TITLE).options.preserveScroll).toBe(true)
    expect(drive(ACCEPT).options.preserveScroll).toBe(true)
  })
})

describe('the wire payload does not move (AC2)', () => {
  beforeEach(() => { posted.length = 0 })

  it('each door carries exactly the native field set, `_csrf_token` included', () => {
    const expected: Array<[string, Drive, string[]]> = [
      [ACCEPT, {}, ['_csrf_token', 'disposition', 'position']],
      [REJECT, {}, ['_csrf_token', 'disposition', 'position']],
      [FINALIZE, {}, ['_csrf_token']],
      [TITLE, {}, ['_csrf_token', 'position', 'title']],
      [INTENT, {}, ['_csrf_token', 'intent', 'position']],
      [MOVE, {}, ['_csrf_token', 'move_to', 'position']],
      [RETIRE, {}, ['_csrf_token', 'disposition', 'position']],
      [RESTORE, { skeleton: { sections: [{ ...chapter, chapter: { ...chapter.chapter, state: 'retired' } }] } },
        ['_csrf_token', 'disposition', 'position']],
      [THETA, {}, ['_csrf_token', 'position', 'reason', 'theta']],
      [STANCE, { choose: ['expansion-trigger', 'refinement'] }, ['_csrf_token', 'expansion', 'position', 'reason']],
      [ADDS, { choose: ['add-stance-trigger', 'aspect'] }, ['_csrf_token', 'expansion', 'question', 'reason', 'title']],
    ]
    for (const [selector, options, keys] of expected) {
      const post = drive(selector, options)
      expect(keysOf(post.data), selector).toEqual(keys)
      // jsdom has no cookie, so the token's PRESENCE is the arm, never its value
      expect(post.data.has('_csrf_token'), selector).toBe(true)
    }
  })

  it('carries the values a native submit carried — and nothing a form did not name', () => {
    const title = drive(TITLE).data
    expect(title.get('title')).toBe('The two proof structures')
    expect(title.get('position')).toBe('2')
    expect(title.has('intent'), 'the title form does not name the intent').toBe(false)

    const intent = drive(INTENT).data
    expect(intent.get('intent')).toBe('because the operator said so')
    expect(intent.has('title')).toBe(false)

    expect(drive(ACCEPT, { index: 1 }).data.get('position')).toBe('5')
    expect(drive(ACCEPT).data.get('disposition')).toBe('accept')
    expect(drive(REJECT).data.get('disposition')).toBe('reject')
    expect(drive(RETIRE).data.get('disposition')).toBe('retire')

    const theta = drive(THETA).data
    expect(theta.get('theta')).toBe('depth')
    expect(theta.get('reason')).toBe('because the operator said so')

    const stance = drive(STANCE, { choose: ['expansion-trigger', 'refinement'] }).data
    expect(stance.get('expansion')).toBe('refinement')

    const add = drive(ADDS, { choose: ['add-stance-trigger', 'aspect'] }).data
    expect(add.get('title')).toBe('because the operator said so')
    expect(add.get('question')).toBe('because the operator said so')
    expect(add.get('expansion')).toBe('aspect')
    expect(add.get('reason')).toBe('because the operator said so')
    expect(add.has('position'), 'the add form addresses no position').toBe(false)
  })

  it('posts NOTHING while a landed guard still says no', () => {
    // the stance dial starts unchosen: its save is inert (the landed guard)
    const stance = render(pen())
    const stanceForm = formBy(stance.container, STANCE)
    const stanceSave = submits(stanceForm)[0]
    expect(stanceSave.hasAttribute('disabled')).toBe(true)
    act(() => { fireEvent.click(stanceSave) })
    expect(posted).toHaveLength(0)

    // …and so is the add form's, until a stance is chosen
    const add = formBy(stance.container, ADDS)
    fillRequired(add)
    act(() => { fireEvent.click(submits(add)[0]) })
    expect(posted).toHaveLength(0)
  })

  it('disables the control it is posting and re-enables it when the visit finishes', () => {
    const { container } = render(pen())
    const title = formBy(container, TITLE)
    const save = submits(title)[0]
    expect(save.hasAttribute('disabled')).toBe(false)
    const post = click(save)
    expect(submits(title)[0].hasAttribute('disabled')).toBe(true)
    finish(post)
    expect(submits(formBy(container, TITLE))[0].hasAttribute('disabled')).toBe(false)
  })
})

describe('a refusal is the server\'s own line, never a dialog (AC3)', () => {
  beforeEach(() => { posted.length = 0 })

  const REFUSAL = 'REFUSAL: POSITION-UNKNOWN: move_to=9 is not a place in this quest\'s order (1..3)'

  it('drives onHttpException with a door\'s 422: returns false, renders the line verbatim, in that control\'s form', () => {
    const { container } = render(pen())
    const title = formBy(container, TITLE)
    fillRequired(title)
    const post = click(submits(title)[0])

    let suppressed: boolean | void = undefined
    act(() => {
      suppressed = post.options.onHttpException({ status: 422, data: { errors: [REFUSAL] } })
    })
    // false is what keeps Inertia's own dialog (the raw JSON body) off screen
    expect(suppressed).toBe(false)
    const slots = title.querySelectorAll('[data-testid="door-refusal"]')
    expect(slots).toHaveLength(1)
    expect(slots[0].textContent).toBe(REFUSAL)
    expect(slots[0].getAttribute('role')).toBe('alert')
    // one refusal, on the control that was refused, nowhere else
    expect(container.querySelectorAll('[data-testid="door-refusal"]')).toHaveLength(1)
  })

  it('reaches the same slot through onError when a 200 page carries errors', () => {
    const { container } = render(pen())
    const accepted = formBy(container, ACCEPT)
    const post = click(submits(accepted)[0])
    const line = 'REFUSAL: SESSION-CLOSED: no open briefing session — open the briefing first'
    act(() => { post.options.onError({ errors: [line] }) })
    expect(accepted.querySelector('[data-testid="door-refusal"]')!.textContent).toBe(line)
  })

  it('renders the one fallback sentence for a body that names no line, never a blank', () => {
    const { container } = render(pen())
    const finalize = formBy(container, FINALIZE)
    const post = click(submits(finalize)[0])
    act(() => { post.options.onHttpException({ status: 422, data: {} }) })
    expect(finalize.querySelector('[data-testid="door-refusal"]')!.textContent)
      .toBe(DOOR_REFUSAL_FALLBACK)
  })

  it('renders no refusal slot at all until something is refused', () => {
    const { container } = render(pen())
    expect(container.querySelector('[data-testid="door-refusal"]')).toBeNull()
  })

  it('clears the previous refusal when the operator tries again', () => {
    const { container } = render(pen())
    const title = formBy(container, TITLE)
    fillRequired(title)
    const first = click(submits(title)[0])
    act(() => { first.options.onHttpException({ status: 422, data: { errors: [REFUSAL] } }) })
    finish(first)
    expect(title.querySelector('[data-testid="door-refusal"]')).not.toBeNull()
    const again = click(submits(formBy(container, TITLE))[0])
    expect(formBy(container, TITLE).querySelector('[data-testid="door-refusal"]')).toBeNull()
    finish(again)
  })
})

// Two chapters at two addresses — the shape a `move_to` answer rewrites.
function chapters(pairs: Array<{ address: string; title: string; position: number }>): OutlineSection[] {
  return pairs.map((pair) => ({
    ...chapter,
    address: pair.address,
    title: pair.title,
    chapter: { position: pair.position, title: pair.title, state: 'active' },
  }))
}

function twoCards(titles: [string, string]) {
  return chapters([
    { address: '1', title: titles[0], position: 1 },
    { address: '2', title: titles[1], position: 2 },
  ])
}

describe('a stale field can never be written to a renumbered chapter (AC5)', () => {
  beforeEach(() => { posted.length = 0 })

  it('re-reads a card from the server when a DIFFERENT chapter answers its address', () => {
    const before = render(pen({ skeleton: { sections: twoCards(['Alpha', 'Beta']) } }))
    const first = before.container.querySelectorAll('[data-testid="chapter-pen"]')[0] as HTMLElement
    fireEvent.input(first.querySelector('input[name="title"]')!, { target: { value: 'ALPHA DRAFT' } })
    fireEvent.input(first.querySelector('textarea[name="intent"]')!, { target: { value: 'INTENT DRAFT' } })
    expect((first.querySelector('input[name="title"]') as HTMLInputElement).value).toBe('ALPHA DRAFT')

    // the move's answer: Beta now answers address 1 (addresses are positional)
    before.rerender(pen({ skeleton: { sections: twoCards(['Beta', 'Alpha']) } }))
    const cards = Array.from(before.container.querySelectorAll('[data-testid="chapter-pen"]'))
    expect((cards[0].querySelector('input[name="title"]') as HTMLInputElement).value).toBe('Beta')
    expect((cards[0].querySelector('textarea[name="intent"]') as HTMLTextAreaElement).value).toBe('')
    expect((cards[1].querySelector('input[name="title"]') as HTMLInputElement).value).toBe('Alpha')
    expect(before.container.textContent).not.toContain('ALPHA DRAFT')
    expect(before.container.textContent).not.toContain('INTENT DRAFT')
  })

  it('keeps the operator\'s typed text when the props merge is unrelated', () => {
    const sections = twoCards(['Alpha', 'Beta'])
    const before = render(pen({ skeleton: { sections } }))
    const first = before.container.querySelectorAll('[data-testid="chapter-pen"]')[0] as HTMLElement
    fireEvent.input(first.querySelector('input[name="title"]')!, { target: { value: 'ALPHA DRAFT' } })
    fireEvent.input(first.querySelector('textarea[name="intent"]')!, { target: { value: 'INTENT DRAFT' } })

    // an unrelated change: a new staged row landed (the door's own re-render)
    before.rerender(pen({
      skeleton: {
        sections: twoCards(['Alpha', 'Beta']),
        staged: [...stagedRows, {
          position: 7, title: 'a newly staged row', intent: null, state: 'proposed', expansion: null,
        }],
      },
      terminus: { staged: 3 },
    }))
    const cards = Array.from(before.container.querySelectorAll('[data-testid="chapter-pen"]'))
    expect((cards[0].querySelector('input[name="title"]') as HTMLInputElement).value).toBe('ALPHA DRAFT')
    expect((cards[0].querySelector('textarea[name="intent"]') as HTMLTextAreaElement).value)
      .toBe('INTENT DRAFT')
    expect(before.container.querySelectorAll('[data-testid="staged-row"]')).toHaveLength(3)
  })
})

// ── THE PEN READS WHOSE TURN IT IS (I58 `pen-turn-and-fold`) ──────────────
// Rule 5 lives in the seam, the fold is component state. These arms mount the
// pen UNDER a provider the way the page provides it; the landed arms above
// stay provider-less (the default reads as the operator's turn, D13).
describe('the pen reads whose turn it is (I58)', () => {
  beforeEach(() => { posted.length = 0 })

  it('off-turn the pen posts nothing — every control is disabled and a dispatched submit is cancelled without a visit', () => {
    const { container } = render(
      <PenTurnContext.Provider value={{ operatorsTurn: false, register: () => () => {} }}>
        {pen()}
      </PenTurnContext.Provider>,
    )
    const forms = Array.from(container.querySelectorAll('form'))
    // 2 staged rows × 2 disposals + one card's 6 + the terminus + the add form
    expect(forms).toHaveLength(12)
    for (const form of forms) {
      // rule 5: preventDefault ran AND the visit was never posted — a
      // dispatched submit is not stopped by a disabled button, the guard is
      expect(fireEvent.submit(form), form.getAttribute('data-testid') ?? 'form').toBe(false)
    }
    expect(posted).toHaveLength(0)

    // every control disabled: the ten doors' submit buttons and their text
    // fields, selects and textareas
    for (const el of Array.from(container.querySelectorAll(
      'button[type="submit"], input:not([type="hidden"]), textarea',
    )) as HTMLButtonElement[]) {
      expect(el.disabled, (el.textContent ?? el.name ?? el.tagName).slice(0, 24)).toBe(true)
    }
    // the Radix select triggers (not type=submit buttons) are disabled too
    for (const trigger of Array.from(container.querySelectorAll('[data-slot="select-trigger"]'))) {
      expect((trigger as HTMLButtonElement).disabled, 'a select trigger').toBe(true)
    }
    // …and the hidden inputs are NEVER disabled — they carry the payload
    for (const hidden of Array.from(container.querySelectorAll('input[type="hidden"]')) as HTMLInputElement[]) {
      expect(hidden.disabled, hidden.name).toBe(false)
    }
  })

  it('the collapse is component state — it survives a props merge and the door own re-render', () => {
    const first = render(pen())
    const toggle = () => first.container.querySelector('[data-testid="chapter-toggle"]') as HTMLButtonElement
    // opened…
    act(() => { fireEvent.click(toggle()) })
    expect(toggle().getAttribute('aria-expanded')).toBe('true')
    // …it stays open across an unrelated props merge (a staged row lands)…
    first.rerender(pen({
      skeleton: {
        staged: [...stagedRows, { position: 7, title: 'a newly staged row', intent: null, state: 'proposed', expansion: null }],
      },
      terminus: { staged: 3 },
    }))
    expect(toggle().getAttribute('aria-expanded')).toBe('true')
    // …and across a staged door's own visit and re-render
    const accept = first.container.querySelector('[data-testid="staged-accept"]') as HTMLFormElement
    const post = click(submits(accept)[0])
    finish(post)
    first.rerender(pen())
    expect(toggle().getAttribute('aria-expanded')).toBe('true')

    // a title typed, collapsed and reopened reads back: the body stays
    // mounted under `hidden`, so the draft survives the fold
    const card = first.container.querySelector('[data-testid="chapter-pen"]')!
    fireEvent.input(card.querySelector('input[name="title"]')!, { target: { value: 'TYPED WHILE OPEN' } })
    act(() => { fireEvent.click(toggle()) })
    expect((card.querySelector('[data-testid="chapter-body"]') as HTMLElement).hasAttribute('hidden'))
      .toBe(true)
    act(() => { fireEvent.click(toggle()) })
    expect((card.querySelector('[data-testid="chapter-body"]') as HTMLElement).hasAttribute('hidden'))
      .toBe(false)
    expect((card.querySelector('input[name="title"]') as HTMLInputElement).value).toBe('TYPED WHILE OPEN')
  })
})
