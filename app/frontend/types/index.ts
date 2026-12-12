// Shared inertia props (config/providers/inertia.rb): the auth identity carried
// by the session and the flash bucket. Page-local props live with their pages.
export type FlashData = {
  notice?: string
  alert?: string
}

export type User = {
  id: number
  username: string
  avatar_url: string | null
}

// The shell's dynamic Quests rail (lib/kquest/ui/sidebar_quests.rb): the
// operator's non-archived quests, newest activity first, capped — the
// sidebar's live quest list.
export type SidebarQuest = {
  id: string
  topic: string
  state: 'active' | 'paused' | 'complete' | 'stopped' | 'archived'
  // The I11 standby marker (quests.awaiting_inference_since): the derived
  // "waiting for inference since X" signal — a MARKER, never a lifecycle
  // state. Absent/null for quests not parked behind the inference thread.
  awaiting_inference_since?: string | null
}

export type SidebarQuests = {
  quests: SidebarQuest[]
  total: number
}

export type SharedProps = {
  current_user: User | null
  flash: FlashData
  // Enabled OAuth providers (settings.oauth_providers) — the header renders
  // one sign-in door per provider; absent = the github-only default.
  oauth_providers?: string[]
  sidebar_quests?: SidebarQuests | null
}

// ── the read surfaces' page-local prop vocabulary (I16 Parts 1–9) ──────────

// The L15 capped-listing result: when requested > cap the page surfaces
// "showing N of M" (never silent truncation).
export type CappedListing<T> = {
  rows: T[]
  requested: number
  cap: number
  existed: number
}

export type MetricsSample = { labels: Record<string, string>; value: number }
export type MetricsFamily = {
  name: string
  help: string
  type: string
  samples: MetricsSample[]
}

export type QuestRow = {
  id: string
  topic: string
  state: string
  provenance_kind?: string
  created_at?: string
  // The quest's θ — the shape of attention (depth | balanced | breadth;
  // quests.theta, NOT NULL DEFAULT 'balanced' since I47 `theta-replaces-mode`)
  // — carried WITH who set it and why (BRIEF §6 L5), plus `stop`
  // (scope-complete | churn), the terminus axis (BRIEF §6 L6). Optional here
  // like provenance_kind: the quest page's action (quest_show) always sends
  // them and its header line renders them; the capped listings (dashboard,
  // alerts) do not select them.
  theta?: string
  theta_set_by?: string
  theta_reason?: string | null
  stop?: string
  // The I11 standby marker (quests.awaiting_inference_since): the derived
  // "waiting for inference since X" signal — a MARKER, never a lifecycle
  // state. Absent/null for quests not parked behind the inference thread.
  awaiting_inference_since?: string | null
  web_call_budget?: number
  token_budget?: number
  spend_budget_usd?: string
  process_config?: Record<string, unknown>
  model_config?: Record<string, unknown>
}

export type LifecycleEvent = {
  id: string
  from_state: string
  to_state: string
  actor: string
  occurred_at: string
  note: string | null
}

export type SessionRow = {
  id: string
  mode: string
  driver: string
  model: string
  started_at: string
  ended_at: string | null
}

export type PhaseRow = {
  id: string
  kind: string
  round_no: number
  attempt_no: number
  state: string
  started_at: string | null
  ended_at: string | null
}

export type OverhangRow = { surface: string; overhang: number; capped_requests: number }

export type FireSet = {
  predicate: string
  listing: CappedListing<Record<string, unknown>>
}

// ── the steering console + briefing prop vocabulary (I17 Parts 1–3) ───────

