import Markdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import type { UIEvent } from 'react'
import {
  MessageScroller,
  MessageScrollerButton,
  MessageScrollerContent,
  MessageScrollerItem,
  MessageScrollerProvider,
  MessageScrollerViewport,
} from '@/components/ui/message-scroller'
import { Message } from '@/components/ui/message'
import { Bubble, BubbleContent } from '@/components/ui/bubble'
import { cn } from '@/lib/utils'
import type { AgentLine, AgentLive, TranscriptLine } from '@/types'

// THE SHARED CHAT BOX (I06 Lane B's one rendering law, re-founded on the
// vendored shadcn Chat family — I16): ONE rendering path (ChatView) renders
// EVERY chat surface — the briefing/repair transcript through the default
// export, the console's agent card through AgentTranscript. The box owns
// the scroll law end to end: the vendored headless scroller is the ONE
// anchor (live-edge stick → float on scroll-up → re-anchor on catch-up)
// and the ONE prepend restore; the consumers' hand-rolled sticks and
// anchors are gone. NO collapse anywhere (ruling a: tool payloads and
// thinking text render expanded, first-class) and NO message anchoring
// (ruling b: appended lines — including the operator's own turn — never
// yank a floated view). The line shapes are the server vocabularies' frozen
// page lines (lib/kquest/ui/briefing_transcript.rb, console_agent_log.rb —
// read, never detected client-side).

// The box's presentation items: both server vocabularies map onto THIS one
// shape (keyed by index for the transcript, by seq for the agent log), and
// ChatView is the only renderer of it.
export type ChatItem =
  | { kind: 'operator'; id: string; body: string }
  // the agent's prose (the transcript's `final`, the log's `assistant`) —
  // markdown through the one agent-text law
  | { kind: 'agent'; id: string; body: string }
  | { kind: 'thinking'; id: string; body: string }
  | { kind: 'tool_call'; id: string; tool: string; excerpt: string; body?: string }
  | {
      kind: 'tool_result'
      id: string
      tool: string
      excerpt: string
      is_error: boolean
      body?: string
    }
  | { kind: 'teaching'; id: string; body: string }
  | { kind: 'session'; id: string; label: string; started_at: string }
  | { kind: 'salvage'; id: string; body: string }
  | { kind: 'live'; id: string; body: string }

// ONE rendering path. The provider runs the live-edge contract (ruling b):
// autoScroll + end-default + the frozen 80 px "near the bottom" tolerance
// (today's law on both panes), and NO item ever opts into message anchoring
// — a scroll-up floats, catch-up re-anchors, and the vendored arrow button
// is the catch-up affordance. The empty state NEVER renders inside the
// scroller (an empty scroller stays data-pending-scroll — invisible); the
// callers render it as a sibling.
function ChatView({
  items,
  className,
  testId,
  onScroll,
}: {
  items: ChatItem[]
  className?: string
  testId?: string
  onScroll?: (event: UIEvent<HTMLDivElement>) => void
}) {
  return (
    <MessageScrollerProvider autoScroll defaultScrollPosition="end" scrollEdgeThreshold={80}>
      <MessageScroller className={cn('p-1', className)}>
        <MessageScrollerViewport
          onScroll={onScroll}
          data-testid={testId ? `${testId}-viewport` : undefined}
        >
          <MessageScrollerContent className="gap-2">
            {items.map((item) => (
              <MessageScrollerItem key={item.id} messageId={item.id}>
                <ChatRow item={item} />
              </MessageScrollerItem>
            ))}
          </MessageScrollerContent>
        </MessageScrollerViewport>
        <MessageScrollerButton direction="end" />
      </MessageScroller>
    </MessageScrollerProvider>
  )
}

