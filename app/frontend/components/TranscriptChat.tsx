import Markdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import { memo, useEffect, useRef, useState, type UIEvent } from 'react'
import { ArrowDownIcon, BrainIcon, CircleAlertIcon, LoaderCircleIcon, TerminalIcon } from 'lucide-react'
import {
  MessageScroller,
  MessageScrollerContent,
  MessageScrollerItem,
  MessageScrollerProvider,
  MessageScrollerViewport,
  useMessageScroller,
  useMessageScrollerScrollable,
} from '@/components/ui/message-scroller'
import { Button } from '@/components/ui/button'
import { Message } from '@/components/ui/message'
import { Bubble, BubbleContent } from '@/components/ui/bubble'
import {
  Trace,
  TraceCollapsible,
  TraceCollapsibleContent,
  TraceCollapsibleTrigger,
  TraceIcon,
  TraceLine,
  TraceTitle,
} from '@/components/ui/trace'
import { CodeBlock, CodeBlockContent, CodeBlockHeader, CodeBlockTitle } from '@/components/ui/code-block'
import { cn } from '@/lib/utils'
import { looksLikeJson, tokenizeJson } from '@/lib/json-tokens'
import type { AgentLine, AgentLive, LiveBlock, TranscriptLine } from '@/types'

// THE SHARED CHAT BOX (I06 Lane B's one rendering law, re-founded on the
// vendored shadcn Chat family — I16, corrected 2026-12-01): ONE rendering
// path (ChatView) renders EVERY chat surface — the briefing/repair
// transcript through the default export, the console's agent card through
// AgentTranscript.
//
// The agent's WORK renders on the shadcn trace family (2026-12-01, the
// operator's ruling that tool calls and thinking are first-class items):
// a thinking block is a reasoning row (open while it streams, shimmering
// "Thinking" — and STAYS OPEN when it resolves to "Thought"; the reader
// may close it, nothing ever closes itself), and a tool call is a tool row
// — "Running source_read(…)" with its arguments while it runs, then
// "Ran …" with input and output as code blocks, open by default; an error
// result reads "Failed …" on the destructive variant. The server-side
// line vocabularies (lib/kquest/ui/briefing_transcript.rb,
// console_agent_log.rb) are frozen and READ, never detected client-side;
// the stream's agent.live frame is the in-flight turn's BLOCKS snapshot
// (thinking / text / tool_call), so thinking streams AS THINKING.
//
// The scroll law is the operator's (ruling b), owned by this box: the view
// follows the live bottom while the reader is at it; ANY upward scroll
// floats the view where the reader left it (no tolerance band, no
// "autoscrolling" window — the vendored primitive's own follow law floats
// only on a wheel event outside its 180 ms window and snaps back inside an
// 80 px band, which is the behavior the operator rejected); scrolling back
// to the bottom re-anchors, and the vendored arrow button is the catch-up
// affordance. Appended lines — including the operator's own turn — never
// yank a floated view.

// The box's presentation items: both server vocabularies map onto THIS one
// shape (keyed by index for the transcript, by seq for the agent log, by
// position for the live blocks), and ChatView is the only renderer of it.
export type ChatItem =
  | { kind: 'operator'; id: string; body: string }
  // the agent's prose (the transcript's `final`, the log's `assistant`, the
  // live text block) — markdown through the one agent-text law; `live`
  // marks the in-flight edge (the pulsing dot)
  | { kind: 'agent'; id: string; body: string; live?: boolean; edge?: boolean }
  // a reasoning row — `live` while the block streams ("Thinking")
  | { kind: 'thinking'; id: string; body: string; live?: boolean; edge?: boolean }
  // a tool row: the call (its name + input) paired with its result when
  // one has arrived (output, is_error); `live` while the call runs
  | {
      kind: 'tool_call'
      id: string
      tool: string
      input?: string
      output?: string
      is_error?: boolean
      live?: boolean
      edge?: boolean
    }
  // a result with no call to pair with (renders as an output-only tool row)
  | { kind: 'tool_result'; id: string; tool: string; excerpt: string; is_error: boolean; body?: string }
  | { kind: 'teaching'; id: string; body: string }
  | { kind: 'session'; id: string; label: string; started_at: string }
  | { kind: 'salvage'; id: string; body: string }

// "At the bottom" for the follow law: within this many pixels of the live
// edge. Small on purpose — the ruling floats on ANY upward scroll; reaching
// the edge re-anchors (a scroll to the end lands exactly on it).
const NEAR_BOTTOM_PX = 4

