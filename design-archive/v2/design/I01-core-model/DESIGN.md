# I01 — core-model: DESIGN
> Second edition — re-baselined 2026-12-05 from the November ratification (2026-11-22/23) and its
> 32 decision records under BRIEF v2. The first edition is archived byte-identical at
> `design-archive/v1/I01-core-model/` and is not required reading. Every section names its
> sources. Where this document and the machine disagree, the machine wins.

This is the core model as it now stands: the rows that carry the six nouns every other component cites — source, claim, evidence, the skeleton, the map and the report's grade — plus the quests, phases, sessions and ledgers that bracket them. It is written against the machine (`config/db/structure.sql`, the migrations, the seeds and the query objects), not against the November DDL artifact, which lags it (§4.2). Each section ends with its sources: the v1 sections it replaces, the decision records folded in and the BRIEF clauses it derives from. `I01 DR-nn` resolves from the live `DECISIONS.md`, where each record is a two-line stub naming the section that now states it; the full records are in the [archive](../../design-archive/v1/I01-core-model/). [§5](#5-retired--superseded) lists what was retired or superseded; [§6](#6-open) what is still open.

## 1. What this component is for

kquest turns a question into a **warranted claim graph** and the graph into a **citable report**. The defensible claim is that fabrication cannot happen for free or silently: every claim has a return address — which span, which fetch, which session, which phase, which question (BRIEF §1). I01 owns that return address's data model: twenty tables and six views, the constraints a row can prove about itself, and the derived sets the process reads.

In scope: the fetched corpus and its chunking (`sources`, `quest_sources`, `chunk_strategies`, `chunks`); the graph (`claims`, `evidence`, `evidence_edges`, `claim_derivations`); the map (`frontier_entries`); the skeleton (`chapters`, `chapter_claims`, `chapter_builds`); conflicts (`conflicts`, `conflict_sources`); the quest and its phases (`quests`, `phases`); sessions, tool calls and the spend ledger (`sessions`, `tool_calls`, `usage_events`); the tenant root (`users`) — with identity (two URNs, the canonical URL and text), blob-versus-row placement, the enumerations and the five query objects that read the derived sets.

Out of scope, each with its home: what spans quests — the canonical-claims view, lineage, the lifecycle ledger, report versions, visibility (I02); embeddings and retrieval (I03); the loop, cold boot and the one-writer enforcement (I04); the tools and their refusal texts (I05); the transition law, the stop rules and the task texts (I06); verification and tripwires (I07); slices, jobs and surfaces (I08). This document asserts only what the BRIEF, a decision record or the machine warrants.

**Sources:** v1 DESIGN §1 (scope and method), §2 (model overview), §7, §12 (deferrals); BRIEF §1, §2, §3, §11.

## 2. The design

The model in ten views. Names are the machine's: columns, constraints and views as `config/db/structure.sql` carries them; the query objects as `lib/kquest/queries/` names them. Three things moved furthest since v1 and run through every subsection: evidence is a byte range, not a stored span; a source's role is provenance, never a citation permission; and what is owed is derived from the skeleton, never from the map's shape.

**Sources:** v1 DESIGN §2–§4, §6, §7; I01 DR-24–DR-32; BRIEF §3, §4, §9.

### 2.1 Source — the fetched corpus

A source is fetched once per user, content-addressed and kept as an immutable snapshot; chunks and embeddings are rebuildable derivatives (BRIEF §3). The `sources` row is the citation anchor. `url` is the URL as fetched; `canonical_url` is its canonical form (§2.10). `urn` is `kb:src:` plus the first ten base58 characters of a hash over the canonical URL and the snapshot's hash — the same snapshot is the same source everywhere, a changed page a new one. `snapshot_sha256` and `raw_sha256` pin the stored bytes; `snapshot_blob_key` and `raw_blob_key` are GENERATED from them (`blobs/sha256/<2>/<64>`, so a key cannot drift). `published_at` is what the page claims (nullable); `fetched_at` is when the fetch completed. `snapshot_byte_count` is the snapshot's size in bytes — the bound every range is checked against.

`role` is `citable` or `agenda` and is **provenance** — how the source arrived — never a citation permission: every staged source of a quest is citable (BRIEF L1; the R-003 amendment of 2026-11-28). The machine carries no discriminator: no `anchorable` column exists, and `evidence` and `conflict_sources` reference a source by `(source_id, user_id)` with no role condition.

A quest's corpus is the explicit `quest_sources` set (`(quest_id, source_id)` key, `user_id` coherence by composite FKs): staged seeds, agenda documents, fetches made for the quest and inherited corpora all write rows here. **`v_unmined_sources`** lists a quest's staged sources of either role that carry no evidence row in that quest; **`v_decompose_remaining`** is its count per quest (the count column keeps its historical name `unmined_citable`). In report mode the decompose round repeats while the count is above zero.

Chunking is byte-denominated and configured, never hard-coded. A `chunk_strategies` row is `(name, version)`-unique global config with no `user_id`: `target_bytes > 0`, `0 ≤ overlap_bytes < target_bytes`, `paragraph_aligned`, a `notes` field. A `chunks` row is `(source_id, strategy_id, ordinal)`-unique and carries `byte_start`, `byte_end` (0-based, half-open, bounded by the snapshot) and a pinned `snapshot_byte_count`, joined to its source by the composite FK `fk_chunks_source` so the bound cannot drift; `ck_chunks_len_coherent` proves `octet_length(text) = byte_end − byte_start`. A generated `search_tsv` is retrieval's slot (I03). Re-chunking is a new strategy version and new rows; old chunks are retained.

**Sources:** v1 DESIGN §3.2, §3.4, §3.5, §3.6, §3.17, §4, §6; I01 DR-04, DR-07 (retired), DR-08, DR-18, DR-21, DR-29; BRIEF §3 (Source), §6 L1, §9 (the source-role clause), §11.

### 2.2 Claim — terminates or derives

A claim is a proposition the quest earns. The `claims` row: `quest_seq` (≥ 1, unique per quest — the K-alias ordinal, assigned at mint); `text` (non-blank); `canonical_text`, GENERATED as NFC with ASCII-whitespace runs collapsed and stripped — uniqueness is enforced on the generated value (`uq_claims_quest_canonical`), so raw-text variants collide at write time and are refused; `terminal_type` in `definitional-mathematical`, `primary-empirical` or `residual-uncertainty`, paired with a non-blank `terminal_basis` (`ck_claims_terminal_pair`); `urn` — `kb:claim:` plus ten base58 characters of a hash over the quest's id and the canonical text, quest-salted so that two quests may hold the same canonical claim until the hub decides (I02); `origin_quest_id` (a lineage stamp, I02's to interpret); `created_session_id` (same quest — the session half of the return address); and `built_for_chapter_id` (the question it was minted for, §2.4). All ids are uuids.

**The dual-arm law** (BRIEF L2): a claim either **terminates** at one of the three typed terminals or **derives** from parent claims through `claim_derivations` — never both. `edge_add` and `claim_set` refuse the mix (`dual-arm`), and every boundary sweeps `dual_arm_claims` over `v_claim_closure`.

Closure is read from the graph, never from the model's confidence. **`v_path_status`** walks a deriving claim's parents transitively and classifies the leaves: `terminal` closes its path; `pending` is a non-terminal leaf carrying an open question on the map (not a violation, not closed); `dangling` is neither. Per claim it exposes `has_terminal`, `derived_arm`, the leaf counts, `cyclic` (deriving, with no leaf at all) and `path_closed` (deriving, at least one leaf, every leaf terminal). The derived work queue's claims side is exactly those claims, bounded to the ones linked under active chapters (§2.4). **`v_claim_closure`** is the status-and-gate parity view (`has_terminal`, `terminal_type`, `derives_from_count`, `evidence_count`, `open_frontier_count`, `bare`). Its `bare` — no terminal, no derivation and no open question — is the first of the three zeros (§3.3); an open question filed on a claim exempts it from `bare`, which is declared unfinished business, not a completion. What is *owed* is read from the skeleton, never from this flag.

A claim may be minted before it is anchored: `claim_add` takes a text, an optional terminal and an optional chapter position, and the fused `evidence_add` form mints claim, evidence and edges in one call. The grade — `residual`, `open`, `circular`, `established`, `single-source`, `synthesis`, `independent-attested`, first match wins — is computed from the graph at the instant of the read (`Kquest::Queries::ClaimGrade`) and never stored.

**Sources:** v1 DESIGN §3.7, §3.10, §3.17, §4, §5.2; I01 DR-05, DR-06, DR-15; BRIEF §3 (Claim), §6 L2, §6 L11.

### 2.3 Evidence and edges — the return address