// One I08 §5.1 runtime-decision menu — presented, never enforced: NO option
// carries a default/pick/timeout flag (the shape law), the evidence ECHOES
// config (the crossed stop_rules row, the budget columns) — never literals.
export type MenuOption = { id: string; label: string }
export type MenuRow = {
  id: string
  trigger: Record<string, unknown>
  options: MenuOption[]
  evidence: Record<string, unknown>
  routing?: boolean
}
export type LadderPassRow = {
  id: string
  model: string
  rung: string
  serving_stack: string
  passed_at: string
  evidence_ref: string
  passed_by: string
}
export type StopRuleRow = {
  rule_id: string
  scope: string
  metric: string
  default: string
  operator: string
  action: string
  config_key: string
  // The quest's EFFECTIVE values (I68 `router-cutover` AC15): the ONE
  // builder's State at the latest boundary phase — value/threshold ride as
  // the landed fixed-point strings (numeric columns; null = the 0 = OFF
  // budget line's threshold), mode is the landed precedence's mode.
  value: string | null
  threshold: string | null
  mode: string | null
}
export type MuteRow = { key: string; text_value: string | null; provenance: string }
// `sessions.purpose` — the DOOR that opened the session, and therefore the
// CONTRACT that serves it (I51 `briefing-pen`, migration 38, BRIEF §6 L10; note
// §2.10): the closed four-value vocabulary `ck_sessions_purpose` admits. The
// runner serves by it and never by `quests.state`, so a page that wants to say
// WHICH conversation is live reads this cell and nothing else. Optional here
// because only the briefing page's prop carries it today (the console's
// `session_props` is byte-preserved — `slices/quest/**` is not this lane's).
export type SessionPurpose = 'phase' | 'briefing' | 'repair' | 'operator_write'
export type OperatorSessionRow = {
  id: string
  model: string
  started_at: string
  phase_id: string
  purpose?: SessionPurpose
}

// The I06 RepairSession boundary preview (Lane A's ONE dry-run reader,
// PhaseRunner#preview_boundary — the frozen cross-lane interface; the doors
// and the panel consume exactly these keys):
//   zeros        — the three-zeros sweep's values
//   zeros_ok     — all three hold
//   crossed_rules — every stop-rule crossing (value/threshold/operator/mode)
//   firing_rule  — the first ROUTEABLE hard crossing, nil when none
//   transition   — the matched phase_transitions row (ordinal/to_phase), nil
//                  when no row matches the event
//   verdict      — green ⟺ zeros_ok AND no firing rule AND a matched row
//   failing      — the failing check's name + its rendered values
export type BoundaryZeros = {
  bare_claims: number
  unreferenced: number
  dual_arm_claims: number
}
export type BoundaryFailingCheck = 'three_zeros' | 'stop_rule' | 'no_transition'
export type RepairPreview = {
  zeros: BoundaryZeros
  zeros_ok: boolean
  crossed_rules: Array<Record<string, unknown>>
  firing_rule: Record<string, unknown> | null
  transition: Record<string, unknown> | null
  verdict: 'green' | 'red'
  failing: { check: BoundaryFailingCheck; values: string } | null
}

// The console's snapshot rail (2026-11-27 UI revamp): server-truth load
// state — L10 budget derivations + knowledge counts + latest phase. The
// live stream updates these client-side from the load values.
export type ConsoleSnapshot = {
  web_calls_used: number
  web_call_budget: number
  tokens_used: number
  token_budget: number
  spend_used_usd: string
  spend_budget_usd: string
  // The four token legs (U16) — cumulative display totals; the budget line
  // above is the SR-03 sum of the four billed legs.
  token_legs: {
    input_tokens: number
    output_tokens: number
    cache_read_tokens: number
    cache_write_tokens: number
    reasoning_tokens: number
    cost_usd: string
  }
  // The hidden caps that bound a quest (U16): the per-session turn backstop
  // and SR-01's phase cap, with the phases launched so far.
  caps: { turns: number; phases: number; phases_used: number }
  claims: number
  evidence: number
  bare_claims: number
  unreferenced: number
  dual_arm_claims: number
  frontier_open: number
  frontier_mass: number
  decompose_remaining: number
  phase: {
    kind: string
    round_no: number
    attempt_no: number
    state: string
    started_at: string | null
    session_id: string | null
    session_started_at: string | null
    model: string | null
    turns: number
    tool_calls: number
    context_tokens: number | null
    context_window: number | null
  } | null
}