// The provider runs the structure (items, the end-default on first mount,
// the prepend restore, the catch-up button) with the primitive's OWN
// follow law OFF; FollowScroller owns the law.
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
    <MessageScrollerProvider autoScroll={false} defaultScrollPosition="end">
      <FollowScroller items={items} className={className} testId={testId} onScroll={onScroll} />
    </MessageScrollerProvider>
  )
}

function FollowScroller({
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
  const { scrollToEnd } = useMessageScroller()
  const viewportRef = useRef<HTMLDivElement>(null)
  const contentRef = useRef<HTMLDivElement>(null)
  const following = useRef(true)
  // Where the box last put the view (its own follow scrolls), or null until
  // the first scroll event lands. The reader "moved up" when the view sits
  // ABOVE that position — never inferred from the previous event, which our
  // own programmatic scrolls do not produce in time.
  const anchoredTop = useRef<number | null>(null)

  const isAtBottom = (el: HTMLElement) =>
    el.scrollHeight - el.scrollTop - el.clientHeight <= NEAR_BOTTOM_PX

  // Every scroll event — the reader's or ours: landing at the live edge
  // re-anchors; sitting ABOVE where the box last put the view floats it; any
  // other position (below it — a prepend restore, a smooth catch-up in
  // flight — or the same position with the content grown under it, the
  // classic stick-to-bottom race) keeps the current state.
  const handleScroll = (event: UIEvent<HTMLDivElement>) => {
    const el = event.currentTarget
    if (isAtBottom(el)) {
      following.current = true
    } else if (anchoredTop.current === null || el.scrollTop < anchoredTop.current - 1) {
      following.current = false
    }
    anchoredTop.current = el.scrollTop
    onScroll?.(event)
  }

  // Content growth — appended lines (child-list mutations) AND a growing
  // live block (resize) — follows the live edge only while following; a
  // floated view is left where it is. Two observers, one law: mutations
  // for the appends (the path every environment has), resize for the
  // in-place growth a mutation never reports.
  useEffect(() => {
    const content = contentRef.current
    const viewport = viewportRef.current
    if (!content || !viewport) return
    const follow = () => {
      if (!following.current) return
      scrollToEnd({ behavior: 'auto' })
      anchoredTop.current = viewport.scrollTop
    }
    const mutations = typeof MutationObserver === 'undefined' ? null : new MutationObserver(follow)
    mutations?.observe(content, { childList: true })
    const resize = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(follow)
    resize?.observe(content)
    return () => {
      mutations?.disconnect()
      resize?.disconnect()
    }
  }, [scrollToEnd])

  return (
    <MessageScroller className={cn('p-1', className)}>
      <MessageScrollerViewport
        ref={viewportRef}
        onScroll={handleScroll}
        data-testid={testId ? `${testId}-viewport` : undefined}
      >
        <MessageScrollerContent ref={contentRef} className="gap-2">
          {items.map((item) => (
            <MessageScrollerItem key={item.id} messageId={item.id}>
              <ChatRow item={item} />
            </MessageScrollerItem>
          ))}
        </MessageScrollerContent>
      </MessageScrollerViewport>
      <DelayedScrollToEnd />
    </MessageScroller>
  )
}

// The catch-up affordance, with the operator's delay (2026-12-01): the
// primitive's edge state flickers "end scrollable" for a frame on every
// append while the view is pinned — the follow scroll lands a frame later —
// and the vendored button flashed on each one. This button APPEARS only
// after the view has been away from the edge continuously for a second;
// it hides the moment the view is back. Same shell as the vendored one.
const SCROLL_BUTTON_DELAY_MS = 1_000
function DelayedScrollToEnd() {
  const { scrollToEnd } = useMessageScroller()
  const { end } = useMessageScrollerScrollable()
  const [active, setActive] = useState(false)
  useEffect(() => {
    if (!end) {
      setActive(false)
      return
    }
    const timer = setTimeout(() => setActive(true), SCROLL_BUTTON_DELAY_MS)
    return () => clearTimeout(timer)
  }, [end])
  return (
    <Button
      type="button"
      variant="secondary"
      size="icon-sm"
      data-slot="message-scroller-button"
      data-direction="end"
      data-active={active}
      aria-label="Scroll to end"
      inert={!active}
      tabIndex={active ? 0 : -1}
      onClick={(e) => {
        e.currentTarget.blur()
        scrollToEnd({ behavior: 'smooth' })
      }}
      className={cn(
        'absolute inset-s-1/2 -translate-x-1/2 transition-[translate,scale,opacity] duration-200 data-[active=false]:pointer-events-none data-[active=false]:scale-95 data-[active=false]:opacity-0 data-[active=false]:duration-400 data-[active=false]:ease-[cubic-bezier(0.7,0,0.84,0)] data-[active=true]:translate-y-0 data-[active=true]:scale-100 data-[active=true]:opacity-100 data-[active=true]:ease-[cubic-bezier(0.23,1,0.32,1)] data-[direction=end]:bottom-4 data-[direction=end]:data-[active=false]:translate-y-full rtl:translate-x-1/2'
      )}
    >
      <ArrowDownIcon />
    </Button>
  )
}

// ONE markdown law for everything the agent writes (2026-12-01): the
// reply AND the reasoning render as markdown through the typography plugin,
// with the line-height taken from the plugin's inherited 1.75 to 1.16 (the
// operator: 1.5 was "a bit tighter", 1 "just a little too tight", 1.16 is
// the number) — paragraphs, list items, quotes, headings and inline code
// alike.
// U12 (2026-12-06): MEMMOIZED BY BODY. During a streamed turn every agent.live
// delta re-renders the transcript; the markdown parse is the expensive part,
// and a block's body only changes while THAT block is the live edge. Without
// this memo each chunk re-parses every assistant block in the window (the
// operator's "worse than quadratic" report). The props are primitives, so
// shallow comparison is exact.
export const MarkdownText = memo(function MarkdownText({ body }: { body: string }) {
  return (
    <div className="prose prose-sm dark:prose-invert max-w-none prose-p:leading-[1.16] prose-li:leading-[1.16] prose-blockquote:leading-[1.16] prose-headings:leading-[1.16] prose-code:leading-[1.16]">
      <Markdown remarkPlugins={[remarkGfm]}>{body}</Markdown>
    </div>
  )
})

// JSON highlighting for the tool rows (2026-12-01): keys, numbers,
// literals and punctuation on the `syntax-*` semantic tokens (bright enough
// to read on the code block — the operator found the first cut's ring tone
// and muted/70 "a little too dim"), strings plain. `force` for an
// INPUT (JSON by construction — `JSON.generate(args)`), which highlights
// even while the arguments stream as partial JSON; an OUTPUT highlights
// only when it reads as JSON, else renders plain.
export function JsonCode({ source, force = false }: { source: string; force?: boolean }) {
  if (!force && !looksLikeJson(source)) return <>{source}</>
  const tokens = tokenizeJson(source)
  // ONE child of the code element: the vendored CodeBlockContent lays its
  // `<code>` out as a grid (one CodeBlockLine per row), so loose token
  // spans would each take a row — every token on its own line (the
  // operator, 2026-12-01). One wrapper span = one grid item; the tokens
  // flow inline inside it and wrap with the block.
  return (
    <span data-json="root">
      {tokens.map((t, i) => {
        switch (t.type) {
          case 'key':
            return (
              <span key={i} data-json="key" className="text-syntax-key">
                {t.value}
              </span>
            )
          case 'num':
            return (
              <span key={i} data-json="num" className="text-syntax-number">
                {t.value}
              </span>
            )
          case 'lit':
            return (
              <span key={i} data-json="lit" className="text-syntax-literal italic">
                {t.value}
              </span>
            )
          case 'punct':
            return (
              <span key={i} data-json="punct" className="text-syntax-punct">
                {t.value}
              </span>
            )
          case 'str':
            return (
              <span key={i} data-json="str">
                {t.value}
              </span>
            )
          default:
            return <span key={i}>{t.value}</span>
        }
      })}
    </span>
  )
}

// A reasoning row (shadcn Trace, reasoning pattern): open while it streams
// — status running, the title shimmers — and open when it has resolved;
// nothing ever collapses on resolve (ruling a). The reader may close it.
// The thinking renders as markdown, exactly like the reply (never dimmed
// monospace — the operator, 2026-12-01).
// Shallow props (body/live/testId) — memo keeps resolved thinking rows from
// re-rendering while a later block streams (U12).
const ReasoningRow = memo(function ReasoningRow({ body, live, testId }: { body: string; live: boolean; testId?: string }) {
  return (
    <Trace>
      <TraceCollapsible defaultOpen>
        <TraceCollapsibleTrigger>
          <TraceLine status={live ? 'running' : undefined}>
            <TraceIcon>{live ? <LoaderCircleIcon className="animate-spin" /> : <BrainIcon />}</TraceIcon>
            <TraceTitle>{live ? 'Thinking' : 'Thought'}</TraceTitle>
          </TraceLine>
        </TraceCollapsibleTrigger>
        <TraceCollapsibleContent className="text-foreground" data-testid={testId}>
          <MarkdownText body={body} />
        </TraceCollapsibleContent>
      </TraceCollapsible>
    </Trace>
  )
})

// A tool row (shadcn Trace, tool pattern): "Running <tool>" while the call
// runs; "Ran <tool>" once its result lands, or "Failed <tool>" when the
// result is an error. The input (the call's arguments) and the output
// render as code blocks, open by default — the operator skim-reads them as
// they are produced (ruling a). The title carries the tool NAME only: the
// input block already shows the full arguments (the operator, 2026-12-01).
// Line-height 1.16 on the blocks, like the markdown.
const ToolRow = memo(function ToolRow({
  tool,
  input,
  output,
  isError,
  live,
  testId,
}: {
  tool: string
  input?: string
  output?: string
  isError?: boolean
  live?: boolean
  testId?: string
}) {
  const verb = live ? 'Running' : isError ? 'Failed' : 'Ran'
  return (
    <Trace>
      <TraceCollapsible defaultOpen>
        <TraceCollapsibleTrigger>
          <TraceLine status={live ? 'running' : isError ? 'error' : undefined}>
            <TraceIcon>
              {live ? (
                <LoaderCircleIcon className="animate-spin" />
              ) : isError ? (
                <CircleAlertIcon />
              ) : (
                <TerminalIcon />
              )}
            </TraceIcon>
            <TraceTitle>
              {verb} {tool}
            </TraceTitle>
          </TraceLine>
        </TraceCollapsibleTrigger>
        <TraceCollapsibleContent className="space-y-2">
          {input !== undefined && (
            <CodeBlock size="sm" data-testid={testId}>
              <CodeBlockHeader>
                <CodeBlockTitle>input</CodeBlockTitle>
              </CodeBlockHeader>
              <CodeBlockContent wrap className="leading-[1.16]">
                <JsonCode source={input} force />
              </CodeBlockContent>
            </CodeBlock>
          )}
          {output !== undefined && (
            <CodeBlock size="sm" variant={isError ? 'destructive' : 'default'}>
              <CodeBlockHeader>
                <CodeBlockTitle>{isError ? 'error' : 'output'}</CodeBlockTitle>
              </CodeBlockHeader>
              <CodeBlockContent wrap className="leading-[1.16]">
                <JsonCode source={output} />
              </CodeBlockContent>
            </CodeBlock>
          )}
        </TraceCollapsibleContent>
      </TraceCollapsible>
    </Trace>
  )
})

// One item, one row. The consumer tests' pins: the ` · ` + ` — fresh
// context window` divider, `taught`, the salvaged partial, the live testids.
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
      // agent-text law for the briefing's finals, the log's assistants AND
      // the live text block (the pulsing dot marks the in-flight edge).
      return (
        <Message align="start" data-testid={item.edge ? 'live-tail' : undefined}>
          <Bubble variant="muted">
            <BubbleContent>
              <MarkdownText body={item.body} />
              {item.edge && (
                <span className="inline-block size-1.5 animate-pulse rounded-full bg-chart-3 align-middle" />
              )}
            </BubbleContent>
          </Bubble>
        </Message>
      )
    case 'thinking':
      return <ReasoningRow body={item.body} live={item.live === true} testId={item.edge ? 'live-tail' : undefined} />
    case 'tool_call':
      return (
        <ToolRow
          tool={item.tool}
          input={item.input}
          output={item.output}
          isError={item.is_error}
          live={item.live}
          testId={item.edge ? 'live-tool-input' : undefined}
        />
      )
    case 'tool_result':
      return <ToolRow tool={item.tool} output={item.body ?? item.excerpt} isError={item.is_error} />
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
  }
}

