# I02 — cross-quest: DESIGN
> Second edition — re-baselined 2026-12-06 from the November ratification
> (`design-archive/v1/I02-cross-quest/`) and its 19 decision records under BRIEF v2.
> Every section names its sources.
> Where this document and the machine disagree, the machine wins.

Cross-quest is the component that answers one question: **what crosses a quest boundary, and on what
terms?** A quest is a closed world by construction — its claims, its evidence and its map are its own
(BRIEF §8 D3) — so everything that leaves or enters that world is stated here: the canonical-claims
view that lets one quest see another's claim without merging into it (§2.1), the lineage stamps that
record how a quest was born (§2.2), the audited lifecycle with its archive and its re-open door
(§2.3), the graph fingerprint that makes staleness visible rather than impossible (§2.4), the report
version chain and its one standing pointer (§2.5), the deterministic citation binder that turns
inline ordinals into cited sources (§2.6), and the visibility layer that is the only way a row of one
owner becomes readable by another (§2.7).

It is written against the machine, not against the first edition's prose: `config/db/structure.sql`
(the six tables, the four views and every constraint named here), `lib/kquest/queries/report_binding.rb`
and `lib/kquest/queries.rb` (the citation index and the staging ordinal), `lib/kquest/tools/report_draft.rb`
and `report_bind.rb` (the draft allocator and the binding pass), `lib/kquest/ui/operator_write.rb`
(the re-open door's transaction) and `slices/quest/actions/{archive,console_reopen}.rb`,
`slices/reports/actions/{report_flip,report_import_mark}.rb` (the four console doors). Where this
document and any of those disagree, the machine wins and this document is the defect.

How to read it. Each numbered section ends with a one-line **Sources:** — the first edition's sections
it replaces, the decision records folded into it, and the BRIEF clauses it derives from. `DR-nn` is
bare for this component's records and prefixed (`I01 DR-06`) for a neighbour's; the live
`DECISIONS.md` carries a two-line stub per archived record naming the section that now states it, and
the full records are in the [archive](../../design-archive/v1/I02-cross-quest/) — preserved, never
required reading. [§5](#5-retired--superseded) names what the first edition said that no longer
stands, each clause in this document's own words with its authority;
[§6](#6-open) names what is open, in the BRIEF's words and asserted nowhere as law.

## 1. What this component is for

I02 owns the laws that bind quests to each other and to the things outside them, and nothing else:

- **The canonical-claims view** (§2.1) — the hub: one derived row per `(user_id, canonical_text,
  terminal_type)` over the quest-scoped `claims` table, with a reuse lookup that is a query, a
  divergence flag that is a signal, and no stored state to reconcile (BRIEF §8 D3).
- **Quest lineage** (§2.2) — the semantics of the three `quests.provenance_kind` values and the
  recursive ancestor walk `v_quest_lineage`: what a continuation copies and what it never copies.
- **The quest lifecycle** (§2.3) — `quest_lifecycle_events`, the ten legal transition pairs, the
  archive door with its mandatory payload, and the one door out of `complete` (BRIEF §4 step 5,
  §6 L18).
- **The fingerprint law** (§2.4) — `v_quest_graph_fingerprint`, the pinned fingerprints on archive
  rows and report versions, and `tw_fingerprint_drift`: drift is detected, never prevented.
- **Report versions** (§2.5) — `report_versions`: the append-only chain, the one standing pointer,
  the allocator, and the session scope stated as the law as it stands.
- **Citation binding** (§2.6) — `report_citations` and the deterministic finalization pass: the
  index, the import manifest, `[^n]` = `C<n>`, the footnote block, and the refusals that teach.
- **Visibility and sharing** (§2.7) — `workspaces`, `workspace_members`, `resource_grants` and
  `v_resource_visibility`: one grant mechanism over owner-scoped rows (BRIEF §8 D6).

**What it does not own, and does not restate.** It owns no tool surface and no refusal text of its
own (I05 owns the tools, their canonical calls and their frozen refusals); no phase kind, no
transition row and no stop rule (I06 owns the process, `config/db/seeds/transitions.tsv` is its law
of record); no loop, session or context mechanics (I04); no retrieval index, embedding or dedup
machinery (I03); no tripwire sweep or verification machinery (I07); no slice, event stream or user
interface (I08). Where this document needs one of those, it links to it and states only the contract
it consumes. The model it builds on — sources, claims, evidence, edges, the map, the skeleton,
sessions, the phase row — is I01's, consumed as frozen.

**The requirements it carries** are R-019 through R-027 (BRIEF §11: the v1 requirements catalog is
archived, and a v2 design document carries its own traceability): the hub, its reuse and divergence
surfacing (R-019, R-020), lineage (R-021), the lifecycle (R-022), the report chain (R-023), stale
hygiene (R-024), the visibility layer (R-025), the binding pass (R-026) and imports (R-027). [§4.2](#42-the-traceability-table--r-019-to-r-027)
is the table; every row is DESIGNED and names the section that carries it.

**Four readings are load-bearing, and a reader who takes only these away has the right model.** (1)
The lifecycle is **ten legal pairs**, `complete → active` among them; the one door out of `complete`
is the ledgered re-open, which mints the phase the work resumes onto; `archived` never re-opens and a
re-open touches no report (§2.3). (2) Report versions are **append-only with one standing**, and the
version chain is **scoped to the session that created it** — a fresh synthesis session starts an empty
draft; that is the law as it stands, and the carry-forward question it produced is OPEN (§2.5, §6).
(3) The citation index reads **every staged source** with no role predicate, and `[^n]` is the
staging ordinal `C<n>` the `source_list` tool renders (§2.6). (4) `v_resource_visibility` computes the
scope of **sources alone**; tenancy is the only structural scope and the ladder is additive (§2.7).

**Sources:** v1 DESIGN §1, §2, §12; BRIEF §3, §4, §6 L18, §8 D3, §8 D6, §8 D8, §11.

## 2. The design

Six new tables, four new views, and three additive unique keys on frozen I01 tables (DR-15 as
amended; §3.2), in four groups. **The hub** is a derived view, not a table: `v_canonical_claims` with
identity `(user_id, canonical_text, terminal_type)`, and `tw_hub_divergence` over it (§2.1). **The
lifecycle**: `quest_lifecycle_events`, the audited state machine, whose archive rows carry the
verification gate, the counts at freeze and the pinned fingerprint (§2.3), read for drift by
`tw_fingerprint_drift` (§2.4). **The report chain**: `report_versions` (the append-only chain about
report bodies, each version pinning the quest fingerprint it was synthesized against) and
`report_citations` (the binding pass's output — in-corpus rows and explicit imports) (§2.5, §2.6).
**Access**: `workspaces`, `workspace_members` and `resource_grants`, one mechanism, `source_id` as the
one resource column (§2.7). The fourth view, `v_quest_lineage`, walks the ancestor chain (§2.2); the
fourth group member is the fingerprint view `v_quest_graph_fingerprint` (§2.4).

Cross-quest reads work directly on quest-scoped rows by design (BRIEF §8 D3): every query family reads
quest-scoped rows, and the hub is a derived index over them — never a gate, never a store. The two
doors that write are the lifecycle's (`slices/quest/actions/archive.rb` and
`slices/quest/actions/console_reopen.rb`, §2.3) and the report's (`lib/kquest/tools/report_bind.rb`
and the two console actions, §2.5, §2.6). Nothing in this document asks another component to enforce
one of its laws (L13: one writer per law).

**Sources:** v1 DESIGN §2; DR-16, DR-17, DR-18, DR-19; BRIEF §8 D3, §8 D6, §8 D8, §6 L13.

### 2.1 The hub — canonical claims as a derived view

The hub is one view over `claims` — no table, no stored membership, nothing derived to invalidate
(BRIEF §8 D3: "canonical claims as a derived view — no approval workflow; divergence is a signal").
Identity is **`(user_id, canonical_text, terminal_type)`**: exact-text matches that disagree on their
terminal type are *distinct* hub entries (DR-16's operator ruling, 2026-11-22), so there is no
reconciliation step in this component at all — nothing is adopted into the hub and nothing is refused
by it.

| column | derivation |
|---|---|
| `user_id` | the owner whose claims derive the entry — the tenancy key, as for every domain row (I01 DR-01) |
| `canonical_text` | `claims.canonical_text`, the I01 generated column: `NORMALIZE(text, NFC)`, ASCII whitespace collapsed, trimmed. The derivation is therefore exact-match **on the normalized form**, with no second normalizer in this component to drift from it (DR-02's ruled option A) |
| `terminal_type` | the entry's typed axis; NULL means "unterminated occurrences", and is a grouping value like any other |
| `member_claim_ids` | `array_agg(id ORDER BY quest_id, id)` — the membership, in a deterministic order, computed per read |
| `quest_count` | `count(DISTINCT quest_id)` — across how many quests the text/type is held |
| `first_seen` / `latest_seen` | `min`/`max` of the members' `created_at`; informational, never part of identity |
| `type_divergent` | a windowed `count(*) FILTER (WHERE terminal_type IS NOT NULL) OVER (PARTITION BY user_id, canonical_text) > 1` — TRUE on every entry of a text that carries more than one non-null terminal type |

**Coverage.** Every claim lands in exactly one hub entry: the view groups `claims` by the identity
triple, so nothing is adopted, nothing refused, nothing lost — a claim cannot be absent from a view
that reads the table it lives in. **Coexistence.** The same text with two terminal types is two
sibling rows, both members of the same text; the fixture pair is a `primary-empirical` and a
`residual-uncertainty` reading of one plateau sentence. **Divergence is a signal, not a refusal.** An
unterminated claim (terminal type NULL) is its own entry value and is *not* by itself divergence: one
quest concluding a terminal while another is still reading is ordinary mid-flight state. Divergence —
one text, more than one distinct non-null type — is surfaced by the `type_divergent` flag and
collected by the tripwire view `tw_hub_divergence`; the adjudication belongs to the quest that holds
the claims, not to the hub, because the hub holds no rows to repair (I07 owns the sweep; §3.3).

**The reuse lookup is a query.** For each claim of a focus quest, the hub entries sharing its
canonical text whose members sit in *other* quests — with those members named — is one join; the
artifacts' query family M1 is that join. The value is the one the ruling preserved: a validated
reading is drawable-on by a later quest without re-deriving it, at zero operator load and zero stored
state. **Evidence is never copied, and never owned by the hub.** A hub entry's witness set is the
union of its member claims' evidence, reached through `member_claim_ids`; the hub is an index over the
graph, not a second graph (BRIEF §6 L11, and §2's "the graph is the product").

**Near duplicates are the designated slot, not a feature of this document.** Texts that differ in
wording but not in meaning need similarity scores, which are I03's embedding registry and the
near-duplicate candidate generation that rides it
([I03's dedup seam](../../design-archive/v1/I03-retrieval/DESIGN.md#9-dedup-by-construction-r-036-and-the-i02-seam)).
Nothing in the machine scores similarity today, and this document claims nothing about it.

**The growth path (DR-16).** Materializing the identity as a table — when embeddings make near-dup
real — is the recorded path, not a scheduled change; the unsalted content-hash URN algorithm the first
edition preserved (DR-03) is recorded with it, and the canonical-claim grant kind returns to
`resource_grants` at the same time (§2.7, §6). Cross-user pairing is deferred behind the visibility
layer and needs both a ruling and an authorization model (§6).

**Sources:** v1 DESIGN §2, §3.1, §4; DR-01, DR-02, DR-03, DR-06, DR-07, DR-16; BRIEF §3, §6 L11, §8 D3.

### 2.2 Quest lineage — what a continuation copies, and what it never copies

I01 froze the stamps on `quests`: `provenance_kind` with `ck_quests_provenance` admitting `fresh`,
`from_corpus` and `graph_graft`, `source_quest_id` paired with them by `ck_quests_provenance_pair`
(`fresh` ⇔ no `source_quest_id`), and `claims.origin_quest_id` for a grafted claim. The stamp that
creates the edge lives on the **descendant**, which is why the lineage view labels each hop with the
descendant's kind: "how this quest was born", not "what its parent was".

| `provenance_kind` | the corpus (`quest_sources`) | the graph (claims, evidence, edges, the map) |
|---|---|---|
| `fresh` | staged by the quest's own briefing and build | built fresh; no ancestor |
| `from_corpus` | copied at init — an **at-init snapshot**, never a live sync: the ancestor may keep fetching, and the child does not follow | built fresh. Claims are question-relative; the frontier discipline is honest only if the question is singular |
| `graph_graft` | copied at init (a superset of `from_corpus`) | the ancestor's claims under `origin_quest_id`, each carried by a **quest-salted URN** minted for the child (I01 DR-06 — a claim URN is never rewritten, so a copy is a new row); evidence re-anchored to the same spans in the child's quest (span uniqueness is per quest); open map entries re-posed with their inherited scores |

`v_quest_lineage` is the recursive ancestor walk: `WITH RECURSIVE`, seeded on the quests that have a
`source_quest_id`, joining each ancestor upward, **capped at depth 20** — and it carries, per hop, the
ancestor's id and topic, the walk's depth and `via_provenance_kind`. A continuation therefore names
its whole ancestry, and a hop names the stamp that made it. Cross-quest claim identity is the
**hub's** — `(user_id, canonical_text, terminal_type)` (§2.1) — never a URN's: two quests holding the
same canonical text hold two claim rows with two URNs and one hub entry.

**What the machine has, and what it does not.** The stamps, the pairing constraint and the view are
law today. **No door writes `from_corpus` or `graph_graft` today**: the create surface inserts
`provenance_kind: "fresh"` and nothing else (`app/actions/dashboard/create_quest.rb`), so lineage rows
exist only for a quest an operator or a future graft operation stamps. The graft copy itself — one
transaction that copies rows and re-poses the map — is a tool-time operation that is not built, and
this document does not assert it ([§6](#6-open)).

**Continuations are the recommended shape, and no longer the only one.** A new question still gets a
new quest more often than not; since DR-18 it is a recommendation of practice, not a constraint: a
completed quest may be re-opened in place (§2.3). Nothing in the schema or the tools refuses either
route.

**Sources:** v1 DESIGN §5; I01 DR-06, I01 DR-18; BRIEF §3, §6 L18, §8 D3.

### 2.3 The quest lifecycle — ten legal pairs, the archive, and the re-open door

`quests.state` is one of five values — `active`, `paused`, `complete`, `stopped`, `archived`
(`ck_quests_state`, I01) — and the **ledger, not the column, is the state diagram as law**:
`quest_lifecycle_events` records every transition with `from_state`/`to_state` (both in the five-value
vocabulary, `ck_qle_from_state` / `ck_qle_to_state`), the `actor` (`ck_qle_actor`:
`operator` or `orchestrator` — I01 DR-08's promotion, BRIEF §6 L13's audited calls), `occurred_at`,
an optional `note`, and — on archive rows only — the payload the next paragraphs name. Keeping
`quests.state` in step with the ledger is the door's own transaction, never a bare column update
(§3.3, Q-SYNC).

**The ten pairs.** `ck_quest_lifecycle_transition` is ten OR-ed state pairs — the boundary as a
named CHECK, so an unledgerable transition is unrepresentable rather than merely discouraged.
In the order the constraint lists them:

| from | to | what the pair is |
|---|---|---|
| `active` | `paused` | the steering door (BRIEF §5, §6 L15) |
| `paused` | `active` | resume |
| `active` | `complete` | the finisher completed clean — never reportless (BRIEF §2, §4) |
| `paused` | `complete` | the same, from a paused quest |
| `active` | `stopped` | a stop rule or the operator |
| `paused` | `stopped` | the same, from a paused quest |
| `stopped` | `active` | restart (the PoC's phase-cap restart precedent) |
| `complete` | `active` | **the re-open** (DR-18: a logged law amendment, operator ruling 2026-12-02) |
| `complete` | `archived` | the freeze |
| `stopped` | `archived` | the freeze, from a stopped quest |

There is no pair **out of** `archived`, and no pair into `archived` from `active` or `paused`: the
freeze is reachable only from a finished quest, and `archived` never re-opens (BRIEF §6 L18).

**The archive door.** `slices/quest/actions/archive.rb` — `POST /quests/:quest_id/archive`,
visibility-gated, one `for_update` transaction. It accepts a quest in `complete` or `stopped` only;
anything else is a 422 with **no ledger row, no state change** and a message naming the states the
arm does take. It then requires a **complete verification phase** — the freshest one by
`created_at desc, id desc` — and refuses with a 422 when the quest has none, because the payload is
not optional:

- `verification_phase_id`, bound by `ck_quest_lifecycle_archive_pair` (archive ⇔ present) and by
  `fk_quest_lifecycle_verification`, a composite FOREIGN KEY over
  `(verification_phase_id, quest_id, verification_phase_kind, verification_phase_state)` referencing
  `phases (id, quest_id, kind, state)`; the kind and state literals ride the row as
  `DEFAULT 'verification'` / `DEFAULT 'complete'` columns pinned by `ck_qle_verification_kind` and
  `ck_qle_verification_state`. "Archived without a completed verification" is therefore not a shape
  the table can hold (probes X17, X18, X19).
- the three counts — `claims_at_archive`, `evidence_at_archive`, `frontier_open_at_archive`, read
  from the quest's rows at that instant — bound by `ck_quest_lifecycle_archive_counts_pair`
  (archive ⇔ all three present) and by their three non-negative CHECKs (X20, X21).
- `graph_fingerprint`, read from `v_quest_graph_fingerprint` in the same statement sequence, bound by
  `ck_quest_lifecycle_archive_fingerprint_pair` (archive ⇔ present) and by
  `ck_qle_graph_fingerprint_format` (64 lowercase hex; X43, X44).

Once-only is `uq_quest_lifecycle_archive_once`, a partial unique index on `(quest_id) WHERE to_state =
'archived'` (X16). **The payload is a record, not a lock.** After the freeze the graph may legally
move — rework in place is legal (§2.4) — and every pinned count and the pinned fingerprint then differ
from live; that difference *is* the signal, read by `tw_fingerprint_drift`'s `archive_pin` row. The
freeze records what the graph was; it does not forbid the graph from becoming something else.

**The re-open door — the one way out of `complete`.** `POST /quests/:quest_id/reopen` →
`slices/quest/actions/console_reopen.rb` → `Kquest::Ui::OperatorWrite.reopen!`, owner-gated (a
non-owner's quest is a 404 — existence is never leaked). One `for_update` transaction, four numbered
steps:

1. **The kind is named and validated.** The operator names the phase kind the quest re-opens onto;
   an empty kind is refused with the live catalog listed, and a kind outside `ck_phases_kind` — read
   from the constraint's own definition, never a Ruby list — is refused with the catalog too.
2. **The state must be `complete`.** Every other state is refused with its own next step
   (`REOPEN_NEXT_STEP`): `active` "is already running — there is nothing to re-open"; `paused` names
   the resume door; `stopped` names the restart door; `archived` says "archive is the freeze — a
   re-open never leaves it; continue the work in a new quest".
3. **A live writer refuses the door.** If a session currently holds the quest, the supervisor's
   frozen write-guard refusal is raised instead (one active writer per quest, BRIEF §6 L15) with the
   hand-off's next step: end the session first.
4. **The mint, then the state, then the ledger row.** A `pending` phase row is minted for the named
   kind with `round_no` = that kind's current phase count + 1; `quests.state` becomes `active`; ONE
   `quest_lifecycle_events` row lands with `from_state`/`to_state` = `complete`/`active`, `actor`
   `operator`, and **no** verification phase, counts or fingerprint — the archive pairs bind archive
   targets only (X46, X47). The note names the operator and the mint. Every refusal precedes a write
   or rolls the whole transaction back: no phase, no state change, no row.

**Why the door mints.** The runner's resume path evaluates the boundary from the quest's *latest*
phase; a completed quest's latest phase is `verification`, so a re-open that flipped only the column
would have `verification → quest-done` fire again on the next tick and bounce the quest straight back
to `complete`. The mint is what makes the re-open mean something: further work is a legitimate section
of the same quest (BRIEF §4 step 5). The console's default kind is the mode's own entry kind
(`REOPEN_KIND_BY_MODE`: `report → settle`, `depth → corroborate`, `breadth → explore`,
`library → survey`) — the same table the briefing hand-off reads (I01 DR-24 to DR-26).

**Reports are never touched by re-opening.** The transaction writes `phases`, `quests` and
`quest_lifecycle_events` and nothing else: the standing report version stays standing, its pins stay
pinned, and its citations stay bound. A re-open adds work, not prose.

**Sources:** v1 DESIGN §3.2, §6; DR-08, DR-09, DR-18; I06 DR-04; I01 DR-08, I01 DR-24, I01 DR-26; BRIEF §4, §5, §6 L13, §6 L15, §6 L18.

### 2.4 The fingerprint law — drift is detected, not prevented

**The law.** Every quest has a **graph fingerprint**: a sha256 over a canonical serialization of the
quest's graph and corpus state, computed on demand by `v_quest_graph_fingerprint` (one row per quest).
Archive rows record it at the freeze (§2.3); report versions pin it at synthesis (§2.5). Drift between
a pin and the live graph is a visible staleness signal (`tw_fingerprint_drift`), never a refusal: a
completed or archived quest may be reworked in place — the operator's revisit-in-place pattern, which
the PoC ran on — and the drift is exactly what makes that rework visible afterwards (DR-17).

**The serialization** (the view implements it verbatim; the version tag changes if the spec ever
changes):

- The document is the version line `kquest-graph-fingerprint/1` followed by **six sections**, in a
  fixed order — `corpus`, `claims`, `evidence`, `edges`, `derivations`, `frontier` — each rendered as
  its name, a colon and its rows.
- **Field encoding is netstring-style and NULL-safe.** A NULL field is the single character `N`. A
  non-null field with text form `v` is `S`, the byte length of `v` in UTF-8, `:` and `v` — so the
  empty string is `S0:` and is distinct from NULL. Fields of a row are joined by `;` (each
  self-delimits, so the join is unambiguous); rows are joined by one newline; sections are joined by
  one newline, and an empty section is its name and a colon with nothing after it.
- **Each section's rows have a total order**, taken from the table's own quest-scoped unique key:
  `corpus` by `source_id` (fields: source_id, `extract(epoch from added_at)::text`); `claims` by
  `(quest_seq, id)` (quest_seq, id, canonical_text, terminal_type, terminal_basis, origin_quest_id);
  `evidence` by `(source_id, span_start, span_end, id)` (id, source_id, span_start, span_end,
  span_text, reading); `edges` by `(evidence_id, relation, position)` (evidence_id, relation,
  claim_id, position); `derivations` by `(claim_id, position)` (claim_id, parent_claim_id, position);
  `frontier` by `need` (claim_id, need, uncertainty, relevance, state, closure_type). Values render as
  `uuid::text`, decimal integers, and enum text.
- **Deliberately excluded:** `quests.state` and every `created_at` stamp. The fingerprint covers
  content, so a lifecycle transition — the archive itself included — never changes it, while any
  change to a claim, witness, edge, derivation, frontier entry or corpus row does.

`fingerprint(q) = encode(sha256(convert_to(S(q), 'UTF8')), 'hex')` — 64 lowercase hex characters, the
same format law as every other hash column in the system.

**Where it is pinned.** `report_versions.quest_fingerprint` is `NOT NULL`, hex-64 by
`ck_report_versions_quest_fingerprint`, written when the draft version is allocated
(`ReportDraft#draft_version` reads it from the view in the same transaction, §2.5).
`quest_lifecycle_events.graph_fingerprint` is present exactly on archive rows (§2.3).

**How drift is read.** `tw_fingerprint_drift` unions two pin kinds against the live view:
`pin_kind = 'report_pin'` — every report version whose pinned fingerprint differs from the quest's
live fingerprint, with its `version_seq` — and `pin_kind = 'archive_pin'` — every archive row whose
pinned fingerprint differs. A staler standing report is the loudest row, and it is I07's sweep to
adjudicate (BRIEF §6 L12; the tripwire catalog is
[I07's](../../design-archive/v1/I07-assurance/DESIGN.md#4-the-tripwire-catalog-r-069)). Nothing in
this component refuses a graph mutation on a finished quest — that precondition class died with DR-17.

**Sources:** v1 DESIGN §6; DR-17; I01 DR-09; BRIEF §6 L11, §6 L12, §6 L17.

### 2.5 Report versions — the chain, the standing pointer, and the session scope

`report_versions` is the version chain about report bodies: the body lives in object storage (BRIEF §8
D8), the row carries its content hash, its lineage and its pins, and one row per quest is the standing
pointer.

| column | law |
|---|---|
| `quest_id` / `version_seq` | `uq_report_versions_quest_seq` — a dense, never-reused chain per quest; `ck_report_versions_seq` keeps it ≥ 1 |
| `synthesis_phase_id` + `synthesis_phase_kind` | `fk_report_versions_phase`, a composite FOREIGN KEY over `(synthesis_phase_id, quest_id, synthesis_phase_kind)` referencing `phases (id, quest_id, kind)`, with `ck_report_versions_phase_kind` pinning the literal `synthesis` — "a report version without a synthesis phase behind it" is structurally unrepresentable (X22) |
| `created_session_id` | `fk_report_versions_session` over `(created_session_id, synthesis_phase_id)` referencing `sessions (id, phase_id)`: the writing session ran inside **that** synthesis phase (X25) |
| `model` | which model wrote this version; non-empty (`ck_report_versions_model_nonempty`) — re-synthesis economics read it |
| `body_blob_key` | `ck_report_versions_body_key`, `^reports/<quest-uuid>/v<n>\.md$` — the D8 placement law (X27) |
| `body_sha256` | the content hash of the blob, hex-64 by `ck_report_versions_body_sha` |
| `quest_fingerprint` | the graph fingerprint **at synthesis** (§2.4), NOT NULL, hex-64 (X42) |
| `standing` | `uq_report_versions_one_standing`, a partial unique index on `(quest_id) WHERE standing`: at most one standing version per quest (X24) |
| `bound_at` / `binding_pass` | `ck_report_versions_binding_pair` — `bound_at IS NULL` ⇔ `binding_pass IS NULL` (X26); the pass's name is non-empty when present |

**Append-only, one standing.** A version row is superseded, never deleted: the chain is the report's
history and its backup. The pointer moves; the rows do not.

**The allocator.** `ReportDraft#draft_version` — the write path behind the `report_draft` tool — reads
the quest's version whose `created_session_id` is **this session** and whose `bound_at` is NULL,
newest `version_seq` first; if there is none it inserts a new row at `max(version_seq) + 1` **under the
per-quest allocation lock**, with `body_sha256` of the empty string, `body_blob_key` derived from its
own id, the writing session and model, and `quest_fingerprint` read from `v_quest_graph_fingerprint`
in the same transaction.

**The session scope, as the law as it stands.** Because that lookup is keyed on `created_session_id`,
**a fresh synthesis session starts an empty draft**: the quest's prose lives on versions created by
earlier sessions, and this session does not read them, adopt them or extend them. That is the
mechanism, stated as plainly as the code states it. A re-synthesis is therefore a new synthesis round
— a new `phases` row at the next `round_no`, a new session, a new version row with its own model,
pinning the then-current fingerprint — and the prose of the earlier round stays exactly where it is,
on its own version. What that means for a report whose chapters were written across two sessions is
[§6](#6-open)'s question, recorded in the BRIEF's words and **not ruled here**.

**The standing flip.** Two writers move the pointer, each inside one transaction. The **binding pass**
flips it as the last step of finalizing a draft (§2.6): the version it just bound becomes standing.
The **console door** — `slices/reports/actions/report_flip.rb`, `POST
/quests/:quest_id/report/versions/:version_seq/flip`, owner-gated — moves the pointer to a version
that is already bound: a draft refuses ("a draft cannot stand; bind it first — the standing flag rides
the binding pass"), a version that already stands refuses ("the pointer is already on it"), and the
accepted call clears the current standing row, sets the target's and records the audit pair (tool
`report_flip`, old → new) — all in one transaction. The at-most-one law is the partial unique index's,
not a convention.

**Stale hygiene is structural, not a runbook.** No tool the synthesis session can call returns
report-body bytes: the tool surface has the two report tools (`report_draft` writes the session's own
draft; `report_bind` binds it, §2.6 — [I05 §2.6](../I05-tool-surface/DESIGN.md#26-the-reports-two-tools))
and nothing that reads a prior body. Report bodies are read by the finalization path (the session's
own draft) and by the rendering surface only, so a prior version cannot leak into a new synthesis
context by being present — the read path does not exist. Superseded versions keep `standing = false`
forever.

**Sources:** v1 DESIGN §3.3, §7; DR-10, DR-11, DR-17; I05 DR-14; I01 DR-13; BRIEF §3, §6 L11, §8 D8.

### 2.6 Citation binding — the deterministic index and the staging ordinal

The finalization pass is deterministic and total: the same body, the same corpus and the same import
manifest produce the same citations and the same footnote block, byte for byte.
`Kquest::Queries::ReportBinding` is its transcription, `lib/kquest/tools/report_bind.rb` is its door,
and the artifacts' `queries-i02.sql` B1 runs it as SQL over the fixtures. Five steps.

1. **The citation index** (`ReportBinding#citation_index`). The quest's **staged corpus**: every
   `quest_sources` row of the quest,
   joined to `sources` on `(id, user_id)`, with **no role predicate at all** — not a whitelist of
   today's two roles, because a whitelist is still a permission predicate and a third role would be
   un-citable by omission (DR-19). The order is `(added_at, source_id)`: a total order, cold-boot
   recomputable, independent of any embedding or ranking. Ordinals 1..N are reserved for it.
2. **The import manifest.** Sources a synthesis wants to cite from outside the quest's corpus ride the
   synthesis phase's `result.imports` — `{ordinal, source_urn, from_quest}` entries beyond N — **minted
   by tooling at context assembly, never by the model**.
3. **Extraction.** The inline ordinal tokens `[^n]` are parsed from the body (the storage seam reads
   the blob; `body_sha256` pins which bytes).
4. **Binding.** Ordinal *n* maps to the *n*-th index source when *n* ≤ N, and to the manifest entry
   with that ordinal otherwise; anything else does not resolve. Each binding becomes one
   `report_citations` row, and a re-run appends nothing: the insert rides
   `uq_report_citations_ordinal` with `ON CONFLICT DO NOTHING`, so a racing same-batch re-bind of one
   draft is idempotent rather than a raw unique blow.
5. **The footnote block.** Rendered deterministically, one line per citation:
   `[^n]: <urn> — <title>, <canonical_url>, fetched <YYYY-MM-DD>`, plus ` [IMPORT from quest <uuid>]`
   on an imported line. `fetched` is I01's fetch-completion timestamp at date granularity. The block is
   appended to the body, `standing` becomes true, `bound_at` and `binding_pass` are set — one
   transaction, and the version is bound.

**`[^n]` is `C<n>` — one law, two renderers.** The staging ordinal the model sees is the one the
`source_list` tool prints: `Kquest::Queries.source_index` selects the quest's `quest_sources` rows
with the same join and the **same `(added_at, source_id)` order**, and `source_list` renders them as
`C1`, `C2`, … (and `resolve_source` resolves a `C<n>` reference back through it, guarding `C0`). The
binding pass reserves ordinals over the same index, so "the third staged source" means one thing in
the corpus listing, in a tool argument and in a citation — the disagreement between a role-filtered
index and the listing was the defect DR-19 records.

**The pairing constraints.** `uq_report_citations_ordinal` — one currency per version and ordinal
(X28); `ck_report_citations_ordinal` — ordinals start at 1 (X29); `ck_report_citations_resource_exactly_one`
— in-corpus XOR import, never both and never neither (X31); `ck_report_citations_import_pair` —
`imported` ⇔ `imported_source_id` present ⇔ `import_source_quest_id` present (X30);
`fk_report_citations_source` over `(source_id, user_id)` → `sources (id, user_id)` — the in-corpus arm
is tenancy-pinned; `fk_report_citations_imported_source` over `(imported_source_id)` →
`sources (id)` — deliberately **no** tenancy pin (an import is the sanctioned read of someone else's
visible source) and no role predicate either; `fk_report_citations_import_quest` over
`(import_source_quest_id, user_id)` → `quests (id, user_id)` — the origin quest is the operator's own,
which is the same-user posture the door teaches.

**The model never transcribes hashes.** `report_bind` scans the body for a `kb:` hash token before it
writes anything and refuses `hash-transcription`; URNs exist in tool-written manifests and in the
binder's own output, never in a body a model authored.

**A graph alias in citation position refuses.** `[^E37]`, `[^K12]`, `[^C3]` are markers the ordinal
grammar cannot bind; the numeric tokens beside them would bind standing, which the never-silent law
forbids — so the door refuses the alias in the `ordinal-unbound` class before the pass, naming the
place.

**The two located refusals, verbatim** (the frozen I05 `report_bind` texts; both carry the named
`%{section}` slot whose value is where the token first appears):

```text
ORDINAL-UNBOUND: citation %{ordinal} does not resolve (first appears %{section}) — the quest's staged corpus %{corpus} and the import manifest %{imports}; cite inside that range, or stage the source first (web_fetch save:true) and re-bind
IMPORT-UNMARKED: %{ordinal} resolves to a source outside this quest's corpus (first appears %{section}) — out-of-corpus citations must ride the import manifest (minted by tooling at context assembly, never by the model); own-quest evidence or explicitly marked imports, never silent
```

and the `%{corpus}` value for an empty index, verbatim:
`holds 0 sources (none staged in this quest yet — stage or fetch a source before citing)`. An empty
index refuses in the unbound class — the true one — and `import-unmarked` requires this quest's own
index to be non-empty, its premise made true (DR-19).

**Never-silent imports, and the one door that carries a role test.** A source outside the quest's
corpus can only be cited through the manifest, and the operator's explicit mark
(`slices/reports/actions/report_import_mark.rb`, owner-gated, one transaction) is how an import
becomes a row after the fact: the source must resolve to the operator's **own `citable` source by
urn**, the origin quest must be the operator's own, and an ordinal already bound on that version
refuses (the XOR law, taught). That action is the one place a role test survives in this component —
because an import is the operator's deliberate act, not the index's permission model. The index reads
every staged source; the door that mints an import still asks for a deliberate one.

**Sources:** v1 DESIGN §3.4, §9; DR-12, DR-13, DR-19; I05 DR-15; I01 DR-21; I14 DR-01; BRIEF §3, §6 L1, §7.

### 2.7 Visibility and sharing — one grant mechanism over owner-scoped rows

Three tables, one mechanism. `workspaces` — a named group (`ck_workspaces_name` pins the slug
`^[a-z0-9][a-z0-9-]{0,63}$`, `uq_workspaces_name` makes it unique) with its creator.
`workspace_members` — the many-to-many, primary key `(workspace_id, user_id)`. `resource_grants` —
**the one sharing table**: `owner_user_id`, `source_id` as **the one resource column** (`NOT NULL`),
and exactly one grantee among `grantee_user_id`, `grantee_workspace_id` and the `is_public` flag, by
`ck_resource_grants_grantee_exactly_one` (the three presence integers sum to 1 — X37). The ownership
pin is `fk_resource_grants_source`, a composite FOREIGN KEY over `(source_id, owner_user_id)`
referencing `sources (id, user_id)`: a grant of someone else's source is unrepresentable, so a
cross-visibility leak like one user granting another's source is structurally impossible (X38).

**Private is the absence of a row.** No scope column on `sources`, no default grant, nothing to
backfill: the ladder is **private** (no grant) < **shared** (a grant to one user) < **workspace** (a
grant to a named workspace) < **public** (the global door), and `v_resource_visibility` computes the
effective scope per shared resource — `public` when any grant is public, else `workspace` when any
grant names a workspace, else `shared`. It computes exactly one resource kind today,
`resource_kind = 'source'`: **the visibility layer is the sharing layer for sources**, and every other
kind is additive (§6).

**Workspace doors are additive modes, not baked scoping.** No query outside the visibility family
filters by workspace, and **tenancy (I01 DR-01) remains the only structural scope** — every domain row
still answers "whose is this". A workspace grant widens who may read a source; it never re-scopes a
competence boundary, and the workspace administration surface is
[I08's](../../design-archive/v1/I08-app-architecture/DESIGN.md#4-ui-surface-map-r-076).

**The additive kinds.** Quests and report versions join `resource_grants` as a nullable resource
column with a composite FK in the same shape (or a parallel table in the same form — DR-14 records the
trade), with no migration of existing grants. The canonical-claim kind is **deferred with the
materialized hub**: a view holds no rows to grant on, so the kind returns when the hub's identity
becomes a table (§2.1, §6).

**What the door does at the edges.** Import citations consume this layer at binding and fetch time
(V-IMPORT, §3.3); the schema deliberately does not pin tenancy on the imported arm (§2.6), so the
visibility check is the door's own obligation, named rather than implied.

**Sources:** v1 DESIGN §3.5, §8; DR-14, DR-16; I01 DR-01; BRIEF §5, §6 L9, §8 D6.

## 3. Laws and invariants

The laws below are the component's own: what crosses a quest boundary and on what terms. They are
stated twice on purpose — once by name with the constraint or door that enforces them (§3.2, §3.3)
and once by the situation in which they refuse (§3.4) — because a law nobody can find in the refusal
it produces is a law nobody learns.

**Sources:** v1 DESIGN §10; DR-09, DR-14, DR-16, DR-17, DR-19; BRIEF §6, §7.

### 3.1 The component's share of the nineteen laws

| BRIEF law | this component's share | where |
|---|---|---|
| **L1** verbatim anchoring; every staged source of the quest is citable | the citation index reads every `quest_sources` row with **no role predicate**, and `[^n]` is the staging ordinal `C<n>` — the R-003 amendment's law at the binding pass (DR-19) | §2.6 |
| **L9** refusals that teach; fused atomic writes | every refusal here creates nothing and names the fix; each door writes its mutation and its audit row in one transaction | §3.4 |
| **L11** the graph is the product; the report is a view, a bound version an append-only projection | `report_versions` is the chain and one standing pointer; nothing rewrites a version row's content; the hub itself is a view over the graph, never a copy of it | §2.1, §2.5 |
| **L13** durable state, audited calls | `quest_lifecycle_events` records every state change with its actor; the re-open's ledger row, the standing flip's audit pair and the import mark's audit row are written with their mutations | §2.3 |
| **L15** participation is pull-based; steering through pause; one active writer | the re-open door refuses when a live session holds the quest; every door is owner-gated | §2.3 |
| **L17** derived-ness; no blind spots | the hub is derived and rebuildable by construction — there is no hub state to invalidate, and the divergence and drift views are the listing surfaces that make the unseen visible | §2.1, §2.4 |
| **L18** the lifecycle supports the work | ten legal pairs including `complete → active`; the door mints the phase the work resumes onto; `archived` never re-opens; reports are never touched by re-opening | §2.3 |

Two more citations matter and are not laws of their own: **BRIEF §8 D3** ("canonical claims as a
derived view — no approval workflow; divergence is a signal") is the authority for the hub's whole
shape, and **BRIEF §7**'s at-bind-time row ("every citation in a bound report resolves mechanically")
is the honesty bound this component actually reaches — the binder proves resolution, not relevance.
`v_resource_visibility`'s one resource kind (§2.7) is a **limit** stated as a limit: the sharing
layer's law today covers sources.

**Sources:** v1 DESIGN §10, §11; DR-16, DR-18, DR-19; BRIEF §6 L1, §6 L9, §6 L11, §6 L13, §6 L15, §6 L17, §6 L18, §7, §8 D3.

### 3.2 The schema law — every constraint named

Every law this component carries is enforced by a named constraint in the design DDL, proven by the
named probe in `artifacts/check-constraints.sh` (the probe letter is the checker's own). TOOL and GATE
rows are the ones the schema cannot see (§3.3).

| id | invariant | primary enforcement | probe |
|---|---|---|---|
| `H-VIEW` | the hub is a derived view; identity `(user_id, canonical_text, terminal_type)`; exact-text derivation; nothing adopted, nothing refused | SCHEMA `v_canonical_claims` (the view is the law); the seed self-verification and the M1 inquiry prove coverage, grouping and the divergence flag | control |
| `H-DIV` | type divergence (one text, more than one distinct non-null terminal type) is a tripwire signal, adjudicated in the source quest — never a refusal | SCHEMA `type_divergent`, surfaced by `tw_hub_divergence`; TOOL/GATE: I07's sweep (§3.3) | — |
| `Q-TR` | lifecycle transitions follow the ten-pair set | SCHEMA `ck_quest_lifecycle_transition` | X15 (positive control: the lawful re-open), X45 (`archived → active` refused) |
| `Q-ONCE` | archive is once-only | SCHEMA `uq_quest_lifecycle_archive_once` | X16 |
| `Q-VER` | archive requires a completed verification phase | SCHEMA `ck_quest_lifecycle_archive_pair` + `fk_quest_lifecycle_verification` with `ck_qle_verification_kind` / `ck_qle_verification_state` | X17, X18, X19 |
| `Q-CNT` | archive records the graph counts at freeze; after the freeze a count may move and the difference is signal | SCHEMA `ck_quest_lifecycle_archive_counts_pair` + the three non-negative CHECKs | X20, X21 |
| `Q-FP` | quests have graph fingerprints; archive rows pin at freeze, report versions at synthesis; drift is a signal, rework in place is legal | SCHEMA `ck_quest_lifecycle_archive_fingerprint_pair`, `ck_qle_graph_fingerprint_format`, `ck_report_versions_quest_fingerprint`; the views `v_quest_graph_fingerprint` and `tw_fingerprint_drift` | X42, X43, X44 |
| `R-SEQ` | the version chain: dense sequence per quest, one standing, synthesis-phase lineage, session-in-phase | SCHEMA `uq_report_versions_quest_seq`, `ck_report_versions_seq`, `uq_report_versions_one_standing`, `fk_report_versions_phase` (kind literal), `fk_report_versions_session` | X22, X23, X24, X25 |
| `R-BODY` | the body lives in object storage at the layout's key, content-hashed | SCHEMA `ck_report_versions_body_key`, `ck_report_versions_body_sha`; TOOL: the storage seam proves hash equality | X27 |
| `R-BIND` | citations exist ⇔ the version is bound; ordinals are one-per-version and dense | SCHEMA `ck_report_versions_binding_pair`, `uq_report_citations_ordinal`, `ck_report_citations_ordinal`; TOOL: the binding pass is the only writer | X26, X28, X29 |
| `R-CIT` | a citation resolves to a quest-staged source — every role; `role` is provenance, never a citation permission | SCHEMA `fk_report_citations_source` (tenancy-pinned) and `fk_report_citations_imported_source` (no tenancy pin, no role predicate); TOOL: the pass's index (DR-19) | X32, X33 (the design artifact's pre-amendment discriminator — §4.1), X34 |
| `R-IMP` | imports are explicit: imported ⇔ imported source ⇔ origin quest, and the origin is the same user | SCHEMA `ck_report_citations_import_pair`, `ck_report_citations_resource_exactly_one`, `fk_report_citations_import_quest`; TOOL: the unmarked-out-of-corpus refusal | X30, X31 |
| `V-OWN` | a grant is only made by the resource's owner | SCHEMA `fk_resource_grants_source` over `(source_id, owner_user_id)` | X38 |
| `V-ONE` | a grant names exactly one grantee; `source_id` is the one resource column | SCHEMA `source_id NOT NULL` + `ck_resource_grants_grantee_exactly_one` | X35, X37 |
| `V-PRIV` | private is the default — no grant row means owner-only | SCHEMA (absence semantics) + the visibility view | — |

**The three additive unique keys on frozen I01 tables** (DR-15 as amended; `schema-i02.sql` opens with
exactly these three `ALTER TABLE … ADD CONSTRAINT … UNIQUE` statements and changes nothing else in
I01): `sources (id, anchorable)` — the target the design's citable-only import arm references; `phases
(id, quest_id, kind)` — the target `fk_report_versions_phase` needs; `phases (id, quest_id, kind,
state)` — the target `fk_quest_lifecycle_verification` needs. The **fourth** key of the ratified set,
`claims (id, user_id)`, was **dropped** by DR-15's amendment: its only consumer was the tenancy pin of
the table the operator's ruling excised. A unique key is strictly additive — any query true before it
is true after — which is why these are ALTERs and no I01 file is edited.

**Sources:** v1 DESIGN §3, §10; DR-09, DR-14, DR-15; BRIEF §11.

### 3.3 The tool-time and gate laws

What the schema cannot see, and the ONE place each is enforced. None of these is a second opinion on
a constraint: a law is either visible to the database (and then §3.2 owns it) or visible to a door or
a sweep (and then it is here).

| id | the law | the one enforcement point |
|---|---|---|
| `Q-SYNC` | `quests.state` changes only with a ledgered lifecycle row | the doors: `slices/quest/actions/archive.rb` writes the state and the archive row in one transaction; `OperatorWrite.reopen!` writes the phase, the state and the re-open row in one transaction (§2.3). No other code path updates `quests.state` for a lifecycle transition |
| `R-STAND` | the standing pointer moves atomically, and only onto a bound version | `lib/kquest/tools/report_bind.rb` flips it inside the binding transaction (§2.6); `slices/reports/actions/report_flip.rb` moves it onto a bound version inside its own transaction with the audit pair (§2.5). The at-most-one half is the partial unique index's |
| `R-BIND` | ordinals are dense per version and the binding pass is the only writer | `report_bind` (one transaction: the citation rows, the footnote block, the pin, the flip); a re-run appends nothing |
| `R-BODY` | the body is at the layout's key and its hash is the row's | the storage seam: `Kquest::BlobUploader.store` writes the blob and `report_versions.body_sha256` is updated with it in the same call path (`report_draft`, `report_bind`); the layout key is the constraint's |
| `R-STALE` | a prior report version never enters a new synthesis context, and a stale pin is visible | the absence of a read path (§2.5) — no tool returns report-body bytes; the inventory is `tw_fingerprint_drift`'s `report_pin` rows, swept by I07 |
| `R-HASH` | the model never transcribes a hash | `report_bind`'s hash scan, before any write: a `kb:` token in the body refuses `hash-transcription` |
| `H-DIV` | type divergence is a signal, adjudicated where the claims live | `tw_hub_divergence` (the listing surface); the adjudication is the quest's, and I07's sweep reads the view |
| `Q-FP` | a pin is recorded where a version or an archive row is written, and drift is detected, not prevented | the two writers (§2.4, §2.5) plus `v_quest_graph_fingerprint`; the drift inventory is `tw_fingerprint_drift` |
| `Q-TR` at the door | a transition the CHECK refuses cannot be written by a door either | both doors refuse before the insert: the archive door's `complete\|stopped` test, the re-open door's `complete` test with its per-state next step |
| `V-IMPORT` | an import citation consumes the visibility layer at binding and fetch time | the door that resolves an imported source — `slices/reports/actions/report_import_mark.rb` — and the binder's manifest path, which resolves a source by urn for this user only. The schema deliberately does not pin tenancy on that arm (§2.6) |
| the write guard | a re-open never races a live writer | `OperatorWrite.reopen!` raises the supervisor's frozen write-guard refusal when a session holds the quest, before any write (§2.3) |

**Sources:** v1 DESIGN §7, §9, §10; DR-10, DR-11, DR-12, DR-19; I05 DR-14; BRIEF §6 L9, §6 L15.

### 3.4 The refused-when list

Every refusal below creates nothing, names what is wrong and names the fix (BRIEF §6 L9). The two
located texts of §2.6 are quoted verbatim there; the rest are named by class, as the tools carry them.

| when | the refusal | what it teaches |
|---|---|---|
| the archive door is called on a quest that is not `complete` or `stopped` | 422, no ledger row, no state change: "quest is not complete or stopped (state …) — archived is a ledgered transition from complete or stopped" | the two states the freeze takes, named |
| the archive door finds no complete verification phase | 422: "no complete verification phase — the archive payload REQUIRES verification_phase_id" | the payload is not optional; the gate is the verification phase |
| the re-open door is called on a quest that is not `complete` | 422 with the state and **its own** next step: `active` already running, `paused` → resume, `stopped` → restart, `archived` → "continue the work in a new quest" | the door that fits the state, not just that this one does not |
| the re-open door names no kind, or a kind `ck_phases_kind` does not admit | 422 listing the catalog the constraint carries | the mint is the operator's choice, and the catalog is the law's |
| the re-open is attempted while a session holds the quest | the frozen write-guard refusal with "end the session first (the hand-off is explicit)" | one writer per quest; the hand-off is deliberate |
| the standing flip targets a draft | 422: "version N is a DRAFT — a draft cannot stand; bind it first" | the flag rides the binding pass |
| the standing flip targets the version that already stands | 422: "version N already stands — the pointer is already on it" | a flip is a move, not a re-assertion |
| `report_draft` names a version that is bound or standing | `version-frozen` | a bound version is immutable; rework is a NEW draft version |
| `report_draft` names a version that is not this session's draft | `version-not-draft` | an explicit version is never created |
| `report_draft` is called outside a synthesis phase | `phase-not-synthesis`, naming the phase and its round/attempt | the composite FK would otherwise 500; the precondition is taught at the tool |
| `report_draft`'s body exceeds the configured cap | `section-too-large`, naming the cap | sections are bounded; the cap is configuration, not a hidden limit |
| `report_bind` finds a `kb:` hash in the body | `hash-transcription` | the model cites ordinals; URNs are tool-written |
| an ordinal resolves nowhere | `ordinal-unbound`, with the place (`first appears %{section}`), the corpus and the manifest | the range to cite inside, and how to widen it (stage the source, or mint an import) |
| a numeric ordinal points outside the quest's corpus with no manifest entry | `import-unmarked`, with the place | out-of-corpus citations ride the manifest, never a silent read |
| a graph alias sits in citation position | `ordinal-unbound`, with the place | the marker does not resolve, and the numerics beside it will not bind standing |
| an operator marks an import whose source is not their own `citable` source, or whose origin quest is not theirs, or whose ordinal is already bound | 422, naming which condition failed | the import is explicit, own-source, own-origin, one row per ordinal |

**Sources:** v1 DESIGN §9, §10; DR-12, DR-19; I05 DR-14, I05 DR-15; BRIEF §6 L9, §6 L15, §7.

## 4. Artifacts and checkers

The machine-checkable half of this document: three checkers over the artifacts under
`design/I02-cross-quest/artifacts/` (which never move — the checkers, the serial suite, the fidelity
harness, CI and the consumption map resolve them where they are), the serial suite's re-proof of the
same laws as Minitest, one table of requirements, and the diagram the DDL and this prose share.

**Sources:** v1 DESIGN §1, §11; DR-15, DR-19; BRIEF §11.

### 4.1 What is machine-checked here, and how to run it

Run from the repository root; each exits 0 and prints its own summary line.

- `bash design/I02-cross-quest/artifacts/check-ddl.sh` — the design DDL loads through `psql`, the seed
  fixtures apply, and the **seed-contract minimums** are proven: 37 rows, each a fixture the seed
  promises to produce.
- `bash design/I02-cross-quest/artifacts/check-constraints.sh` — every named constraint is bitten by
  its probe and the schema is proven **non-vacuous**: the probe set is `X15`–`X47` (a positive
  control, then one negative probe per law), and the summary reads
  `== summary: 32 passed, 0 failed ==`. Two probes carry this edition's amendments: `X15` is the
  **positive control of the re-open** — the bare `complete → active` operator row is accepted since
  DR-18 — and `X45` still refuses `archived → active`, with `X46`/`X47` refusing a re-open row that
  carries archive payload.
- `bash design/I02-cross-quest/artifacts/check-coverage.sh` — four laws: the traceability table covers
  R-019..R-027 exactly once each with a status from the closed vocabulary; `DECISIONS.md` parses (DR
  ids sequential from 01 and unique, every record with a non-empty Decision, Rationale and
  Alternatives — **the checker never required a per-record `**Status:**` line**, which is why the
  two-line stub shape passes it as it stands); the `erDiagram`'s entity set equals `schema-i02.sql`'s
  six `CREATE TABLE`s **both ways**, with every relationship entity resolving against I01's and I02's
  tables; and `design/I01-core-model/` is byte-identical to its ratified state.
- The serial suite re-proves the same laws as ordinary Minitest over the same artifacts:
  `TEST='test/design/*_test.rb' bundle exec rake test:serial` reads the R-range **from the checker's
  own header**, parses the records, and compares the ERD against the DDL. It is the one Ruby gate
  this component has; nothing in the suite reads this document's prose by byte or by string, so there
  is no pinned-string test to satisfy.

**The fidelity residue's I02 share.** `bash script/design_fidelity_check.sh` compares the design DDL
against the migrated schema for the law-bearing catalog and exits non-zero on a mismatch set that is
today **130 lines**; **ten of them are this component's, all on `report_citations`**: eight design-side
lines (the two discriminator columns `source_anchorable` and `imported_source_anchorable`, their two
NOT NULLs, the two citable CHECKs, and the two composite FKs those columns ride) and two migrated-side
lines (the live `fk_report_citations_source` over `(source_id, user_id)` and
`fk_report_citations_imported_source` over `(imported_source_id)`). The design artifact still carries
the pre-amendment discriminator; that is why probes `X32` and `X33` bite a law the machine no longer
has — they run against the design DDL, not the migrated schema. Reconciling the artifact is the
design↔migration reconciliation's work (**BACKLOG D28**), not this edition's: no DDL moves here.

**Sources:** v1 DESIGN §1, §11; DR-15, DR-19; BRIEF §10, §11; BACKLOG D28.

### 4.2 The traceability table — R-019 to R-027

| R-item | Status | carried by | hands forward |
|---|---|---|---|
| R-019 | DESIGNED | §2.1 — the hub as the derived view `v_canonical_claims`: identity `(user_id, canonical_text, terminal_type)`, exact-text derivation over the generated column, member and quest counts, the reuse lookup as a query (DR-16) | materialized identity and near-duplicate generation, with I03's embedding registry (§6) |
| R-020 | DESIGNED | §2.1, §3.3 — the same view's divergence flag `type_divergent` and the `tw_hub_divergence` surface: a signal adjudicated in the source quest, never a refusal (DR-16, DR-19) | the divergence sweep → I07; hub review UI → I08 |
| R-021 | DESIGNED | §2.2 — lineage: the three `provenance_kind` values and what each copies, `v_quest_lineage`'s depth-capped ancestor walk, the descendant naming the hop | the graft operation itself → a tool entry; cross-user lineage → the visibility layer (§6) |
| R-022 | DESIGNED | §2.3 — the lifecycle: ten legal pairs, the archive door and its mandatory payload, the re-open door and its mint (DR-08, DR-09, DR-18) | the archive op's process home → I06; the staleness sweep → I07 |
| R-023 | DESIGNED | §2.5 — `report_versions`: the append-only chain, the one standing pointer, the allocator, re-synthesis as a new round, the model stamp and the fingerprint pin (DR-10, DR-17) | routing policy for a re-synthesis round → I06 |
| R-024 | DESIGNED | §2.5, §3.3 — stale hygiene as structure (no report-body read affordance) and the stale-pin inventory `tw_fingerprint_drift` (DR-11, DR-17) | the sweep's adjudication → I07; the context assembly's exclusion → I04 |
| R-025 | DESIGNED | §2.7 — `workspaces`, `workspace_members`, `resource_grants`: one mechanism, `source_id` as the one resource column, the ownership pin, the ladder, private as absence (DR-14, DR-16) | workspace administration UI → I08; the additive kinds → §6 |
| R-026 | DESIGNED | §2.6 — the binding pass: the index, the manifest, extraction, binding, the footnote block, the determinism guards, the no-hash law, the located refusals (DR-12, DR-19) | the bind-time tool wiring → I05 (landed); the completeness term → §6 |
| R-027 | DESIGNED | §2.6 — imports: the exactly-one XOR, the import pair, the same-user origin, the import mark door, the never-silent refusal texts (DR-13, DR-19) | cross-user import origins → the visibility-layer follow-up (§6) |

**Sources:** v1 DESIGN §11; DR-13, DR-16, DR-17, DR-18, DR-19; BRIEF §11.

### 4.3 The entity-relationship diagram

The six new tables and the relationships the DDL holds; I01's entities are cited where a relationship
lands on them. The four views carry no entity block — a view is not an entity: the hub
(`v_canonical_claims`), the lineage walk (`v_quest_lineage`), the fingerprint
(`v_quest_graph_fingerprint`) and the effective scope (`v_resource_visibility`).

```mermaid
erDiagram
  quest_lifecycle_events {
    uuid id PK
    uuid quest_id FK
    text from_state
    text to_state
    text actor
    uuid verification_phase_id FK
    integer claims_at_archive
    integer evidence_at_archive
    integer frontier_open_at_archive
    char graph_fingerprint
  }
  report_versions {
    uuid id PK
    uuid quest_id FK
    integer version_seq UK
    uuid synthesis_phase_id FK
    uuid created_session_id FK
    text model
    text body_blob_key
    char body_sha256
    char quest_fingerprint
    boolean standing UK
    timestamptz bound_at
    text binding_pass
  }
  report_citations {
    uuid id PK
    uuid report_version_id FK
    integer ordinal UK
    uuid source_id FK
    uuid imported_source_id FK
    boolean imported
    uuid import_source_quest_id FK
  }
  workspaces {
    uuid id PK
    text name UK
    uuid created_by_user_id FK
  }
  workspace_members {
    uuid workspace_id PK_FK
    uuid user_id PK_FK
  }
  resource_grants {
    uuid id PK
    uuid owner_user_id FK
    uuid source_id FK
    uuid grantee_user_id FK
    uuid grantee_workspace_id FK
    boolean is_public
  }

  quests ||--o{ quest_lifecycle_events : "transitions recorded"
  phases |o--o{ quest_lifecycle_events : "archive verification gate"
  quests ||--o{ report_versions : "carries versions"
  phases ||--o{ report_versions : "synthesis lineage"
  sessions ||--o{ report_versions : "writes"
  report_versions ||--o{ report_citations : "bound ordinals"
  sources ||--o{ report_citations : "cited, any staged role, or imported"
  quests |o--o{ report_citations : "import origin"
  users ||--o{ workspaces : "creates"
  workspaces ||--o{ workspace_members : "has"
  users ||--o{ workspace_members : "joins"
  users ||--o{ resource_grants : "grants as owner"
  users |o--o{ resource_grants : "grantee"
  workspaces |o--o{ resource_grants : "grantee"
  sources ||--o{ resource_grants : "shared now"
```

The diagram is compared against `schema-i02.sql` in both directions by the coverage checker and by the
serial suite (§4.1), so it can neither lose a table nor gain one.

**Sources:** v1 DESIGN §2.1; DR-15; BRIEF §8 D3, §8 D6, §8 D8.

## 5. Retired / superseded

The first edition's clauses this edition does not carry, each named in this document's own words with
its verdict and the authority that retired it. The BRIEF's supersession ledger is BRIEF §9; the
archived text is `design-archive/v1/I02-cross-quest/DESIGN.md`, preserved and never required reading.
A clause that names a superseded reading here is named **in order to retire it**, which is why none of
the retired wording appears in this document's law.

| the first edition's clause | verdict | authority | where it stands now |
|---|---|---|---|
| the hub as two materialized tables with a propose → approve → reverse workflow, per quest claim | superseded | the operator's ruling of 2026-11-22 (DR-16); BRIEF §8 D3 | §2.1: the hub is the derived view `v_canonical_claims`; there is no workflow and no state to reverse |
| per-user hub rows deduplicated on the canonical text alone | retired | DR-16 (identity gains `terminal_type`) | §2.1: exact-text matches that disagree on type are distinct entries |
| the hub's global identity as an unsalted content hash of the text | retired | DR-16; DR-03's algorithm kept in the record for the materialized era | §2.1: identity is the triple; claim URNs stay quest-salted and are never rewritten (I01 DR-06) |
| terminal reconciliation at merge: adopt the first member's type, refuse a divergent one | superseded | DR-16; BRIEF §8 D3 ("divergence is a signal"); BRIEF §9's source-role row | §2.1, §3.3: divergence is a flag and a tripwire view, adjudicated in the source quest |
| evidence reconciled by copying a member's witnesses onto the hub entry | retired | DR-07's principle, carried inside DR-16 | §2.1: the hub owns no evidence; its witnesses are the union over its members |
| `complete → active` refused as an illegal pair, with a new question always meaning a new quest | superseded | DR-18 (operator ruling 2026-12-02); BRIEF §4 step 5, §6 L18 | §2.3: the pair is legal; the re-open door mints the phase the work resumes onto; continuations stay recommended, no longer required |
| archive as an immutability lock: no new graph rows may reference a frozen quest, and its existing rows may not change | superseded | DR-17 (operator ruling 2026-11-22); BRIEF §6 L17 | §2.4: a fingerprint is recorded at the freeze; rework in place is legal and the drift is the signal |
| the frozen counts as the graph's console: three counts compared to detect movement | amended | DR-17 | §2.3, §2.4: the counts stay as a record, and the fingerprint is the drift detector (counts equal, content different, is now visible) |
| the citation index restricted to sources whose role admits citation | superseded | the R-003 amendment (2026-11-28), carried by DR-19; BRIEF §3, §9 | §2.6: the index reads every staged source, and `[^n]` is the staging ordinal |
| citable-only discriminator columns and their composite FKs on citation rows — the ratification-era shape the design artifact still carries | retired | the R-003 amendment; DR-19; the residue is BACKLOG D28's | §2.6, §4.1: the migrated schema pins tenancy on the in-corpus arm and nothing on the import arm; the artifact is reconciled by D28, not here |
| the additive key set as ratified (four keys, one of them on claims) | amended | DR-15's amendment (2026-11-22) | §3.2: three keys; the fourth was dropped with the tables the ruling excised |

**Sources:** v1 DESIGN §2, §3.1, §3.4, §3.5, §6, §9, §10; DR-01, DR-02, DR-03, DR-04, DR-05, DR-06, DR-08, DR-13, DR-15, DR-16, DR-17, DR-19; BRIEF §9.

## 6. Open

Open questions that touch this component, in the BRIEF's words and the BACKLOG's, asserted nowhere as
law. Nothing here is a ruling, and nothing here may be read as a default.

- **The finisher's contract (D35), in the BRIEF's words:** *"a report-completeness term (every chapter
  has a section in the standing body); a durable verification artifact (the narrative, not
  `clean: true`); an `evidence_detach` primitive; report-version carry-forward across sessions. The
  crypto quest completed with one chapter of six bound, and no gate could see it."* **Version
  carry-forward is named and not ruled here.** §2.5 states the law as it stands — versions are scoped
  by `created_session_id`, so a fresh synthesis session starts an empty draft — and the defect that law
  produced on quest `b43fa9be` (one chapter of six in the standing bound report) is a real, measured
  cost with no decided fix. Whether a session should inherit the prior draft is the operator's answer;
  a design document that drafted it would assert law the BRIEF does not carry. Of the four terms, the
  completeness term is the process and verification machinery's (I06, I07), `evidence_detach` is the
  tool surface's (I05), and the durable artifact is the finisher's (I06 with I07).
- **Use-class on reports** (STATEMENT vs TRACE) — BRIEF §10's item, deferred with its trigger: the
  first quest whose sources are artifacts rather than prose. It changes what a bound version *is*, so
  it would change §2.5's shape when it lands.
- **The design↔migration fidelity residue** (BACKLOG D28): ten lines of the 130 are this component's,
  all on `report_citations` — the pre-amendment discriminator columns and their keys (§4.1). No DDL is
  reconciled in this edition, and `X32`/`X33` keep biting a law the machine no longer has until D28
  lands.
- **The materialized hub and the near-duplicate slot** (§2.1): materializing identity as a table, and
  generating near-duplicate candidates from embeddings, are recorded together (DR-16, I03's registry).
  Neither is scheduled; when it lands, the canonical-claim grant kind returns to `resource_grants`.
- **Cross-user hub pairing and cross-user import origins** — deferred behind the visibility layer
  (DR-02, DR-13, DR-16): pairing two users' claims needs an authorization model and a ruling, and the
  import arm's same-user origin is one FK relaxation away from a cross-user one when that model exists.
- **The additive grant kinds** (§2.7): quests and report versions as grantable resources, each a
  nullable resource column with a composite FK and no migration of existing grants — a shape, not a
  decision.

**Sources:** BRIEF §10, §11; BACKLOG D28, D35; DR-02, DR-13, DR-14, DR-16.
