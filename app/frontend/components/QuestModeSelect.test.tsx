import { act, fireEvent, render } from '@testing-library/react'
import { beforeAll, describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { SharedProps } from '@/types'

// The mode select's tests (quest restructure stage 2, I21 `explore-survey`;
// I01 DR-26): the FOUR STATES each rendered, never implied — idle (the
// default report: the trigger shows the report question and the hidden
// name="mode" input carries `report`), open (the listbox with the four
// modes, each its one-line question), selected (a chosen mode: the hidden
// input carries it — the WIRED path, what the form posts — and the terminus
// line says what a budget stop does in that mode), error (a value outside
// the four modes: the vendored Alert names the admitted modes and the next
// step; the trigger is marked invalid; the control never guesses). Mounted
// on the dashboard: the create-quest form carries the hidden `name="mode"`
// input defaulting to `report` beside the topic field, inside the native
// POST form (the Frontier page's file-beside pattern — never a hand-rolled
// control).
const props: SharedProps = { current_user: null, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

vi.mock('@/components/EventFeed', () => ({
  default: ({ url }: { url: string }) => <div data-testid="event-feed">{url}</div>,
}))

import QuestModeSelect, { MODE_QUESTIONS, QUEST_MODES } from './QuestModeSelect'
import Dashboard from '@/pages/Dashboard/Index'

// Radix's select touches browser APIs jsdom lacks (the setup file already
// stubs ResizeObserver) and has no PointerEvent, so the control is driven
// the way a keyboard/touch user drives it — click opens (Radix's onClick
// arm), click on an option selects (its onClick arm; the mouse-only
// pointerup arm is the one path jsdom cannot synthesize).
beforeAll(() => {
  Element.prototype.hasPointerCapture ||= (() => false) as Element['hasPointerCapture']
  Element.prototype.releasePointerCapture ||= (() => {}) as Element['releasePointerCapture']
  Element.prototype.scrollIntoView ||= (() => {}) as Element['scrollIntoView']
})

function openSelect(container: HTMLElement) {
  const trigger = container.querySelector('[data-testid="quest-mode-trigger"]') as HTMLElement
  fireEvent.click(trigger)
  const list = document.querySelector('[role="listbox"]')
  expect(list, 'the listbox opened').not.toBeNull()
  expect(trigger.getAttribute('data-state'), 'the trigger says open').toBe('open')
  return Array.from(document.querySelectorAll('[role="option"]'))
}

function choose(container: HTMLElement, label: string) {
  const options = openSelect(container)
  const option = options.find((o) => o.textContent?.startsWith(label))
  expect(option, `the ${label} option`).toBeDefined()
  act(() => {
    fireEvent.click(option!)
  })
}

function hiddenValue(container: HTMLElement) {
  return (container.querySelector('[data-testid="quest-mode-value"]') as HTMLInputElement).value
}

function control(container: HTMLElement) {
  return container.querySelector('[data-testid="quest-mode"]') as HTMLElement
}

describe('QuestModeSelect', () => {
  it('renders the idle state: report by default, the hidden mode input carries it', () => {
    const { container } = render(<QuestModeSelect />)
    expect(control(container).getAttribute('data-state')).toBe('idle')
    expect(hiddenValue(container)).toBe('report')
    const trigger = container.querySelector('[data-testid="quest-mode-trigger"]') as HTMLElement
    expect(trigger.textContent).toContain('report — does this warrant P?')
    expect(trigger.getAttribute('aria-invalid')).toBe('false')
    expect(container.querySelector('[data-testid="quest-mode-error"]')).toBeNull()
    expect(container.querySelector('[data-testid="quest-mode-terminus"]')!.textContent)
      .toContain('a budget stop is a checkpoint: the quest pauses for the operator')
  })

  it('renders the open state: the four modes, each with its one-line question', () => {
    const { container } = render(<QuestModeSelect />)
    const options = openSelect(container)
    expect(options.map((o) => o.textContent)).toEqual(QUEST_MODES.map((m) => MODE_QUESTIONS[m]))
    expect(options).toHaveLength(4)
    expect(options[0].getAttribute('aria-selected')).toBe('true') // report is the value
  })

  it('renders the selected state: the chosen mode reaches the hidden input and switches the terminus line', () => {
    const { container } = render(<QuestModeSelect />)
    choose(container, 'library')
    expect(control(container).getAttribute('data-state')).toBe('selected')
    expect(hiddenValue(container)).toBe('library')
    const trigger = container.querySelector('[data-testid="quest-mode-trigger"]') as HTMLElement
    expect(trigger.textContent).toContain('library — what is here?')
    expect(container.querySelector('[data-testid="quest-mode-terminus"]')!.textContent)
      .toContain('the budget is the declared terminus: when it is hit the quest completes done (budget)')
    // breadth too — the other budget-terminated mode
    choose(container, 'breadth')
    expect(hiddenValue(container)).toBe('breadth')
    expect(container.querySelector('[data-testid="quest-mode-terminus"]')!.textContent)
      .toContain('completes done (budget)')
    // depth keeps the checkpoint line
    choose(container, 'depth')
    expect(hiddenValue(container)).toBe('depth')
    expect(container.querySelector('[data-testid="quest-mode-terminus"]')!.textContent)
      .toContain('pauses for the operator')
  })

  it('renders the error state: a value outside the four modes is named, never guessed', () => {
    const { container } = render(<QuestModeSelect defaultValue="mining" />)
    expect(control(container).getAttribute('data-state')).toBe('error')
    const alert = container.querySelector('[data-testid="quest-mode-error"]')!
    expect(alert.textContent).toContain('unknown quest mode')
    expect(alert.textContent).toContain('“mining” is not a question this quest can ask')
    expect(alert.textContent).toContain('report, depth, breadth, library')
    const trigger = container.querySelector('[data-testid="quest-mode-trigger"]') as HTMLElement
    expect(trigger.getAttribute('aria-invalid')).toBe('true')
    // the control recovers by choosing: the error clears, the value is real
    choose(container, 'report')
    expect(control(container).getAttribute('data-state')).toBe('selected')
    expect(container.querySelector('[data-testid="quest-mode-error"]')).toBeNull()
  })
})

describe('QuestModeSelect mounted on the dashboard create-quest form', () => {
  function renderDashboard() {
    props.current_user = { id: 1, username: 'rooty', avatar_url: null }
    Object.assign(pageProps, {
      quests: { rows: [], requested: 0, cap: 50, existed: 0 },
      blind_spots: [],
      overhang: [],
      workspaces: { owned: { rows: [], requested: 0, cap: 50, existed: 0 },
                    members: { rows: [], requested: 0, cap: 50, existed: 0 },
                    memberships: { rows: [], requested: 0, cap: 50, existed: 0 },
                    grants: { rows: [], requested: 0, cap: 50, existed: 0 } },
    })
    return render(<Dashboard />)
  }

  it('rides the native POST form as the hidden name="mode" input, default report, beside the topic', () => {
    const { container } = renderDashboard()
    const form = container.querySelector('form[data-testid="create-quest-form"]') as HTMLFormElement
    expect(form.getAttribute('method')).toBe('post')
    expect(form.getAttribute('action')).toBe('/quests')
    const mode = form.querySelector('[name="mode"]') as HTMLInputElement
    expect(mode, 'the mode field is part of the form').not.toBeNull()
    expect(mode.getAttribute('type')).toBe('hidden')
    expect(mode.value).toBe('report')
    const topic = form.querySelector('[name="topic"]')!
    const modeField = form.querySelector('[data-testid="quest-mode"]')!
    expect(topic.compareDocumentPosition(modeField) & Node.DOCUMENT_POSITION_FOLLOWING,
           'the mode field follows the topic field').toBeTruthy()
    expect(form.textContent).toContain('whole-quest lifetime caps')
    expect(form.textContent).toContain('completes done (budget)')
  })

  it('posts what the operator chose: selecting breadth rewrites the form field before submit', () => {
    const { container } = renderDashboard()
    choose(container, 'breadth')
    const form = container.querySelector('form[data-testid="create-quest-form"]') as HTMLFormElement
    expect((form.querySelector('[name="mode"]') as HTMLInputElement).value).toBe('breadth')
    // a native form submit carries every named field — the FormData the door receives
    const data = new FormData(form)
    expect(data.get('mode')).toBe('breadth')
    expect(data.has('topic')).toBe(true)
    expect(data.has('_csrf_token')).toBe(true)
  })
})