// The pairing law for both vocabularies: a tool_call renders AT ITS
// POSITION with its input and absorbs the result that answers it — the
// first result still unassigned when it arrives (results follow their calls
// in conversation order; a call naming the result's tool is preferred).
// A result that arrives with no call open renders standalone (output only).
type Pairable = { kind: string; tool?: string }
function pairToolResults(lines: Pairable[]): { resultFor: Map<number, number>; absorbed: Set<number> } {
  const resultFor = new Map<number, number>()
  const absorbed = new Set<number>()
  const open: number[] = []
  lines.forEach((line, i) => {
    if (line.kind === 'tool_call') open.push(i)
    else if (line.kind === 'tool_result' && open.length > 0) {
      const match = open.find((c) => lines[c].tool === line.tool) ?? open[0]
      open.splice(open.indexOf(match), 1)
      resultFor.set(match, i)
      absorbed.add(i)
    }
  })
  return { resultFor, absorbed }
}

// The briefing/repair transcript (lib/kquest/ui/briefing_transcript.rb's
// page lines, keyed by index). The empty state and the honest omitted count
// render OUTSIDE the scroller (L15 — never silent truncation); the box owns
// the follow law, so the caller hands no refs and no scroll handlers.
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
      <ChatView items={toChatItems(lines)} className={className} testId={testId} onScroll={onScroll} />
      {omitted > 0 && (
        <p className="text-xs text-muted-foreground">
          showing the last {lines.length} of {lines.length + omitted} lines.
        </p>
      )}
    </>
  )
}

