import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'

// U17/U18 (2026-12-06): the create form's own page. The pins are the
// operator's three named fixes — ONE submission to /quests, a TEXTAREA for
// the prompt, and FILLED budget defaults (1024 / 1e9 / $5).
vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  usePage: () => ({
    props: { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} },
  }),
}))

vi.mock('@/layouts/AppLayout', () => ({
  default: ({ children }: { children?: ReactNode }) => <div>{children}</div>,
}))

import NewQuest, {
  DEFAULT_SPEND_BUDGET_USD,
  DEFAULT_TOKEN_BUDGET,
  DEFAULT_WEB_CALL_BUDGET,
} from './NewQuest'

describe('Quests/NewQuest', () => {
  it('is ONE form posting to /quests with the house field names', () => {
    const { container } = render(<NewQuest />)
    const form = container.querySelector('[data-testid="new-quest-form"]') as HTMLFormElement
    expect(form).not.toBeNull()
    expect(form.getAttribute('method')).toBe('post')
    expect(form.getAttribute('action')).toBe('/quests')
    for (const name of [
      '_csrf_token', 'topic', 'theta', 'stop', 'web_call_budget', 'token_budget',
      'spend_budget_usd', 'model_config', 'process_config',
    ]) {
      expect(form.querySelector(`[name="${name}"]`), name).not.toBeNull()
    }
    expect(container.querySelectorAll('form')).toHaveLength(1)
  })

  it('the topic/prompt is a TEXTAREA, never a single-line input', () => {
    const { container } = render(<NewQuest />)
    const topic = container.querySelector('[data-testid="topic-input"]')!
    expect(topic.tagName).toBe('TEXTAREA')
    expect((topic as HTMLTextAreaElement).rows).toBeGreaterThan(1)
  })

  it('budget caps ship FILLED defaults — 1024 web calls, 1e9 tokens, $5', () => {
    const { container } = render(<NewQuest />)
    const web = container.querySelector('[data-testid="web-budget-input"]') as HTMLInputElement
    const tokens = container.querySelector('[data-testid="token-budget-input"]') as HTMLInputElement
    const spend = container.querySelector('[data-testid="spend-budget-input"]') as HTMLInputElement
    expect(web.defaultValue).toBe(String(DEFAULT_WEB_CALL_BUDGET))
    expect(tokens.defaultValue).toBe(String(DEFAULT_TOKEN_BUDGET))
    expect(spend.defaultValue).toBe(DEFAULT_SPEND_BUDGET_USD)
    expect(web.value).toBe('1024')
    expect(tokens.value).toBe('1000000000')
    expect(spend.value).toBe('5')
    // not placeholder text: the values are the controls' values
    expect(web.getAttribute('placeholder')).toBeNull()
    expect(tokens.getAttribute('placeholder')).toBeNull()
  })

  it('carries the θ + stop dials defaulting to balanced / scope-complete, with the terminus line', () => {
    const { container } = render(<NewQuest />)
    const theta = container.querySelector('[data-testid="quest-theta-value"]') as HTMLInputElement
    const stop = container.querySelector('[data-testid="quest-stop-value"]') as HTMLInputElement
    expect(theta.value).toBe('balanced')
    expect(stop.value).toBe('scope-complete')
    expect(container.querySelector('[data-testid="quest-terminus"]')!.textContent)
      .toContain('a budget crossing is not a terminus')
    // the budgets card tells the same truth: a crossing never completes a quest
    expect(container.textContent).toContain('a crossing never completes the')
    // the retired budget completion is taught nowhere on the page
    expect(container.textContent).not.toContain('done (budget)')
  })
})