export type ConsoleProps = {
  quest: QuestRow
  snapshot: ConsoleSnapshot
  menus: MenuRow[]
  alert_param?: string | null
  ladder_passes: CappedListing<LadderPassRow>
  // THE PRINTED TABLE (I68 D11): the routing law AS CODE, served through the
  // SAME renderer `rake routing:table` runs — ordinal order is the listing's
  // ordering; the page renders it with an ordering and a cap (BRIEF §6 L17).
  routing_table: string
  stop_rules: StopRuleRow[]
  // The re-open door's server props (I47): the quest's θ and the work kind
  // its BAND mints — OperatorWrite.reopen_kind_for reads the one band table,
  // so the page never picks a kind (an off-dial θ yields a nil kind and the
  // control says so).
  reopen: { theta: string; kind: string | null }
  lifecycle: CappedListing<LifecycleEvent>
  mutes: CappedListing<MuteRow>
  session: OperatorSessionRow | null
  // The I06 RepairSession panel (computed ONLY for an open session — the
  // panel renders under the console then; the preview DOOR is its live
  // refresh):
  session_transcript?: { lines: TranscriptLine[]; omitted: number }
  repair_preview?: RepairPreview | null
  // THE PROPOSALS (I59 `rivals` §S1.6): the staged rows, the ONE count, the
  // honest `more` and the console's one disposal door. Optional so a payload
  // without it renders "0 proposed" — the block is rendered in every quest
  // state and is NOT a steering control (the disablement law does not reach
  // it).
  proposals?: ProposalsPayload
  // THE COVERAGE GROUP (I65 `ladder-assembly` §S2.9/D11): the ONE payload,
  // rendered in the knowledge block and derived nowhere. Optional so a
  // payload without it (an older cached page, an error props shape) renders
  // the group's absent state instead of crashing on `undefined`.
  coverage?: Coverage
  stream_url: string
  view_url: string
  briefing_url: string
}

export type AgendaRow = { id: string; urn: string; title: string; added_at: string }

// The I18 chat transcript's page lines (the reader's mapping —
// lib/kquest/ui/briefing_transcript.rb): the ledger blob's landed line types
// mapped to the four frozen kinds + the marked salvage (audit-only).
export type TranscriptLine =
  | { kind: 'operator'; body: string }
  | { kind: 'final'; body: string }
  // `body` rides ONLY when the payload exceeded the excerpt clamp
  // (server law: absent = excerpt IS the whole payload) — the chat renders
  // it as the tool row's input/output code block, expanded. The blob keeps
  // verbatim bytes either way; the clamp notes itself when it fires.
  | { kind: 'tool_call'; tool: string; excerpt: string; body?: string }
  | { kind: 'tool_result'; tool: string; excerpt: string; is_error: boolean; body?: string }
  | { kind: 'salvage'; body: string; marked: boolean }

// The agent pane's line shape (lib/kquest/ui/console_agent_log.rb): every
// line carries a stable global seq — the pane's identity, its scroll-up
// cursor, and its GC boundary. ONE definition, shared by the Console page
// and the chat module's agent entry (the one-rendering-law's type half).
export type AgentLine =
  | { kind: 'session'; label: string; started_at: string; seq: number }
  | { kind: 'thinking'; body: string; seq: number }
  | { kind: 'assistant'; body: string; seq: number }
  | { kind: 'tool_call'; tool: string; excerpt: string; seq: number }
  | { kind: 'tool_result'; tool: string; excerpt: string; is_error: boolean; seq: number }
  | { kind: 'teaching'; body: string; seq: number }

// The in-flight turn's BLOCKS — the streaming edge (2026-12-01). The pane's
// live STATE is the turn's blocks in order: thinking, text and tool calls
// (name + the arguments as streamed) — so the pane streams thinking AS
// THINKING (an open reasoning row) and a call AS A CALL (a running tool
// row), never one jumbled tail.
//
// Each agent.live frame on the wire is a PER-DELTA INCREMENT (the
// operator's ruling: pass every engine event straight through — the ~1/s
// coalescing read as a jarring chunk per second): `delta` carries exactly
// the op that event produced. The pane ACCUMULATES the ops into the blocks
// (AGENTS.md: increments accumulate). A `tool_call` op with `append: true`
// extends the last call's arguments; any other op appends to the last block
// of its type or opens a new one. The windowed read's `live` is the same
// state as a snapshot (`blocks`) — the truth layer, which may replace.
export type LiveBlock =
  | { type: 'thinking'; text: string }
  | { type: 'text'; text: string }
  | { type: 'tool_call'; tool: string; arguments: string }