function toChatItems(lines: TranscriptLine[]): ChatItem[] {
  const items: ChatItem[] = []
  const { resultFor, absorbed } = pairToolResults(lines)
  lines.forEach((line, i) => {
    if (absorbed.has(i)) return
    const id = String(i)
    switch (line.kind) {
      case 'operator':
        items.push({ kind: 'operator', id, body: line.body })
        break
      case 'final':
        items.push({ kind: 'agent', id, body: line.body })
        break
      case 'tool_call': {
        const r = resultFor.has(i) ? lines[resultFor.get(i)!] : undefined
        items.push({
          kind: 'tool_call',
          id,
          tool: line.tool,
          input: line.body ?? line.excerpt,
          output: r && r.kind === 'tool_result' ? r.body ?? r.excerpt : undefined,
          is_error: r && r.kind === 'tool_result' ? r.is_error : undefined,
        })
        break
      }
      case 'tool_result':
        items.push({
          kind: 'tool_result',
          id,
          tool: line.tool,
          excerpt: line.excerpt,
          is_error: line.is_error,
          body: line.body,
        })
        break
      case 'salvage':
        items.push({ kind: 'salvage', id, body: line.body })
        break
    }
  })
  return items
}

// The console's agent card (lib/kquest/ui/console_agent_log.rb's page lines,
// keyed by their global seq) with the in-flight turn's BLOCKS as the live
// items after them — a thinking block a reasoning row ("Thinking"), a text
// block the agent bubble in progress, a tool_call block a running tool row.
// The LAST live block is the live edge and carries the `live-tail` testid.
// With no lines and nothing live the precedence is error > loading > empty —
// the caller passes the state it owns (failed / first-read-in-flight), the
// box renders it OUTSIDE the scroller: the four states, each named, never raw.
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
  const items = toAgentItems(lines, live)
  return <ChatView items={items} className={className} testId={testId} onScroll={onScroll} />
}