// One item, one row. The frozen glyphs and testids are the consumer tests'
// pins: `→ tool(excerpt)` / `← tool (error): excerpt` for tool lines, the
// ` · ` + ` — fresh context window` divider, `taught`, the salvaged partial,
// the pulsing live tail. Tool/teaching/session/salvage/live rows are NOT
// bubbles; operator/final/assistant/thinking are.
function ChatRow({ item }: { item: ChatItem }) {
  switch (item.kind) {
    case 'operator':
      return (
        <Message align="end">
          <Bubble variant="default">
            <BubbleContent className="whitespace-pre-wrap">{item.body}</BubbleContent>
          </Bubble>
        </Message>
      )
    case 'agent':
      // The agent's markdown, rendered (2026-11-27): prose through the
      // typography plugin (dark-aware), GFM for tables/strikethrough — one
      // agent-text law for the briefing's finals AND the log's assistants.
      return (
        <Message align="start">
          <Bubble variant="muted">
            <BubbleContent>
              <div className="prose prose-sm dark:prose-invert max-w-none">
                <Markdown remarkPlugins={[remarkGfm]}>{item.body}</Markdown>
              </div>
            </BubbleContent>
          </Bubble>
        </Message>
      )
    case 'thinking':
      // Ruling (a): thinking text is first-class — expanded, visually
      // distinct from both parties' text (the tinted bubble, mono).
      return (
        <Message align="start">
          <Bubble variant="tinted" className="max-w-full">
            <BubbleContent className="gap-1">
              <p className="font-mono text-[10px] uppercase tracking-wide text-chart-3">thinking</p>
              <p className="font-mono text-xs whitespace-pre-wrap text-muted-foreground">
                {item.body}
              </p>
            </BubbleContent>
          </Bubble>
        </Message>
      )
    case 'tool_call':
      // The excerpt always shows; the server `body` (the server's own clamp)
      // renders in full, expanded, no toggle.
      return (
        <div className="min-w-0">
          <p className="font-mono text-xs break-all text-muted-foreground">→ {item.tool}({item.excerpt})</p>
          {item.body !== undefined && (
            <pre className="mt-1 overflow-x-auto rounded-lg bg-muted/60 p-2 font-mono text-xs break-words whitespace-pre-wrap">
              {item.body}
            </pre>
          )}
        </div>
      )
    case 'tool_result':
      return (
        <div className="min-w-0">
          <p className={cn('font-mono text-xs break-all', item.is_error ? 'text-destructive' : 'text-muted-foreground')}>← {item.tool}{item.is_error ? ' (error)' : ''}: {item.excerpt}</p>
          {item.body !== undefined && (
            <pre className="mt-1 overflow-x-auto rounded-lg bg-muted/60 p-2 font-mono text-xs break-words whitespace-pre-wrap">
              {item.body}
            </pre>
          )}
        </div>
      )
    case 'teaching':
      // FM-27: the engine's kept-tool-call corrective — what the model was
      // taught, in stream order (the chart-3 accent).
      return (
        <p
          data-testid="teaching-line"
          className="rounded-lg border border-chart-3/30 bg-muted/20 p-2 text-xs whitespace-pre-wrap text-muted-foreground"
        >
          <span className="font-mono text-[10px] uppercase tracking-wide text-chart-3">taught</span>{' '}
          {item.body}
        </p>
      )
    case 'session':
      // The CANONICAL boundary marker (the 2026-11-28 ruling) — rendered
      // from the server's session lines / phase.state events, in order.
      return (
        <p
          data-testid="session-boundary"
          className="flex items-baseline gap-2 pt-2 font-mono text-[11px] text-primary/80"
        >
          <span className="h-px flex-1 bg-primary/20" />
          {item.label} · {item.started_at} — fresh context window
          <span className="h-px flex-1 bg-primary/20" />
        </p>
      )
    case 'salvage':
      return (
        <p className="rounded border border-dashed px-2 py-1 font-mono text-xs text-muted-foreground">
          [salvaged partial — audit only] {item.body}
        </p>
      )
    case 'live':
      // The in-flight turn's accumulated tail (increments, server-clamped).
      return (
        <p
          data-testid="live-tail"
          className="rounded-lg border border-dashed border-border/60 bg-muted/20 p-2 text-xs whitespace-pre-wrap text-muted-foreground"
        >
          <span className="mr-1 inline-block size-1.5 animate-pulse rounded-full bg-chart-3 align-middle" />
          {item.body}
        </p>
      )
  }
}