Evidence is a byte-exact span of an immutable snapshot, and the witness is the **(source, byte range) pair**. The `evidence` row carries `source_id`, `byte_start`, `byte_end` and a pinned `snapshot_byte_count` (the composite FK `fk_evidence_source` makes drift impossible). `ck_evidence_range_start`, `ck_evidence_range_order` and `ck_evidence_range_bounded` prove the range starts at or after zero, ends after it starts and ends inside the snapshot. `reading` is non-blank — what the span says. There is **no stored span text**: the snapshot is content-addressed and immutable, so the range *is* the quotation. `uq_evidence_quest_range (quest_id, source_id, byte_start, byte_end)` dedupes the witness, so re-attachment never inflates the count: a re-cited exact range that names edges attaches them to the existing node; an exact duplicate with nothing to attach is refused.

The tool proves what the schema cannot (§3.3): that the range does not split a multibyte character, and that a serving tool actually rendered it to this quest — the read-receipt containment (`serve_receipts`; I05 §3.8) that makes a fabricated citation impossible to submit.

An **edge** attaches a witness to a claim under a relation: `supports`, `contradicts`, `undercuts` or `explains-away` (`ck_evidence_edges_relation`; the two non-support relations arrived with I01 DR-25). `evidence_edges` is `(evidence_id, relation, position)`-unique, both endpoints pinned to the same quest by composite FKs — a cross-quest edge is structurally impossible. A **derivation** is a claim-to-claim edge: `claim_derivations (claim_id, parent_claim_id, position)`, positions unique per deriving claim, self-loops refused, same-quest by composite FKs, each row carrying the claim's derivation `kind` (§2.7). Two typed edge tables, never one polymorphic table: the classes have different endpoints, laws and canonical queries.

The return address, assembled: a claim → its edges → (source, byte range) → the fetch; plus the session that minted it, the phase that session attempted, and the question it was built for.

**Sources:** v1 DESIGN §3.8, §3.9, §3.10, §4, §5.2, §6; I01 DR-07 (retired), DR-08, DR-16, DR-25; BRIEF §3 (Evidence), §6 L1, §6 L7.

### 2.4 The skeleton — the scope

The skeleton is the quest's chapters — one per briefing question, operator-editable — and **the skeleton is the scope** (BRIEF L3). A `chapters` row is `"position"` ≥ 1 (unique per quest — `uq_chapters_quest_position`), a non-blank `title`, an optional `intent`, a `state` in `active`, `further_work` or `retired` (default `active`) and a `source`: `topic_questions[i]` while it is an untouched briefing seed, `operator` once edited. It is seeded the moment the briefing records its questions (`ChapterSeed#seed!(resync:)`); a revised agenda replaces prior seeds only while every chapter is an untouched, unreferenced seed — otherwise the chapters are the operator's. A chapter is retired, never deleted.

Two facts about the build are production-time and the builder's to record. The association is not:

- **`claims.built_for_chapter_id`** — which question the builder was answering when it minted the claim (`claim_add chapter_position=`, the chapter resolved before the write). Provenance, never the analysis association.
- **`chapter_builds`** — a declaration `{chapter, phase, note}` (`chapter_build chapter_position=<N> note=<one sentence>`): "this round worked question N". One per chapter per phase (`uq_chapter_builds_chapter_phase`); the note is non-blank; appended, never overwritten.
- **`chapter_claims`** — the chapter↔claim **association**, analysis-time: synthesis's write (`(chapter_id, claim_id)` unique; `role` in `intended` or `supporting`; `position`; `set_by` in `model` or `operator`; a `reason`; a `cosine` hint for the linker). Nothing in the build writes it.

**Coverage.** An *active* chapter is **built** iff any of four signals stands — a declaration, a built-for claim, a filed need (open or closed), a link. ONE reader owns the predicate, `Kquest::Queries::ChapterCoverage` (`signals`, `unbuilt`, `count`), and the **effective association** the per-chapter rollups read: `chapter_claims ∪ built_for` — a claim minted for chapter N counts under N while unlinked; once linked, the link wins and nothing is double-counted. `ChapterMap` and `ClaimGrade#by_chapter` read it, so the skeleton has a shape during the build. The gate is `v_unbuilt_chapters` = `ChapterCoverage#count`: decompose repeats while any active chapter is unbuilt (report and depth); breadth and library have no coverage row; a quest with no chapters reads zero and hands off.

**The derived queue.** `Kquest::Queries::SettleQueue` is the one reader of what `settle` owes: open questions **filed beside a chapter** (mass order), plus claims linked under active chapters that neither terminate nor close by derivation. `v_settle_queue` is its count. Claims under a `further_work` or `retired` chapter owe nothing; a filed need stays owed until closed — the needs side does not read the chapter's state. To the build, the unfiled map is never owed: a question becomes owed when it is filed (§2.5).

**Sources:** v1 DESIGN §3.7, §3.11, §3.11.1; I01 DR-28, DR-29, DR-30, DR-31; BRIEF §3 (The skeleton), §4.2, §6 L3, §9 (ruling B, amended by B′).

### 2.5 The map — questions as the agent met them

The map (the frontier) is the field's open questions as the agent met them: stored, unbounded, unowed (BRIEF L4). A `frontier_entries` row is a **need** riding a claim: `need` (non-blank, unique per quest — `uq_frontier_need`), the agent's `uncertainty` and `relevance` scores (1..5), a `state` of `open` or `closed`, the phase that posed it (`spawned_by_phase_id`), `opened_at`, and on closure `closed_at` with a typed `closure_type`. `uq_frontier_open_per_claim` (a partial unique index over open rows) refuses a second open question on the same claim. Closed rows are never deleted: the history stays.

**Filed or unfiled.** `chapter_id` — with `chapter_set_by` (`model` or `operator`) and a `chapter_reason`: the schema pins the first two together (`ck_frontier_entries_chapter_provenance`), the tools' law supplies the reason (`frontier_add` writes a provenance sentence when it is omitted; `frontier_file` refuses `reason-empty`) — is the adjacency. NULL is **unfiled**: the map proper. Setting it — at posing (`frontier_add chapter_position=`, pose-and-file in one call) or later (`frontier_file`, which resolves the chapter before the entry) — is **the promotion from map to queue**: that chapter's next round owes the question. No build queue reads an unfiled entry. The budget-terminated kinds have their own queues over *untouched* open entries — a question no write-tool call has worked since it was posed, read from the audit trail: `survey`'s `v_survey_queue` is every untouched entry on the map, unfiled and filed alike (production order); `explore`'s `v_explore_queue` is the same predicate bounded to the entries filed beside a chapter, so it never exceeds the other.

**Five closure types** (`ck_frontier_closure_type`): three mechanisms — a `fetch`, an `internal` derivation, a `refusal` — and two verdicts, `undetermined` and `not-checkable`, which are honest results, not failures. A verdict closure carries a `closure_note` and a mechanism closure carries none (`ck_frontier_closure_note`, a biconditional).

**Mass is reported, never owed.** Each entry's mass is `uncertainty × relevance`. `v_frontier_open` lists the open entries per quest in that descending order (then `quest_seq`, then entry id — a principled order for a listing surface; `idx_frontier_open_order` covers its leading keys; callers cap), and **`v_frontier_mass`** sums it with the open count. Each phase row snapshots both at its boundary (`phases.frontier_open`, `phases.frontier_mass`, paired by `ck_phases_mass_pair`, set only on a completed or failed phase). The scores are the agent's self-assessment and carry no warrant (BRIEF L7): no transition row routes a mode-bearing quest on mass, and the stop rules that once did belong to the retired kinds (§2.6).

**Sources:** v1 DESIGN §3.11, §3.17, §5.1 (the L4, L12 and L15 rows), §9; I01 DR-10, DR-11, DR-12, DR-26; BRIEF §3 (The map), §5, §6 L4, §6 L17, §6 L19, §9.

### 2.6 The mode and the phase kinds

**The mode is the question** (BRIEF L5). `quests.mode` — `report`, `depth`, `breadth` or `library` (`ck_quests_mode`, default `report`) — is a column of the quest: the question the whole quest asks. It is read exactly once per entry — by the `briefing-init` rows, by the decompose hand-off rows or by the re-open door's kind — and the create door validates a new quest's value against the live catalog; switching it is pause → set → resume. One phase kind answers each mode:

| mode | the question | kind | what is owed | ends when |
|---|---|---|---|---|
| `report` | does this warrant P? | `settle` | the skeleton's unterminated paths + filed needs (`v_settle_queue`) | queue empty → `synthesis` |
| `depth` | what independent lines support P? | `corroborate` | the settle queue + derived claims under active chapters reaching fewer than two channels (`v_corroborate_queue`) | queue empty → `synthesis`; budget → `synthesis` (`any-work-phase`), never reportless |
| `breadth` | what else could explain this? | `explore` | posed questions filed beside chapters, worked lightly (`v_explore_queue`) | queue drained → `explore-build` (the map is widened); budget → `done (budget)`; cap → paused |
| `library` | what is here? | `survey` | the unexplored map, full effort (`v_survey_queue`) | queue drained → `survey-build` (the map is widened); budget → `done (budget)`; cap → paused |

