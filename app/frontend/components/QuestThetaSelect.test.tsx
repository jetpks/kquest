import { act, fireEvent, render } from '@testing-library/react'
import { beforeAll, describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { SharedProps } from '@/types'

// The θ + stop select's tests (I47 `theta-replaces-mode`; BRIEF §6 L5/L6,
// §4.1): the FOUR STATES rendered for EACH control, never implied — idle
// (the column default: balanced / scope-complete, and the hidden fields
// carry them), open (the listbox with the dial, each value's one-line
// reading), selected (the choice reaches the hidden input — the WIRED path,
// what the native form posts), error (a value off the dial: the vendored
// Alert names the admitted values and the next step, the trigger is marked
// invalid, nothing is guessed). The terminus line states what a budget
// crossing IS NOT — the retired budget completion may not appear anywhere.
const props: SharedProps = { current_user: null, flash: {} }

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props }),
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import QuestThetaSelect, {
  isStop,
  isTheta,
  STOP_READINGS,
  STOPS,
  THETA_READINGS,
  THETAS,
} from './QuestThetaSelect'
import NewQuest from '@/pages/Quests/NewQuest'

// Radix's select touches browser APIs jsdom lacks (the setup file already
// stubs ResizeObserver) and has no PointerEvent, so the control is driven the
// way a keyboard/touch user drives it — click opens (Radix's onClick arm),
// click on an option selects (its onClick arm; the mouse-only pointerup arm
// is the one path jsdom cannot synthesize).
beforeAll(() => {
  Element.prototype.hasPointerCapture ||= (() => false) as Element['hasPointerCapture']
  Element.prototype.releasePointerCapture ||= (() => {}) as Element['releasePointerCapture']
  Element.prototype.scrollIntoView ||= (() => {}) as Element['scrollIntoView']
})

type Dial = 'theta' | 'stop'

function fieldset(container: HTMLElement, dial: Dial) {
  return container.querySelector(`[data-testid="quest-${dial}"]`) as HTMLElement
}

function trigger(container: HTMLElement, dial: Dial) {
  return container.querySelector(`[data-testid="quest-${dial}-trigger"]`) as HTMLElement
}

function hiddenValue(container: HTMLElement, dial: Dial) {
  return (container.querySelector(`[data-testid="quest-${dial}-value"]`) as HTMLInputElement).value
}

function openSelect(container: HTMLElement, dial: Dial) {
  const el = trigger(container, dial)
  fireEvent.click(el)
  expect(document.querySelector('[role="listbox"]'), 'the listbox opened').not.toBeNull()
  expect(el.getAttribute('data-state'), 'the trigger says open').toBe('open')
  return Array.from(document.querySelectorAll('[role="option"]'))
}

function choose(container: HTMLElement, dial: Dial, label: string) {
  const options = openSelect(container, dial)
  const option = options.find((o) => o.textContent?.startsWith(label))
  expect(option, `the ${label} option`).toBeDefined()
  act(() => {
    fireEvent.click(option!)
  })
}

function terminus(container: HTMLElement) {
  return container.querySelector('[data-testid="quest-terminus"]')!.textContent ?? ''
}