export type LiveOp =
  | { type: 'thinking'; text: string }
  | { type: 'text'; text: string }
  | { type: 'tool_call'; tool: string; arguments: string; append?: boolean }
export type AgentLive = { kind: 'live'; blocks: LiveBlock[] }

// The live blocks' display bounds. Text blocks are NOT clamped: a long
// thinking block keeps its whole text as it streams (the operator,
// 2026-12-01: "text falls off the top of long thinking blocks, but it
// should not expire off the top" — the old 4,000-char tail clamp did
// exactly that). A call's arguments keep the head up to LIVE_ARGS_CAP — the
// same bound the server applies to the persisted line.
export const LIVE_ARGS_CAP = 4_000

export function applyLiveOps(prev: AgentLive | null, ops: LiveOp[]): AgentLive {
  const blocks: LiveBlock[] = prev ? prev.blocks.map((b) => ({ ...b })) : []
  const last = () => blocks[blocks.length - 1]
  for (const op of ops) {
    if (op.type === 'tool_call') {
      const l = last()
      if (op.append && l && l.type === 'tool_call') {
        l.arguments = (l.arguments + op.arguments).slice(0, LIVE_ARGS_CAP)
      } else {
        blocks.push({ type: 'tool_call', tool: op.tool, arguments: op.arguments.slice(0, LIVE_ARGS_CAP) })
      }
      continue
    }
    const l = last()
    if (l && l.type !== 'tool_call' && l.type === op.type) {
      l.text = l.text + op.text
    } else {
      blocks.push(op.type === 'thinking' ? { type: 'thinking', text: op.text } : { type: 'text', text: op.text })
    }
  }
  return { kind: 'live', blocks }
}

// A still-`enqueued` operator turn (the open session's service order — the
// worker consumes ORDER BY seq).
export type QueuedTurn = { id: string; seq: number; body: string; created_at: string }
// (the CLOSED sessions' banked leftovers ride the same row shape as unsent —
// same fields, different state; I20 Part 7).

// The I18 CHAT page (the §8 amendment — replaced the I17 staging forms): the
// agenda list and the agenda_staged gate state ride in AS CONTEXT, never as
// forms; the conversation replays from the ledger blob (tail-capped, honest
// omitted count) and the still-enqueued turns render as queued.
//
// I51 `briefing-pen` makes the page the PEN's surface (Spec §S5.2/§S5.3):
// `skeleton` is the ONE `ContractedOutline` payload the Report tab and the
// frontier panel already mount (the same object, one `call` per request) and
// `terminus` is `Queries::BriefingState#terminus` — the derived state and the
// Finalize preconditions, composed from the SAME read the door refuses on, so
// the page renders the server's words instead of guessing. `topic_questions`
// is GONE from this type: the flat chapter-text list it carried was the
// skeleton's stand-in, and the skeleton now arrives as the artefact itself
// (the Ruby prop stays served, unread — Spec D9's recorded follow-up).
export type BriefingProps = {
  quest: { id: string; topic: string; state: string }
  session: OperatorSessionRow | null
  agenda: CappedListing<AgendaRow>
  agenda_staged: boolean
  topic: string
  transcript: { lines: TranscriptLine[]; omitted: number }
  queued: QueuedTurn[]
  unsent: QueuedTurn[]
  binding_phase_id: string | null
  binding_phase: string | null
  // the one outline payload (its `staged` rows included) — the same value the
  // Report tab and the frontier panel render
  skeleton: Outline
  // the briefing's derived state and its terminus (§S1.4) — `can_finalize` and
  // `finalize_refusal` come from the door's own four preconditions
  terminus: BriefingTerminus
  // the ONE blind-spot payload (I59 `rivals` §S1.5), read over this page's one
  // outline — optional so an older payload renders no line (the page invents
  // no number)
  blind_spot?: BlindSpot
  stream_url: string
  console_url: string
  view_url: string
}