Every mode begins in `decompose` (BRIEF §4.2; the briefing's own session binds decompose round 1, §2.9), minting claims beside the chapters. Report and depth loop until every chapter is built; breadth and library hand off after one round, and their own kind then builds and re-builds the map — the drained queue (`v_explore_queue = 0`, `v_survey_queue = 0`) is the next round's work instruction (`explore-build` / `survey-build`), never a terminus, because the question is asked of a map that is never complete (DR-34). The budget stays their only terminus, and the phase cap pauses for the operator rather than routing them into a report.

**The phase row.** `phases` carries `kind`, `round_no` (re-entries), `attempt_no` (wall and retry attempts; `(quest_id, kind, round_no, attempt_no)` unique), a `state` in `pending`, `running`, `complete` or `failed`, ordered `started_at`/`ended_at`, an optional `wall_timeout_s`, a `result` jsonb, the two boundary snapshots (§2.5) and three extra unique keys (`uq_phases_id_quest`, `uq_phases_id_quest_kind`, `uq_phases_id_quest_kind_state`) that exist as composite-FK targets.

**The kind catalog.** `ck_phases_kind` carries eleven kinds: `decompose`, `frontier-build`, `descent`, `synthesis`, `verification`, `descent-drain`, `settle`, `corroborate`, `explore`, `survey` and `remediate`. Three of them — `frontier-build`, `descent` and `descent-drain`, the PoC's control chain — are **retired** (BRIEF §4; the operator's ruling (b), 2026-12-05): unreachable for every mode-bearing quest, with their transition rows, codebook rows and six frontier-shape stop rules leaving the seeds in the Retire entry (§6). The catalog is stated as the machine carries it, retirement included. What runs: `decompose` (the build), the four mode kinds, the two finishers (`synthesis`, `verification`) and `remediate`.

**Exempt kinds.** A work kind bounded by a derived queue — `settle`, `corroborate`, `explore`, `survey` — is not halted by the three zeros: what it cannot close honestly stays open and the next round sees it. `decompose`, the finishers and `remediate` are swept (§3.3).

**`remediate`.** A red boundary on a swept kind routes to a bounded repair round — at most four consecutive (`v_remediate_streak < quest.remediate_max_rounds`) — and returns to a **new** round of the refused kind (`resumes_kind`); a fifth refusal in a row falls to the stop-loud row and the quest stops for the operator (BRIEF L8).

**The lifecycle.** `quests.state` is `active`, `paused`, `complete`, `stopped` or `archived` (`ck_quests_state`); `paused` is the steering door. The audited ledger is `quest_lifecycle_events` (I02): ten legal pairs, including `complete → active` — a re-open is a logged law amendment through the ledgered door, which mints the phase the work resumes onto. `archived` never re-opens; reports are never touched by re-opening (BRIEF L18).

