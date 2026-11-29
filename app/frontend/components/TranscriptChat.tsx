import { Collapsible, CollapsibleContent, CollapsibleTrigger } from '@/components/ui/collapsible'
import Markdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import type { RefObject } from 'react'
import type { TranscriptLine } from '@/types'

// THE SHARED TRANSCRIPT BOX (I06 operator-repair-session, Lane B): the
// briefing chat's line rendering + bounded list, EXTRACTED from Briefing.tsx
// so the RepairSession console panel composes the SAME box — one transcript
// rendering law, never a second copy (the briefing page's behavior and its
// test stay green untouched; the line shapes are the ledger reader's frozen
// page-line vocabulary — lib/kquest/ui/briefing_transcript.rb).

// One tool line — collapsed to the excerpt by default; when the server
// clamped the payload (`body` present), a Collapsible expands to the full
// text (the blob keeps the verbatim bytes; the 16k clamp notes itself).
function ToolLine({
  arrow,
  label,
  line,
  className,
}: {
  arrow: string
  label: string
  line: { excerpt: string; body?: string }
  className: string
}) {
  const head = (
    <span className="break-all">
      {arrow} {label}
    </span>
  )
  if (!line.body) {
    return <p className={`font-mono text-xs ${className}`}>{head}</p>
  }
  return (
    <Collapsible>
      <CollapsibleTrigger className={`w-full text-left font-mono text-xs ${className}`}>
        {head} <span className="text-muted-foreground/60">[expand]</span>
      </CollapsibleTrigger>
      <CollapsibleContent>
        <pre className="mt-1 overflow-x-auto rounded-lg bg-muted/60 p-2 font-mono text-xs break-words whitespace-pre-wrap">
          {line.body}
        </pre>
      </CollapsibleContent>
    </Collapsible>
  )
}

export function ChatLine({ line }: { line: TranscriptLine }) {
  if (line.kind === 'operator') {
    return (
      <div className="flex justify-end">
        <p className="max-w-[80%] rounded-lg bg-primary px-3 py-2 text-sm text-primary-foreground whitespace-pre-wrap">
          {line.body}
        </p>
      </div>
    )
  }
  if (line.kind === 'final') {
    // The agent's markdown, rendered (2026-11-27): prose through the
    // typography plugin (dark-aware), GFM for tables/strikethrough.
    return (
      <div className="flex justify-start">
        <div className="max-w-[85%] rounded-lg bg-muted px-4 py-3">
          <div className="prose prose-sm dark:prose-invert max-w-none">
            <Markdown remarkPlugins={[remarkGfm]}>{line.body}</Markdown>
          </div>
        </div>
      </div>
    )
  }
  if (line.kind === 'tool_call') {
    return (
      <ToolLine
        arrow="→"
        label={`${line.tool}(${line.excerpt})`}
        line={line}
        className="text-muted-foreground"
      />
    )
  }
  if (line.kind === 'tool_result') {
    return (
      <ToolLine
        arrow="←"
        label={`${line.tool}${line.is_error ? ' (error)' : ''}: ${line.excerpt}`}
        line={line}
        className={line.is_error ? 'text-destructive' : 'text-muted-foreground'}
      />
    )
  }
  return (
    <p className="rounded border border-dashed px-2 py-1 font-mono text-xs text-muted-foreground">
      [salvaged partial — audit only] {line.body}
    </p>
  )
}

// The bounded chat pane: the honest empty state, the lines (bottom-anchored
// via the caller's ref/stick handling — the scroll law stays with the page
// that owns the conversation), and the honest omitted count (L15 — never
// silent truncation).
export default function TranscriptChat({
  lines,
  omitted,
  paneRef,
  onScroll,
  emptyText,
  className = 'max-h-[32rem]',
  testId,
}: {
  lines: TranscriptLine[]
  omitted: number
  paneRef?: RefObject<HTMLDivElement | null>
  onScroll?: () => void
  emptyText: string
  className?: string
  testId?: string
}) {
  return (
    <>
      {lines.length === 0 && (
        <p className="text-sm text-muted-foreground" data-testid={testId ? `${testId}-empty` : undefined}>
          {emptyText}
        </p>
      )}
      <div
        ref={paneRef}
        onScroll={onScroll}
        data-testid={testId ? `${testId}-pane` : undefined}
        className={`${className} space-y-2 overflow-y-auto rounded-lg p-1`}
      >
        {lines.map((line, i) => (
          <ChatLine key={i} line={line} />
        ))}
      </div>
      {omitted > 0 && (
        <p className="text-xs text-muted-foreground">
          showing the last {lines.length} of {lines.length + omitted} lines.
        </p>
      )}
    </>
  )
}