// `Queries::BriefingState#terminus` (§S1.4), field for field: the briefing's
// DERIVED state from its one reader. `can_finalize`/`finalize_refusal` are
// composed from the same four preconditions `OperatorWrite.finalize_briefing!`
// raises on, so the page renders the door's own words beside a button it
// disables on the server's verdict — never on a count of anything.
//
// `staged`/`accepted` are nil when the caller passed no `outline:` (a reader
// that did not compute the payload gets no number it did not read); the
// briefing action always passes it. `budget` is the quest's three budget lines
// with the unit each one already carries: `web_calls` = provider web calls,
// `tokens` = tokens, `spend_usd` = US dollars. The page names them; it does not
// convert, divide or extrapolate them.
export type BriefingTerminus = {
  finalized: boolean
  finalized_at: string | null
  finalized_session_id: string | null
  open_session: { id: string; purpose: SessionPurpose; started_at: string } | null
  build_begun: boolean
  awaiting: boolean
  staged: number | null
  accepted: number | null
  budget: { web_calls: number | null; tokens: number | null; spend_usd: number | null }
  can_finalize: boolean
  finalize_refusal: string | null
  // the FROZEN sentences (the I49 `LABELS` posture): what Finalize is, and what a
  // staged count can never mean
  label: { terminus: string; signal: string }
}

// ── the grade view (quest restructure stage 2, I22 `report-view`) ──────────

// A claim's GRADE — Kquest::Queries::ClaimGrade's vocabulary (the one reader
// of the graph); the words themselves ride the server's vocabulary prop
// (Kquest::Ui::ClaimGrades), never the page.
export type ClaimGrade =
  | 'established' | 'independent-attested' | 'single-source' | 'circular'
  | 'synthesis' | 'residual' | 'open'

export type GradeCounts = Record<ClaimGrade, number>

export type GradeWord = { grade: ClaimGrade; label: string; reading: string }

// A rival span: a non-`supports` edge on the claim (contradicts / undercuts /
// explains-away) — the rival set, named where it exists.
export type RivalSpan = {
  relation: string
  evidence_id: string
  reading: string
  source_id: string
  byte_start: number
  byte_end: number
}

// A warrant span: one evidence row bearing on the sampled claim — its own
// (`via: 'own'`) or a terminal leaf's (`via: 'K<n>'`) — with the byte
// coordinates the serve route slices.
export type WarrantSpan = {
  evidence_id: string
  relation: string
  reading: string
  source_id: string
  source_urn: string
  byte_start: number
  byte_end: number
  snapshot_byte_count: number
  via: string
}

export type SampledClaim = {
  claim_id: string
  quest_seq: number
  text: string
  grade: ClaimGrade
  terminal_type: string | null
  kind: string | null
  channels: number
  sources: number
  leaf_channels: number
  own_channels: number
  rivals: number
  rival_set: RivalSpan[]
  path_closed: boolean
  derived_arm: boolean
  cosine: number | null
  why: string
  spans: WarrantSpan[]
  spans_total: number
  spans_more: number
}

export type ViewChapter = {
  id: string
  position: number
  title: string
  state: 'active' | 'further_work' | 'retired'
  warranted: number
  sampled: number
  rows: SampledClaim[]
  grades: GradeCounts
}

export type ReportView = {
  vocabulary: GradeWord[]
  voice: string
  totals: GradeCounts
  claims: number
  chapters: ViewChapter[]
  default_tab: 'report' | 'view'
}

// ── THE FROZEN ARTIFACTS (I55 `frozen-artifact`; Spec §S6/§S10) ────────────