describe('QuestThetaSelect', () => {
  it('renders both idle states: balanced / scope-complete, and the hidden fields carry them', () => {
    const { container } = render(<QuestThetaSelect />)
    expect(fieldset(container, 'theta').getAttribute('data-state')).toBe('idle')
    expect(fieldset(container, 'stop').getAttribute('data-state')).toBe('idle')
    expect(hiddenValue(container, 'theta')).toBe('balanced')
    expect(hiddenValue(container, 'stop')).toBe('scope-complete')
    expect(trigger(container, 'theta').textContent).toContain('balanced — descend when a question')
    expect(trigger(container, 'stop').textContent).toContain('scope-complete — the quest is over')
    expect(trigger(container, 'theta').getAttribute('aria-invalid')).toBe('false')
    expect(trigger(container, 'stop').getAttribute('aria-invalid')).toBe('false')
    expect(container.querySelector('[role="alert"]')).toBeNull()
    // the terminus line states the stop's semantics and what a crossing is
    expect(terminus(container)).toContain('the owed set emptying ends the quest')
    expect(terminus(container)).toContain('a budget crossing is not a terminus')
    expect(terminus(container)).not.toContain('done (budget)')
  })

  it('renders the open state: the θ dial, each value with its reading', () => {
    const { container } = render(<QuestThetaSelect />)
    expect(openSelect(container, 'theta').map((o) => o.textContent))
      .toEqual(THETAS.map((t) => THETA_READINGS[t]))
    expect(fieldset(container, 'theta').getAttribute('data-state'), 'the control says open')
      .toBe('open')
  })

  it('renders the open state: the stop dial, each value with its reading', () => {
    const { container } = render(<QuestThetaSelect />)
    expect(openSelect(container, 'stop').map((o) => o.textContent))
      .toEqual(STOPS.map((s) => STOP_READINGS[s]))
    expect(fieldset(container, 'stop').getAttribute('data-state'), 'the control says open')
      .toBe('open')
  })

  it('renders the selected state: each choice reaches its hidden input; stop moves the terminus line', () => {
    const { container } = render(<QuestThetaSelect />)
    choose(container, 'theta', 'breadth')
    expect(fieldset(container, 'theta').getAttribute('data-state')).toBe('selected')
    expect(hiddenValue(container, 'theta')).toBe('breadth')
    expect(trigger(container, 'theta').textContent).toContain('breadth — coverage first')
    // stop alone decides the terminus: churn promotes from the map
    expect(terminus(container)).toContain('the owed set emptying ends the quest')
    choose(container, 'stop', 'churn')
    expect(fieldset(container, 'stop').getAttribute('data-state')).toBe('selected')
    expect(hiddenValue(container, 'stop')).toBe('churn')
    expect(terminus(container)).toContain('an empty map ends the quest')
    expect(terminus(container)).not.toContain('done (budget)')
    // and depth is on the dial too — the trigger shows its reading
    choose(container, 'theta', 'depth')
    expect(hiddenValue(container, 'theta')).toBe('depth')
    expect(trigger(container, 'theta').textContent).toContain('depth — warrant first')
  })

  it('renders the error state for each control: the off-dial value is named, never guessed', () => {
    const offDial = render(<QuestThetaSelect defaultTheta="library" defaultStop="terminal" />)
    const { container } = offDial
    expect(fieldset(container, 'theta').getAttribute('data-state')).toBe('error')
    expect(fieldset(container, 'stop').getAttribute('data-state')).toBe('error')
    const thetaError = container.querySelector('[data-testid="quest-theta-error"]')!
    expect(thetaError.textContent).toContain('unknown θ — not a shape of attention')
    expect(thetaError.textContent).toContain('“library” is not on the dial')
    expect(thetaError.textContent).toContain('depth, balanced, breadth')
    expect(thetaError.textContent).toContain('a value the machine knows')
    const stopError = container.querySelector('[data-testid="quest-stop-error"]')!
    expect(stopError.textContent).toContain('unknown stop — not a terminus axis')
    expect(stopError.textContent).toContain('scope-complete, churn')
    expect(trigger(container, 'theta').getAttribute('aria-invalid')).toBe('true')
    expect(trigger(container, 'stop').getAttribute('aria-invalid')).toBe('true')
    // an off-dial stop states no terminus, and still never a budget completion
    expect(terminus(container)).toContain('stop is off the dial')
    expect(terminus(container)).not.toContain('done (budget)')
    // the control recovers by choosing: the error clears, the value is real
    choose(container, 'theta', 'balanced')
    expect(fieldset(container, 'theta').getAttribute('data-state')).toBe('selected')
    expect(container.querySelector('[data-testid="quest-theta-error"]')).toBeNull()
  })

  it('knows the two dials and nothing else (the server admits exactly these)', () => {
    expect(THETAS.every(isTheta)).toBe(true)
    expect(STOPS.every(isStop)).toBe(true)
    for (const outside of ['report', 'library', 'mining', 'scope_complete', '']) {
      expect(isTheta(outside), outside).toBe(false)
      expect(isStop(outside), outside).toBe(false)
    }
  })
})

describe('QuestThetaSelect mounted on the new-quest form', () => {
  it('rides the native POST as the hidden theta + stop fields, defaults beside the topic', () => {
    const { container } = render(<NewQuest />)
    const form = container.querySelector('form[data-testid="new-quest-form"]') as HTMLFormElement
    expect(form.getAttribute('method')).toBe('post')
    expect(form.getAttribute('action')).toBe('/quests')
    const theta = form.querySelector('[name="theta"]') as HTMLInputElement
    const stop = form.querySelector('[name="stop"]') as HTMLInputElement
    expect(theta.getAttribute('type')).toBe('hidden')
    expect(stop.getAttribute('type')).toBe('hidden')
    expect([theta.value, stop.value]).toEqual(['balanced', 'scope-complete'])
    const topic = form.querySelector('[name="topic"]')!
    for (const dial of ['theta', 'stop'] as const) {
      expect(topic.compareDocumentPosition(form.querySelector(`[data-testid="quest-${dial}"]`)!)
        & Node.DOCUMENT_POSITION_FOLLOWING, `${dial} follows the topic`).toBeTruthy()
    }
    // the retired budget completion is gone from the page's copy too
    expect(form.textContent).toContain('a crossing never completes the')
    expect(form.textContent).not.toContain('done (budget)')
  })

  it('posts what the operator chose: both fields rewrite before the native submit', () => {
    const { container } = render(<NewQuest />)
    choose(container, 'theta', 'depth')
    choose(container, 'stop', 'churn')
    const form = container.querySelector('form[data-testid="new-quest-form"]') as HTMLFormElement
    // a native form submit carries every named field — the FormData the door receives
    const data = new FormData(form)
    expect(data.get('theta')).toBe('depth')
    expect(data.get('stop')).toBe('churn')
    expect(data.has('mode'), 'the retired field is not posted').toBe(false)
    expect(data.has('topic')).toBe(true)
    expect(data.has('_csrf_token')).toBe(true)
  })
})
