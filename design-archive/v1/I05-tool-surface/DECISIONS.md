# I05 — tool-surface: decision records

Numbered records for iteration I05 (tool-surface). Status is DECIDED or
OPERATOR-RULING-NEEDED (with Options + Recommendation); nothing else is
silently decided. Prior law is never edited by this lane; no prior-law
amendment is proposed by this iteration (tools write through existing
I01–I03 schema law; I04's DR-12 amendment is already ratified into the
I01 DDL). DR numbers are this iteration's; prior-law records are always
qualified (e.g. I04 DR-09).

---

## DR-01 — Refusal dialect: rule-id + violation + legal alternative (the teaching refusal structure)

**Status:** DECIDED
**Decision:** Every frozen refusal is ONE line with three parts, in
order: `<RULE-ID>: <what was violated> — <the legal alternative /
canonical form>`. The rule-id is a stable, census-able token (it lands in
`tool_calls.error_class`, so refusal-class metrics and tripwires are
grep-able — ENTRY 7 consumes the census); the violation is named
concretely (the offending value or field, not a bare type check); the
alternative names the legal move, and where shape is the issue carries
the copy-shape example verbatim. Success-side notes mirror the dialect
(coercion note, bare note, cap-continuation note — DESIGN §3.9). No
scolding, no rule without its fix.
**Rationale:** Quest 2's pre-teaching refusals named rules but not
fixes: `supports_new must be a non-empty array of field objects` fired
287 times (class a, 90 sessions, still live at snapshot) because the
caller had passed a JSON-encoded string and the refusal never said so
(`arc-run-20261121T-quest2-failure-taxonomy.md` §1 class a, §verbatim
(a), §3). The composed teaching refusal that finally fired in the
adoption session carried all layers in one line and the agent echoed
the wording 3× afterward — self-teaching visible
(`arc-run-20261121T-quest2-teaching-patch.md` §adoption datum). I04
DR-09's ruling makes the alternative-naming LAW: refusals and caps that
name the legal alternative.
**Alternatives considered:** (a) terse PoC-voice refusals (42–76 ch) —
rejected: "terse to a fault — the one place more bytes (coordinates,
nearest line) would pay" (`2026-11-17-arc-decompose-review.md` §Q8);
(b) free-form prose refusals — rejected: unparseable, uncensus-able,
untestable; (c) error codes with a lookup table the model cannot read —
rejected: the refusal is the teaching surface; the model must be able
to act on it in the next call.

## DR-02 — Coercion write-back boundary: parse once, store the parsed value