// THE QUEST'S PROMISE — `Kquest::Queries::ReportBaseline`'s prop, field for
// field. `present: false` is a NAMED absence, never a missing key and never an
// empty object: `reason` says which rung of the ladder fired and `sentence` is
// the server's frozen sentence for it (rendered verbatim — the page words
// nothing). Present carries the row's identity, the composed `kq:` URI and the
// download door for the `v000-baseline-…` artifact.
export type Baseline = {
  present: boolean
  reason: 'not_finalized' | 'pre_artifact' | 'missing_object' | null
  sentence: string | null
  id: string | null
  uri: string | null
  download_url: string | null
  created_at: string | null
}

// A PAST VERSION'S OUTLINE, read FROM ITS ARTIFACT (`Kquest::Queries::FrozenOutline`,
// §S6): the four arms and nothing else. `draft` (a draft carries prose),
// `missing_object` (the bytes are gone), `pre_artifact` (bound before the region
// existed) — or the payload itself, the same shape the live tab renders through
// the same `components/Outline.tsx`, with the reader's frozen `label` sentences
// re-attached. The page derives nothing: `outline` is exactly what the artifact said.
export type BoundOutline = {
  version_seq: number
  present: boolean
  reason: 'draft' | 'missing_object' | 'pre_artifact' | null
  sentence: string | null
  outline: Outline | null
}

// THE REPORT PAGE'S FRAME (I65-R16) — `Kquest::Queries::ReportFrame`'s prop,
// field for field: the STANDING version's honesty-frame REGION, sliced from its
// own artifact by the ONE server reader — the bytes between the frame markers,
// EXCLUSIVE, the markers never travelling to the page (the ONE markdown law
// renders an HTML comment as escaped text). `present: false` is a NAMED
// absence, never a missing key: `reason` says which rung fired (`draft`,
// `missing_object`, `pre_artifact`) and `sentence` is the server's frozen
// sentence for it, rendered verbatim — the page words nothing and slices
// nothing. Nil on the wire when no version stands.
export type ReportFrame = {
  version_seq: number
  present: boolean
  reason: 'draft' | 'missing_object' | 'pre_artifact' | null
  sentence: string | null
  markdown: string | null
}

// THE NAMED DIFFERENCE between the promise and the live outline
// (`ReportBaseline.promise_vs_now`, §S10): compared by CHAPTER TITLE on the
// server, with the sentence that says so. `identical` is both lists empty — the
// page never compares anything itself.
export type PromiseDelta = {
  appeared: string[]
  retired: string[]
  identical: boolean
  sentence: string
}

// ── THE CONTRACTED OUTLINE (I49 `contracted-outline`; BRIEF §3, §6 L22) ────

// Kquest::Queries::ContractedOutline's payload (§S1.3), field for field: the
// question tree with every unary chain contracted to its deepest question —
// ONE reader, recomputed at read time and handed to BOTH pages as the same
// value (report_show.rb / frontier_index.rb call it once each on the same
// connection, and the surfaces test asserts they are JSON-equal). This file
// is a TRANSCRIPTION of the Ruby, not a design: when the two disagree, the
// Ruby is right. Nothing here is derived on the page — the address, the
// level, the partition, θ and the counts are the server's, and the `label`
// sentences are the server's words, rendered verbatim.
export type OutlineTheta = {
  // θ is the shape of attention: the three values Theta::THETAS admits.
  value: 'depth' | 'balanced' | 'breadth'
  set_by: 'operator' | 'model'
  reason: string | null
  // whose row HOLDS the value: this section's own chapter override, or the quest's
  set_on: 'chapter' | 'quest'
  // false only for a CHAPTER section whose own row carries the override; every
  // question section is inherited (there is no per-question θ column, and
  // I49 adds none)
  inherited: boolean
}

export type OutlineChainStep = {
  // the Q the tools address — the section's contracted run, root→deepest
  question_seq: number
  state: 'open' | 'closed'
  depth: number
  // the edge that created this question; nil at the run's head (a FILING, not a stance)
  expansion_kind: 'aspect' | 'refinement' | 'rival' | null
}