**The boundary's guard variables.** The transition law is I06's ([the transition law](../I06-quest-process/DESIGN.md#23-the-transition-law--first-match-data)); the model supplies the values the guards read, through `PhaseRunner::GuardValues`: `v_settle_queue` (SettleQueue), `v_corroborate_queue` (CorroborateQueue), `v_explore_queue`, `v_survey_queue`, `v_decompose_remaining`, `v_unbuilt_chapters` (ChapterCoverage), `v_remediate_streak` and `v_frontier_open`. Each is read from one reader, never re-derived. The live seeds' `transitions.tsv` (62 rows) is the law of record, and each prompt's boundary state shows the same values the gate enforces. The context window is the bound on a round (BRIEF L16; [I04](../I04-agent-loop/DESIGN.md#28-context-budgets--the-lines-their-modes-and-the-opt-out)).

**Sources:** v1 DESIGN §3.3, §3.13, §5.1 (the L13 row), §9; I01 DR-19, DR-23, DR-24, DR-25, DR-26, DR-31, DR-32, DR-34; BRIEF §4, §6 L5, §6 L6, §6 L8, §6 L16, §6 L18.

### 2.7 Independence and derivation kinds — lines, not copies

**Repetition is not corroboration** (BRIEF L7). Independence is a typed, per-source field, not a count of citations. `sources.independence_kind` is `independent`, `derives-from`, `same-sphere` or `unknown`, and the default is `unknown` — never `independent`. `independence_of` names the source a referencing kind derives from or shares a sphere with (required exactly for those two kinds, never the source itself, always a source of the same user); `independence_set_by` records `unknown`, `model` or `operator`. The model proposes at `evidence_add`; the operator disposes on a later surface; an omitted argument never clobbers a declaration. A structural cross-check through shared ancestry is a flag on a grade, never a refusal.

A **channel** is a set of sources connected through `independence_of` in either direction: a cycle is one channel, a source with no reference is its own channel whatever its kind, and an `unknown` source stands apart — independence is never assumed. Lines are counted by channels, structurally, in the depth queue and the grade.

A **derivation kind** is declared at the edge: `claim_derivations.kind` is `restatement` (one parent), `accumulation` (independent lines) or `synthesis` (a structure none of the parents asserts), with `kind_set_by`; every row of a claim carries the claim's kind. The parent-count law — a restatement has exactly one parent — is tool-time (§3.3): `edge_add` refuses `lines-required` and `restatement-one-parent`. A restatement adds no warrant and is never owed; it inherits its one parent's lines.

**The depth queue.** `Kquest::Queries::CorroborateQueue` is the one reader of what `corroborate` owes: the settle side plus closed (`accumulation` or `synthesis`) claims under active chapters whose terminal leaves reach fewer than two channels through `supports` edges. `v_corroborate_queue` is its count. Citation ancestry — the canonical query Q2 and `Kquest::Queries::CitationAncestry` — remains the structural cross-check.

**Sources:** v1 DESIGN §3.10, §5.1 (the L3 row), §8 (Q2); I01 DR-25; BRIEF §3 (Claim), §6 L7, §9 (the independence clause), §10 (independence elicitation).

### 2.8 The quest — state, budgets, configuration

The `quests` row is the hermetic build unit (BRIEF §8 D3). `topic` is non-blank; `state` and `mode` are §2.6's. `provenance_kind` is `fresh`, `from_corpus` or `graph_graft`, paired with `source_quest_id` by `ck_quests_provenance_pair` (a fresh quest has no source quest) and same-user by composite FK — the lineage stamp I02 interprets. `awaiting_inference_since` is a nullable marker, never a lifecycle state: the quest stays `active` while parked behind a saturated inference thread (I11).

**Three budgets, three columns**: `web_call_budget` (integer ≥ 0), `token_budget` (bigint ≥ 0 — widened after the operator typed a budget past the 32-bit ceiling on a quest whose own ledger stood near five hundred million tokens) and `spend_budget_usd` (numeric(12,4) ≥ 0). The columns are the ceilings; the used values are **derived, never stored** — web calls from `tool_calls` (the web tools' successful rows), tokens from `usage_events` (input + output + cache reads + cache writes), spend from `usage_events.cost_usd` — and every boundary re-reads them. **Budgets enforce** (BRIEF L14): checkpoints the operator sees on report and depth; the declared terminus on breadth and library, honestly `done (budget)` and never `paused`; a budget spent on a **report-bearing** work phase (report and depth) routes to synthesis, never reportless — and the build and a finisher pause for the operator (BRIEF §4, L14). A budget past its column's ceiling is the teaching refusal on the create door (I08); the ceiling is read from the live catalog, never from a second list.

**Two configuration maps.** `model_config` is the per-phase-kind routing map; `process_config` is the quest-local law overlay — the carrier of every override a quest makes over the seeded defaults (I01 DR-20) — re-read at every boundary because steering happens through pause (BRIEF L15; [I06](../I06-quest-process/DESIGN.md#213-live-re-readable-configuration)). The PoC extraction economics v1 carried as routing defaults no longer route any mode-bearing quest (§5).

**Sources:** v1 DESIGN §3.3, §9; I01 DR-20, DR-24, DR-27; BRIEF §4, §5, §6 L6, §6 L14, §6 L15, §8 (D3, D10).

### 2.9 Sessions, tool calls and the spend ledger

**A session is always a phase attempt**: `sessions.phase_id` is NOT NULL and pinned to the quest, so initiation work runs as decompose round 1 and the cost chain session → phase → quest → user is total. A session records `mode` (`autonomous` or `interactive`) and `driver` (`orchestrator` or `operator`): same tools, same constraints and the same audit either way (BRIEF L13). `model` is the model actually served; the transcript is an append-only blob at `sessions/<uuid>/transcript.jsonl` (`ck_sessions_transcript_key`); `context_tokens_peak` is the evidence the context ceiling leaves (BRIEF L16). **One active writer per quest** is not a schema constraint: a killed session leaves an unfinished row until reaped, which a partial unique key would refuse (I01 DR-12). It is enforced by the orchestrator's launch path and reaper ([I04](../I04-agent-loop/DESIGN.md#27-the-session-lifecycle--the-gate-the-cold-boot-pause-the-reaper)). Every session reconstructs from committed rows.

**Every tool call is recorded verbatim.** `tool_calls` is one row per call, `(session_id, seq)`-unique, with `tool` (text NOT NULL), `op` (nullable text), `args` and `result` (jsonb NOT NULL) — refusals included — and an `ok`/`error_class` pair whose shape is checked (`ck_tool_calls_error_shape`). The row is written in the same transaction as the mutation (BRIEF L9), and this audit trail is the one source the map's "untouched" predicate reads (I01 DR-26).

**The spend ledger** (BRIEF §8 D10). `usage_events` is one row per LLM or embedding API call; retries and failed-but-billed calls each get their own row. `kind` is `llm` or `embedding`; `model`; `input_tokens`/`output_tokens` (≥ 0); the four provider-token columns — `cache_read_tokens`, `cache_write_tokens`, `reasoning_tokens` (default 0, ≥ 0) and `seed` (nullable, ≥ 0) — record what the provider actually returned and the seed served (I01 DR-22); `cost_usd` is numeric(12,6), NULL for a local or free call. The chain is pinned: the session must belong to the row's phase, the phase to the quest, the quest to the user.

**Sources:** v1 DESIGN §3.14, §3.15, §3.16, §6; I01 DR-12, DR-13, DR-14, DR-22; BRIEF §5, §6 L9, §6 L13, §6 L16, §8 (D10).

### 2.10 Tenancy, identity and conflicts

**Tenancy** (R-001; BRIEF §8 D6). Every domain row carries `user_id NOT NULL`, and coherence is a real schema law: composite FKs to `(id, user_id)` unique keys pin each row's user to its owner's (`fk_claims_quest`, `fk_evidence_quest`, `fk_frontier_quest`, `fk_sources_user`, `fk_usage_user` and their kin) — a cross-tenant citation is structurally impossible (probe C14). Config and registry rows (`chunk_strategies`) are global and carry no `user_id`. Sources are per-user; sharing is a visibility layer over the same rows (I02), never a schema change. `users` is the tenant root: `handle` (`ck_users_handle`, unique), `display_name`, and the six sign-in columns the users-table unification added (`github_uid`, unique; `username`, `name`, `email`, `avatar_url`, `updated_at`).

**Identity** is two URNs and two canonical forms. The **source URN**: `kb:src:` plus the first ten base58 characters of `sha256(utf8(canonical_url) || utf8(hex(sha256(snapshot_bytes))))` — no separator, safe because the digest suffix is fixed-length; `ck_sources_urn_format`; one row per `(user_id, urn)`. The **claim URN**: `kb:claim:` plus ten base58 characters of a hash over the quest's uuid string and the canonical text — deterministic and cold-boot stable; `uq_claims_quest_urn`. The seed re-derives every URN through these algorithms and fails the load on a mismatch. The **canonical URL** (the operator's Option A, 2026-11-22): lowercase scheme and host, default port and fragment dropped, percent-encoding normalized, dot-segments removed, query parameters sorted, a fixed tracking-parameter list stripped — no `www` stripping and no scheme rewriting, because silently merging distinct content is the dearer error; `url` preserves the URL as fetched. The **canonical text** is the generated column of §2.2; blob keys are generated from the content hashes (§2.1; [I08](../I08-app-architecture/DESIGN.md#24-the-store-fetched-not-uploaded)). In prose, sources are cited by their staging ordinal (`C<n>`) and the binder resolves ordinals mechanically ([I02](../I02-cross-quest/DESIGN.md#26-citation-binding--the-deterministic-index-and-the-staging-ordinal)) — the model never transcribes a hash.

**Conflicts.** `conflicts` records a divergence on a claim: `claim_id` (same quest), a non-blank `divergence`, an optional non-blank `resolution_hypothesis`, and the session that found it. `conflict_sources` is the junction (`(conflict_id, source_id)` key — distinctness by construction) over any source of the same user. The floor of two distinct sources is decided at tool-time (DR-17) because a CHECK cannot count children; the creation path — the operator's ledger action — accepts any count today, so the floor is unbuilt (§3.3, §6). Adjudication is I07's ([conflict adjudication](../I07-assurance/DESIGN.md#24-the-conflict-adjudication-workflow-and-its-four-relations)).

**Sources:** v1 DESIGN §3.1, §3.12, §4, §7; I01 DR-01, DR-02, DR-03, DR-04, DR-06, DR-17; BRIEF §3 (Source), §6 L1, §8 (D3, D6).

## 3. Laws and invariants

The executable law's prose twin: the nineteen laws and where each lands (§3.1), the constraints and keys by table (§3.2), the laws the schema cannot see and where they are enforced (§3.3), and the refused-when list (§3.4). Each law has one primary enforcement point; defense-in-depth is named after it. The rule that places them (I01 DR-09): a CHECK cannot see other rows, so a law that needs other rows lives either at the tool surface — a refusal that names the fix — or at the phase boundary, shown to the agent exactly as enforced.

**Sources:** v1 DESIGN §5.1, §5.2; I01 DR-09, DR-24, DR-32; BRIEF §4, §6, §7, §9.

### 3.1 The component's share of the nineteen laws

| Law | Where it lands in the model | Enforcement point |
|---|---|---|
| L1 Verbatim anchoring | `evidence` is the (source, byte range) witness into the immutable snapshot; every staged source citable (§2.1, §2.3) | Tool-time: the range proof at `evidence_add` (I05); schema: `ck_evidence_range_*`, the pinned `snapshot_byte_count`; boundary: the `unreferenced` zero |
| L2 Done is a property of the graph | Terminates or derives, never both; `v_path_status` closes the derived arm (§2.2) | Tool-time: `edge_add`/`claim_set` refuse `dual-arm`; boundary: `dual_arm_claims`; the finisher's path check (I07) |
| L3 The skeleton is the scope | `chapters`, the four build signals, `ChapterCoverage`, `v_unbuilt_chapters` (§2.4) | The transition rows reading the one reader (I06) |
| L4 The frontier is the map | `frontier_entries`: unfiled is the map, filed is owed; mass on the phase row (§2.5) | The build's queues never read an unfiled entry (SettleQueue, CorroborateQueue) |
| L5 The mode is the question | `quests.mode`, one kind per mode (§2.6) | The transition rows and the task texts (I05, I06) |
| L6 Termination is practical | Queue-empty and budget rows; no shape rule in the model (§2.6, §2.8) | I06 (the rows); nothing here reads the map's shape to end a quest |
| L7 Repetition is not corroboration | `independence_kind`, channels, `claim_derivations.kind` (§2.7) | `CorroborateQueue` and `ClaimGrade` count channels; the cross-check (I07) flags |
| L8 Integrity at the boundary | The three zeros over `v_claim_closure`; the exempt kinds; the `remediate` route (§2.6, §3.3) | One definition (`StatusSnapshot::ZERO_PREDICATES`); the boundary sweep and the route rows (I04, I06) |
| L9 Refusals that teach; fused atomic writes; dedup by construction | `uq_claims_quest_canonical`, `uq_evidence_quest_range`, `uq_frontier_need`, `uq_frontier_open_per_claim` (§3.2) | The fused `evidence_add` form and the frozen refusal texts ([I05](../I05-tool-surface/DESIGN.md#33-the-refusal-dialect-and-the-locate-law)) |
| L10 The prompt is the codebook | Nothing in the model — task texts are versioned config rows (`tool_config`, `phase_task_text.*`) | I05, I06 |
| L11 The graph is the product; the report is a view | No report table in I01; the grade is computed, never stored (§2.2) | `report_versions`/`report_citations` ([I02](../I02-cross-quest/DESIGN.md#25-report-versions--the-chain-the-standing-pointer-and-the-session-scope)); `ClaimGrade` |
| L12 Verification is continuous and final | The view grades every claim at every instant (§2.2) | `ClaimGrade`; the finisher phase ([I06](../I06-quest-process/DESIGN.md#33-the-guard-vocabulary), [I07](../I07-assurance/DESIGN.md#23-verification-second-half--the-finisher)) |
| L13 Durable state, audited calls | `sessions` (always a phase attempt), `tool_calls` verbatim, the transcript blob (§2.9) | The tool harness's same-transaction write; cold boot (I04) |
| L14 Budgets enforce | The three budget columns; the used values derived from the ledgers (§2.8) | The budget rows (I06); the teaching refusal (I08) |
| L15 Participation is pull-based; steering through pause | `quests.state = 'paused'` is the door; `sessions.driver` recorded (§2.6, §2.9) | One active writer per quest (I04); the console (I08) |
| L16 The context window is the bound | `sessions.context_tokens_peak`; `phases.wall_timeout_s` (§2.9) | The wall rules (SR-15, SR-16) and end-and-route (I04) |
| L17 Derived-ness; no blind spots | Generated keys, text and `search_tsv`; the derived queues and budget lines; `v_frontier_open`'s principled order (§2.1, §2.5, §2.8) | The rebuild jobs (I03); listing caps (I05) |
| L18 The lifecycle supports the work | `ck_quests_state`; the ten lifecycle pairs including `complete → active` (§2.6) | The ledgered re-open door ([I02](../I02-cross-quest/DESIGN.md#23-the-quest-lifecycle--ten-legal-pairs-the-archive-and-the-re-open-door)) |
| L19 The parallelism door stays open | The map is a partitionable work set — independent rows; dedup by construction (§2.3, §2.5) | Unbuilt, preserved (I06) |

**Sources:** v1 DESIGN §5.1, §5.2; I01 DR-24, DR-32; BRIEF §4, §6 (L1–L19), §9.

### 3.2 The CHECK constraints and unique keys

Enumerations are `text` with a named CHECK, never a PostgreSQL enum type (I01 DR-19): adding a value is a one-line constraint swap, and a CHECK's name appears verbatim in a refusal. By table, as `config/db/structure.sql` carries them. The `(id, …)` unique keys are the composite-FK targets (§2.10); the rest are dedup and ordering laws.

| Table | CHECK constraints | Unique keys and indexes |
|---|---|---|
| `users` | `ck_users_handle` | `uq_users_handle`; `index_users_on_github_uid` |
| `sources` | `ck_sources_canonical_url`, `ck_sources_independence_kind`, `ck_sources_independence_not_self`, `ck_sources_independence_of`, `ck_sources_independence_set_by`, `ck_sources_raw_sha`, `ck_sources_role`, `ck_sources_snapshot_bytes`, `ck_sources_snapshot_sha`, `ck_sources_title_nonempty`, `ck_sources_url`, `ck_sources_urn_format` | `uq_sources_id_user`, `uq_sources_id_user_bytes`, `uq_sources_user_urn` |
| `quests` | `ck_quests_mode`, `ck_quests_provenance`, `ck_quests_provenance_pair`, `ck_quests_spend_budget`, `ck_quests_state`, `ck_quests_token_budget`, `ck_quests_topic_nonempty`, `ck_quests_web_budget` | `uq_quests_id_user` |
| `quest_sources` | — (the key is the law) | `pk_quest_sources` |
| `chunk_strategies` | `ck_chunk_strategies_name`, `ck_chunk_strategies_overlap`, `ck_chunk_strategies_overlap_lt_target`, `ck_chunk_strategies_target`, `ck_chunk_strategies_version` | `uq_chunk_strategies_name_version` |
| `chunks` | `ck_chunks_len_coherent`, `ck_chunks_offsets`, `ck_chunks_ordinal`, `ck_chunks_snapshot_bytes`, `ck_chunks_span_bounded`, `ck_chunks_start`, `ck_chunks_text_nonempty` | `uq_chunks_id_user`, `uq_chunks_source_strategy_ordinal` |
| `claims` | `ck_claims_seq`, `ck_claims_terminal_basis_nonempty`, `ck_claims_terminal_pair`, `ck_claims_terminal_type`, `ck_claims_text_nonempty`, `ck_claims_urn_format` | `uq_claims_id_quest`, `uq_claims_id_user`, `uq_claims_quest_canonical`, `uq_claims_quest_seq`, `uq_claims_quest_urn` |
| `evidence` | `ck_evidence_range_bounded`, `ck_evidence_range_order`, `ck_evidence_range_start`, `ck_evidence_reading_nonempty`, `ck_evidence_snapshot_bytes` | `uq_evidence_id_quest`, `uq_evidence_quest_range` |
| `evidence_edges` | `ck_evidence_edges_position`, `ck_evidence_edges_relation` | `uq_evidence_edges_positions` |
| `claim_derivations` | `ck_claim_derivations_kind`, `ck_claim_derivations_kind_set_by`, `ck_claim_derivations_no_self`, `ck_claim_derivations_position` | `uq_claim_derivations_positions` |
| `frontier_entries` | `ck_frontier_closure_note`, `ck_frontier_closure_pair`, `ck_frontier_closure_type`, `ck_frontier_entries_chapter_provenance`, `ck_frontier_entries_chapter_set_by`, `ck_frontier_need_nonempty`, `ck_frontier_relevance`, `ck_frontier_state`, `ck_frontier_uncertainty` | `uq_frontier_id_user`, `uq_frontier_need`; the partial unique index `uq_frontier_open_per_claim` |
| `chapters` | `ck_chapters_position`, `ck_chapters_state`, `ck_chapters_title` | `uq_chapters_id_quest`, `uq_chapters_id_user`, `uq_chapters_quest_position` |
| `chapter_claims` | `ck_chapter_claims_cosine`, `ck_chapter_claims_position`, `ck_chapter_claims_role`, `ck_chapter_claims_set_by` | `uq_chapter_claims_pair` |
| `chapter_builds` | `ck_chapter_builds_note` | `uq_chapter_builds_chapter_phase` |
| `conflicts` | `ck_conflicts_divergence_nonempty`, `ck_conflicts_hypothesis_nonempty` | — |
| `conflict_sources` | — (the key is the law) | `pk_conflict_sources` |
| `phases` | `ck_phases_attempt`, `ck_phases_frontier_mass`, `ck_phases_frontier_open`, `ck_phases_kind`, `ck_phases_mass_pair`, `ck_phases_round`, `ck_phases_snapshots_only_after_start`, `ck_phases_state`, `ck_phases_times`, `ck_phases_wall` | `uq_phases_id_quest`, `uq_phases_id_quest_kind`, `uq_phases_id_quest_kind_state`, `uq_phases_quest_kind_round_attempt` |
| `sessions` | `ck_sessions_driver`, `ck_sessions_mode`, `ck_sessions_model_nonempty`, `ck_sessions_times`, `ck_sessions_transcript_key` | `uq_sessions_id_phase`, `uq_sessions_id_quest` |
| `tool_calls` | `ck_tool_calls_error_shape`, `ck_tool_calls_seq`, `ck_tool_calls_tool_nonempty` | `uq_tool_calls_session_seq` |
| `usage_events` | `ck_usage_cache_read`, `ck_usage_cache_write`, `ck_usage_cost`, `ck_usage_input`, `ck_usage_kind`, `ck_usage_model_nonempty`, `ck_usage_output`, `ck_usage_reasoning`, `ck_usage_seed` | `uq_usage_events_id_user` |

**Sources:** v1 DESIGN §3 (the per-table constraint columns), §5.1, §7; I01 DR-01, DR-19; `config/db/structure.sql` (the regenerated dump) and the migrations under `config/db/migrate/`.

### 3.3 Tool-time laws — what the schema cannot see

A CHECK cannot see other rows. The laws that need them live at two enforcement points — the tool surface (a refusal that names the fix; the frozen texts are I05's) and the phase boundary (shown to the agent exactly as enforced) — and the schema backstops each with what a single row can prove:

- **The range proof** (L1). The schema proves a range is in-snapshot, ordered and pinned to its source's byte count; `evidence_add` proves it does not split a multibyte character and that a serving tool rendered it to this quest (`serve_receipts`; `invalid-range`, `unread-range`).
- **The dual-arm exclusion** (L2). `edge_add` and `claim_set` refuse `dual-arm`; `edge_add` refuses `self-derivation`; the boundary sweeps `dual_arm_claims`.
- **At least one witness per claim** (L1; BRIEF §7). A claim may be minted ahead of its anchor (`claim_add` carries no evidence argument); the law is the boundary's `unreferenced` zero — `v_claim_closure.evidence_count = 0` — computed for every swept kind. The fused `evidence_add` form mints a claim and its witness in one call.
- **The derivation kind's parent count** (L7). `edge_add` refuses `lines-required` (a first parent declared `accumulation` or `synthesis`) and `restatement-one-parent` (a second parent left a `restatement`).
- **The conflict floor** (R-010) — decided at tool-time (DR-17), unbuilt. The creation path — the operator's ledger action — accepts any count today; `pk_conflict_sources` gives the distinctness of the sources a conflict does record.
- **Position assignment** (R-008). Edge and derivation positions are assigned dense by the fused op; `uq_evidence_edges_positions` and `uq_claim_derivations_positions` backstop.
- **The three zeros at the boundary** (L8). `bare_claims` (`v_claim_closure.bare`), `unreferenced` (`evidence_count = 0`) and `dual_arm_claims` (`has_terminal AND derives_from_count > 0`) have ONE definition (`Kquest::Queries::StatusSnapshot::ZERO_PREDICATES`); the sweep runs for every kind outside the exempt set before any transition row is consulted, and the prompt's violations block reads the same sets.
- **The remediate route** (L8; I01 DR-32). A red boundary routes to `remediate` while `v_remediate_streak < quest.remediate_max_rounds` (seeded at 4) and returns to a new round of the refused kind; the fifth refusal in a row stops loud.
- **The chapter before the write** (L3). `claim_add chapter_position=`, `frontier_add`, `frontier_file` and `chapter_build` resolve the chapter first (`unknown-chapter`, then `chapter-retired`); a verdict closure requires its note (`closure-note-required`) and a mechanism closure forbids it (`closure-note-forbidden`), with `ck_frontier_closure_note` as the backstop.

**Sources:** v1 DESIGN §3.8, §3.9, §3.12, §5.1 (the L1, L2, L5 and L6 rows), §5.2; I01 DR-09, DR-17, DR-25, DR-28, DR-32; BRIEF §4, §6 L1, §6 L2, §6 L7, §6 L8, §6 L9, §7.

### 3.4 The refused-when list

By law, in the tools' own refusal classes (I05's fixtures). A refusal creates nothing and names the fix; every refusal precedes the write.

| Law | A write is refused when | The refusal |
|---|---|---|
| L9 Dedup by construction | A claim's canonical text already exists in the quest; a `derives_from` edge that already exists — the derivation set is an ordered set | `duplicate-label`; `duplicate-edge` |
| L1, L9 The witness | An exact byte range is already cited with nothing to attach; a range is outside the snapshot or splits a character; bytes were never served to this quest | `duplicate-range`; `invalid-range`; `unread-range` |
| L2 The dual arm | A terminal is set on a deriving claim or an edge on a terminal claim; a claim derives from itself | `dual-arm`; `self-derivation` |
| L7 Lines, not copies | A first parent is declared `accumulation` or `synthesis`; a second parent leaves a `restatement`; an unknown kind or relation; an independence declaration that is unknown, names no reference, names a forbidden reference or names itself | `lines-required`; `restatement-one-parent`; `kind-unknown`; `relation-unknown`; `independence-unknown`; `independence-of-required`; `independence-of-forbidden`; `independence-of-self` |
| L3 The skeleton | A chapter position that does not exist or is retired, on a claim, a need, a filing or a declaration; a blank build note | `unknown-chapter`; `chapter-retired`; `note-empty` |
| L4 The map | A second open question on a claim; a duplicate need; a score outside 1..5; filing a closed entry or one already filed; an empty filing reason; closing with no open entry | `frontier-re-add`; `duplicate-need`; `score-range`; `entry-closed`; `already-beside`; `reason-empty`; `no-open-entry` |
| Typed closure | A verdict closure without its note; a note on a mechanism closure; an unknown closure type | `closure-note-required`; `closure-note-forbidden`; `closure-type-unknown`; `closure-violation` |
| L9 Shape | An unknown node or field; a wrong endpoint; a stamped (immutable) field; a nested key colliding with a flat one; a malformed terminal; a text over the length cap; a malformed fused form | `unknown-node`; `unknown-field`; `wrong-endpoint`; `stamped-field`; `flat-nested-collision`; `terminal-shape`; `text-too-long`; `fused-shape` |
| L14 Budgets (I08) | A budget past its column's ceiling on the create door | the teaching 422 |
| L8 Boundaries (not a tool refusal) | A swept kind's boundary with a zero above zero; a context wall on a work round | `graph_invalid` → `remediate` (the cap → `stopped`); end-and-route |

**Sources:** v1 DESIGN §3.8, §3.9, §5.1 (the L5 row), §7; I01 DR-09, DR-25, DR-27, DR-28, DR-30, DR-32; BRIEF §6 L1–L9, §6 L14; I05 §3.8 and the `artifacts/fixtures/*.md` refusal classes.

## 4. Artifacts and checkers

What proves this document's claims, and where the proof stops: the artifacts and how to run them (§4.1), the DDL artifact's measured lag (§4.2), and the two structural blocks the coverage checker reads — the traceability table (§4.3) and the entity-relationship diagram (§4.4).

**Sources:** v1 DESIGN §1 (the artifacts list), §8, §11, §12; BRIEF §10, §11.

### 4.1 What is machine-checked here, and how to run it

| Artifact | What it proves | How to run |
|---|---|---|
| `artifacts/schema.sql` | The design DDL: twenty tables and five views, loading clean on a scratch PostgreSQL with pgvector. It lags the machine (§4.2) | applied by the two checkers below |
| `artifacts/seed.sql` | Self-verifying fixtures: every URN re-derived in SQL through the frozen algorithm; the load fails on a mismatch | via `check-ddl.sh` |
| `artifacts/canonical-queries.sql` | Four recursive CTEs, each asserted non-empty: Q1 and Q1V, derivation paths to typed terminals and their violations (L2); Q2, citation-ancestry independence (L7's structural cross-check); Q3, a bounded-radius neighborhood read; Q4, dedup candidates through quest lineage | `psql -f`, after the schema and the seed |
| `artifacts/check-ddl.sh` | The schema and the seed apply on scratch database `kquest_i01_check` and the minimums hold | `bash design/I01-core-model/artifacts/check-ddl.sh` |
| `artifacts/check-constraints.sh` | Thirty-two probes (C01–C32): each law-bearing constraint refuses its violating row on the artifact DDL | `bash design/I01-core-model/artifacts/check-constraints.sh` |
| `artifacts/check-coverage.sh` | This file's R-001…R-018 table (each exactly once, a known status); `DECISIONS.md`'s record law; the ERD's entity set equals the DDL's twenty tables | `bash design/I01-core-model/artifacts/check-coverage.sh` |
| `script/design_fidelity_check.sh` | The app's own migrations produce the design DDL's law-bearing catalog — judged by its mismatch set's delta, never by a green word (§4.2) | `bash script/design_fidelity_check.sh` |
| `test/design/*_test.rb` | The design census: the suite's readers of this corpus as ordinary Minitest — coverage, constraints, DDL, transitions, consumption, failure modes, fixtures, fidelity (35 cases) | `TEST='test/design/*_test.rb' bundle exec rake test:serial` |

The four canonical queries have named query objects (BRIEF §8 D2): `Kquest::Queries::DerivationPaths`, `CitationAncestry`, `Neighborhood` and `DedupCandidates`. `SettleQueue`, `CorroborateQueue`, `ChapterCoverage`, `ChapterMap` and `ClaimGrade` are the five readers of the derived sets (§2). The shell run loop is `for s in design/*/artifacts/check-*.sh; do bash "$s" || echo "FAILED: $s"; done`; the checkers create and drop their own scratch databases and touch no existing one. Two facts about the neighbours: I02–I08's `check-coverage.sh` pin this directory against `HEAD`, so a change to I01's prose trips them until it lands; and I06's `check-transitions.sh` requires every `v_*` guard token of its design table to be named in this file (§2.6).

**Sources:** v1 DESIGN §1 (the artifacts list), §8, §11, §12; `design/I01-core-model/artifacts/`; `script/design_fidelity_check.sh`; `test/design/`; BRIEF §8 (D2), §11.

### 4.2 What the design DDL does not carry — the fidelity residue

`artifacts/schema.sql` is the November DDL plus what later records moved into it: the DR-30 chapter objects and the later enumerations (the mode column, the eleven kinds, the independence field, the derivation kind, the four relations, the five closure types, `closure_note`, and a `v_unmined_sources` that already counts both roles). It **lags the machine**, and the machine wins (§1). Read against `config/db/structure.sql`, the residue is four kinds:

- **The byte law.** The artifact still chunks and anchors in characters (`char_start`, `char_end`, `snapshot_char_count`, `target_chars`, `overlap_chars`); the machine is byte-denominated (`byte_start`, `byte_end`, `snapshot_byte_count`, `target_bytes`, `overlap_bytes`, `uq_evidence_quest_range`, `uq_sources_id_user_bytes`).
- **The citable discriminator.** The artifact still carries `anchorable` (generated from the role), the `source_anchorable` mirrors and the conditional FKs that refused an agenda source as evidence; the machine has none of them — every staged source is citable (L1).
- **The stored span.** The artifact's witness still stores `span_text` and proves its length; the machine stores no span text (§2.3).
- **Later objects.** `quests.awaiting_inference_since` and `sessions.context_tokens_peak` exist only in the machine.

The migration fidelity harness measures this continuously: its mismatch set is **130 lines** today (sorted-set sha256 `fab0b82b…`), and it is judged by its delta. The I01-owned lines of that set are the four kinds above and no others. Reconciling them — rewriting the artifact to the machine's truth — is the named post-arc item (BRIEF §10; BACKLOG D28), not this document's work: no DDL artifact moves with the re-baseline. Until then, note what the constraint checker proves: the artifact's laws, two of which the BRIEF has retired — probes C02 and C24 show an agenda source refused as evidence, a refusal the machine no longer makes (§5).

**Sources:** v1 DESIGN §3.2, §3.6, §3.8, §6; `design/I01-core-model/artifacts/schema.sql` and `check-constraints.sh`; `config/db/structure.sql`; `script/design_fidelity_check.sh` (130 lines, sha256 `fab0b82b…` at the base); I01 DR-30; BRIEF §10, §11.

### 4.3 The traceability table — R-001 to R-018

The requirement identifiers I01 owned in the design phase, each with the section that now carries it. The catalog itself is archived with v1 (BRIEF §9); the identifiers survive as the coverage checker's rows (§5).

| R-item | Status | Carried by | Destination |
|---|---|---|---|
| R-001 | DESIGNED | §2.10, §3.2 — tenancy by composite FKs | — |
| R-002 | DESIGNED | §2.1, §2.10 — sources, the URN, the canonical URL, blob keys | — |
| R-003 | DESIGNED | §2.1, §2.3 — role is provenance; every staged source citable | — |
| R-004 | DESIGNED | §2.1 — byte-denominated chunks: bounds, length coherence | — |
| R-005 | DESIGNED | §2.1 — `chunk_strategies` | — |
| R-006 | DESIGNED | §2.2, §2.10 — canonical text, terminals, the URN, the lineage stamp | effect-size door → I07 |
| R-007 | DESIGNED | §2.3 — the byte-range witness | — |
| R-008 | DESIGNED | §2.3, §2.7 — edges and derivations | — |
| R-009 | DESIGNED | §2.5 — the map: history, closure types, one open question per claim, boundary snapshots | — |
| R-010 | DESIGNED | §2.10 — conflicts; the floor at tool-time | adjudication → I07 |
| R-011 | DESIGNED | §2.8 — the quest row | routing map contents → I06 |
| R-012 | DESIGNED | §2.6 — phases: kinds, rounds, attempts, walls, snapshots | — |
| R-013 | DESIGNED | §2.9 — sessions and tool calls | pause and cold boot → I04 |
| R-014 | DESIGNED | §2.9 — `usage_events` | — |
| R-015 | DESIGNED | §2.1, §2.10 — blob-versus-row placement | — |
| R-016 | DESIGNED | §4.1 — `canonical-queries.sql` and the named query objects | storage-seam wrapper → I08 |
| R-017 | DESIGNED | §4.1, §4.2 — the DDL artifact and its residue | D28 (§6) |
| R-018 | DESIGNED | §2.8 — `process_config` as the override carrier | consumption → I06 |

**Sources:** v1 DESIGN §11 (the traceability table), §12; `artifacts/check-coverage.sh`; BRIEF §9 (the catalog's verdict).

### 4.4 The entity-relationship diagram

The twenty tables of `artifacts/schema.sql` — the coverage checker requires the entity set to equal the DDL's `CREATE TABLE` set. Each entity's key attributes are shown with the machine's truth in their comments (§4.2 names where the artifact's own columns differ); the six views are not entities.

```mermaid
erDiagram
  users {
    uuid id PK
    text handle UK
  }
  sources {
    uuid id PK
    uuid user_id FK
    text urn UK
    text role "citable or agenda, provenance only"
    integer snapshot_byte_count "the anchor bound"
    text independence_kind "default unknown"
  }
  quests {
    uuid id PK
    uuid user_id FK
    text state "5 states"
    text mode "report depth breadth library"
    bigint token_budget
    jsonb process_config
  }
  quest_sources {
    uuid quest_id PK_FK
    uuid source_id PK_FK
    uuid user_id FK
  }
  chunk_strategies {
    uuid id PK
    text name
    integer version
    integer target_bytes
    integer overlap_bytes
  }
  chunks {
    uuid id PK
    uuid source_id FK
    uuid strategy_id FK
    integer ordinal
    integer byte_start
    integer byte_end
    integer snapshot_byte_count "pinned"
  }
  claims {
    uuid id PK
    uuid quest_id FK
    integer quest_seq UK "the K-alias ordinal"
    text canonical_text "generated"
    text terminal_type "3 types"
    text urn UK
    uuid built_for_chapter_id FK "minted for a chapter"
  }
  evidence {
    uuid id PK
    uuid quest_id FK
    uuid source_id FK "any staged source"
    integer byte_start
    integer byte_end
    integer snapshot_byte_count "pinned"
    text reading
  }
  evidence_edges {
    uuid id PK
    uuid evidence_id FK
    text relation "supports contradicts undercuts explains-away"
    uuid claim_id FK
    integer position
  }
  claim_derivations {
    uuid id PK
    uuid claim_id FK "the deriving claim"
    uuid parent_claim_id FK
    integer position
    text kind "restatement accumulation synthesis"
  }
  frontier_entries {
    uuid id PK
    uuid claim_id FK
    text need UK "per quest"
    integer uncertainty "1..5"
    integer relevance "1..5"
    text state "open or closed"
    uuid chapter_id FK "nullable, filed beside"
    text closure_type "5 types"
    text closure_note "verdict closures only"
  }
  chapters {
    uuid id PK
    uuid user_id FK
    uuid quest_id FK
    integer position UK "per quest, 1 or more"
    text title
    text state "active further_work retired"
  }
  chapter_claims {
    uuid id PK
    uuid chapter_id FK
    uuid claim_id FK
    text role "intended or supporting"
    text set_by "model or operator"
  }
  chapter_builds {
    uuid id PK
    uuid chapter_id FK
    uuid phase_id FK
    text note "one sentence"
  }
  conflicts {
    uuid id PK
    uuid claim_id FK
    text divergence
    text resolution_hypothesis
  }
  conflict_sources {
    uuid conflict_id PK_FK
    uuid source_id PK_FK
  }
  phases {
    uuid id PK
    uuid quest_id FK
    text kind "11 kinds, 3 retired"
    integer round_no
    integer attempt_no
    text state
    integer frontier_open "boundary snapshot"
    integer frontier_mass "boundary snapshot"
  }
  sessions {
    uuid id PK
    uuid quest_id FK
    uuid phase_id FK
    text mode "autonomous or interactive"
    text driver "orchestrator or operator"
    text model
    integer context_tokens_peak
  }
  tool_calls {
    uuid id PK
    uuid session_id FK
    integer seq UK
    jsonb args "verbatim"
    jsonb result "verbatim"
    boolean ok
  }
  usage_events {
    uuid id PK
    uuid user_id FK
    uuid quest_id FK
    uuid phase_id FK
    uuid session_id FK
    text kind "llm or embedding"
    integer input_tokens
    integer output_tokens
    numeric cost_usd "nullable"
    integer seed "nullable (DR-22)"
  }

  users ||--o{ sources : "fetches once per user"
  users ||--o{ quests : "runs"
  quests ||--o{ quest_sources : "stages"
  sources ||--o{ quest_sources : "staged in"
  quests ||--o{ phases : "sequences"
  phases ||--o{ sessions : "hosts"
  quests ||--o{ sessions : "scopes"
  sources ||--o{ chunks : "chunked into"
  chunk_strategies ||--o{ chunks : "produces"
  quests ||--o{ claims : "scopes"
  sessions |o--o{ claims : "coins"
  quests ||--o{ evidence : "scopes"
  sources ||--o{ evidence : "anchors, any staged source"
  sessions |o--o{ evidence : "records"
  evidence ||--o{ evidence_edges : "orders"
  claims ||--o{ evidence_edges : "targeted by"
  claims ||--o{ claim_derivations : "derives"
  claims ||--o{ claim_derivations : "derived from"
  quests ||--o{ claim_derivations : "scopes"
  claims ||--o{ frontier_entries : "poses"
  phases ||--o{ frontier_entries : "spawns"
  chapters ||--o{ frontier_entries : "files beside"
  quests ||--o{ chapters : "asks"
  chapters ||--o{ chapter_claims : "associates"
  claims ||--o{ chapter_claims : "associated"
  chapters ||--o{ chapter_builds : "declared built"
  phases ||--o{ chapter_builds : "declared in"
  chapters ||--o{ claims : "built for"
  claims ||--o{ conflicts : "carries"
  conflicts ||--o{ conflict_sources : "cites"
  sources ||--o{ conflict_sources : "cited by"
  quests ||--o{ conflicts : "scopes"
  sessions ||--o{ tool_calls : "records"
  quests ||--o{ tool_calls : "scopes"
  users ||--o{ usage_events : "billed"
  quests ||--o{ usage_events : "budgeted"
  phases ||--o{ usage_events : "attributed"
  sessions ||--o{ usage_events : "spent in"
  sources |o--o{ sources : "independence_of"
  quests |o--o| quests : "lineage source_quest_id"
```

**Sources:** v1 DESIGN §2.1 (the ERD), §3 (the entity specifications), §6; `artifacts/schema.sql`; `config/db/structure.sql`; I01 DR-30.

## 5. Retired / superseded

What v1 stated as law and no longer is. Each row names the v1 clause in this document's words, the verdict and its authority; where v1 and the BRIEF disagree the BRIEF wins (BRIEF §9), and where v1 and the machine disagree the machine wins (BRIEF §11). The full v1 text is in the archive (`design-archive/v1/I01-core-model/`); the reasoning, in its decision records.

| v1 clause, in this document's words | Verdict | Authority |
|---|---|---|
| The frontier *is* its mass — the sum of uncertainty times relevance — with mass floors and a re-entry law routing the build (v1 §5.1 L4, §9) | Retired | BRIEF §6 L4, §6 L6; ruling 2; Reading B (2026-12-01). The arithmetic is kept as reported metadata (§2.5) |
| The frontier as a scored work queue that the build drains, its ordering a routing law (v1 §3.11, §3.17, §5.1 L12) | Superseded | BRIEF §6 L4, §6 L19: the map is a partitionable work set, never a queue; what is owed derives from the skeleton (§2.4) |
| Agenda sources not citable; the conditional foreign key that refused them as evidence; the decompose gate admitting one role only (v1 §3.2, §3.8, §3.12, §3.17) | Retired | BRIEF §6 L1; the R-003 amendment (2026-11-28); I01 DR-29; migration `20261128000002`. Every staged source is citable (§2.1, §2.3) |
| Evidence edges of two relations only (v1 §3.9) | Superseded | I01 DR-25; BRIEF §3 (Evidence): four relations |
| Three closure types for a question (v1 §3.11) | Superseded | I01 DR-26: five, two of them honest verdicts |
| Independence defined as citation ancestry (v1 §5.1 L3, §8 Q2) | Amended | BRIEF §6 L7; I01 DR-25: a typed per-source field; ancestry remains the structural cross-check (§2.7) |
| A claim held closed by an open question; the three zeros as a phase's condition of completion (v1 §5.1 L6) | Amended | BRIEF §6 L2, §6 L8; I01 DR-24, DR-32: the zeros exempt the queue-bounded work kinds and a red boundary routes to a repair round (§2.2, §3.3) |
| Five phase kinds at ratification (v1 §3.13 and its ERD) | Superseded | I01 DR-23–DR-26, DR-32: eleven, three of them retired (§2.6) |
| The `descent-drain` kind's catch-up round (v1 §3.13; I01 DR-23) | Retired | The operator's ruling (b), 2026-12-05 (BRIEF §4) |
| A quest's lifecycle with no return from complete to active — by omission, not a stated law (v1 §3.3 lists the five states and no transition) | Amended | BRIEF §6 L18; I02 DR-18; migration `20261202070000` (§2.6) |
| Character offsets into the snapshot; a stored span text; the generated citable discriminator and its keys (v1 §3.2, §3.6, §3.8, §6) | Superseded by the machine | `config/db/structure.sql`; migrations `20261129150000`, `20261130120000`, `20261128000002` (§2.1, §2.3, §4.2) |
| The fused write's refusal of a claim without evidence and of a witness without edges (v1 §3.9, §5.1 L6) | Superseded by the tool surface | I05's `claim_add` and `evidence_add` fixtures as built: a claim may be minted ahead of its anchor, a witness ahead of its edges; the boundary's zeros are the law (§3.3) |
| The chapter-to-claim link as the only chapter-to-claim fact (ruling B, 2026-12-03 — v1 §3.11.1 at base already carries DR-30's amendment) | Amended | I01 DR-30, DR-31: two production-time facts join it; the link stays analysis-time (§2.4) |
| The unconditional decompose hand-off, and "every staged source mined" as the coverage proxy (v1 §3.17) | Superseded | I01 DR-29, DR-31: the coverage-gated hand-off (§2.4); the proxy row stays as a backstop |
| Interactive steering requires pause (the kquest BRIEF's L13; v1 L13 names one writer and defers pause to I04); budgets as steering only (v1 §3.14, §5.1 L9 and L13) | Amended | L15 — participation pull-based; steering still through pause (BRIEF §9, ruling 3); BRIEF §6 L14, §6 L15: the budget is the terminus on breadth and library (§2.8) |
| The PoC extraction economics as the build's routing defaults (v1 §9; I01 DR-20's constants) | Historical | BRIEF §2 (exhaustiveness retired), §9 (the process clause retired); `process_config` remains the override carrier (§2.8) |
| The R-001…R-081 catalog as the anti-re-merge device (v1 §11) | Archived with v1 | BRIEF §9: the second-edition documents carry their own traceability (§4.3) |

**Sources:** v1 DESIGN §3.2, §3.6, §3.8, §3.9, §3.11, §3.13, §3.17, §5.1, §6, §8, §9, §11; I01 DR-07, DR-10, DR-11, DR-12, DR-20, DR-23, DR-24, DR-26, DR-29, DR-30, DR-31; BRIEF §2, §4, §6, §9.

## 6. Open

BRIEF §10 carries the named-but-unruled questions. Those that touch the model, in the BRIEF's words, with the component that owns the fix where it is not I01's:

- **The briefing over-produces** — many chapters and questions even on a narrow prompt. The fix is codebook and skeleton work (a thin skeleton widened by proposal): I05's task texts and I08's briefing surface. The seeder (§2.4) already handles a revised agenda.
- **The finisher's contract** (BACKLOG D35): a report-completeness term (every chapter has a section in the standing body), a durable verification artifact, an `evidence_detach` primitive, report-version carry-forward. I06's and I07's; the model needs no change to detach an edge.
- **The Retire entry**: the three retired kinds' rows, codebook rows and SR-09..14 leave the seeds, with D14. Until then the catalog (§2.6) carries the three kinds, unreachable. Precondition: the two legacy quests are exported (ruling (b)).
- **Use-class on reports** (STATEMENT vs TRACE) — deferred until the first quest whose sources are artifacts rather than prose; it would grade a terminal claim's kind (§2.2).
- **The K279 audit gate** — when the loop asks "is this decomposition right, is more needed?" I06's; `v_unbuilt_chapters` (§2.4) is its structural half.
- **Independence elicitation** — who sets `independence_kind` beyond the model's proposal (§2.7). The field and its provenance column are ready; the operator surface is I08's.
- **Relatedness cross-check** — flag a filing the anchor-sharing cross-check contradicts (I07); `chapter_claims.reason` and `cosine` (§2.4) carry the hint.
- **Saturation** — structural candidates only; no terminator (I06).
- **Whether depth should also loop on unmined sources** (BACKLOG D29 (3)) — today the unmined row names report alone (I01 DR-31).
- **The design ↔ migration fidelity residue** (BACKLOG D28) — the 130-line mismatch set and the artifact's lag (§4.2); Phase C's measured target.
- **`SettleQueue#needs` against its own comment** (BACKLOG D37) — the reader's header comment says a `further_work` or `retired` chapter owes nothing; its query filters no chapter state, so an open need filed beside such a chapter stays owed until closed (§2.4). This document states the machine. BRIEF §3 reads with the comment (the needs filed beside the active chapters); whether the comment's law is restored — a state filter on the needs side — is the operator's to confirm, post-arc.
- **The conflict floor is unbuilt** (BACKLOG D38) — v1 DR-17 decided that a conflict carries at least two distinct sources, enforced by its creation path; the machine's only creation path, the operator's ledger action, accepts any count today (§2.10, §3.3). Building the floor is post-arc code work; the BRIEF never stated the floor, so no ledger row is owed.
- **The honesty bound's place in time — amended 2026-12-05 (BRIEF §7's amendment log).** BRIEF §7 enforces "no claim without a verbatim span" at the phase boundary, not at the claim's write: the machine mints a claim ahead of its anchor and enforces the law at the boundary (§3.3). Whether the surface grows a mint-time refusal is I05's question and is not ruled.

**Sources:** BRIEF §7, §10; BACKLOG D14, D28, D29, D35, D37, D38; I01 DR-29, DR-31.