**Status:** DECIDED
**Decision:** String-coercion at type boundaries WITH write-back (R-049):
parse ONCE at each complex-type parameter boundary — only Strings whose
stripped form starts `{`/`[` AND parse (`JSON::ParserError` leaves the
value untouched; the refusal voice is unchanged) — every downstream
invariant validates the PARSED value, and the PARSED value is what the
call STORES at every storage site (node creation, fused entries,
node_set writes). Coerced successes carry the frozen teach note
(`coerced <what> — the tool-call layer stringified a complex value;
nest it under fields: to avoid`). Coerce-for-validation-only is
FORBIDDEN (T-COERCE). Split authoring orders are never silently
reassembled; the fused-form DIRECTION is fixed structurally (evidence-
side fusion canonical; claim-side `supports_new` refused with the
inverse named — the descent-observation incident A consumed).
**Rationale:** The cold-verifier bomb: tart's first coercion layer
validated a parsed COPY of a stringified `terminal` and stored the
original String — the creation SUCCEEDED, the raw string reached the
store, and the trusted tier's boundary check died LATE (`bad terminal
type` at the next phase launch). A refusal that fires at a boundary
about a value the model demonstrably sent correctly — or a gate that
dies late on a planted string — is audit pollution with a delayed
fuse (`arc-run-20261121T-quest2-teaching-patch.md` §STRING-COERCION
LAYER live-risk note 1; fixed upstream by the write-back at the storage
boundary, `coerce_field_value` in the current graph.rb with the
phase-117 regression note in-source). kquest makes the fix the spec.
The stringification defect itself is live provider behavior (the
05:09:57–05:11:16 sequence: three burns, then the model restructuring
under `fields:` where the emitter stays native — teaching-patch §class
evidence).
**Alternatives considered:** (a) refuse all stringified complex values —
rejected: refuses provably-correct content; measured cost 3 calls ≈ 50 s
per incident, and the model cannot stop its own emitter; (b)
coerce-for-validation-only (tart's first cut) — rejected: the bomb;
(c) coerce everywhere a String appears — rejected: T6 — a string-rule
field whose VALUE looks like JSON stays a string, stored verbatim
(teaching-patch §T1–T6 battery).

## DR-03 — Container-naming law: one name per concept (fields)

**Status:** DECIDED
**Decision:** One container name per concept (R-050): nested field values
go under `fields:` — the single container name for every tool that
accepts one (node_add, node_set). Flat-at-top-level remains the primary
shape (every key outside the tool's reserved set is a field value); a
key supplied both flat and nested must carry the same value (collision
refusal, frozen). `set:` does not exist in kquest.
**Rationale:** tart's `set:`/`fields:` split — `node_add` nested under
`fields:`, `node_set` under `set:` — was a defect generator living in
the shared repo: the teaching example showed only the flat form, so the
refusal never demonstrated the container it names; quest-2's class-d
`{"op":"node_set","node":"K92","fields":{…}}` refusal was exactly this
confusion (`arc-run-20261121T-quest2-failure-taxonomy.md` §shared-repo
harness defect, class (d) `fields` ×7). The unification (commit 83f1362,
probes P1–P6 green, `/set:` occurrences → 0 in session) is adopted
(`arc-run-20261121T-quest2-teaching-patch.md` §CONTAINER UNIFICATION
LAYER).
**Alternatives considered:** (a) keep two names for backward
compatibility — there is no backward compatibility to keep (D7: no PoC
migration path); (b) flat-only (no container at all) — rejected: the
live recovery path for the stringification defect IS `fields:`-nesting
(the emitter stringifies only top-level complex values), so the
container must exist and be taught by the coercion note.

## DR-04 — Sliced-read defaults: offset/limit values and the slice cap

**Status:** DECIDED (operator ruling 2026-11-22: **A — keep the hard
default for the read_slice line only**, formally amending the I04 DR-09
all-advisory default for this single line; every other budget line stays
advisory-default. The judge-F1 flag question is resolved by this ruling.)
**Decision:** `source_read` takes `offset` (1-based line) and `limit`
(lines), DEFAULT limit 60 lines, hard cap 8,000 chars per slice
(`read_slice_cap_chars`, carried from I04 FM-22); a read that would
exceed the cap — or an unbounded read of a long snapshot — is refused
with the frozen `non-sliced-read` text naming the slice form and the
grep-first pattern. `offset` beyond EOF is refused with the actual line
count and the legal range. Grep-then-slice is the canonical reading
discipline (source_grep locates; source_read extracts); retrieval-first
sits above both (DESIGN §7.3; I04 §7 policy).
**Rationale:** The 78% lesson: corpus file reads were ≈62,260 of a
79,677-token final context (78%) while the entire graph loop was 5.1%;
S1 loaded ~122K chars before its first write; the ONE observed sliced
re-read (limit=20 offset=1, 1.4K chars) "is the pattern that should
have been the default" (`2026-11-17-arc-decompose-review.md` §Q5). I04
adopted the 8,000-char cap as the config default (FM-22); this record
fixes the tool-side values and refusal. The 60-line default mirrors the
PoC's observed `[59]`-style line-range pattern.
**Alternatives considered:** (a) char-based slices instead of lines —
rejected: spans are proven byte-exact against lines the model just SAW;
line slices keep the span-copy discipline local (the anchor is in the
slice you read); (b) advisory-only (never refuse) — rejected: the
refusal IS the teaching (I04 DR-09: advisory lines teach, and the
teaching shape here is the refusal naming the slice form — the line is
config data `{scope: read_slice, value, mode}`, toggleable per the
ruling; mode=hard is the shipped default for this line because its
crossing is silent context blowout, the exact class the lesson is
about); (c) larger default slices — rejected: 8,000 chars ≈ 2K tokens
keeps read→extract interleaving visible to the ContextBudgeter.
**Ruling needed (judge F1):** the I04 DR-09 ruling is ALL-ADVISORY BY
DEFAULT; this record excepted one line without the flag. **Options:**
- **(A) Keep the hard default for read_slice only** (the designer's
  choice + judge's reading of the rationale): a hard slice cap is a
  teaching refusal at the read boundary — the frozen non-sliced-read
  text exists and never destroys anything; crossing it is the silent
  78%-class blowout. Formally amends the I04 DR-09 default for this
  single line; every other line stays advisory-default.
- **(B) Revert to all-advisory default per the ruling:** the line ships
  mode=advisory like all others; the operator flips it hard (likely
  immediately — the frozen refusal then fires only in hard mode; the
  advisory shape is the cap-continuation/echo teaching pattern).
**Recommendation:** (A) — the exception is substantively right (the
refusal is itself the teaching mechanism, not a stop), but it is the
operator's call because the I04 ruling was explicit and recorded.

## DR-05 — Unknown-tool response: in-band error + the session's legal-tools list

**Status:** DECIDED
**Decision:** An unknown tool name finalizes as that call's in-band
error result — the gem's fixed voice `no such tool: <name>` VERBATIM
(the gem contract, never altered) — and the harness APPENDS the
session's legal-tools list so the refusal teaches: `… — this session's
legal tools: <legal-tools>; call one of those (the tool name IS the
operation; there is no op key)`. For subagent sessions the list IS the
profile's restricted surface (DR-06). 3 consecutive unknown-tool calls
escalate to a wedge-guard alert (a stuck model, not a bad call — I04
FM-12's `unknown_tool_alert_at`, default 3).
**Rationale:** One tool per operation (D2) retires tart's `op`-key
dispatch and its defect classes structurally (quest-2 class b: `unknown
op nil` ×38, one assistant message with 5 op-less calls; invented ops ×7
— taxonomy §1 class b, class i) — but the model can still name a
nonexistent tool, so the failure mode needs a teaching shape. The gem
already gives the in-band contract ("nothing executes for it" —
fast-completions `docs/reference/tools.md`); the list-appending is
I04 FM-12's required behavior, frozen here.
**Alternatives considered:** (a) silently ignore unknown tools —
rejected: silent no-ops are the anti-teaching; (b) fuzzy-match the name
to the nearest legal tool and run it — rejected: executing a call the
model did not make is worse than refusing one it did; (c) keep an
`op:`-key dispatch with a legal-op list in the refusal — rejected: the
defect classes above are the evidence against the shape.

## DR-06 — Profile restriction mechanics: registration-is-restriction, no recursion

**Status:** DECIDED
**Decision:** A subagent's tool surface is a NAMED PROFILE — a
config-data restriction of the parent session's registered surface —
and the profile IS the registration: the ToolHarness registers exactly
the profile's tools into the child's `Chat#with_tools`; an unregistered
tool call lands in the unknown-tool path, which teaches with the
profile's own legal list (DR-05). No profile contains `subagent_spawn`
or `subagent_status` (no recursion; one level of nesting). Day-one
profiles are `survey` (read-only: status, mass, node_get, neighbors,
search, list, paths, source_read, source_grep, source_list, retrieve)
and `operator` (the full surface — L13 parity: same tools, same
constraints, same audit; restriction is empty BY DESIGN; one-writer is
the launch gate's job, not the profile's). Profiles are declared per
quest-local config, so a future phase can name a wider profile without
code changes (the I04 DR-08 shape, made normative here).
**Rationale:** Restriction-by-registration is the only shape that cannot
be talked around (prompt-discipline restrictions are the class of law
the PoC repeatedly proved fragile — the dedup search-cap law was blown
through ~8× with the law in context, `arc-run-20261122T-llm-trading-
midarc.md` §4). The band-survey workers that produced the one complete,
intervention-free report needed exactly the survey shape: parallel,
context-free, read-only
(`arc-run-20261122T-quest2-arc-summary.md` §3 item 7). Recursion stays
excluded: spend attribution and deadline accounting stay legible at one
level (I04 DR-08's rationale, consumed).
**Alternatives considered:** (a) full parent surface + prompt
instructions — rejected (the fragile class above); (b) code-defined
per-purpose subsets — rejected: config data survives quest-local law
changes without code edits; (c) nesting to depth 2 — rejected: no
measured need, doubles the wedge/accounting surface (I04 DR-08
alternatives, adopted).

## DR-07 — Dedup-by-construction wiring at node_add (thresholds ruled A)

**Status:** DECIDED (operator ruling 2026-11-22: **A — ship k=5 / cosine ≥ 0.6
defaults + a mandatory recalibration task against the real registry
model as a BLOCKING implementation-arc entry**)
**Ruling note:** the values gate only candidate SURFACING (near-dups never
refuse, never auto-merge): over-surfacing is a teach-note nuisance;
under-surfacing loses the I02 DR-16 growth-slot data. The recalibration
task is a blocking arc entry — k=5/0.6 are provisional until calibrated
against the real registry model (I03 DR-15: synthetic fixtures prove
machinery, never model quality).
**Decision:** Wiring (DECIDED): claim creation (`node_add` label=claim)
runs the I03 dedup candidate check BEFORE the write — exact leg
(canonical-text byte-equality, the `uq_claims_quest_canonical`
normalizer) and near leg (cosine neighbors in the registry's claim
vectors, user-scoped) — and the ANSWER surfaces hub-mapped candidates
with the frozen note (`dedup candidates: [K<m> (near_dup, cosine …)] —
attach evidence to the existing claim or reword if genuinely distinct;
nothing is auto-merged`). An EXACT duplicate is refused (the frozen
`duplicate-label` text names the existing claim — refusal-locates).
Near-dups NEVER refuse (a growth signal, I03 DR-13). This retires the
PoC's search-first model discipline: no SKILL cap law ("one search per
candidate claim; fragment sweeps forbidden") can hold — synthesis blew
through it ~8× with 78 single-word searches, 0 mutations
(`arc-run-20261122T-llm-trading-midarc.md` §4), and the phase-16
SCATTER storm (hundreds of 1–2-word searches, 2 mutations in 7.5 min —
§2) is the earlier evidence class. The check the model cannot skip
replaces the law the model cannot keep.
**Rationale:** The PoC's measured failure mode is not bad dedup intent
but UNENFORCEABLE dedup discipline: the search-cap law sat in context
from the boot read and was still violated ~8× in one phase (78
single-word searches, 0 mutations), and the phase-16 SCATTER storm
(hundreds of 1–2-word searches over the session's OWN claim texts,
2 mutations in 7.5 minutes) is the same class
(`arc-run-20261122T-llm-trading-midarc.md` §4, §2). A tool-side check
is the structural remedy class the PoC repeatedly proved is the only
one that holds (I11's refusal-with-locations, I17's deadlines, I20's
mass floors — all tool/driver-side, all effective where SKILL laws
were not).
**Thresholds (OPERATOR-RULING-NEEDED):** near-leg top-k and similarity
floor are TOOL CONFIG. I03's fixture values (k=5, floor 0.6) are
methodology-limited — calibrated against the deterministic synthetic
fixture encoder, not a real registry model (I03 DR-15). The floor gates
a BEHAVIOR (candidate surfacing) not a hard edge, so a provisional
default is safe; the operator should rule the shipped defaults.
**Options:**
- **(A) Adopt k=5, floor=0.6 as shipped config defaults** with an
  implementation-arc recalibration step against the real registry
  model (bge-m3 via OpenRouter) recorded as a required calibration
  task.
- **(B) Ship config rows with NO default** (per-quest values only) —
  refuses nothing, surfaces nothing until configured; safe but the
  guard is off for every quest that does not set it.
- **(C) Defer the near leg entirely until the arc calibrates** — exact
  leg only (canonical-text byte-equality) day one; loses the
  embeddings-era rationale (I03 DR-13 alternative (c), rejected there).
**Recommendation:** (A). The exact leg is schema law regardless; the
near leg's cost is one vector query per claim creation; a provisional
floor that over-surfaces candidates is a teach-note nuisance, while
under-surfacing loses growth-slot data. Recalibration is a config
change, not a design change.
**Alternatives considered:** (a) auto-refuse near-dups — rejected:
blocking would re-create the merge-gate load I02 DR-16 ruled out
(I03 DR-13 alternative (b)); (b) keep the search-cap SKILL law and add
teaching — rejected on the PoC evidence above; (c) run the check AFTER
the write and warn — rejected: dedup-by-construction means BEFORE
(R-036/I03 D-DUP; an after-the-fact warning re-creates the clone-then-
reconcile shape the exact leg refuses).

## DR-08 — Retrieval tools without model names: the registry is the only path at the tool surface

**Status:** DECIDED
**Decision:** `retrieve` (and every future retrieval surface) takes NO
model parameter: the hybrid legs (dense via the registry's generated
table, PG FTS over `chunks.search_tsv`), RRF fusion (K=60), and
per-user scoping are resolved by kquest behind the registry (I03 G-REG,
DR-01 there). A call that supplies a model field is refused with the
frozen `model-name-refused` text. `usage_events.model` is an audit
echo, never an access path.
**Rationale:** R-054 + I03 law: the registry is the only model path;
no model string in query text (check-coverage greps model strings out
of I03's queries — the same law mechanically). The agent's job is to
name WHAT to find; HOW it is embedded is registry config (register/
retire/A-B without code changes, D4).
**Alternatives considered:** (a) accept-and-ignore a model parameter —
rejected: silent acceptance teaches the wrong shape and invites
model-name smuggling into prompts; (b) expose per-leg weights to the
agent — rejected: RRF fusion weights are config, not agent-tunable
(leg-swap correctness is rank-based and must stay provider-configured).

## DR-09 — Listing/result caps: principled order + caps that teach continuation

**Status:** DECIDED
**Decision:** Every listing/result surface carries a PRINCIPLED ORDER
(id ascending, staging order, mass order — deterministic, L15) and a
CAP whose crossing TEACHES continuation instead of silently truncating:
the frozen cap-continuation note `(capped at <n> rows — resume with
after:"<last-id>"; ordering is principled, never shuffled)`. Shipped
caps (config defaults, tart's proven values adopted): search 20 rows /
120-char snippets, list 50 rows, neighbors 50 aliases, paths depth 128,
source_list 50 rows. Result-size caps for mutation answers ride the
I04 ToolHarness result caps; read tools carry their own.
**Rationale:** L15: "what the agent never saw" is measurable — a cap
with a continuation token keeps the blind spot queryable, never silent.
tart's caps are the measured, exemplary sizes: `status` 65 ch, `search`
60 ch, `node_add` answers 107–413 ch — "no graph op is chatty"
(`2026-11-17-arc-decompose-review.md` §Q8); the ONE observed sliced
re-read shows the slice pattern pays. Caps are config data (I04 DR-09's
per-line shape).
**Alternatives considered:** (a) no caps — rejected: unbounded listings
are the context-blowout class; (b) caps with silent truncation —
rejected: silent truncation is the frozen-index trap's shape (a lagging
view the agent trusts); (c) random or relevance-shuffled listing order
— rejected: principled order is the L15 law and the continuation token
depends on it.

## DR-10 — Tool-call transaction shape: audit row in the mutation transaction

**Status:** DECIDED
**Decision:** Every mutating tool runs its mutation + its `tool_calls`
audit row (args/result VERBATIM — refusals included, `ok`/`error_class`
shape-checked) + the transcript append in ONE transaction: a refused
call writes its refusal as the call's own audit row and NOTHING else; a
successful mutation and its audit row commit together or not at all.
Read tools record their rows outside mutation transactions (nothing to
roll back). The refusal's rule-id (DR-01) is the `error_class` value —
the census surface ENTRY 7 tripwires read.
**Rationale:** I01 §3.15 ruled the shape ("the wrapper writes the row in
the same transaction as the mutation — ENTRY 5 tool harness") and I04
E-AUDIT pinned it to the ToolHarness; this record fixes the tool-side
contract. The PoC's refusal census ran on exactly this verbatim shape
(taxonomy methodology: "read-only parse of all session transcripts" —
in kquest the same census is one query over `tool_calls.error_class`).
L7 falls out: committed mutations survive killed sessions because
there is no in-memory-only state anywhere in the tool path.
**Alternatives considered:** (a) audit rows written after commit —
rejected: a crash between mutation and audit row loses the audit half
of double-entry; (b) audit only mutations, not reads — rejected: L8 is
"every tool call recorded verbatim"; read paths matter for replay and
blind-spot measurement; (c) a separate audit service consuming an event
stream — rejected: same-transactionality is the point (I04 E-AUDIT).

## DR-11 — frontier_file: the reader files an open question beside the chapter whose answer hinges on it (quest restructure stage 2, I19 `settle`)

**Status:** DECIDED (quest restructure stage 2, ENTRY 2 — I19 `settle`,
2026-12-03; stage-2 note `notes/plan-20261202T-stage2-work-phase.md` §2 and
§7 ruling 3 — the architect's reading, no objection on record)
**Decision:** A 26th tool, `frontier_file entry=<K-alias|urn>
beside=<chapter position> reason="<one sentence>"`, joins the `graph` group
of the inventory. It writes exactly three columns of the claim's OPEN
frontier entry — `chapter_id` (the chapter at that position), `chapter_set_by
= 'model'`, `chapter_reason` (the reason) — and nothing else; it never
opens, closes or re-poses an entry and never mints a claim. Six frozen
refusals (the fixture `artifacts/fixtures/frontier_file.md`): `reason-empty`,
`unknown-node` (the eighth byte-identical copy — the ONE node-address seam),
`entry-closed`, `unknown-chapter`, `chapter-retired` (a `further_work` or
`retired` chapter is not asking its question), `already-beside` (the same
chapter; a MOVE to another chapter rewrites the three columns). The call is
session-bearing through the harness like `frontier_add` (the `tool_calls`
audit row in the mutation transaction, DR-10; the one-writer guard). It is
registered on the phase surface `PhaseRunner::OPERATOR_SURFACE` and in the
two censuses (`Tools::INVENTORY`, `Texts::TOOL_NAMES`: 26 tools, 65 refusal
sections). The write funnel and the dual-arm law are untouched.
**Rationale:** Parent plan §6 reframed by the operator's delegation ruling
(2026-12-02, verbatim: *"this is exactly the kind of work i would expect an
llm to be good at and delegate to it"*): whether a chapter's answer hinges
on a question is a judgment a reader performs (K111, Eco — a relation
matters when it is *"exceptional, at least under a certain description"*),
so the model files with a reason and provenance `model`, and the operator
reviews by glance. The anchor-sharing computation stays an operator
cross-check, never a gate. Filed questions are the MAP (K23, K99 — posing is
a by-product of reading for surprise, never a generation step); they become
owed only because the chapter's question derives the queue
(`v_settle_queue` counts open needs with a chapter), never by a computed
promotion.
**Alternatives considered:** (a) a kind picker or a computed promotion from
cosine adjacency — rejected: a gate on a judgment the reader is better
placed to make, and an anchor-sharing score is a cross-check by ruling;
(b) a separate `frontier_move` tool — rejected: one verb, one audit trail
(the rewrite IS the move); (c) letting the tool file a CLOSED entry —
rejected: closed entries are history, and re-posing is `frontier_add`'s
law (I09).

## DR-12 — The typed arguments: `evidence_add` declares a source's independence and a non-support relation; `edge_add` declares the derivation kind (quest restructure stage 2, I20 `corroborate`)

**Status:** DECIDED (quest restructure stage 2, ENTRY 3 — I20 `corroborate`,
2026-12-03; stage-2 plan `notes/plan-20261202T082938Z-quest-restructure-stage2.md`
ENTRY 3; parent plan §4b and §14 "Independence elicitation" — frozen by the
spec: the model proposes, the operator disposes)
**Decision:** Three optional arguments on two existing tools; every
existing canonical call is byte-identical (the fixtures' `### canonical`
blocks are unchanged — the parameters schema teaches the new arguments).
`evidence_add` gains `independence` (independent | derives-from |
same-sphere | unknown) and `independence_of` (a source ref), written on the
CITED source's row with `independence_set_by = 'model'` (an omitted
`independence` never clobbers a declaration), and `relation` (supports —
the default | contradicts | undercuts | explains-away), written on every
edge the call lands — the create path and the attach path (I05 DR-10; the
attach skip-guard reads the call's relation). Five frozen refusals
(`artifacts/fixtures/evidence_add.md`): `independence-unknown`,
`independence-of-required`, `independence-of-forbidden`,
`independence-of-self`, `relation-unknown`; an unresolvable
`independence_of` borrows `source_read`'s frozen `unknown-source` (the
one-copy borrow precedent). `edge_add` gains `kind` (restatement — the
default for a claim's first parent | accumulation | synthesis); an omitted
`kind` keeps the claim's declared kind; a re-declaration rewrites the
claim's rows with `kind_set_by = 'model'`. Three frozen refusals
(`artifacts/fixtures/edge_add.md`): `kind-unknown`, `lines-required`,
`restatement-one-parent`. The dual-arm refusal (`edge_add`'s `dual-arm`) is
untouched. The census: 26 tools, 73 refusal sections.
**Rationale:** K164 — independence must be *"elicited as an explicit typed
per-item field"*; K60 — lines, never copies (I01 DR-25 carries the
warrants). The model is the reader who knows whether a new source is a
second LINE or a second copy; it proposes with provenance and the operator
disposes (the delegation ruling, parent §15).
**Alternatives considered:** (a) a separate `independence_set` tool —
rejected: the judgment belongs to the moment of citation (one verb, one
audit trail); (b) new canonical calls showing the new arguments — rejected:
the canonical blocks are byte-pinned by landed tests; the parameters schema
and the refusal teaching carry the shape; (c) amending `DESIGN.md`'s tool
rows — not needed: the inventory line and each row's description stay
true.

## DR-13 — frontier_close files the note: the two verdict closures carry `closure_note`, the three mechanism closures do not (quest restructure stage 2, I21 `explore-survey`)

**Status:** DECIDED (quest restructure stage 2, ENTRY 4 — I21
`explore-survey`, 2026-12-03; I01 DR-26 (d); parent plan §5; stage-2 note
§7 ruling 12 (d))
**Decision:** `frontier_close`'s `closure_type` enum grows from three
mechanism closures (`fetch | internal | refusal` — how the need was
resolved, byte-identical to the landed behavior and the default `internal`)
to five with the two VERDICT closures a light pass writes when it files a
three-valued note: `undetermined` (graded likely / possible — recorded with
its grade, not settled) and `not-checkable` (not-diagnostic — K75's entry
gate). A new optional `closure_note` carries the note (the grade, what was
found and what was not — the K235 discipline). Three NEW frozen refusals in
the fixture (`artifacts/fixtures/frontier_close.md`, one `REFUSAL:` line
each): `closure-note-required` (a verdict closure without a note, or with a
blank one — a filed note with no note is no filed note), `closure-note-forbidden`
(a mechanism closure with a note — it would violate the biconditional
`ck_frontier_closure_note`; refused in-band, never a DB CHECK 500), and
`closure-type-unknown` (a type outside the five — the schema's enum is the
registry's teaching, not a gate: the harness validates no enum, the I20
`relation-unknown` precedent; the tool refuses before the write). The
closure-violation law (L6 — a close may not leave the claim satisfying
nothing) applies to a verdict close exactly as to a mechanism close: a
light pass that would orphan a claim leaves the question open (settle work).
The call stays session-bearing through the harness (DR-10); the write
funnel and the dual-arm law are untouched. Census: 26 tools, 76 refusal
sections (73 + 3).
**Rationale:** The output of a light pass is a grade, not a verdict (K148:
the failure *"says nothing for or against its authenticity"*; the battery
*"TERMINATES IN AN ASYMMETRIC, THREE-VALUED DECISION RULE, NOT IN PROOF"*);
the filed note is a NEED closure, never a claim — a question graded
not-diagnostic is a recorded result, so it closes with its reason, exactly
as `residual-uncertainty` closes a claim (the settle text's own move).
**Alternatives considered:** (a) a note on the open entry (no closure) —
rejected: a note with no closure type has no law (the open row carries no
closure), and the queue predicate would keep owing it; (b) stripping a
stray note silently for mechanism closures — rejected: a silent drop lies
about what the model said; (c) a parallel `frontier_note` tool — rejected:
the plan's own direction ("extend, never a parallel vocabulary").

## DR-14 — `frontier_file`'s fields named for what they accept (`claim`,
`chapter_position`); `retrieve` stops advertising its two
refused-for-any-value fields; `report_draft` parses the house version label
and refuses `version-not-draft` (the stage-2 live observation on quest
58020251)

**Status:** DECIDED (operator ruling, 2026-12-03, verbatim: *"`beside` is a
bad name for a field that accepts a chapter position -- it should be
chapter_position… for the tool schemas, we should name the input fields
according to what they accept. i.e. entry is ambiguous k_ordinal=… is not. we
should go over all the tools' surface area and look for problems like this."*
— confirmed inline 2026-12-04: *"i think we wanted to change the tool call
parameter from `beside=<chapter position>` to a version that named what it
wants, e.g. `chapter_position=<chapter position>`"*; the observation is
recorded in the space note
`notes/note-20261204T0317Z-stage2-live-observation-skeleton-and-tool-naming.md`
§5–§6; worked inline after the quest paused — never mid-quest, a running
session's schema is its own).

**Decision:** (1) `frontier_file`'s two fields are renamed: `entry` → `claim`
(it accepts a claim alias/URN — the tool then finds that claim's OPEN entry;
the old name said what the tool does, not what the field takes; `frontier_add`
and `frontier_close` already use `claim`) and `beside` → `chapter_position`
(it accepts a chapter position, 1, 2, …). Carried identically in the tool's
schema and reads, the fixture's canonical call and its `unknown-chapter`
template ("chapter_position= takes a chapter position"), the five task-text
rows that embed the example (I01 DR-28 (3)), the eleven test call sites, and
the anchor-sharing script's column header. Historical `tool_calls.args` keep
the old names — history, never rewritten.

(2) `retrieve` no longer ADVERTISES `model` or `quest` in its schema. Both are
refused for ANY value (`model-name-refused`, T-NOMODEL / I03 G-REG at the
tool; `quest-param-refused`, H8 — the uuid-shaped parameter is RETIRED) and
advertising them is a trap: the synthesis model passed `"model": "local"` on
58020251 because the schema invited it, and was refused. The refusals stay as
the catch for a hallucinated field; `fields.rb` RESERVED still lists both so
the keys reach `execute` to be refused there. Audit v1's row "`quest` →
`quest_id`" was wrong: the parameter is retired, not misnamed — the right act
is to stop advertising it.

(3) `report_draft` parses the house version label — `v1` and `1` both name
sequence 1 — and an explicit version is never CREATED: it must name a bound
version (refused `version-frozen`, as before) or THIS session's unbound draft
by its sequence number; anything else is the NEW frozen refusal
`version-not-draft` (one `REFUSAL:` line in
`artifacts/fixtures/report_draft.md`), refused before any write (L5). The
incident: the synthesis model's first two writes passed `version: "v1"` — the
house vocabulary's label — on a session with no draft yet; `"v1".to_i` is 0,
so no bound target was found, `draft_version(create: false)` returned nil, and
`read_body(nil)` raised NoMethodError (19:52:24 and 19:52:49) — the witness
inventory and the I-1/I-2/I-3 flags, the most doctrine-rich prose of the run,
were lost and rewritten smaller. The same line also hid a bound `v1` from the
frozen refusal. And before this DR an explicit version naming a sequence other
than the session's draft wrote onto the session's latest unbound draft under
the wrong name; that path now refuses.

**Rationale:** no parameter on any tool carries a `description` — the model
learns what a field accepts only from the canonical example, the task text and
the refusals, so the FIELD NAME is the only contract (the operator's ruling
C). `beside` and `entry` bit on the first fresh quest for exactly that reason,
and the five task-text rows embed the example — renaming after the vocabulary
plan would have amended them twice. A parameter refused for every value has
exactly one honest advertisement: none. A crash is never a teaching: the nil
draft is now the tool's own refusal, in the fixture's voice, and the answer
tells the model where writes land.

**Alternatives considered:** (a) keep `beside` in the task texts now and
rename after the vocabulary plan — rejected: two logged instrument changes for
one fix. (b) fold `version: "v1"` silently onto the session's draft —
rejected: honest for a fresh session (the draft IS v1-to-be) but a silent
mismatch whenever the draft's sequence differs; the tool refuses instead and
names the draft as the target. (c) a new refusal for `retrieve`'s retired
fields — unnecessary: the refusals exist; only the invitation is removed. (d)
rename `retrieve.quest` → `quest_id` per audit v1 — rejected: the parameter is
retired (H8). (e) take the whole audit inline — rejected: `node` → `claim`,
`edge_add`'s `type`/`kind`, `evidence_add`'s `supports` pair, `source_read`'s
`chunk`, `subagent_spawn`'s `band`, `src` → `source` and parameter
`description`s touch many fixtures at once and want a census-pinned iteration;
this DR takes only the two tools that bit on the first fresh quest.

**Consequences declared:** the rename is breaking for anything that still
sends `entry`/`beside`: the harness's blank-param teaching line now names
`claim:"K<n>"`, and a call with the old keys is refused `unknown-node` with
the composed locate "(no claim in the call …)". `frontier_file_test` pins the
names and the chapter-before-entry order; `retrieve_test` pins the advertised
property set (`cross_quest kinds limit query`); `report_draft_test` pins the
new refusal byte-matched, `v1` on a bound version → `version-frozen`, `v1`
naming this session's unbound draft, and the sequence-mismatch refusal with
nothing written. The census is 26 tools / 77 refusal sections (76 + 1);
`check-fixtures.sh` passes. The rest of the audit stays with the tool-surface
vocabulary plan (I05's next DR).

---

## DR-15 — `report_bind`'s two ordinal refusals carry the PLACE: a named
`%{section}` slot on both frozen lines, the stray `)` and the empty-corpus
range fixed (the two fresh quests' unbindable reports — I02 DR-19's
instrument)

**Status:** DECIDED (architect spec, I23 `citation-index` — ENTRY 0 of the
plan `notes/plan-20261204T213039Z-skeleton-driven-build.md`; the operator's
ruling 2026-12-04 ~22:11Z on the spec's escalation that these refusal
TEMPLATES are runtime-parsed from this directory while the entry's bounds
excluded it, verbatim: *"a -- widen the touch set in all cases / b -- agree /
c -- i) keep, ii) keep"* — (a) widens the touch set to this fixture and this
record; (b) agrees the declared-amendment shape for the existing tests; (c)
keeps both refusal additions I02 DR-19 lands. A slot is named for what it
accepts — DR-14's law.)

**Decision:** (1) The two frozen refusal lines of
`artifacts/fixtures/report_bind.md` — `ordinal-unbound` and `import-unmarked`
— gain the named slot `%{section}`, rendered as `first appears %{section}`
right after the marker: its value is the located place of the offending
token, `in section "<key>"` (the nearest `## ` heading at or before the
token's first occurrence — `report_draft`'s own section line), with a clause
when that key is written more than once (`report_draft` appends a re-write,
it never replaces) and one clause, never silence, when the store cannot
attribute the token (`Kquest::Queries::ReportBinding.located` — I02 DR-19
Decision 2 (c)). `report_bind` passes `section:` beside `ordinal:`,
`corpus:` and `imports:`. (2) The `ordinal-unbound` line's stray `)` after
"by staging order" is gone; the clause reads *"— the quest's staged corpus
%{corpus} and the import manifest %{imports}"* (the line had opened no
parenthesis). (3) The line's `%{corpus}` value at an EMPTY index — where the
landed text read *"holds 0 sources (ordinals 1..0)"* and then *"cite inside
that range"* — says `holds 0 sources (none staged in this quest yet — stage
or fetch a source before citing)`: the cause and the next step, the
never-raw law (I15). A NON-EMPTY index keeps the landed bytes exactly
(`holds N sources (ordinals 1..N)`). (4) The fixture's description says the
index is the quest's STAGED corpus — every role, staging order — and the
`hash-transcription` line's *"citations are local ordinals [^n]"* becomes
*"citations are corpus ordinals [^n] (the source's C<n> staging ordinal in
source_list)"*: the codebook's one vocabulary for `[^n]` (I02 DR-19
Decision 3 — the synthesis task text says the same).

**Rationale:** the refusals are the model's ONLY window into a failed bind,
and every line is this fixture — `Kquest::Tools::Texts` parses the
`REFUSAL:` lines at runtime and `Tools::Base#refuse` raises the rendered
line as the whole message. Two fresh quests' syntheses died on the two lines
as they stood: the crypto synthesis took nine `IMPORT-UNMARKED` refusals
against an EMPTY index (the R-003 residue I02 DR-19 removes), re-wrote all
six chapters twice into an append-only draft and reasoned, verbatim: *"I
can't list report sections with available tools."* The refusal is the listing
it asked for — a place the writer can find. Composing the place into the
`%{ordinal}` slot was the in-bounds default; the operator ruled the cleaner
instrument in: a slot named for what it accepts. The plural of a one-source
corpus (*"holds 1 sources"*) is left as landed — the ruling's amendment shape
freezes every other slot byte-identical; it is named for the backlog.

**Alternatives considered:** (a) compose the place into the `%{ordinal}`
slot's value (the `blank_param_locate` precedent) — rejected by the ruling:
a located value in a slot named for the token is a workaround where a proper
fix needs one widened path; (b) a third refusal class (`section-unbound`,
`empty-corpus`) — rejected: the class must say what is true, and what is
true is that the marker does not resolve (`ordinal-unbound`); the cause and
the place are slot values, and a new class is a new census row the model
must learn for no new fact; (c) fix the plural too — rejected here, kept for
the backlog: the declared-amendment ruling freezes every non-place slot.

**Consequences declared:** the refusal census is unchanged — **26 tools / 77
refusal sections** (`check-fixtures.sh` PASS): the two sections keep their
one `REFUSAL:` and one `EVIDENCE:` line. Three existing tests are amended,
one hunk each: `test/tools/report_bind_test.rb`'s two byte-match refusals
gain the `section:` slot and its `planted:` pin (class and every other slot
byte-identical) and `test/tools/texts_test.rb`'s frozen-line spot check
names the new token. I06's, I07's and I08's `check-coverage.sh` prior-law
immutability tripwires read THIS directory's drift in-lane (this file and
the fixture) beside I02's — RED by construction until the commit lands;
GREEN on the integrated tree is the driver's post-integrate step. ENTRY 1's
I05 decision is **DR-16**, not DR-15.

## DR-16 — the map made readable: `frontier_list`, the skeleton in every
prompt, `frontier_add chapter_position=`, and the codebook's ONE vocabulary
(filing is the PROMOTION from map to queue — quest restructure stage 2, the
skeleton-driven build's ENTRY 1)

**Status:** DECIDED (architect spec, I24 `map-visibility` — ENTRY 1 of the
plan `notes/plan-20261204T213039Z-skeleton-driven-build.md`; the operator's
rulings 2026-12-04, verbatim: *"agree -- settle should be able to file; it's
the honest shape"* and, on the names, *"agreed"*; the stage-2 note's ruling
(C) — a field is named for what it accepts, DR-14's law; the phase-surface
path was widened into the entry's touch set under the operator's standing
ruling of 2026-12-04, *"a -- widen the touch set in all cases"*).

**Decision:** (1) A 27th tool, `frontier_list [after=<K-alias>]
[filed=<true|false>]` — the frontier LISTING: every OPEN frontier question
of the quest in the `v_frontier_open` order (mass desc, entry_id), one line
each — `K<n> <need> (u<uncertainty> r<relevance> mass<m>) [beside ch.N
"<title>" | unfiled]` — capped at `ui.listing_cap.frontier` with the list
tool's cap note (the K-cursor) plus the honest `(+N more)`. `filed=` filters
(`true`: the questions filed beside a chapter — the queue's needs; `false`:
the unfiled map; omitted: both). The cursor refuses through the ONE cursor
law (list's frozen `invalid-cursor` line, borrowed — no second copy); a
`filed` that is not a JSON boolean is refused `filed-invalid`, the tool's
ONE owned refusal section; an empty listing says what is empty and its next
step — never the silent empty string. The name is the one the models
invented — four sessions across two fresh quests, and the arc-run's
`unknown op "frontier_list"` ×7 before them (DESIGN §2) — rename-free,
named for what it does. It rides the phase surface
(`PhaseRunner::OPERATOR_SURFACE` gains the one name — the `frontier_file`
precedent, DR-11; pinned the same way). (2) `frontier_add
chapter_position=<N>` (optional) and `reason=` (optional): pose-and-file in
ONE call — the entry is opened ALREADY FILED beside the chapter whose answer
hinges on it, carrying the three columns `frontier_file` writes
(`chapter_id`, `chapter_set_by "model"`, `chapter_reason` — the reason, or
the sentence `posed beside chapter N`); the chapter is resolved and
validated BEFORE the write in the `frontier_file` order (`unknown-chapter`,
then `chapter-retired` — byte-identical lines in `frontier_add.md`, pinned
against `frontier_file.md`); omitted, the row is unfiled exactly as before;
the re-add / duplicate-need laws and the conflict triage are untouched.
(3) THE SKELETON IN EVERY PROMPT: `PhaseContract#topic_text` renders the
`chapters` TABLE under the topic questions for every kind (every prompt is
assembled through the one method) — `CHAPTER N — "<title>"`, with
` (further_work)` / ` (retired)` when the chapter is not active, and
`CHAPTERS: none seeded` for a quest with no chapter rows — never silence.
(4) SETTLE SEES THE MAP: `boundary_state`'s `settle` branch renders
`MAP (unfiled, N): …` beside the SETTLE QUEUE — read through
`SettleQueue#unfiled`, the SAME reader's complement (`chapter_id IS NULL`),
mass order, the same cap and the honest overflow, `none unfiled` when empty;
`v_settle_queue` and `SettleQueue#count` are unchanged — the unfiled are NOT
owed, they become owed when filed. No other kind's prompt carries the line.
(5) THE CODEBOOK, one vocabulary everywhere: filing is the PROMOTION from
map to queue — a filed question is owed by its chapter's next work round
(the next settle round in the settle row); the unfiled are the map. Five
task-text rows are amended (`system-preamble`, `settle`, `corroborate`,
`explore`, `survey`) with the provenance logging the instrument change
(truth quest K69): the contradiction *"filed questions are the map — do not
work them"* is gone; the settle row says *close what's filed; file what you
find; pose a new question only when a chapter's answer hinges on it* —
*"never build the queue"* is gone (*"never re-pose a closed need"* stays);
both filing forms are named (`frontier_add … chapter_position=`, the
one-call form; `frontier_file`, the file-an-existing-one form);
`frontier_file.rb`'s header and the fixture's description carry the same
law; `list`'s `UNKNOWN-LABEL` line names `frontier_list` as the route for
open questions; `retrieve`'s empty result renders the frozen `### answer:
no-matches` segment (the `source_grep` zero-matches law, I15) with the
call's own kinds located. No schema, no transition, no migration.

**Rationale:** three gaps, four sessions deep (the plan's Standing context,
finding 2 and the codebook contradiction). (i) Nothing enumerated the
frontier: no registered tool read `frontier_entries` but the three writers;
decompose r2 (`bad8363e…`) emitted `frontier_list` as a tool call, then
`list {"label":"frontier"}` (UNKNOWN-LABEL), then `retrieve
kinds=["frontier_need"]` three times — `ok=true`, content `""`. The cause,
recorded: needs ride the dense leg ONLY (`RetrieveHybrid#dense_leg` has no
FTS arm for them) and their embeddings are written by embed jobs
`frontier_add` never mints (0 of 13 and 0 of 15 needs embedded on the two
fresh quests), so the join was empty and `hits.map {…}.join("\n")` rendered
the empty string as success — a broken-tool reading. (ii) No prompt listed
the skeleton: `TOPIC_QUESTIONS 1..N` never said chapter N = question N;
decompose r1 believed *"no chapters yet"* nineteen minutes after six
existed. (iii) The preamble, the settle row and `frontier_file.rb`'s header
all said *"filed questions are the map — do not work them"* while
`SettleQueue#needs` IS the filed set (`chapter_id IS NOT NULL`): settle r1
resolved it in the only direction the text allows (*"That suggests the 10
open frontier entries are all filed map entries (not workable needs)"*) and
made zero writes in four sessions; the crypto quest's fifteen unfiled needs
(mass 231 — its most substantive questions) were invisible to the one phase
that could file them. The prompt is the codebook (K69): the model follows
the text over the code, so the text must say what the code does — and the
map must be LISTABLE, by the name the model already reaches for.

**Alternatives considered:** (a) extend `list` with `label=frontier` —
rejected: `list`'s labels address node tables with another line law and
cursor; two routes to one reading is the duplication the
one-tool-per-operation law (D2) forbids, and the model's own name was
`frontier_list`. (b) repair the `frontier_need` retrieval path here (mint
the need embed job at `frontier_add`) — deferred to the BACKLOG: a pipeline
change outside this entry; the cause is recorded, the honest render is in.
(c) leave `frontier_list` registered but off the phase surface (the plan's
literal bounds) — rejected: a tool absent from `OPERATOR_SURFACE` is
refused `no such tool` in a phase — a dead instrument frozen against the
entry's objective; the one-name widening touches no transition, guard
variable or boundary. (d) a second `MAP` line for `corroborate` — rejected:
the plan scopes the line to `settle` (ruling (4)); depth's filing habit is
ENTRY 3's decompose-row change. (e) home the codebook record in I01 (a
DR-30, the DR-28/DR-29 task-text precedent) — rejected for ONE home: the
change is driven by this surface's instruments (the tool, the parameter,
the listing) and the rows are their users; I01's file stays untouched.
(f) a schema flag or a computed promotion for filing — rejected: no schema
(this entry changes none); the promotion is a reading of `chapter_id`.
(g) a second copy of the chapter refusals' lines — rejected for the two
NEW sections: every refusal class a tool raises lives in its OWN fixture
(the `unknown-node` copies' precedent), byte-pinned against
`frontier_file`'s.

**Consequences declared:** the refusal census moves **26 tools / 77 refusal
sections → 27 tools / 80 refusal sections** (+ the second `### answer:`
segment) — `check-fixtures.sh` PASS; `DESIGN.md`'s tools block and table
carry the 27th row. Three existing tests are amended, one hunk each:
`test/tools/registry_test.rb` (the ordered inventory), `test/tools/texts_test.rb`
(the census), `test/engine/tool_failure_rig_test.rb` (the routes-table
exclusion — `frontier_list` rides the DEFAULT failure route like
`frontier_file`; the engine table is frozen). I06's, I07's and I08's
`check-coverage.sh` prior-law immutability tripwires read THIS directory's
drift in-lane — RED by construction until the commit lands; GREEN on the
integrated tree is the driver's post-integrate step. The chapter resolution
now has two sites (`frontier_file`, `frontier_add`): ENTRY 2 copies it into
`claim_add` by extracting the ONE helper there (the `find_node!` precedent)
— never a third copy. The seeds' `operator` subagent profile
(`OPERATOR_TOOLS`, which already lacked `frontier_file`) and the ladder's
`OPERATOR_SURFACE` are untouched — a spawned operator-profile subagent can
neither list nor file the map (BACKLOG). The live DB's five config rows
move only at the operator's post-landing `db seed` (snapshot before and
after — exactly five rows change) and the falcon host needs its restart
(the fixture is parsed at runtime).

## DR-17 — `chapter_build` is the 28th tool (a frozen fixture) and `claim_add` learns `chapter_position=` — the tool surface of ruling B′ (I01 DR-30)

**Status:** DECIDED (architect spec, I25 `build-provenance` — ENTRY 2 of the plan `notes/plan-20261204T213039Z-skeleton-driven-build.md`; the operator's ruling 2026-12-04, verbatim: *"i do think we should amend the B ruling and actually do all three options: α, β, and γ. we can leave the existing quests in their current state until all of this lands."*; the combinator ruling (2) — OR; the names ruling (6) — *"agreed"*: `chapter_build chapter_position=<N> note=<one sentence>`, `claim_add chapter_position=<N>`).

**Decision:** (1) `chapter_build` takes a FROZEN FIXTURE (`fixtures/chapter_build.md`), not the `topic_questions` in-code shape: unlike the briefing-only `agenda_stage` / `topic_questions`, it is a WORK-PHASE write tool the phase models call every round, and every work-phase tool's refusal texts are runtime-parsed from its fixture (`Kquest::Tools::Texts`) — the census (`check-fixtures.sh`), the `TOOL_FAILURE_ROUTES` keying and the `tool_failure_rig_test` exclusion list all read the census names. The census is therefore **28 tools / 85 refusal sections / 2 answer segments** (27 / 80 / 2 before): `chapter_build.md` owns three sections — `note-empty` (teaching: even "the staged sources were silent" is an honest note), `unknown-chapter`, `chapter-retired` (both REFUSAL lines BYTE-IDENTICAL to `frontier_file.md`'s — every class a tool raises lives in its own fixture, the I24 ruling (d)); `claim_add.md` gains the same two sections byte-identical, and a SECOND canonical call carrying `chapter_position: 3` (the built-for variant). (2) `claim_add chapter_position=` is a STRUCTURAL key: `Fields::RESERVED["claim_add"]` is `%w[chapter_position]` (empty before); `LEGAL_FIELDS["claim"]` is unchanged (`text terminal`) — a structural key is never a claim field value. (3) `chapter_build` rides the phase surface: `PhaseRunner::OPERATOR_SURFACE` gains exactly `chapter_build` — the one-hunk append the I24 judge ruled within bounds for `frontier_list` and required ENTRY 2 to declare and gate in its OWN freeze (BACKLOG D27 (5) — the operator's confirm/countermand stays open). (4) `chapter_build` rides the DEFAULT tool-failure route (`tool_failure_rig_test.rb`'s exclusion list gains its name — the frozen engine's `TOOL_FAILURE_ROUTES` is untouched). (5) The chapter resolution is ONE helper at the third site: `CreationCommon#resolve_chapter!(tool, args)` — the `find_node!` precedent, called by `claim_add` and `chapter_build`; the two landed copies (`frontier_file.rb`, `frontier_add.rb#resolve_chapter!`) are out of this entry's bounds and are re-homed by a later entry (BACKLOG) — never a third copy.

**Rationale:** A registered tool absent from `OPERATOR_SURFACE` is refused `no such tool` in every phase session (I24's finding); a census name the engine's routes table does not key breaks the frozen rig test unless it rides the default route (the I24 exclusion-list precedent); a fixture-less work-phase tool would put refusal prose in code, against the I14 one-source law.

**Alternatives considered:** rejected — the `topic_questions` in-code shape (no fixture): right for briefing-only tools whose texts are few and teaching-only, wrong for a work-phase tool the census and the failure routes read. A `chapter_build`-worded unknown-chapter / chapter-retired line: the house shape is the byte-identical copy (I24 (d)). The helper inside `frontier_add.rb`: must-not-touch for this entry; `CreationCommon` is the shared-write-tool home.

**Consequences declared:** `check-fixtures.sh` PASS at 28 / 85 / 2; `registry_test.rb` pins the 28-name inventory (one amended hunk); `texts_test.rb` pins 28 and 85 (two amended hunks, one per number — the I24 shape); `tool_failure_rig_test.rb`'s exclusion list is `%w[harness frontier_file frontier_list chapter_build]` (one amended hunk); NEW `test/tools/chapter_build_test.rb` pins the write, the idempotent re-declare, the three refusals, the status line and the phase surface; NEW `test/tools/claim_add_chapter_test.rb` pins `claim_add` both ways and the refusals BEFORE any write. The I06–I08 `check-coverage.sh` tripwires are RED in-lane on the I01 and I05 drift lines (the judge records; GREEN on the integrated tree is the driver's post-integrate step). The live DB's config rows do not move (no task-text row changes here); the falcon host needs its restart after the migration lands (the fixture is parsed at runtime).