export type OutlineSection = {
  // the dotted positional ADDRESS ("2.1.3") — never a heading level: `level`
  // is derived by the server and carried separately, and `level` is what
  // indents the row (§S3)
  address: string
  level: number
  parent_address: string | null
  kind: 'chapter' | 'question'
  // a chapter's own title, or the surviving question's `need`
  title: string
  // the branch's ROOT chapter — every section of a branch names it
  chapter: { position: number; title: string; state: 'active' | 'further_work' | 'retired' }
  // the contracted run, root→deepest; [] for a chapter section
  chain: OutlineChainStep[]
  // the question-graph PROXY for per-section acceptance (label.coverage says
  // which signal it is and who owns the real thing)
  section: 'settled' | 'partial' | 'fresh'
  open: number
  closed: number
  theta: OutlineTheta
  // CHAPTERS ONLY (§S5.3): the effective association × v_path_status tally —
  // a claim attaches to a chapter, never to a question, so a question section
  // carries none
  warrant: { claims: number; terminal: number; path_closed: number; open: number } | null
}

export type OutlineTotals = {
  // over the WHOLE outline, not the capped array — so `more` cannot disagree
  sections: number
  settled: number
  partial: number
  fresh: number
  owed: number
  with_content: number
  out_of_scope: number
}

// The FROZEN sentences (§S5.5): the server says the words, the page detects
// nothing. Each names its number's signal and, where the number is a proxy,
// who owns the real thing — so the page cannot render a number without its
// limit.
export type OutlineLabels = {
  sections: string
  coverage: string
  warrant: string
  map: string
}

// A staged row is a CHAPTER (the landed shape, `kind` optional so landed
// literals without the key read as chapters) or a QUESTION (I59 `rivals`
// §S1.6: addressed by `question=Q<n>` on the dispose door, its parent edge,
// its inherited θ, its stance and its staging cell) — narrow on `kind`
// before reading either arm's own cells.
export type OutlineStagedChapterRow = {
  kind?: 'chapter'
  position: number
  title: string
  intent: string | null
  // the row's own `chapters.state` — `proposed`, and nothing else: every other
  // state is compiled into `sections` by the reader
  state: 'proposed'
  // the stance — how the row stands to what it was cut from — or nil when the
  // proposer recorded none (the three columns are all-or-nothing)
  expansion: { kind: 'aspect' | 'refinement' | 'rival'; set_by: 'model' | 'operator'; reason: string } | null
  theta?: OutlineTheta
  staged?: { phase: string | null; at: string | null }
}

export type OutlineStagedQuestionRow = {
  kind: 'question'
  question_seq: number
  need: string
  state: 'proposed'
  // filed beside a chapter (`chapter`) or under a question (`parent`) or
  // neither (a map root)
  on_map: boolean
  parent: { question_seq: number; need: string } | null
  chapter: { position: number; title: string } | null
  // the BRANCH's resolved cell — the root chapter's, or the quest's for a map
  // root — inherited, said so
  theta: OutlineTheta
  expansion: { kind: 'aspect' | 'refinement' | 'rival'; set_by: 'model' | 'operator'; reason: string } | null
  staged: { phase: string | null; at: string | null }
}

export type OutlineStagedRow = OutlineStagedChapterRow | OutlineStagedQuestionRow

// `Queries::BlindSpot#call` (I59 §S1.5) — the ONE blind-spot payload, read
// whole and derived at read time; the pages render its cells and compute
// nothing.
export type BlindSpot = {
  quest_id: string
  quest: { questions: number; without_rival: number; considered: number }
  sections: { address: string; kind: 'chapter' | 'question'; questions: number; without_rival: number }[]
  map: { questions: number; without_rival: number }
  whole_document: boolean
  label: string
}

// `console_index.rb`'s `proposals` (I59 §S1.6): the staged rows from the ONE
// read, the count from the ONE count reader (I56), the honest `more`, and the
// console's one disposal door.
export type ProposalsPayload = {
  staged: OutlineStagedRow[]
  more: number
  total: number
  door: string
}