// The briefing/repair transcript (lib/kquest/ui/briefing_transcript.rb's
// page lines, keyed by index). The empty state and the honest omitted count
// render OUTSIDE the scroller (L15 — never silent truncation); the box owns
// the anchor, so the caller hands no refs and no scroll handlers.
export default function TranscriptChat({
  lines,
  omitted,
  emptyText,
  className = 'max-h-[32rem]',
  testId,
  onScroll,
}: {
  lines: TranscriptLine[]
  omitted: number
  emptyText: string
  className?: string
  testId?: string
  onScroll?: (event: UIEvent<HTMLDivElement>) => void
}) {
  if (lines.length === 0) {
    return (
      <p className="text-sm text-muted-foreground" data-testid={testId ? `${testId}-empty` : undefined}>
        {emptyText}
      </p>
    )
  }
  return (
    <>
      <ChatView items={lines.map(toChatItem)} className={className} testId={testId} onScroll={onScroll} />
      {omitted > 0 && (
        <p className="text-xs text-muted-foreground">
          showing the last {lines.length} of {lines.length + omitted} lines.
        </p>
      )}
    </>
  )
}

function toChatItem(line: TranscriptLine, i: number): ChatItem {
  const id = String(i)
  switch (line.kind) {
    case 'operator':
      return { kind: 'operator', id, body: line.body }
    case 'final':
      return { kind: 'agent', id, body: line.body }
    case 'tool_call':
      return { kind: 'tool_call', id, tool: line.tool, excerpt: line.excerpt, body: line.body }
    case 'tool_result':
      return {
        kind: 'tool_result',
        id,
        tool: line.tool,
        excerpt: line.excerpt,
        is_error: line.is_error,
        body: line.body,
      }
    case 'salvage':
      return { kind: 'salvage', id, body: line.body }
  }
}

// The console's agent card (lib/kquest/ui/console_agent_log.rb's page lines,
// keyed by their global seq) with the in-flight `live` tail as the LAST item.
// With no lines the precedence is error > loading > empty — the caller
// passes the state it owns (failed / first-read-in-flight), the box renders
// it OUTSIDE the scroller: the four states, each named, never raw.
export function AgentTranscript({
  lines,
  live,
  loadingText,
  errorText,
  emptyText,
  className,
  testId,
  onScroll,
}: {
  lines: AgentLine[]
  live: AgentLive | null
  loadingText?: string
  errorText?: string
  emptyText?: string
  className?: string
  testId?: string
  onScroll?: (event: UIEvent<HTMLDivElement>) => void
}) {
  if (lines.length === 0 && !live) {
    // the precedence is error > loading > empty; each OUTSIDE the scroller
    if (errorText !== undefined) {
      return (
        <p className="text-sm text-destructive" data-testid={testId ? `${testId}-error` : undefined}>
          {errorText}
        </p>
      )
    }
    if (loadingText !== undefined) {
      return (
        <p className="text-sm text-muted-foreground" data-testid={testId ? `${testId}-loading` : undefined}>
          {loadingText}
        </p>
      )
    }
    if (emptyText !== undefined) {
      return (
        <p className="text-sm text-muted-foreground" data-testid={testId ? `${testId}-empty` : undefined}>
          {emptyText}
        </p>
      )
    }
    return null
  }
  const items = lines.map(toAgentItem)
  if (live) items.push({ kind: 'live', id: 'live', body: live.body })
  return <ChatView items={items} className={className} testId={testId} onScroll={onScroll} />
}

function toAgentItem(line: AgentLine): ChatItem {
  const id = String(line.seq)
  switch (line.kind) {
    case 'session':
      return { kind: 'session', id, label: line.label, started_at: line.started_at }
    case 'thinking':
      return { kind: 'thinking', id, body: line.body }
    case 'assistant':
      return { kind: 'agent', id, body: line.body }
    case 'tool_call':
      return { kind: 'tool_call', id, tool: line.tool, excerpt: line.excerpt }
    case 'tool_result':
      return { kind: 'tool_result', id, tool: line.tool, excerpt: line.excerpt, is_error: line.is_error }
    case 'teaching':
      return { kind: 'teaching', id, body: line.body }
  }
}
