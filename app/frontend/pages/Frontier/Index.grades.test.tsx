import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { ReactNode } from 'react'
import type { SharedProps } from '@/types'

// The Frontier page's grade line (quest restructure stage 2, I22
// `report-view`; AC (2) "the rollup"): each chapter's rollup gains a second
// line with the grade counts over its linked claims, in the server's
// vocabulary (the `grade_labels` prop) — additive: the landed rollup line is
// unchanged; honest zeros when nothing is linked; no line at all when the
// server sent no grades for a chapter (never a guessed zero).
const props: SharedProps = { current_user: { id: 1, username: 'rooty', avatar_url: null }, flash: {} }
const pageProps: Record<string, unknown> = {}

vi.mock('@inertiajs/react', () => ({
  Head: (_props: { title?: string }) => null,
  Link: ({ children }: { children?: ReactNode }) => <a>{children}</a>,
  usePage: () => ({ props: { ...props, ...pageProps } }),
}))
vi.mock('@/layouts/AppLayout', () => ({ default: ({ children }: { children?: ReactNode }) => <div>{children}</div> }))

import Index, { gradeLine } from './Index'

const zero = { established: 0, 'independent-attested': 0, 'single-source': 0, circular: 0, synthesis: 0, residual: 0, open: 0 }
const labels = { established: 'established', 'independent-attested': 'independent-attested', 'single-source': 'single-source',
                 circular: 'circular', synthesis: 'synthesis', residual: 'residual', open: 'open' }
const chapter = (id: string, position: number, title: string, grades: typeof zero) => ({
  id, position, title, intent: null, state: 'active', source: 'test', claims: Object.values(grades).reduce((a, b) => a + b, 0),
  intended: 0, terminal: 0, path_closed: 0, open: grades.open, on_path_needs: [], grades,
})

function renderPage(page: Record<string, unknown> = {}) {
  Object.keys(pageProps).forEach((k) => delete pageProps[k])
  Object.assign(pageProps, {
    listing: { rows: [], requested: 0, cap: 50, existed: 0 },
    mass: { open_entries: 0, mass: 0 }, closure_classes: [], aging_bands: {}, filters: {},
    split: { open: 0, on_path: 0, filed: 0 }, ...page,
  })
  return render(<Index />)
}

describe('Frontier/Index — the grade line (I22)', () => {
  it('renders each chapter\'s grade counts beside the unchanged rollup line, in the server\'s words', () => {
    const { container } = renderPage({
      grade_labels: labels,
      chapters: [
        chapter('c1', 1, 'Which fields study text-as-evidence', { ...zero, established: 15, 'independent-attested': 6 }),
        chapter('c2', 2, 'The thin one', { ...zero, established: 12, 'independent-attested': 6, synthesis: 1 }),
      ],
    })
    const cards = container.querySelectorAll('[data-testid="chapter"]')
    expect(cards[0].querySelector('[data-testid="chapter-rollup"]')!.textContent).toContain('21 linked · 0 intended · 0 terminal · 0 closed by derivation · 0 open · 0 on-path')
    expect(cards[0].querySelector('[data-testid="chapter-grades"]')!.textContent).toBe('grades: 15 established · 6 independent-attested')
    expect(cards[1].querySelector('[data-testid="chapter-grades"]')!.textContent).toBe('grades: 12 established · 6 independent-attested · 1 synthesis')
  })

  it('says "no claims linked yet" for honest zeros and renders no line when the server sent no grades', () => {
    const { container } = renderPage({
      grade_labels: labels,
      chapters: [chapter('c1', 1, 'The empty one', zero), { ...chapter('c2', 2, 'The ungraded one', zero), grades: undefined }],
    })
    const cards = container.querySelectorAll('[data-testid="chapter"]')
    expect(cards[0].querySelector('[data-testid="chapter-grades"]')!.textContent).toBe('grades: no claims linked yet')
    expect(cards[1].querySelector('[data-testid="chapter-grades"]')).toBeNull()
  })

  it('gradeLine keeps the count order and names an unknown grade by its key', () => {
    expect(gradeLine({ ...zero, residual: 7, open: 2 }, labels)).toBe('7 residual · 2 open')
    expect(gradeLine({ ...zero, synthesis: 1 }, {})).toBe('1 synthesis')
  })
})
