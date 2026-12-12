# I05 — tool-surface: DESIGN
> Second edition — re-baselined 2026-12-06 from the November ratification; the first edition is archived, byte-identical, at `design-archive/v1/I05-tool-surface/` (not required reading).
> This document restates the first edition and its 17 decision records under BRIEF v2.
> Every section names its sources.
> Where this document and the machine disagree, the machine wins.

I05 owns the agent-facing tool surface: the registered tools and the surfaces they
ride, their canonical calls and frozen refusal texts, the fixture census those texts
live in, the teaching grammar and the coercion boundary that shape every call, the
status-is-gate parity law, and the harness dispatch contract's texts. Design output
here is CONTRACT, not prose: the refusal and canonical texts are frozen fixture
bytes that the runtime parses (`Kquest::Tools::Texts`) and the implementation arc's
tests pin verbatim. The first edition was ratified 2026-11-22/23 and amended through
2026-12-05 by seventeen decision records (DR-01…DR-17); this second edition folds
those records in, states the surface as the machine now runs it, and records what
was retired under the project brief's supersession ledger (BRIEF §9) in
[§5](#5-retired--superseded). The re-baseline
record is DR-18.

## 1. What this component is for

The tool surface is the only door: the agent has no shell and no arbitrary code
execution — only the registered tool surface, with egress only through
`web_search` / `web_fetch` (BRIEF §8, containment by construction). Everything the
agent does to a quest's graph, corpus, map or report passes through a registered
tool whose canonical call, refusal texts and success notes are frozen here as
parseable fixtures; every refusal names the violated rule and the legal alternative
(the teaching refusal, BRIEF §7's enforced ladder); every mutating call lands its
mutation, its audit row and its transcript entry in one transaction.

In scope: the tool inventory and the census of frozen texts; the teaching stack as
normative spec (canonical calls in descriptions, the refusal dialect, stray-hints,
legal-fields lists, the frozen success notes); string coercion with write-back;
status = gate parity (1:1, both directions); refusal-locates; subagent
restricted-tool profiles; budget enforcement at the tool boundary; the tool-time law
catalog (T-CALL … T-NOTRAW); the traceability rows R-047…R-055.

Out of scope, each by subject: the schema and law views every tool writes through
([I01 §1](../I01-core-model/DESIGN.md#1-what-this-component-is-for)); the report version chain and the binding pass's storage law
([I02 §2.6](../I02-cross-quest/DESIGN.md#26-citation-binding--the-deterministic-index-and-the-staging-ordinal)); the
retrieval pipeline and the embedding registry behind `retrieve`
([I03 §2.6](../I03-retrieval/DESIGN.md#26-hybrid-retrieval--two-legs-rank-fusion-one-scope-law)); the loop
mechanics, wedge guards and failure-mode taxonomy the harness implements (I04);
phase contracts, gate wiring, stop rules and the never-reportless finisher
([I06 §1](../I06-quest-process/DESIGN.md#1-what-this-component-is-for));
tripwire enforcement
([I07 §2.5](../I07-assurance/DESIGN.md#25-the-thirteen-predicates-signal-only)); app wiring, named query objects and SSE/UI (I08). Where
this document states a fact of another component's law, it cites it.

**Sources:** v1 DESIGN §1, §2; BRIEF §8; DR-01.

## 2. The design

**Sources:** v1 DESIGN §2, §7; DR-17; DR-18; BRIEF §8.

### 2.1 The surface as it stands — the registry and the census

The registry is `Kquest::Tools::TOOL_CLASSES` (`lib/kquest/tools.rb`): 29 registered
tools, each name mapped to its class. `Kquest::Tools.build` constructs one tool bound
to the session's tenancy and raises a typed `KeyError` for any other name — "census
names are not callable; the legal surface is the registered list" — and
`Kquest::Tools.registry` filters the census name `harness` when instantiating a
surface. A tool absent from a session's registered surface is refused in the
unknown-tool path (§2.8): the registration IS the restriction.

The fixture census is a census of fixture headers, not of registered tools. Under
`artifacts/fixtures/` there are 28 fixture files — 27 tool fixtures plus the
`harness` dispatch contract, a census name that is not a callable tool — carrying 85
refusal sections and 2 answer segments (the frozen zero-match answers of
`source_grep` and `retrieve`). `Tools::INVENTORY` (`lib/kquest/tools.rb`) and
`Texts::TOOL_NAMES` (`lib/kquest/tools/texts.rb`) are the same ordered 28 census
names, and the `tools` block below — the byte source of the census order — is
verified 1:1 against the fixture set in both directions by
`artifacts/check-fixtures.sh` ([§4.1](#41-the-fixtures--the-byte-source-of-record)). The registry carries 29 registered tools: the two
without a fixture are the briefing's tools, `agenda_stage` and `topic_questions`,
which ride the briefing's surface alone and carry the in-code shape DR-17 ruled for
them (§2.7) — no fixture is added for them (R-12, ruled 2026-12-06; DR-18). The
repository README's census block reads its numbers from source — 29 registered
tools and 85 frozen refusal texts (`script/readme_census.sh`) — and is untouched by
this edition.

```tools
graph claim_add
graph evidence_add
graph claim_set
graph node_get
graph edge_add
graph frontier_add
graph frontier_close
graph frontier_file
graph frontier_list
graph chapter_build
graph status
graph search
graph list
graph paths
graph mass
graph neighbors
corpus source_read
corpus source_grep
corpus source_list
web web_search
web web_fetch
retrieval retrieve
report report_draft
report report_bind
session harness
session quest_status
session subagent_spawn
session subagent_status
```

The surfaces (each a restriction of the registered 29):

- **The briefing's surface** — `BriefingExecutor::BRIEFING_SURFACE`: four names,
  `web_search web_fetch agenda_stage topic_questions`. The two briefing tools ride
  this surface alone; no work-phase session registers them.
- **The phase surface** — `PhaseRunner::OPERATOR_SURFACE`: 25 names, every
  registered tool except the two briefing tools and the subagent pair
  (`subagent_spawn`, `subagent_status`); it gained `frontier_list` (DR-16) and
  `chapter_build` (DR-17) by the one-name appends those records declared. (The
  constant's code comment still says "full 24 tools" — stale; §6.)
- **The ladder's surface** — `Ladder::OPERATOR_SURFACE`: 22 names — the phase
  surface without `frontier_file`, `frontier_list` and `chapter_build`, the three
  map-filing names the rung gates never call.
- **The seeded profiles** — `config/db/seeds.rb`: `survey` 11 names (read-only:
  status, mass, node_get, neighbors, search, list, paths, source_read, source_grep,
  source_list, retrieve) and `operator` 25 names (the November 21 list plus
  `harness quest_status subagent_spawn subagent_status`) — carrying no
  `frontier_file`, `frontier_list` or `chapter_build` (BACKLOG D27 (2), §6).

**Sources:** v1 DESIGN §2; DR-17; DR-18; I04 DR-08; BRIEF §8.
### 2.2 The reading tools — corpus reads, retrieval and the web tools

| tool | what it does | refusal classes |
|---|---|---|
| tool | what it does | refusal classes |
|---|---|---|
| `source_read` | read a window of chunk parcels of a staged source — each parcel carries the byte range to cite | `non-sliced-read`, `unknown-source`, `mismatched-chunk-owner`, `unchunked-source` |
| `source_grep` | grep a staged source's content; parcels with context lines | `unknown-source`, `pattern-required`, `pattern-invalid` |
| `source_list` | the staged corpus listing with chunk and embed state, cursor-paged | — none — |
| `retrieve` | hybrid dense + full-text retrieval behind the registry — no model, ever | `model-name-refused`, `quest-param-refused` |
| `web_search` | query the web; every result carries the budget echo | `budget-exceeded` |
| `web_fetch` | fetch a page and register it — snapshot, `sources` row and `quest_sources` membership in one transaction | `budget-exceeded`, `duplicate-fetch`, `empty-fetch` |

```text
source_read {"src": "C13", "chunk": "<chunk id copied from a served parcel header>", "limit": 5}
source_grep {"src": "C13", "pattern": "atomis[mc]|holis[mc]", "ignore_case": true, "context": 2}
source_list {}
retrieve {"query": "evidence on asset allocation impact vs stock selection", "kinds": ["chunk", "claim", "frontier_need"], "limit": 10}
retrieve {"query": "evidence on asset allocation impact vs stock selection", "cross_quest": true, "limit": 5}
web_search {"query": "Brinson Hood Beebower 1986 Determinants of Portfolio Performance Financial Analysts Journal", "max_results": 5}
web_fetch {"url": "https://www.jstor.org/stable/4479068", "save": true}
```

**Corpus reads are chunk-parcel reads.** `source_read` takes `src`, an optional
`chunk` (a chunk id — omitted means the source's first chunk) and `limit` (a window
of consecutive chunks, default 5, truncating at the source's last chunk). The
source's chunk rows order by `(byte_start, byte_end, id)` regardless of chunking
strategy — deterministic, multi-strategy-safe — and every rendered parcel carries
its ABSOLUTE document byte coordinates (the range the model cites, `bytes [s,e)`)
plus the chunk id as the fetch handle. The call is capped at
`engine.read_slice_cap_chars` (8000) chars of rendered text: the seeded mode is hard
(DR-04's operator ruling A) and a crossing refuses with the frozen
`non-sliced-read` text re-taught to chunk windows; an operator flip to advisory
truncates and appends the cap-continuation note with `last_id` set to the last
served chunk id — never silent. Receipts: one per rendered chunk covering the
chunk's full `[byte_start, byte_end)` — and for a truncation-cut chunk, its
truncated prefix, byte-precise, never past the last rendered byte; refusals and
empty serves write nothing. The read-receipt union is what `evidence_add` proves a
cited range against (§2.3): a range never served is refused `unread-range` and the
refusal LOCATES the nearest served range.

`source_grep` greps a staged source's content — line numbers and context lines,
Ruby regex semantics (the pattern is compiled, not a SQL LIKE): the grep-then-read
discipline locates the passage, `source_read` serves it. `source_list` is the
staged corpus listing with chunk and embed state, capped and cursor-paged. A grep
with zero matches answers EXPLICITLY — `source_grep.md`'s frozen `### answer:
zero-matches` segment: nothing was served, no receipt, alternate forms named — and
`retrieve` with no hits renders the same law (its frozen `### answer: no-matches`
segment, borrowed with the call's own kinds located); never the silent empty
string.

`retrieve` is hybrid dense + full-text retrieval behind the registry
([I03 §2.6](../I03-retrieval/DESIGN.md#26-hybrid-retrieval--two-legs-rank-fusion-one-scope-law)) — no model,
ever (T-NOMODEL): `model` and `quest` are refused for ANY value
(`model-name-refused`, `quest-param-refused`) and, since DR-14, not advertised in
the tool's schema (advertising a refused-for-any-value key is a trap). The session's
quest scopes every leg by default; `cross_quest: true` is the explicit opt-in whose
foreign hits name their quest of origin. Frontier needs ride the dense leg only
(their retrieval path is a recorded gap, §6).

**The web tools are the only egress** (BRIEF §8). `web_search` queries; every
result carries the budget echo (§3.6). `web_fetch` fetches and REGISTERS in one
transaction: the snapshot blob, the content-addressed `sources` row and the
`quest_sources` membership row — the source is anchorable in the same session (no
frozen-index trap). A re-fetch of a saved URL refuses `duplicate-fetch` and teaches
`source_read`; a reply with no content refuses `empty-fetch` with the alternates
named (another URL form, `web_search`) — never a saved empty page, never a raw
pipeline error.

**Sources:** v1 DESIGN §7.2, §7.3; DR-04; DR-08; DR-14; DR-16; BRIEF §8; I03 G-REG.

### 2.3 The graph writes

| tool | what it does | refusal classes |
|---|---|---|
| tool | what it does | refusal classes |
|---|---|---|
| `claim_add` | mint a claim (text; an optional typed terminal; `chapter_position` is structural — DR-17) | `duplicate-label`, `text-too-long`, `terminal-shape`, `unknown-chapter`, `chapter-retired` |
| `evidence_add` | cite a served byte range as evidence, optionally fusing new claims (`supports_new`) or attaching existing ones (`supports`); declares `independence` and `relation` (DR-12) | `duplicate-range`, `invalid-range`, `unread-range`, `fused-shape`, `independence-unknown`, `independence-of-required`, `independence-of-forbidden`, `independence-of-self`, `relation-unknown` |
| `claim_set` | set or clear fields on one claim (flat or under `fields:`) | `unknown-field`, `flat-nested-collision`, `dual-arm`, `stamped-field`, `unknown-node` |
| `edge_add` | wire a typed `derives_from` edge claim → claim; declares the derivation `kind` (DR-12) | `unknown-node`, `duplicate-edge`, `dual-arm`, `self-derivation`, `wrong-endpoint`, `kind-unknown`, `lines-required`, `restatement-one-parent` |

```text
claim_add {"text": "In Brinson, Hood & Beebower's study of 91 large U.S. corporate pension plans (1974-1983), long-term investment policy explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data (Table II)"}}
claim_add {"text": "In Brinson, Hood & Beebower's study of 91 large U.S. corporate pension plans (1974-1983), long-term investment policy explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data (Table II)"}, "chapter_position": 3}
evidence_add {"src": "C13", "byte_start": 17240, "byte_end": 17497, "reading": "Investment policy (normal weights and market index returns) explained an average 93.6 percent of the variance in actual plan returns across 91 plans.", "supports_new": [{"text": "Long-term investment policy - normal asset class weights applied to passive benchmark returns - explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data"}}]}
evidence_add {"src": "C13", "byte_start": 17240, "byte_end": 17497, "reading": "Investment policy (normal weights and market index returns) explained an average 93.6 percent of the variance in actual plan returns across 91 plans.", "supports": ["K1"]}
claim_set {"node": "K24", "fields": {"text": "Long-term investment policy explained an average 93.6 percent of the variance of each plan's total return across the 91 plans studied (1974-1983)."}}
edge_add {"from": "K1", "type": "derives_from", "to": "K37"}
```

**`claim_add`** mints a claim: `text`, an optional typed terminal with its `basis`
INSIDE it (`{"type":T,"basis":"…"}`, T one of definitional-mathematical,
primary-empirical, residual-uncertainty). There is no `label` discriminator —
`chapter_position` (optional) is a STRUCTURAL key (`Fields::RESERVED["claim_add"]`),
recording which question the builder was answering (provenance, I01 DR-30), never a
claim field value. The dedup candidate check runs BEFORE the write (T-DEDUP, DR-07):
an exact canonical duplicate is REFUSED naming the existing claim
(`duplicate-label` — locate is dedup: attach evidence to the existing claim instead);
a near duplicate is SURFACED with the frozen candidates note and nothing is
auto-merged. The chapter, when `chapter_position` is given, is resolved before the
write (`unknown-chapter`, then `chapter-retired` — §2.4).

**`evidence_add`** cites a served byte range as evidence: the `[byte_start, byte_end)`
range is proven in-snapshot and character-boundary-aligned (`invalid-range` names
the snapshot's actual bounds) AND covered by the union of the byte ranges actually
served to this quest (`unread-range` locates the nearest served range — the
anti-hallucination guard). The fused form `supports_new` is ATOMIC: evidence, its
new claims and their edges in one call, the range proven before any write, failure
creating nothing; the claim-side inverse is refused `fused-shape` (evidence-side
fusion is the canonical direction). `supports` attaches existing claims.
`independence` (independent | derives-from | same-sphere | unknown) is declared on
the cited source's row and `relation` (supports — the default | contradicts |
undercuts | explains-away) on every edge the call lands (DR-12; L7: lines, not
copies). An overlapping but distinct range ingests with the frozen overlap note — a
different reading of an overlapping range is independently citable; exact duplicate
ranges are refused.

**`claim_set`** sets or clears fields on one claim, flat or under `fields:` (§2.10);
stamped fields are refused (`stamped-field`), a dual-arm write is refused
(`dual-arm` — a claim carries a terminal or derivations, never both, L2).

**`edge_add`** wires a typed `derives_from` edge claim → claim and declares the
derivation `kind` (restatement — the default for a first parent | accumulation |
synthesis, DR-12). The endpoints law is I01's: a derivation is a claim-to-claim
edge — `wrong-endpoint` refuses an evidence node (or anything else) as a target
([I01 §2.3](../I01-core-model/DESIGN.md#23-evidence-and-edges--the-return-address)).
The parent-count refusals: `dual-arm` (a terminal-bearing claim derives nothing),
`self-derivation`, and `restatement-one-parent` (a restatement takes exactly one
parent). `lines-required` guards the kind declaration.

**Sources:** v1 DESIGN §3.1, §3.8; DR-07; DR-12; DR-17; I01 DR-25, DR-30.
### 2.4 The map's tools and the build

| tool | what it does | refusal classes |
|---|---|---|
| tool | what it does | refusal classes |
|---|---|---|
| `frontier_add` | pose an open question on a claim; optionally file it beside a chapter in the same call (`chapter_position`, `reason` — DR-16) | `frontier-re-add`, `duplicate-need`, `score-range`, `unknown-node`, `unknown-chapter`, `chapter-retired` |
| `frontier_close` | close the claim's open question with a typed closure; a verdict closure carries its note (DR-13) | `no-open-entry`, `closure-violation`, `unknown-node`, `closure-note-required`, `closure-type-unknown`, `closure-note-forbidden` |
| `frontier_file` | file the claim's OPEN question beside a chapter, with a reason (DR-11; field names DR-14) | `unknown-node`, `reason-empty`, `entry-closed`, `unknown-chapter`, `chapter-retired`, `already-beside` |
| `frontier_list` | list every open question — filed beside a chapter or unfiled — in map order; `filed` filters | `filed-invalid` |
| `chapter_build` | declare the chapters this round worked; one append-only `chapter_builds` row per declaration (DR-17) | `note-empty`, `unknown-chapter`, `chapter-retired` |

```text
frontier_add {"claim": "K1", "need": "the Brinson, Hood & Beebower (1986, Financial Analysts Journal) study the guide cites", "uncertainty": 4, "relevance": 5}
frontier_add {"claim": "K12", "need": "the Chaum, Fiat & Naor (1988) e-cash papers' unforgeability proof", "uncertainty": 4, "relevance": 5, "chapter_position": 3, "reason": "the chapter's claim that signatures prove authorship depends on this proof"}
frontier_close {"claim": "K1"}
frontier_file {"claim": "K12", "chapter_position": 3, "reason": "the chapter's claim that testimony is handled by regressive justification depends on whether this study separates trust from competence"}
frontier_list {}
frontier_list {"filed": false}
chapter_build {"chapter_position": 3, "note": "worked question 3: minted K14 and K15 from Bernstein's scale arguments; the staged sources were silent on key-recovery cost, so no claim there — posed that as a frontier need beside the chapter"}
```

The frontier is the MAP, not a queue (BRIEF L4): stored, unbounded, unowed. Filing
is the PROMOTION from map to queue — a question filed beside a chapter is owed by
that chapter's next work round; the unfiled are the map, never owed, never "worked".
An entry is reached through its claim: every map tool addresses a claim and the
claim's OPEN entry.

**`frontier_add`** poses an open question on a claim (need, uncertainty,
relevance — the self-scores are reported, never a priority), and since DR-16 it can
file in the SAME call: `chapter_position=<N>` (optional) and `reason=` (optional)
open the entry ALREADY FILED beside the chapter whose answer hinges on it — the
one-call pose-and-file form, carrying exactly the three columns `frontier_file`
writes. The chapter is resolved and validated before the write in the
`frontier_file` order (`unknown-chapter`, then `chapter-retired` — byte-identical
lines in `frontier_add.md`, pinned against `frontier_file.md`'s). The re-add and
duplicate-need laws are untouched: a claim's open entry is never re-posed
(`frontier-re-add`), the same need is never posed twice (`duplicate-need`).

**`frontier_file`** files the claim's OPEN question beside a chapter, with a reason
(DR-11): it writes exactly three columns — `chapter_id`, `chapter_set_by =
'model'`, `chapter_reason` — and nothing else; it never opens, closes or re-poses
an entry and never mints a claim. Its fields are named for what they accept (DR-14):
`claim` (a claim alias or urn — renamed from `entry`) and `chapter_position` (a
chapter position — renamed from `beside`). A second filing beside the same chapter
refuses `already-beside`; a MOVE to another chapter rewrites the three columns. A
closed entry refuses `entry-closed`; an empty reason refuses `reason-empty`.

**`frontier_close`** closes the claim's open question with a typed closure — five
closures since DR-13: the three mechanism closures (`fetch | internal | refusal` —
how the need was resolved, default `internal`) and the two VERDICT closures a light
pass files when it grades the question (`undetermined`, `not-checkable`), which
carry a `closure_note` (the grade, what was found and what was not). A verdict
closure without a note refuses `closure-note-required`; a mechanism closure with a
note refuses `closure-note-forbidden` (the biconditional CHECK, refused in-band,
never a DB 500); a type outside the five refuses `closure-type-unknown` (the
harness validates no enum — the tool refuses before the write). The
`closure-violation` law (L2) applies to a verdict close exactly as to a mechanism
close: a close that would leave the claim satisfying nothing is refused.

**`frontier_list`** lists every OPEN question — filed beside a chapter or unfiled —
in map order (mass desc, entry id), one line each, marked `beside ch.<n>` or
`unfiled`; `filed=true` filters to the queue's needs, `filed=false` to the map
(DR-16). The cursor rides the ONE cursor law (§2.5); a non-boolean `filed` refuses
`filed-invalid`, the tool's one owned section.

**`chapter_build`** declares the chapters this round WORKED (DR-17, ruling B′):
`chapter_position=<N> note=<one sentence>` — one append-only `chapter_builds` row
per chapter per round, idempotent on re-declare (the re-read says the row exists),
the answer's last line the coverage reading (I01 DR-30/31). An empty note refuses
`note-empty` — even "the staged sources were silent" is an honest note.

The chapter is resolved before ANY write: `unknown-chapter`, then `chapter-retired`
(a `further_work` or `retired` chapter is not asking its question), through the ONE
helper `CreationCommon#resolve_chapter!` beside two landed copies
(`frontier_file.rb`, `frontier_add.rb`) recorded as debt (§6, D28 (4)).

**Sources:** v1 DESIGN §2; DR-11; DR-13; DR-14; DR-16; DR-17; BRIEF §6 L4; I01 DR-30.

### 2.5 The graph reads

| tool | what it does | refusal classes |
|---|---|---|
| tool | what it does | refusal classes |
|---|---|---|
| `node_get` | read one claim by K-alias or urn, with its edges | `unknown-node`, `evidence-id` |
| `status` | the gate dashboard — exactly the parity fields (§2.11) | — none — |
| `search` | substring search over node text, capped, cursor-paged | `id-probe` |
| `list` | the capped node listing by label, cursor-paged | `unknown-label`, `invalid-cursor` |
| `paths` | walk derivation paths to typed terminals (depth-capped) | `unknown-node`, `depth-cap` |
| `mass` | frontier mass and open count | — none — |
| `neighbors` | bounded-radius, cycle-safe neighborhood of one claim | `unknown-node`, `types-invalid` |

```text
node_get {"node": "K1"}
status {}
search {"text": "asset allocation", "label": "claim"}
list {"label": "claim"}
paths {"node": "K1"}
mass {}
neighbors {"node": "K1", "types": ["derives_from", "supports", "contradicts"], "direction": "both"}
```

Every listing surface carries a PRINCIPLED ORDER and a CAP whose crossing teaches
continuation (T-CAP, DR-09): search 20 rows / 120-char snippets, `list` and
`source_list` 50 rows, `neighbors` 50 aliases, `paths` depth 128 — config rows
under `tools.*`, deterministic (L17: anything derivable is rebuildable; what the
agent never saw is measurable and lives on the map). The ONE cursor law: a cursor
is an id copied from the listing's own lines or cap note — the letter names the
listing (K claims, E evidence, C sources), the ordinal counts from 1 and addresses
an issued row; anything else refuses `invalid-cursor`, ONE frozen copy in `list.md`
(`search`, `source_list` and `frontier_list` borrow it — no second copy). Never a
re-page from the start, never a wrapped tail, never a raw engine error.

`status` is the gate dashboard — exactly the parity fields (§2.11), nothing
decorative. `mass` reports the frontier's mass and open count (L4: mass is
reported, never owed). `node_get` reads one claim by K-alias or urn with its edges
(`evidence-id` refuses an evidence id where a claim is required — the node tools
take a CLAIM); `neighbors` walks a bounded-radius, cycle-safe neighborhood; `paths`
walks derivation descent to typed terminals, depth-capped. `search` is substring
match over node text and refuses id-probes (`id-probe`: search is not a lookup).
`list` is the capped node listing by label and refuses an unknown label with the
legal labels named (`unknown-label` names `frontier_list` as the route for open
questions, DR-16).

**Sources:** v1 DESIGN §9; DR-09; DR-16; BRIEF §6 L17.

### 2.6 The report's two tools

| tool | what it does | refusal classes |
|---|---|---|
| tool | what it does | refusal classes |
|---|---|---|
| `report_draft` | author a report section on the session's draft version, cited by local ordinal | `section-too-large`, `version-frozen`, `phase-not-synthesis`, `version-not-draft` |
| `report_bind` | the deterministic binding pass; a bound version is standing | `ordinal-unbound`, `import-unmarked`, `hash-transcription` |

```text
report_draft {"version": "draft", "section": "findings/brinson-attribution", "body": "Brinson, Hood and Beebower attribute the overwhelming share of plan return variance to investment policy.[^13] The study decomposes …"}
report_bind {"version": "draft"}
```

`report_draft` authors a report SECTION on the session's draft version: `version`
is the house label `v1` (the session's draft) — anything else refuses
`version-not-draft` (DR-14: the tool parses the version label and refuses a bound
or unknown one), a bound version refuses `version-frozen`, and outside the
synthesis phase the tool refuses `phase-not-synthesis` BEFORE any write (a
non-synthesis binding would hit the phase's composite key raw). Citations are
LOCAL ordinals `[^n]` — never global ids; a section above the size cap refuses
`section-too-large` and teaches "write in sections".

`report_bind` is the deterministic binding pass: it resolves every local ordinal
against the quest's staged corpus and the import manifest, marks imports, and
flips the version standing (append-only, L11); the binding pass's storage law is
[I02 §2.6](../I02-cross-quest/DESIGN.md#26-citation-binding--the-deterministic-index-and-the-staging-ordinal). The two ordinal refusals —
`ordinal-unbound` and `import-unmarked` — carry the PLACE: the named `%{section}`
slot renders where the offending token first appears (the nearest section key,
with a clause when the key is written more than once and one clause, never
silence, when the store cannot attribute the token — DR-15, I02 DR-19). At an
empty index the `%{corpus}` value names the cause and the next step (stage or
fetch a source before citing) — the never-raw law. `hash-transcription` guards
the body hash.

**Sources:** v1 DESIGN §2; DR-14; DR-15; I02 DR-19; BRIEF §6 L11.

### 2.7 The briefing's two tools

| tool | what it does | refusal classes |
|---|---|---|
| tool | what it does | refusal classes |
|---|---|---|
| `agenda_stage` | fetch a web page and stage it as an agenda document of the briefing (the briefing's surface only) | `agenda-url-required`, `budget-exceeded` |
| `topic_questions` | record the briefing's topic questions into the binding phase; one chapter per question is seeded by the same write (the briefing's surface only) | `questions-required`, `questions-entry`, `topic-blank` |

```text
agenda_stage agenda_stage url="https://…" title="…"
topic_questions topic_questions questions=["…", "…"] topic="…"
```

The two tools of the briefing conversation, alone on
`BriefingExecutor::BRIEFING_SURFACE` (with `web_search` and `web_fetch`):

**`agenda_stage`** fetches a web page and STAGES it as an agenda document for the
quest's briefing — a budget-checked wire fetch (a wire fetch is a web call: the
three-name budget line counts it; hard + exhausted refuses BEFORE the wire, and
the budget echo rides every answer). The staged source is role-`agenda`: readable
direction AND a citable corpus member like any fetched source — role is
PROVENANCE, never a citation permission (the R-003 amendment, 2026-11-28; BRIEF §9).

**`topic_questions`** records the briefing's topic questions (and optionally
freezes the topic) as the binding phase's durable result — one audited write into
`phases.result`. The questions ARE the skeleton: one chapter per question, in
order, is seeded by the SAME write (the 2026-12-03 ruling; I01 DR-30's skeleton),
and a revised agenda re-seeds untouched, unreferenced chapters.

By DR-17's rule (E4) these two carry the IN-CODE shape, not a fixture: the
description opens with the canonical call (the `CANONICAL_CALL` constant — the
T-CALL shape, in code), and the teaching refusals are raised in code as
`Kquest::Engine::Error` carrying the census-able rule-id token as `error_class` —
audited `ok=false` through the standard harness path. Neither calls
`Kquest::Tools::Texts.refusal`: a fixture would be a second copy no code reads.
`agenda_stage`'s budget refusal interpolates its values at the raise, and
`topic_questions` carries two texts under one class id (`QUESTIONS-ENTRY`), which
the one-line-per-class fixture format cannot hold. They get NO fixture and NO
census name (R-12; §2.1).

**Sources:** DR-17; DR-18; I01 DR-30; BRIEF §4.1, §10; the R-003 amendment.

### 2.8 Subagents, quest orientation and the harness contract

| tool | what it does | refusal classes |
|---|---|---|
| tool | what it does | refusal classes |
|---|---|---|
| `subagent_spawn` | spawn a profile-restricted child run over a disjoint band; returns immediately | `profile-unknown`, `band-overlap` |
| `subagent_status` | poll a child run against the run registry | `unknown-run` |
| `quest_status` | the agent's orientation — quest, phase, writer and the three budget lines | — none — |
| `harness` | the dispatch contract (not a callable tool): unknown-tool, write-guard, tool deadline, tool failure | `unknown-tool`, `write-guard`, `tool-deadline`, `tool-failure` |

```text
subagent_spawn {"profile": "survey", "band": ["K1", "K199"], "brief": "survey derivation threads in this band for terminal coverage and bare claims"}
subagent_status {"run": "run/7c1d"}
quest_status {}
harness {"tool": "<any registered tool>", "…": "the tool's own canonical call"}
```

**Restricted-tool profiles** (DR-06, T-PROFILE, the normative shape of
[I04 §2.11](../I04-agent-loop/DESIGN.md#211-the-subagent-profile--read-only-survey-no-recursion)): a subagent's surface is a NAMED
PROFILE — a config-data restriction of the registered surface — and the profile IS
the registration: `Kquest::Tools.profile_tools` resolves a profile row into its
callable list, the `Kquest::Engine::ToolHarness` registers exactly those tools,
and an unregistered call lands in the unknown-tool path, which teaches with the
profile's own legal list. No profile contains the spawn pair (no recursion; one
level of nesting). `subagent_spawn` takes `profile`, `band` and `brief` — the
band is checked at spawn (union = target range, pairwise disjoint; `band-overlap`
refuses), and the call RETURNS IMMEDIATELY; verification is a separate
`subagent_status` call keyed by run id against the run registry (`unknown-run`).
The two seeded profiles are §2.1's (`survey`, `operator`).

**`quest_status`** is the agent's orientation: quest, phase, writer and the three
budget lines (§3.6) — composed through the one method the UI's parity line echoes
(`test/ui/parity_line_test.rb` pins the same bytes).

**The harness contract** — `harness` is a census name, NOT a callable tool
(`Kquest::Tools.build` raises for it): its four frozen texts are the dispatch
contract's law, runtime-parsed from `harness.md` and byte-compared against the
landed `ToolHarness` constants (§4.1):

- **`unknown-tool`** — an unknown name finalizes as that call's in-band error
  result, the gem's fixed voice `no such tool: <name>` VERBATIM, and the harness
  APPENDS the session's legal-tools list so the refusal teaches (DR-05). Three
  consecutive unknown-tool calls escalate to a wedge-guard alert
  (`engine.unknown_tool_alert_at`, default 3 — a stuck model, not a bad call).
- **`write-guard`** — one active writer per quest (L15): a quest held by a live
  writer session refuses every mutation, with pause-and-resume taught.
- **`tool-deadline`** — every call runs under `engine.tool_timeout_s` (120 s); a
  crossing names the tool, the elapsed time and what ran, narrows the request, and
  says the session is alive and routes around it.
- **`tool-failure`** — the never-raw backstop (§3.7).

Every mutating call lands its mutation, its verbatim `tool_calls` audit row and
its transcript append in ONE transaction — the audit row in the mutation
transaction (DR-10; §3.7).

**Sources:** v1 DESIGN §8, §6; DR-05; DR-06; DR-10; I04 DR-08, DR-09.
### 2.9 The teaching grammar

Every frozen refusal is ONE line in the dialect DR-01 ruled: `<RULE-ID>: <what was
violated> — <the legal alternative / canonical form>`. Rule-id first (grep-able,
census-able over `tool_calls.error_class`), the violation named, the alternative
named; where shape is the issue the refusal carries the copy-shape example; no
scolding, no bare type checks. The rule-id is the census-able token:
`Kquest::Tools::Texts.error_class` upper-cases it for the audit row.

Every tool's registered description OPENS with its canonical call (T-CALL) — the
copy-shape example the model imitates before its first call. The fixture `###`
canonical blocks are exactly what the description carries, READ FROM THE FIXTURE
at runtime (`Kquest::Tools::Texts.canonical_calls`) — never a copy in any tool.

On an `unknown-field` refusal two further layers teach:

- **the stray-hint map** (`Fields::STRAY_HINTS`, frozen): where the stray key
  belongs — `basis`/`type` belong INSIDE terminal; `derives_from` is a claim field
  or `edge_add`'s from,to; `text` is a claim field; `src` is an evidence field;
  `label` is a top-level key of the call, never a field value.
- **the legal-fields lists** (`Fields::LEGAL_FIELDS`, as the machine carries them):
  claim — `text terminal`; evidence — `src span reading`; need — `need uncertainty
  relevance`. The refusal ends with the label's legal fields, composed into one
  line with the hint.

Two recipes are frozen in fixtures because the PoC measured them winning: the
frontier re-add recipe (close or work the existing entry — never re-pose) and the
create-the-claim-first recipe (`unknown-node` teaches resolving by id or urn after
creating the claim). Refusals LOCATE (R-055, §3.3): an unanchored refusal is the
one unrecoverable class the PoC recorded — every frozen line names the rule AND the
place (the existing claim, the nearest served range, the source list, the actual
bounds).

The burst law: graph mutations one at a time; on a shape refusal, fix that call
before re-issuing anything else. The tool-side half is the harness's per-call
isolation — one raising call is that call's own error result, results append in
call order, every refusal in a burst carries the same teaching text — so the first
result the model reads is the fix (the SKILL-side law text is I06's).

**Sources:** v1 DESIGN §3.1–§3.8; DR-01; DR-03; BRIEF §7.

### 2.10 Container naming and the coercion write-back boundary

One container name per concept (T-NAME, DR-03): field values arrive FLAT at the
top level or nested under `fields:` — never both shapes, never a second container
name. A key supplied both flat and nested must carry the same value;
`flat-nested-collision` refuses a mismatch. Every key OUTSIDE the tool's reserved
set is a field value; the reserved sets are the STRUCTURAL keys per tool
(`Fields::RESERVED`): `claim_add` — `chapter_position`; `evidence_add` —
`supports_new`; `claim_set` — `node fields`; `node_get` — `node`; `edge_add`,
`frontier_add`, `frontier_close`, `subagent_spawn`, `subagent_status` and
`retrieve` carry their own (I05 DR-14: the union's `label` discriminator is gone —
a structural key is never a field value).

String coercion with write-back (T-COERCE, DR-02): the provider tool-call layer
stringifies top-level complex values — content perfectly formed, type wrong — so
each complex-type parameter boundary parses ONCE: only strings whose stripped form
starts `{` or `[` AND parse; a parse failure leaves the value untouched and the
refusal voice unchanged. Downstream invariants validate the PARSED value, and the
PARSED value is what the call STORES at every storage site — coerce-for-validation-
only is forbidden (the cold-verifier bomb: a validated copy beside a stored string
dies LATE at a boundary the model never see, with a message about a value it never
sent). A coerced success carries the coercion note (§3.9) and the answer shows what
was coerced. `test/tools/coercion_test.rb` is the landed test set.

**Sources:** v1 DESIGN §3.3, §4; DR-02; DR-03; DR-14.

### 2.11 Status = gate parity

One view family, no second validator: `Kquest::Queries::StatusSnapshot` composes
the fields the agent sees, and the phase gate sweeps the same law views (I01's
closure family) — every gate rule is a status field, every status field is a parity
row naming its consuming rule (gate or named rule); no decorative fields, no
invisible rules. The parity block (machine-checked 1:1 BOTH directions against the
frozen canonical result lines of the `status` and `quest_status` fixtures by
`artifacts/check-coverage.sh`):

```parity
gate: closure_contract (L2: a claim terminates or derives — and an open question filed on it is declared unfinished business, not a completion) | status.bare_claims
gate: referencing (L1; enforced at the phase boundary — BRIEF §7) | status.unreferenced
gate: terminal_exclusivity (L2: a claim carries a terminal or derivations, never both) | status.dual_arm_claims
gate: decompose_completeness (the structural backstop under the coverage gate — I01 DR-29, DR-31) | status.decompose_remaining
gate: frontier_open_state (L4: the map's open questions, listed and never owed) | status.frontier_open
rule: frontier_mass_report (L4: mass is reported, never owed — no transition row of a mode-bearing quest reads it) | status.frontier_mass
rule: cold_boot_reconstruction (L13: durable state, audited calls) | status.claims
rule: cold_boot_reconstruction (L13: durable state, audited calls) | status.evidence
gate: web_call_budget (L14: used is the quest's ok web-call count, the cap its budget column — counted at the tool) | quest_status.web_calls
gate: token_budget (L14: used is a ledger rollup, the cap the quest's token budget column) | quest_status.tokens
gate: spend_budget (L14: used is a ledger rollup, the cap the quest's spend budget column) | quest_status.spend_usd
gate: one_active_writer (L15: the launch gate and the harness's write-guard) | quest_status.writer
rule: quest_state_lifecycle (L18: the lifecycle table and the re-open door) | quest_status.quest
rule: phase_terminal_contract (I06's phase contract; the loop's turn boundary) | quest_status.phase
```

The three zeros (no bare claim, no unreferenced claim, no dual-arm violation) are
computed at every boundary and shown to the agent exactly as enforced (BRIEF §6
L8; §7's enforced ladder: at the phase boundary, not at the claim's write; at write
time, no span without a fetched source on file). Which phase checks which field,
the transition law and the remediate routing are I06's
([I06 §2.9](../I06-quest-process/DESIGN.md#29-integrity-at-the-boundary--the-three-zeros-and-remediate));
the parity LAW — the fields above are exactly what any gate may sweep — is fixed
here.

**Sources:** v1 DESIGN §5; BRIEF §6 L8, §7; I06 §2.9.

### 2.12 The task texts as versioned instruments

The prompt is the codebook (BRIEF §6 L10): every task text is a VERSIONED
instrument and every edit is a logged change. The 13 `phase_task_text.*` rows —
eleven phase kinds, `briefing` and `system-preamble` — are `tool_config` rows in
`config/db/seeds.rb`, each with its value and a non-empty `provenance` cell naming
the instrument and its amendment; five were amended by DR-16 to carry the ONE
filing vocabulary (§2.4: filing is the promotion from map to queue — the
contradictory sentence is gone;
[I06 §2.10](../I06-quest-process/DESIGN.md#210-the-codebook--task-texts-and-the-per-phase-contracts)
carries the per-phase contracts). The rows teach the calls BY EXAMPLE: both filing
forms in one vocabulary (`frontier_add … chapter_position=`, the one-call form;
`frontier_file`, the file-an-existing-one form), the canonical shapes and the
census names a phase's work rides. A live database's rows move only at the
operator's re-seed (the provenance snapshot before and after is the record);
no code path writes them.

**Sources:** v1 DESIGN §11; DR-14; DR-16; BRIEF §6 L10; I01 DR-28.
## 3. Laws and invariants

**Sources:** v1 DESIGN §1, §9; BRIEF §6.

### 3.1 The component's share of the nineteen laws

The BRIEF's nineteen laws, and where each that binds a tool call lands in this
component:

- **L1 (verbatim anchoring)** — `evidence_add` proves the cited range in-snapshot,
  character-aligned and served (§2.3); every staged source is citable (`web_fetch`
  registers; BRIEF's R-003 amendment: role is provenance).
- **L2 (done is a property of the graph)** — `edge_add`'s `dual-arm` and
  `frontier_close`'s `closure-violation` enforce terminates-or-derives, never both.
- **L3 (the skeleton is the scope)** — `chapter_build` records what was worked;
  `claim_add`'s `chapter_position` records what was minted for.
- **L4 (the frontier is the map, not a queue)** — the map tools (§2.4); mass is
  reported, never owed.
- **L8 (integrity at the boundary)** — the three zeros are status fields and parity
  rows (§2.11); shown exactly as enforced, routed by I06.
- **L9 (refusals that teach; fused atomic writes; dedup by construction)** — the
  whole teaching grammar (§2.9, §3.3); `supports_new` atomicity (§2.3); the dedup
  candidate check (§2.3).
- **L10 (the prompt is the codebook)** — the task texts as versioned instruments
  (§2.12).
- **L11 (the graph is the product; the report is a view)** — the report tools write
  only draft views; a bound version is standing and append-only (§2.6).
- **L13 (durable state, audited calls)** — the audit row in the mutation
  transaction (§3.7); the model never sees raw error text (T-NOTRAW).
- **L14 (budgets enforce)** — the budget law at the tool boundary (§3.6):
  hard by default for every quest and every mode at the boundary, the echo on every web result, and
  the `budget-exceeded` refusal before the wire where the quest's own line reads `hard`.
- **L17 (derived-ness; no blind spots)** — principled order and caps on every
  listing (§2.5, §3.5).

Not this component's: L5, L6, L7's elicitation vocabulary (the phase kind's task
text carries it), L12 (the finisher), L15's pause door (the write-guard teaches
it; the door is I06's), L16, L18, L19 — each cited where a tool touches it.

**Sources:** BRIEF §6; v1 DESIGN §1.

### 3.2 The tool-time laws — the T-catalog

Every surface law has exactly ONE primary enforcement point; TOOL = a frozen
fixture text (this component's contract), LOOP = an engine component, GATE = prior
law. The catalog:

| id | invariant | primary enforcement | carrier |
|---|---|---|---|
| T-CALL | every refusal names the violated rule AND the legal alternative; every description opens with its canonical call | TOOL: the fixture texts; the loader renders them | fixtures; DR-01; `registry_test.rb` |
| T-COERCE | complex-typed args parse once at the boundary; the PARSED value is stored at every storage site | TOOL: the field boundaries of the write tools | DR-02; `coercion_test.rb` |
| T-NAME | one container name per concept; flat/nested collision refused | TOOL: the field partition | DR-03; `Fields::RESERVED` |
| T-SLICE | corpus reads are chunk-parcel windows, capped at the rendered-char cap | TOOL: `source_read`'s cap | DR-04; `engine.read_slice_cap_chars` |
| T-DEDUP | claim creation runs the exact+near candidate check; exact refused naming the existing claim, near surfaced; nothing auto-merged | TOOL: `claim_add`/`evidence_add` before any write | DR-07; I03 family d |
| T-NOMODEL | retrieval/query surfaces take no model; the registry is the only model path | TOOL: `retrieve` refuses the field for any value | DR-08; I03 G-REG |
| T-GATE | status fields = gate rules, 1:1 both directions; no invisible rule, no decorative field | TOOL+GATE share the law views | §2.11; `check-coverage.sh` |
| T-CAP | every listing carries a principled order + a cap that teaches continuation | TOOL: the listing caps | DR-09; `tools.*` config |
| T-LOCATE | refusals locate: the rule AND the place | TOOL: the fixture texts | R-055; §3.3 |
| T-PROFILE | subagent surfaces are named profile restrictions; no recursion | LOOP+TOOL: registration IS the restriction | DR-06; `Kquest::Tools.profile_tools` |
| T-BUDGET | web calls counted at the tool; advisory lines teach with the echo, hard lines refuse before the wire | TOOL: the web tools + `agenda_stage` | DR-09; §3.6 |
| T-AUDIT | every tool call lands a verbatim `tool_calls` row in the SAME transaction as the mutation; refusals included | TOOL: the harness wraps execute | DR-10; §3.7 |
| T-NOTRAW | the model never sees raw exception text; every non-domain exception becomes the frozen backstop | TOOL: the harness rescue arm | §3.7; BACKLOG H0 |

**Sources:** v1 DESIGN §9; DR-01, DR-02, DR-03, DR-04, DR-06, DR-07, DR-08, DR-09, DR-10; BRIEF §6.
### 3.3 The refusal dialect and the locate law

The dialect (DR-01, §2.9) and the locate law (R-055) are one rule in practice: a
refusal that names the rule but not the location is the PoC's only unrecoverable
class (three unanchored-span refusals, the model shrinking the span without ever
seeing where the break sat). Every frozen refusal line therefore carries the rule
id, the violation, the legal alternative, and — where an id, range or source is at
issue — the LOCATED value: `duplicate-label` names the existing claim;
`unread-range` names the nearest served range; `unknown-source` teaches
`source_list`; `invalid-range` names the snapshot's actual bounds;
`mismatched-chunk-owner` names the chunk's true owner. The frozen `REFUSAL:` lines
are TEMPLATES: a token is `%{key}`, whose value is the call's own located data
passed by the caller; a missing or typo'd slot raises the native loud `KeyError`
from the format render — a wiring defect, never a silent fallback; no literal `%`
exists outside well-formed tokens anywhere in the fixtures (a loader test enforces
it).

In place of raw errors, the explicit answers: `empty-fetch` names the alternates
(never a saved empty page), and the two zero-match answers (§2.2) say nothing was
served, no receipt, alternate forms named. Model-addressable causes get their OWN
frozen refusal; silence is ruled out.

**Sources:** v1 DESIGN §3.2, §6; DR-01; DR-05; DR-15; R-055; BRIEF §7.

### 3.4 The container and coercion laws

T-NAME and T-COERCE (§2.10) restated as laws: (1) a concept has ONE container name
— `fields:` — and a key supplied both flat and nested must agree
(`flat-nested-collision`); the reserved keys per tool are structural, never field
values (DR-03). (2) A complex-typed argument arrives as a string the tool-call
layer stringified; the boundary parses it once, stores the PARSED value at every
site, and says what it coerced (DR-02) — refusing provably-correct content burns
turns, and validating a copy beside a stored string is the late-death shape the
record retired.

**Sources:** v1 DESIGN §3.3, §4; DR-02; DR-03.

### 3.5 The listing laws — slices, caps and cursors

Corpus reads are windowed (T-SLICE, §2.2): the chunk-parcel window and the
rendered-char cap keep read-extract interleaving visible to the budget; a crossing
in hard mode refuses with the slice form named, in advisory mode truncates with
the cap note. Every listing carries principled order and a cap that teaches
continuation (T-CAP, §2.5), and one cursor law covers them all: the cursor is an
id the listing itself issued — resume with `after:"<last-id>"`, never a re-page,
never a wrapped tail. "What the agent never saw" is measurable and lives on the map
(L17): the cap note's `<last-id>` makes the blind spot queryable, and the
census over `tool_calls` reads the same refusal ids these fixtures freeze
([I07 §2.5](../I07-assurance/DESIGN.md#25-the-thirteen-predicates-signal-only)).

**Sources:** v1 DESIGN §7.3, §9; DR-04; DR-09; BRIEF §6 L17.

### 3.6 The budget law at the tool boundary

Web calls are counted AT THE TOOL — each wire fetch is a tool call, exact
counting, no rollup lag: the used value is the quest's ok `tool_calls` rows under
the three web names (`web_search`, `web_fetch`, `agenda_stage`), and the cap is
the quest's `web_call_budget` column. The MODE is the quest's
`process_config["modes"]` under the registry key `quest.web_call_budget`. The three `quest.*` budget
lines enforce by default for every quest and every mode — BRIEF §6 L14 as amended 2026-12-06, and §5's
"budgets enforce at every boundary (§6 L14), with a per-quest opt-out to advisory" — with DR-09's
per-line mode token as that opt-out; this tool's own reader, `Tools#quest_budget_mode`
(`lib/kquest/tools.rb:201–203`), still falls back to `advisory` when the quest states no `modes` entry,
so the pre-wire refusal fires where that entry says `hard`, and a crossing this reader does not see is
stopped at the next boundary (I06). An advisory line
TEACHES: every web result carries the frozen echo `web_calls=<used>/<cap>` and
`quest_status` shows all three budget lines. A hard line REFUSES before the wire
(`budget-exceeded`, the frozen text of the web fixtures and `agenda_stage`'s
in-code line). Token and spend lines are turn-boundary rollups over the ledger —
shown by `quest_status`, routed by the phase machinery (I06); a budget stop routes
loudly through I06's table, never a silent stop. Budgets are re-read at every
boundary (L14).

**Sources:** v1 DESIGN §7.1; DR-09; BRIEF §5, §6 L14; I04 DR-09.

### 3.7 The audit and never-raw laws

**T-AUDIT (DR-10).** Every mutating tool runs its mutation + its verbatim
`tool_calls` audit row (args and result verbatim, refusals included,
`ok`/`error_class` shape-checked — the rule-id of DR-01 is the `error_class`
value) + the transcript append in ONE transaction: a refused call writes its
refusal as the call's own audit row and NOTHING else; a successful mutation and
its audit row commit together or not at all. Read tools record their rows outside
mutation transactions (nothing to roll back — but every call is recorded, L13).
This is the surface the I07 tripwire censuses read.

**T-NOTRAW.** Any non-domain exception inside a tool becomes ONE frozen line —
`tool-failure`: the tool, the class, "an internal failure, not your arguments",
retry once, then the per-tool route-around from the frozen routes table
(`TOOL_FAILURE_ROUTES`, one route per census name; the four map-and-build late
names ride the default route). The raw class stays in the audit row; the raw
message and its backtrace go to the operator log. The model never sees raw
exception text.

**Sources:** v1 DESIGN §9; DR-01; DR-10; I04 E-AUDIT; BACKLOG H0.

### 3.8 The refused-when list

Every refusal class the surface raises, by the law that refuses it (the tool
tables of §2.2–§2.8 carry each tool's classes in fixture order):

| the law refused | class ids (the tools that raise them) |
|---|---|
| verbatim anchoring — the range must be served and valid | `invalid-range`, `unread-range` (evidence_add); `non-sliced-read`, `unknown-source`, `mismatched-chunk-owner`, `unchunked-source` (source_read); `unknown-source`, `pattern-required`, `pattern-invalid` (source_grep) |
| dedup by construction | `duplicate-label` (claim_add); `duplicate-range`, plus the overlap law's refusal of exact duplicates (evidence_add); `frontier-re-add`, `duplicate-need`, `score-range` (frontier_add) |
| the graph's shape — L2 | `dual-arm` (claim_set, edge_add); `self-derivation`, `wrong-endpoint`, `restatement-one-parent`, `lines-required`, `kind-unknown`, `duplicate-edge` (edge_add); `evidence-id` (node_get); `unknown-label` (list); `closure-violation`, `no-open-entry`, `closure-note-required`, `closure-note-forbidden`, `closure-type-unknown` (frontier_close) |
| the map's shape — L4 and the skeleton | `unknown-chapter`, `chapter-retired` (claim_add, frontier_add, frontier_file, chapter_build); `reason-empty`, `entry-closed`, `already-beside` (frontier_file); `note-empty` (chapter_build); `filed-invalid` (frontier_list) |
| teaching the shapes — T-NAME, T-COERCE | `unknown-field`, `flat-nested-collision`, `stamped-field`, `unknown-node` (claim_set); `text-too-long`, `terminal-shape` (claim_add); `fused-shape`, `independence-unknown`, `independence-of-required`, `independence-of-forbidden`, `independence-of-self`, `relation-unknown` (evidence_add) |
| retrieval — no model, ever | `model-name-refused`, `quest-param-refused` (retrieve); `id-probe` (search); `types-invalid` (neighbors); `depth-cap` (paths); `invalid-cursor` (list, borrowed) |
| budget and egress | `budget-exceeded` (web_search, web_fetch, agenda_stage); `duplicate-fetch`, `empty-fetch` (web_fetch); `agenda-url-required` (agenda_stage) |
| the report's version chain | `version-not-draft`, `version-frozen`, `section-too-large`, `phase-not-synthesis` (report_draft); `ordinal-unbound`, `import-unmarked`, `hash-transcription` (report_bind) |
| the briefing's record | `questions-required`, `questions-entry`, `topic-blank` (topic_questions) |
| the dispatch contract | `unknown-tool`, `write-guard`, `tool-deadline`, `tool-failure` (harness) |
| the subagent door | `profile-unknown`, `band-overlap` (subagent_spawn); `unknown-run` (subagent_status) |

The census over these ids — 85 fixture sections plus the briefing pair's in-code
ids and the harness's four — is the tripwire surface (I07).

**Sources:** v1 DESIGN §2, §6; BRIEF §7.
### 3.9 Success-side teaching notes (frozen)

Teaching does not live only in refusals — the PoC's advisory answers are adopted
as contract, frozen here and byte-pinned against this section by the serial suite
(`test/tools/texts_test.rb` splits the live document on this heading and equates
the seven backticked notes with the `Kquest::Tools::Texts` constants). The frozen
notes, one physical line each:

- **the bare note**, on a claim created satisfying nothing:
  `(satisfies nothing — add terminal, derives_from, or frontier_add before the phase gate)`
  — the closure law (L2) taught at the moment the debt is minted.
- **the unreferenced note**, on a claim created with no evidence:
  `(unreferenced — claims need ≥1 evidence node before the phase gate)`
  — the law the BRIEF enforces at the phase boundary, not at the claim's write
  (BRIEF §7: the three zeros are computed at every boundary and shown exactly as
  enforced); the note makes the debt visible at creation.
- **the coercion note**, on a coerced success:
  `(coerced <what> — the tool-call layer stringified a complex value; nest it under fields: to avoid)`
  (§2.10).
- **the dedup candidates note**, on claim creation with near-duplicate hits:
  `dedup candidates: [K<m> (near_dup, cosine 0.82)] — attach evidence to the existing claim or reword if genuinely distinct; nothing is auto-merged`
  (§2.3: dedup by construction — exact refused, near surfaced, never auto-merged).
- **the budget echo**, on every web result: `web_calls=<used>/<cap>` (§3.6).
- **the cap-continuation note**, on every capped listing:
  `(capped at <n> rows — resume with after:"<last-id>"; ordering is principled, never shuffled)`
  (§3.5: the cap note keeps the blind spot queryable, L17).
- **the overlap note**, on an overlapping-but-distinct citation ingesting:
  `(overlaps <E>, bytes <s>–<e> — a different reading of an overlapping range is independently citable; exact duplicate ranges are refused)`
  (§2.3).

**Sources:** v1 DESIGN §3.9; DR-01; DR-02; DR-07; DR-09; BRIEF §7.

## 4. Artifacts and checkers

**Sources:** v1 DESIGN §1, §10; DR-18; BRIEF §9.

### 4.1 The fixtures — the byte source of record

`artifacts/fixtures/*.md` are the BYTE SOURCE OF RECORD: `Kquest::Tools::Texts`
parses them at runtime — no refusal text, canonical call or answer shape is copied
into any tool, query object or test (copies drift). The strict format is law: a
`## <tool_name>` header; a `### canonical` section whose fenced `json` blocks are
the canonical calls; one `### refusal: <class_id>` section per class, each with
EXACTLY ONE `REFUSAL:` line inside a fence plus an `EVIDENCE:` cell citing the
PoC note (file + section) or `schema-law (<named constraint/view>)`; an optional
`### answer:` segment for the frozen answers. `artifacts/check-fixtures.sh`
parses the same format and equates the fixture set with the `tools` block in
both directions.

By design, some lines are BYTE-IDENTICAL copies across fixtures — every class a
tool raises lives in its own fixture, so `unknown-chapter` and `chapter-retired`
are byte-identical in `claim_add.md`, `frontier_add.md`, `frontier_file.md` and
`chapter_build.md` (pinned against `frontier_file.md`'s), and `evidence_add.md`
borrows `source_read`'s `unknown-source` — and some are borrowed, ONE copy with
named borrowers: `invalid-cursor` lives in `list.md` (`search`, `source_list`,
`frontier_list` borrow it) and `retrieve` borrows the zero-match answer law.
`harness.md`'s four texts keep their landed `ToolHarness` constants, and the
loader's byte-comparison proves the fixture and the code agree. The two briefing
tools are the exception by rule (§2.7, DR-17): in-code shape, no fixture — the
registry test pins that every CENSUS tool's description opens with its fixture's
canonical call, and both tools' in-code descriptions open with a code fence.

**Sources:** v1 DESIGN §1, §3; DR-17; DR-18; BRIEF §8.
### 4.2 What is machine-checked here, and how to run it

- **`artifacts/check-fixtures.sh`** proves the census and the strict format: every
  fixture parses, every `EVIDENCE:` cell resolves (a PoC path with its section
  suffix stripped, or a schema object present in the DDL artifacts), the required
  refusal classes are present, the headers are globally unique, and the fixture
  set equals the `tools` block 1:1 BOTH directions. It does NOT compare a refusal
  text against the code — the tool tests do that (`test/tools/*_test.rb` pin the
  rendered refusals, the canonical calls and the answer shapes verbatim, and
  `test/tools/texts_test.rb` byte-pins this document's §3.9 notes).
- **`artifacts/check-coverage.sh`** (amended 2026-12-06 under R-12, the I06
  precedent) proves the traceability rows R-047..R-055 once each; the DECISIONS
  structure — every record either a two-line stub (the archived header plus the
  v2 section, one pointer line) or a full record with Status, Decision,
  Rationale, Alternatives considered; the parity block 1:1 both directions
  against the `status` and `quest_status` fixtures' result lines; and prior-law
  immutability (I01–I04 byte-identical to the ratified state).
- **The census tests** (`test/design/`): `fixtures_census_test.rb` (the strict
  format, the floors — at least 28 tools, 85 refusal sections, 2 answer
  segments — every fixture tool a registered tool, every evidence cell
  resolving), `coverage_census_test.rb` (the traceability rows and the DECISIONS
  parse law), `consumption_census_test.rb` (the I08 consumption map's I05-owned
  rows resolve against this directory).
- **`script/readme_census.sh --check`** — the repository README's census block
  matches source (29 registered tools, 85 frozen refusal texts).
- **The checker class** (the corpus's own run loop): I06's, I07's and I08's
  coverage checkers pin this directory byte-identical to its ratified state, so
  they are RED on any in-lane edit of it (including this edition's) and GREEN
  again once the lane merges — a drift here can never silently pass the corpus.
  I08's consumption checker greps this document for its two fixed anchors
  (`tool inventory`, `restricted-tool profiles`) — a missing anchor is a
  derivation break.
- The fidelity harness (`script/design_fidelity_check.sh`) does not read this
  component (no DDL, seed or migration artifact is I05's).

**Sources:** v1 DESIGN §10; DR-18; BRIEF §9; I06 §4; I08 §4.

### 4.3 The traceability table — R-047 to R-055

| R-item | Status | Carried by (v2) | Destination |
|---|---|---|---|
| R-047 | DESIGNED | §2.1 the inventory + the `tools` block; §2.2–§2.8 the tool tables and canonical blocks; the fixtures (canonical calls + frozen refusal texts) | implementation contract tests → the implementation arc |
| R-048 | DESIGNED | §2.9 the teaching grammar; §3.3 the dialect and locate law; §3.9 the frozen notes; DR-01 | SKILL-side law text → ENTRY 6 |
| R-049 | DESIGNED | §2.10 the coercion write-back boundary; T-COERCE (§3.2); `test/tools/coercion_test.rb` | the implementation arc's tests |
| R-050 | DESIGNED | §2.10 one container name (`fields:`); the `flat-nested-collision` refusal; DR-03 | — |
| R-051 | DESIGNED | §2.11 status = gate parity, the parity block 1:1 both directions (machine-checked) | gate wiring → ENTRY 6 |
| R-052 | DESIGNED | §2.2 the corpus/web tools (chunk-parcel reads, grep, the listing; budget echo, auto-indexing, duplicate-fetch, empty-fetch); §3.5, §3.6 | the never-reportless finisher → ENTRY 6 |
| R-053 | DESIGNED | §2.6 the report tools (draft on the session's version, local ordinals, the binding pass, `%{section}` places); §3.6's budget routing | re-synthesis routing → ENTRY 6 |
| R-054 | DESIGNED | §2.2 `retrieve` — hybrid behind the registry, no model parameter for any value, not advertised; T-NOMODEL | BM25 slot adoption → operator ruling with data (I03 DR-09) |
| R-055 | DESIGNED | §3.3 refusal-locates; §2.9 the recipes and stray-hints; DR-01 | — |

**Sources:** v1 DESIGN §10; BRIEF §9.
## 5. Retired / superseded

The first edition's clauses that did not survive, each named in its own words with
its verdict and authority (the project brief's supersession ledger is BRIEF §9;
the archived text is `design-archive/v1/I05-tool-surface/DESIGN.md`, not required
reading):

| v1 clause | verdict | authority | where it stands in v2 |
|---|---|---|---|
| the twenty-four-fixture inventory — one fused graph operation and its node-set updater carrying the whole write surface | superseded | the domain split (I01 DR-25) | §2.3's four graph-write tools (`claim_add`, `evidence_add`, `claim_set`, `edge_add`), each with its own fixture |
| a frozen fixture file for every tool, stated as the format's own law | amended | DR-17 Decision (1); R-12 (ruled 2026-12-06) | §2.1: the census counts fixture headers — 27 tool fixtures plus the `harness` contract; the two briefing tools carry the in-code shape, no fixture |
| the union's label discriminator on claim and evidence shapes | retired | DR-14 (a structural key is never a field value) | §2.10's reserved-key law (`Fields::RESERVED`); the canonical shapes carry no label |
| `source_read` as line-offset slices with a sixty-line window | superseded by the machine | DR-04's ruling A stands (the hard cap); the landed tool reads chunk parcels | §2.2: `src`, `chunk`, `limit` (default 5 chunks), capped at `engine.read_slice_cap_chars` (8000) |
| the byte-offset legal-fields list and its stray-hints | amended | the machine (`lib/kquest/tools/fields.rb`) | §2.9: evidence carries `src span reading`; the hints name where a stray key belongs |
| per-line budget records carrying scope, value and a mode token | superseded | the machine (`lib/kquest/tools.rb`'s `quest_budget_mode`) | §3.6: the mode is the quest's `process_config["modes"]` row under `quest.web_call_budget` — all three enforce by default at the boundary, and §3.6 names this reader's `advisory` fallback |
| the v1 law numbers — the budget line under the old ninth law, the caps law under the old fifteenth, the parity law under the old sixth | amended | BRIEF §6's ledger | §3.1: L14 (budgets enforce), L17 (no blind spots), L8 (integrity at the boundary) |
| the three zeros stated as the gate's own closure verdict, with the decompose phase's extra counter | superseded | BRIEF §6 L8, §7 | §2.11: the zeros are parity fields computed at every boundary and shown as enforced; `decompose_remaining` is a field like the rest; the verdict is the boundary's routing (I06) |
| the frontier mass floor as a gate the phase transition machinery reads | retired | BRIEF §6 L4, L6 | §2.11: the parity block's mass row is a `rule:` — mass is reported, never owed; nothing ends a quest on the frontier's shape |
| a budget stop routed by the tool surface's own table | superseded | I06's routing table | §3.6: the tool surface refuses (hard) or teaches (advisory); the stop's routing is the boundary's law |
| the codebook's filed-questions sentence — the filed set described as the map itself, with an instruction against working them | amended | DR-16 (the one filing vocabulary) | §2.4: filing is the promotion from map to queue; the unfiled are the map; §2.12's rows teach it |
| the container law carried over the node tools' own vocabulary | amended | DR-03 with DR-14's reserved sets | §2.10: `fields:`, the flat/nested collision refusal, the per-tool reserved keys |
| the fused write's claim-without-evidence and witness-without-edges refusal texts | superseded | the tool surface (BRIEF §7) | §3.8's refused-when list; edge-min itself is OPEN, never decided (D36, §6) |
| `retrieve` advertising the two keys it refuses for any value | retired | DR-14 | §2.2: `model` and `quest` are refused and not advertised |
| `frontier_file`'s two field names that named what the tool does, not what it accepts | retired | DR-14 (ruling C) | §2.4: `claim` and `chapter_position` |
| the operator profile described as the unrestricted registered surface | superseded by the machine | the seeded row (`config/db/seeds.rb`) | §2.1: `operator` carries 25 names — three short of the phase surface (D27 (2), §6) |
| three closure types on `frontier_close` | superseded | DR-13 | §2.4: five closures; the two verdict closures carry a note |
| the implementation deferral — the fixtures as contract, the tools unbuilt | landed | the implementation arc | the whole of §2: the tools run, the loader parses the fixtures at runtime, the harness wraps every call |

**Sources:** v1 DESIGN §2, §3, §5, §7; DR-04, DR-13, DR-14, DR-16, DR-17; BRIEF §9.

## 6. Open

In the BRIEF's and the BACKLOG's words, the open questions that touch this
surface — asserted nowhere as law:

- **The naming audit's residue** (BACKLOG D27, ruling C): the `node` → `claim`
  rename left names behind (`node_get`, `claim_set`'s `node` parameter,
  `node-tools` vocabulary); `edge_add` carries both a `type` and a `kind`
  (`derives_from` and the declared derivation kind); the corpus prefix `src`
  stands where `source` reads better; parameter descriptions wait on the audit.
- **`evidence_detach`** (D35): no tool detaches evidence from a claim; the ask is
  open.
- **The three zeros' discoverability** (D35): the tool list names `status`; whether
  the boundary's routing teaches it harder is the finisher critique's ask.
- **Edge-min — OPEN, never decided** (D36; R-5): a claim without evidence and a
  witness without edges are not machine-refused today; the fix's shape is not
  ruled.
- **The briefing over-produces** (BRIEF §10): many chapters and questions even on
  narrow prompts; the intended behavior is fewer, wider questions — a briefing
  change, not a tool-surface one ([§2.7](#27-the-briefings-two-tools)).
- **`report_draft` outside synthesis** and the finisher's durable artifact (D35 —
  I06's and I07's to resolve).
- **The two landed chapter-resolution copies** (D28 (4)): `frontier_file.rb` and
  `frontier_add.rb#resolve_chapter!` still stand beside the one helper
  `CreationCommon#resolve_chapter!` — re-homing them is the reconciliation's call.
- **The seeded operator profile and the ladder's copy** (D27 (2)): neither
  carries `frontier_file`, `frontier_list` or `chapter_build`; a spawned
  operator-profile subagent can neither list nor file the map, and the rung gates
  call none of the three.
- **The operator's confirm or countermand of the two surface appends** (D27 (5)):
  `frontier_list` (DR-16) and `chapter_build` (DR-17) ride
  `PhaseRunner::OPERATOR_SURFACE` by each record's declared widening — the
  operator's ruling on both appends together is awaited.
- **Needs not retrievable by name** (D27 (1)): needs ride the dense leg only; the
  retrieval repair (minting the need embed job) is a pipeline change, deferred with
  the cause recorded.
- **The fidelity residue** (D28): the design↔migration reconciliation's measured
  set — no line of it is I05's.

**Sources:** BRIEF §10; BACKLOG D27, D28, D35, D36; R-5; DR-16, DR-17.