// ─── THE ONE COVERAGE PAYLOAD (I65 `ladder-assembly` §S2.1/§S2.9/D11) ─────
// The server's accepted coverage reading, read whole by the ONE reader and
// rendered verbatim by the surfaces; a page computes nothing over it (I49's
// rule: one reader, many presentations). Every key below is the payload's
// own — measured from the wire at the lane's base (PHASE 0 Q2), never
// invented here.

// One promised section's row: `state` is the payload's own word (the reader's
// precedence: accepted > bound > drafted > undrafted; retired = the promise
// names it and the live outline does not), `escalated` rides beside the
// state — never folded into it.
export type CoverageSection = {
  address: string
  chapter: string
  title: string
  state: 'accepted' | 'bound' | 'drafted' | 'undrafted' | 'retired'
  escalated: boolean
  revision: number | null
  open_defects: number
}

// One chapter's grouping: θ with its provenance (R4 — render `set_by`,
// `reason`, `inherited` as the payload states them), the chapter's own
// pair of promised and accepted counts, and its escalated sections' ADDRESSES.
export type CoverageChapter = {
  address: string
  position: number
  title: string
  theta: string
  set_by: string
  reason: string | null
  inherited: boolean
  promised: number
  accepted: number
  escalated: string[]
  sections: CoverageSection[]
}

export type CoverageOpenQuestion = {
  address: string
  title: string
  open: number
  questions: string[]
}

export type Coverage = {
  quest_id: string
  // `baseline` = the promise (v000) is the denominator; `live` = no baseline
  // yet and the live outline stands as the promise — stated, never a silent
  // zero
  denominator: 'baseline' | 'live'
  baseline: { id: string; sha256: string } | null
  promised: number
  promised_chapters: number
  accepted: number
  coverage: number
  percent: number
  drafted: number
  bound: number
  undrafted: number
  retired: number
  escalated: number
  appeared: string[]
  unplaced: number
  unplaced_keys: string[]
  unplaced_more: number
  // chapter-keyed drafts, counted SEPARATELY from the one number (R3)
  chapter_drafts: { accepted: number; drafted: number }
  map: { open: number }
  open_questions: CoverageOpenQuestion[]
  open_questions_more: number
  chapters: CoverageChapter[]
  cap: number
}

// `frontier_index.rb`'s `section_states` (I65 §S2.9/D11): the SAME payload's
// rows as {address => {state, escalated}} — QUESTION addresses only (a
// chapter is the grouping, never a badge). The badge word is the payload's:
// the state verbatim, or `escalated` where the flag stands (the binder's own
// frontier-line vocabulary).
export type SectionState = {
  state: 'accepted' | 'bound' | 'drafted' | 'undrafted' | 'retired'
  escalated: boolean
}

export type Outline = {
  quest_id: string
  // the cap actually applied (ContractedOutline::OUTLINE_CAP): `sections` is
  // the pre-order document truncated to it
  cap: number
  sections: OutlineSection[]
  // sections NOT shown — honest, never silent (L15)
  more: number
  totals: OutlineTotals
  // A STAGED ROW IS NOT A SECTION (§S5.1, note §2.8): the `proposed` chapters in
  // `position` order, beside the document — every other cell above is unchanged
  // by their existence. Optional in this transcription, not in the payload: the
  // reader always sends the key (an empty list is `[]`), but two landed
  // fixtures (Reports/Show.outline.test.tsx, Frontier/Index.outline.test.tsx) build
  // `Outline` literals and are outside I51's fence, so the key is additive here
  // and a consumer reads `?? []`. The surfaces that predate I51 ignore it.
  staged?: OutlineStagedRow[]
  // open questions whose branch stands beside no chapter: the MAP (BRIEF §3),
  // never a section and never owed
  map: { open: number }
  label: OutlineLabels
}

// The serve route's JSON (GET /quests/:id/graph/evidence/:evidence_id/span —
// Graph::Actions::EvidenceSpan): the cited snapshot byte range, byte-pinned.
export type EvidenceSpan = {
  evidence_id: string
  source_urn: string
  byte_start: number
  byte_end: number
  reading: string
  snapshot_byte_count: number
  cited_text: string
  verified: boolean
}
