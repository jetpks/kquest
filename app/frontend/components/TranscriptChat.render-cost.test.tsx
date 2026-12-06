import { render } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import type { AgentLive } from '@/types'

// U12 (2026-12-06) — the stream render cost, measured instead of eyeballed.
// The operator's report: "the constant redrawing from the fast chunks is
// killing performance … probably re-rendering full markdown on every chunk."
// The fix's contract is a PARSE COUNT: one chunk means ONE markdown parse
// (the block that grew), never one per block in the window. react-markdown
// is replaced by a counting stub — the assertion is the number of parses,
// not a wall-clock duration.
const counts = vi.hoisted(() => ({ markdown: 0 }))

vi.mock('react-markdown', () => ({
  default: ({ children }: { children: string }) => {
    counts.markdown += 1
    return <div data-testid="md">{children}</div>
  },
}))
vi.mock('remark-gfm', () => ({ default: () => undefined }))

// Imported AFTER the mocks (vitest hoists the factories above every import).
import { AgentTranscript } from './TranscriptChat'

describe('the stream render cost (U12)', () => {
  it('re-parses only the changed live block per chunk, not the whole window', () => {
    counts.markdown = 0
    const first: AgentLive = {
      kind: 'live',
      blocks: [
        { type: 'thinking', text: 'scoping the sweep' },
        { type: 'thinking', text: 'a second thought' },
        { type: 'text', text: 'reply so far' },
      ],
    }
    const view = render(<AgentTranscript lines={[]} live={first} />)
    expect(counts.markdown).toBe(3)

    // One chunk lands on the LAST block: only that block's body changes.
    const grown: AgentLive = {
      kind: 'live',
      blocks: [
        { type: 'thinking', text: 'scoping the sweep' },
        { type: 'thinking', text: 'a second thought' },
        { type: 'text', text: 'reply so far and more' },
      ],
    }
    view.rerender(<AgentTranscript lines={[]} live={grown} />)
    expect(counts.markdown).toBe(4)

    // Another chunk on the same block: still exactly one parse.
    const grownAgain: AgentLive = {
      kind: 'live',
      blocks: [
        { type: 'thinking', text: 'scoping the sweep' },
        { type: 'thinking', text: 'a second thought' },
        { type: 'text', text: 'reply so far and more still' },
      ],
    }
    view.rerender(<AgentTranscript lines={[]} live={grownAgain} />)
    expect(counts.markdown).toBe(5)
  })
})