function toAgentItems(lines: AgentLine[], live: AgentLive | null): ChatItem[] {
  const items: ChatItem[] = []
  const { resultFor, absorbed } = pairToolResults(lines)
  lines.forEach((line, i) => {
    if (absorbed.has(i)) return
    const id = String(line.seq)
    switch (line.kind) {
      case 'session':
        items.push({ kind: 'session', id, label: line.label, started_at: line.started_at })
        break
      case 'thinking':
        items.push({ kind: 'thinking', id, body: line.body })
        break
      case 'assistant':
        items.push({ kind: 'agent', id, body: line.body })
        break
      case 'tool_call': {
        const r = resultFor.has(i) ? lines[resultFor.get(i)!] : undefined
        items.push({
          kind: 'tool_call',
          id,
          tool: line.tool,
          input: line.excerpt,
          output: r && r.kind === 'tool_result' ? r.excerpt : undefined,
          is_error: r && r.kind === 'tool_result' ? r.is_error : undefined,
        })
        break
      }
      case 'tool_result':
        items.push({ kind: 'tool_result', id, tool: line.tool, excerpt: line.excerpt, is_error: line.is_error })
        break
      case 'teaching':
        items.push({ kind: 'teaching', id, body: line.body })
        break
    }
  })
  const blocks = live?.blocks ?? []
  const edge = blocks.length - 1
  blocks.forEach((block: LiveBlock, i) => {
    const id = `live:${i}`
    switch (block.type) {
      case 'thinking':
        items.push({ kind: 'thinking', id, body: block.text, live: true, edge: i === edge })
        break
      case 'text':
        items.push({ kind: 'agent', id, body: block.text, live: true, edge: i === edge })
        break
      case 'tool_call':
        items.push({ kind: 'tool_call', id, tool: block.tool, input: block.arguments, live: true, edge: i === edge })
        break
    }
  })
  return items
}
