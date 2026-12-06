# I03 — retrieval: DESIGN
> Second edition — re-baselined 2026-12-06 from the November ratification
> ([`design-archive/v1/I03-retrieval/`](../../design-archive/v1/I03-retrieval/)) and its sixteen decision
> records under BRIEF v2. Every section names its sources. Where this document and the machine
> disagree, the machine wins.

Retrieval is the component that answers one question: **how does text become findable, and what is
allowed to count as a match?** Four nouns carry it — a registry row for every model deployment
(§2.1), one generated table per model whose typed column and one-row-per-target key are the law
(§2.2), a job ledger that makes fetch → chunk → embed idempotent, resumable and cost-accounted
(§2.5), and a query surface that fuses a dense leg with the lexical one by rank (full section
references follow in §1). Two boundaries are stated up front and are not negotiable anywhere below:
**a vector is a derived artifact** — rebuildable from (target text, model), never a source of truth
(BRIEF §6 L17) — and **a similarity is a candidate, never a verdict** — cosine ranks, a reader
decides (BRIEF §6 L7).

How to read it. Each numbered section ends with a one-line **Sources:** — the first edition's
sections it replaces, the decision records folded into it, and the BRIEF clauses it derives from.
`DR-nn` is bare for this component's records and prefixed (`I01 DR-11`) for a neighbour's; the live
`DECISIONS.md` carries a two-line stub per archived record naming the section that now states it, and
the full records are in the [archive](../../design-archive/v1/I03-retrieval/) — preserved, never
required reading. §5 names what the first edition said that no longer stands, each clause in the first
edition's own words with its authority; §6 names what is open, in the BRIEF's words and the backlog's,
asserted nowhere as law.

## 1. What this component is for

I03 owns the machinery that turns the corpus into something a question can reach, and nothing else:

- **The embedding-model registry** (§2.1) — one row per model deployment, dimensions/endpoint/batch
  policy as data, register/retire/A-B as data operations. The registry is the **only** model path:
  jobs address models by foreign key, queries and tools by the config uuid, and the one sanctioned
  exception to "no model name" is the generated table name itself, which is registry-derived; the known
  non-path readers — the chapter linker's `:emb_bge_m3_1024` default and the chapter seed's direct query
  of it — are named at §2.1.
- **The generated per-model vector tables** (§2.2) — one table per model, `vector(<dims>)` typed at
  generation, an hnsw index with the model's opclass, and a per-row law that pins the model, its
  active status, the target's tenancy, the target itself (exactly one) and the producing job.
- **The fetch → chunk → embed pipeline** (§2.4, §2.5) — the corpus is jobs all the way down: fetch
  rows minted complete by the web-ops seam, chunk jobs that write verbatim byte-range chunks under a
  per-source build lock, and embed jobs whose ledger is idempotent by key, resumable by cursor,
  skip-not-fail at admission, and terminal in the same transaction as its spend row.
- **The embedding target set** (§2.3) — chunks, claim canonical text, frontier needs and chapters;
  evidence readings carry no vector, structurally.
- **Hybrid retrieval** (§2.6) — a dense leg (cosine over the configured model's table) and an FTS
  leg (the GENERATED `search_tsv` + GIN), fused by reciprocal rank, with one scope law per leg.
- **Dedup by construction** (§2.7) — the candidate check that runs *before* a claim write, exact and
  near, because a law the tool runs cannot be skipped by the model that forgot it.
- **Mechanical relevance** (§2.3, §6) — need text against the quest's topic questions, so the map's
  currency is computed rather than self-assigned.

Three boundaries keep it honest. **I01 owns the substrate** — sources, `chunks`, `claims`, `evidence`,
`chapters`, `frontier_entries`, `usage_events` and the tenancy law ([I01 §2.1](../I01-core-model/DESIGN.md#21-source--the-fetched-corpus));
I03 reads it, and touches it only through the additive keys and the generated FTS column of §2.2. **I05 owns the tool surface** — the
canonical calls, the frozen refusal texts, the listing caps; this component supplies the query objects
those tools call. **I04 owns the loop** — the turn cycle and the retry classes; a failed embed is a
ledger row the loop may retry, never a retry loop inside the wire client.

**Sources:** v1 DESIGN §1, §2, §13; BRIEF §3, §6 L1, §6 L7, §6 L9, §6 L17, §8 D4, §8 D10.

## 2. The design

Eight subsections, in the order a reader needs them: the registry that is the only model path (§2.1),
the generated tables and their lifecycle (§2.2), the four kinds that carry a vector (§2.3), chunking
as config generations (§2.4), the job ledger (§2.5), hybrid retrieval and the BM25 slot (§2.6), the
dedup check (§2.7), and the reading tools with the serve receipts (§2.8). Every machine claim below was
read out of the file it names against the base this edition was built on.

**Sources:** v1 DESIGN §2, §3; BRIEF §8 D4.

### 2.1 The registry — one model path, and it is config

`embedding_models` is the single model authority. One row per model **deployment**: identity is
`(provider, wire_name)` (`uq_embedding_models_provider_wire`) — the same wire model served at two
providers is two rows — plus a unique `slug` and a unique `table_name`. The row carries no `user_id`
(the I01 `chunk_strategies` posture: model deployments are shared infrastructure), and it pins at
registration what the rest of the component reads as data:

| column | law |
|---|---|
| `dimensions` | `ck_embedding_models_dims` `1..2000` — pgvector's ANN cap, refused at the door |
| `metric` | `ck_embedding_models_metric` ∈ {`cosine`, `ip`, `l2`}; it selects the generated table's hnsw opclass (`vector_cosine_ops` for cosine, which is what bge-m3 is) |
| `endpoint` | `ck_embedding_models_endpoint` `^https?://`; the **full** wire endpoint |
| `api_key_ref` | a credential **reference** (`env:OPENROUTER_API_KEY`), never a secret; resolution is app-side (`Pipeline::KeyRef.resolve`) |
| `batch_max_texts`, `input_max_chars` | `> 0`; the batch discipline the wire calls are sliced by |
| `status`, `retired_at` | `ck_embedding_models_status` ∈ {`active`, `retired`} + `ck_embedding_models_retire_pair` (retired ⇔ `retired_at`) |
| `table_name` | `ck_embedding_models_table_name` `^emb_[a-z0-9_]+$` + `ck_embedding_models_slug_table` (`= 'emb_' ‖ slug with '-'→'_'`), UNIQUE |

`uq_embedding_models_id_status UNIQUE (id, status)` is the composite-FK target that makes the retire
gate bite (§2.2).

**The machine's seed registers one active model.** `config/db/seeds.rb` inserts `bge-m3-1024` —
`bge-m3` at `openrouter`, `https://openrouter.ai/api/v1/embeddings`, `env:OPENROUTER_API_KEY`, 1024
dimensions, cosine, `batch_max_texts = 64`, `input_max_chars = 8192`, table `emb_bge_m3_1024`, id
`92000000-0000-4000-8000-000000000001` — and that uuid is the value of both `tools.claim_embedding_model`
and `tools.chunk_embedding_model`. The insert is insert-if-absent/UPDATE-heal and never deletes: the
live database's vector rows and jobs foreign-key it. The **schema** carries two generated tables
(`emb_bge_m3_1024`, `emb_minilm_ab_384`), one per model by the §2.2 law; the second table exists while
no live registry row selects it. The **design fixture** (`artifacts/seed-i03.sql`) carries two further
rows — the challenger `minilm-ab-384` (`sentence-transformers/all-MiniLM-L6-v2` on a local `tei-local`
endpoint, active) and `nomic-s1-768` (`nomic-embed-text-v1.5`, `tei-local`, **retired** with
`retired_at` set and no table ever created, the legal terminal state its own header names). They are
the fixture's rows, not the machine's: the fixture proves the A/B and retire shapes end to end.

**Register, retire and A/B are data operations** — one INSERT plus the generated DDL, the retire
sequence of §2.2, and two active rows whose ids the queries choose between.
**The registry is the model path**, and three lines in `lib/` are the named exceptions: jobs address
models by foreign key, queries and tools by the config uuid, and `EmbedBridge` resolves that uuid
through the registry to a table — while `lib/kquest/tools.rb:30–31` carries the seeded uuid as the
frozen `DEFAULT_CONFIG` under the two embedding-model keys,
`lib/kquest/queries/chapter_claim_linker.rb:52` defaults `table:` to `:emb_bge_m3_1024` (the operator
script `script/link_claims_to_chapters.rb:38` takes that default), and
`lib/kquest/queries/chapter_seed.rb:85` queries `@conn[:emb_bge_m3_1024]` directly. The linker and the
chapter seed's direct query are the known non-path readers, and the chapter target is 1024-dimension
only (§2.3), so neither can disagree with the registry today; beyond those three lines the model is
config, all the way down.

**The one model path**, concretely: `embed_jobs.model_id` is a foreign key to the registry
(`fk_embed_jobs_model`); query objects and tools resolve the configured uuid to a row and then to a
table through `Kquest::Queries::EmbedBridge` — `model_row` (raising `Kquest::Pipeline::Error` when the
uuid has no row), `table` (validating the registry's own `table_name` against `TABLE_PATTERN
/\Aemb_[a-z0-9_]+\z/` before it can reach SQL), `dimensions`, `embed` (batch-sliced by the row's
`batch_max_texts`, one `Wire.client_for` client per call) and `vector_for(text)` (one text, one
vector — the query seam's whole surface). `usage_events.model` keeps storing the wire name; it is an
**audit echo** of what was called, a record for cost forensics, never an access path — nothing joins
on it to pick a model. The bridge's own note is law for tests: a keyless test points
`tools.claim_embedding_model` at its own upserted registry row (endpoint = the in-process mock
embeddings server) and the pristine `bge-m3` row is never touched.

**Sources:** v1 DESIGN §2, §3.1, §4.3; DR-01; BRIEF §6 L7, §8 D4.

### 2.2 Registration, generation, retirement — one table per model

The registrar emits **exactly** the template DDL in `artifacts/schema-i03.sql` with four
substitutions (slug, model uuid, dimensions, opclass); the two concrete tables are hand-instantiated
from it, so the contract is executed twice in the gate battery (`check-ddl.sh` asserts the typed
dimensions via `format_type` and `USING hnsw … vector_cosine_ops`; `check-constraints.sh` probes the
laws below). The typography is load-bearing: `vector(1024)` is a **type**, so a wrong-dimension insert
is refused by the column, not repaired by the application.

Every generated row carries seven laws:

1. **the model** — `ck_emb_<slug>_model` is a CHECK literal equal to the registry row's id; rows
   cannot migrate between models.
2. **the status pin** — `model_status` CHECK `'active'` plus the composite FK
   `(model_id, model_status) → embedding_models (id, status)`. This is the **retire gate**: the flip
   to `retired` is refused while any vector pins `active`.
3. **the target's tenancy** — three composite FKs over `(id, user_id)` to `chunks`, `claims` and
   `frontier_entries` (plus the fourth for `chapters` on the 1024-dimension table, §2.3), so a vector
   row's `user_id` is pinned to its target's and cross-user vector rows are unwritable, not merely
   unreadable.
4. **exactly one target** — `ck_emb_<slug>_target_exactly_one`.
5. **the kind matches the target** — `ck_emb_<slug>_target_matches_kind` (a `CASE` over the id
   columns).
6. **one row per (model, target)** — `uq_emb_<slug>_target UNIQUE NULLS NOT DISTINCT (target_kind,
   chunk_id, claim_id, need_id[, chapter_id])`. Re-embed REPLACES (a delete-then-insert by target
   id, the write path of `EmbedBody#replace_vector!` and `SkeletonEmbedder#replace_vector!`), never
   duplicates. `NULLS NOT DISTINCT` is load-bearing: all but one target column is NULL on every row,
   and default NULLS-distinct uniqueness would never collide.
7. **the producing job and the witness text** — `job_id` with a tenancy-pinned FK (every vector has
   the job that paid for it), and `embedded_text` NOT NULL with
   `ck_emb_<slug>_text_nonempty`. `embedded_text` is the exact wire input, kept for two duties:
   audit (the usage ledger records tokens, not text) and rebuild diffing (a re-embed generation
   byte-compares old against new to detect target-text drift).

Indexes: `hnsw` on `embedding` with the metric's opclass, built with pgvector's defaults —
`m = 16`, `ef_construction = 64` — because build parameters are a reindex-cost tuning surface and
ranking quality, not index recall, is the early bottleneck; `ef_search` (default 40) is query-time,
owned by the query seam, and nothing in the tree sets it. Plus `(job_id)` and `(user_id)` b-trees and
`uq_emb_<slug>_id_user`.

**Retirement — retire means gone.** The sequence is: drain or cancel live jobs → `DROP` the generated
table (the vectors die with the model) → flip `status = 'retired'` and set `retired_at`. The status
pins make the flip refuse while a vector still exists; the job **ledger** rows deliberately survive,
because `fk_embed_jobs_model` carries no status pin and audit history is never delete-on-retire.
Admission control refuses new work against a retired row: `EmbedBody#registry_model` raises when the
row's status is not `active`. A frozen-but-readable status was considered and deferred — adding it
later is an additive CHECK value plus registry rows, not a redesign.

**A/B** is two active rows and a query that names one, by config. Switching the default model is a
pointer change in `tool_config`, never a code change. The composite keys named below are this
component's only motion on the frozen substrate, and they are additive by design
([I01 §2.1](../I01-core-model/DESIGN.md#21-source--the-fetched-corpus)).

**The additive I01 touches** (this component's only motion on frozen tables, and all of it additive):
`uq_chunks_id_user`, `uq_claims_id_user`, `uq_frontier_id_user` (the target-tenancy FK targets) and
`uq_usage_events_id_user` (the spend-tenancy target), plus `chunks.search_tsv` — a GENERATED ALWAYS
tsvector column with a GIN index, which is the lexical leg's substrate: derived from chunk text at
write time, so no writer can drift it and every query reads the same normalization.

**Sources:** v1 DESIGN §2, §3.1, §3.3, §4; DR-02, DR-03, DR-04, DR-11, DR-16; BRIEF §6 L17, §8 D4.

### 2.3 The target set — what carries a vector, and what does not

Four kinds carry a vector in the machine. The table is the law; the producers are named underneath
because the sharp edge is *who* mints what.

| kind | embedded text | scope | readers |
|---|---|---|---|
| `chunk` | `chunks.text`, verbatim (a byte substring of the snapshot) | the vector row's user; quest-narrowed at query time through `quest_sources` | `RetrieveHybrid`'s dense leg and the FTS leg; `source_read`/`source_grep` serve chunks by id, not by vector |
| `claim` | `claims.canonical_text` (the I01 DR-05 GENERATED normalizer), clipped to the row's `input_max_chars` | the vector row's user; the claim's own `quest_id` at query time | `DedupCandidates`' near leg; `ChapterClaimLinker#topk` (the claim side) |
| `frontier_need` | `frontier_entries.need` | the vector row's user; the need's own `quest_id` | `RetrieveHybrid`'s dense leg only — needs carry no tsvector |
| `chapter` | `chapters.intent || title` (the intent, falling back to the title) | the vector row's user; the chapter's own `quest_id` | `ChapterClaimLinker#topk` (the chapter side), as a hint for the linker's prompt |

**The fourth kind, and its provenance.** Migration `20261202060000` gave `emb_bge_m3_1024` a
`chapter_id` target with its tenancy FK `(chapter_id, user_id) → chapters (id, user_id)`, widened the
kind CHECK to admit `chapter`, widened the exactly-one-target and kind-matches-target CHECKs to count
the fourth column, widened `uq_emb_bge_m3_1024_target` to the five-column key, and widened
`embed_jobs.target_kind`. **The 1024-dimension table only.** `emb_minilm_ab_384` still carries three
kinds and no `chapter_id`, and its target key is still four columns
(`config/db/structure.sql`) — the A/B challenger was not migrated, so a chapter can be embedded for
the active model and not for the challenger. The reader is `Kquest::Queries::ChapterClaimLinker`: for
each claim it takes the top-3 chapters by cosine (`topk`) and puts them in the prompt as a lead. The
measurement that shapes that reading is in the linker's own header — against the truth quest's own
chapter→K footnotes, pure cosine put the report's chapter in the top 3 only **63 %** of the time,
because a chapter's intent is an abstract question and the claims are dense theses. Cosine is a
featured input and never the gate; the model judges, and the link is written with `set_by = 'model'`,
the reason and the cosine as provenance. The producer is the operator script
`script/embed_skeleton.rb` (§2.5's producer map).

**Evidence readings carry no vector**, in either table: `ck_emb_<slug>_kind` refuses any other kind,
so the exclusion is structural rather than conventional. A reading is an interpretation label attached
to a span; retrieval reaches evidence through the span text, which lives in the immutable snapshot and
its chunks. Adding a reading kind would be a schema decision with a named query family attached — not
a quiet data addition.

**The producer map, and its sharp edge.** The pipeline mints **chunk** vectors (the chunk job's
completion mints the per-source embed job, `ChunkBody#mint_source_embed!`) and **claim** vectors
(`CreationCommon#mint_claim_embed_job!` after a successful `claim_add`). **Need and chapter vectors
exist only after the operator script runs.** Nothing in `lib/` mints a `frontier_need` job:
`frontier_add`, `frontier_file` and `frontier_close` write their rows and stop. So
`retrieve kinds: ["frontier_need"]` answers `no-matches` on a fresh quest — the path is unpopulated by
construction, not unreachable, and the repair is a pipeline change, recorded in §6 and not drafted
here. Mechanical relevance (§6) rides the same gap: the carrier exists, the vector path does not.

**Sources:** v1 DESIGN §5, §10; DR-05, DR-14; migration `20261202060000`; BRIEF §3, §6 L7, §6 L17.

### 2.4 Chunking as config generations

Chunk parameters are **rows**, not code. `chunk_strategies` carries `(name, version)` unique,
`target_bytes`, `overlap_bytes` and `paragraph_aligned`; the seeds heal one row in place —
`para-800`, version 1, `target_bytes = 800`, `overlap_bytes = 0`, `paragraph_aligned = true` — because
live chunks and embed jobs reference its id and a seed block never deletes a row quest data can
reference. The default strategy is resolved by the **sole-row law**
(`Kquest::Pipeline::Enqueue.default_strategy_id`): zero rows or more than one is a loud
`Kquest::Pipeline::Error` naming the operator action, never an arbitrary pick and never a strategy uuid
literal in code. Multi-strategy is the named future and carries its own config pin when it lands.

Two strategies, both L1-verbatim: **paragraph-aligned** accumulates whole paragraph spans toward
`target_bytes` (a paragraph longer than the target stands alone, and overlap re-carries trailing
paragraphs at paragraph granularity), and **window-slide** slides byte windows of `target_bytes` with
`overlap_bytes` between them. Both edges of every boundary adjust **forward** to the next UTF-8
character boundary, so a chunk boundary never splits a multibyte character and ASCII inputs keep
byte-identical coordinates. Every chunk is `text.bytes[byte_start...byte_end]` — a byte range into the
immutable snapshot, never a re-rendered string.

**The hard cap is target-derived.** A paragraph span longer than `CAP_FACTOR = 2 × target_bytes` is
window-sliced at character boundaries into cap-sized sub-spans with `step = cap − overlap_bytes`
before accumulation, so no chunk exceeds the cap whatever the extraction did to the text. This is the
2026-11-29 shakedown law: a 10,801-byte unbroken PDF-extracted line stood alone as one chunk, the
embed body refused the whole job for it, and the source went permanently dense-dead because failed
jobs never pin and the source re-mint-failed forever. The cap is derived from the **strategy row**,
never from the model's ceiling: the model's window is a truncation backstop, and the registry's
`input_max_chars = 8192` is ~3–4× inside bge-m3's 8,192-**token** window. The research note is
explicit that the window is not a chunking recommendation, that framework defaults are folklore, that
the size optimum is task-shaped, and that overlap is contested in both directions — which is why the
seeded `0` is a **default** and not a finding, and why the ablation of §6 is the measurement that
would settle it.

**Re-chunk is a generation, never an edit.** A new strategy is a new `chunk_strategies` row (name,
version) and new chunk rows; old generations stay in place and stay queryable. The write is a
**per-source REPLACE** inside one transaction, under the per-source advisory build lock
(`SOURCE_BUILD_LOCK_NAMESPACE = 27_506`, a lock object no other machinery touches, released by COMMIT),
with the idempotence predicate `(ordinal, byte_start, byte_end)` — the deterministic coordinates are
the identity, and text is deliberately not compared, so a re-run over the same snapshot and strategy
writes nothing and the served chunk ids stay stable. Serving order is `(byte_start, byte_end, id)`
whatever strategy produced a row: the strategy is provenance, never an ordering law.
`uq_chunks_source_strategy_ordinal` is what makes the REPLACE bite.

**Sources:** v1 DESIGN §6; DR-10; `notes/research-20261129T222041Z-chunking-parameters.md` §BLUF;
BRIEF §6 L1, §6 L17.

### 2.5 The pipeline — fetch → chunk → embed, and its ledger

One table, three kinds, and one law per column family. `embed_jobs` is the ledger: `kind` ∈ {`fetch`,
`chunk`, `embed`}; `state` ∈ {`pending`, `running`, `complete`, `failed`}; `total_items`/`done_items`
with `ck_embed_jobs_progress` (`done_items ≤ total_items`); `started_at`/`ended_at` with
`ck_embed_jobs_run_pair`, `ck_embed_jobs_end_pair` and `ck_embed_jobs_times`; `error_note` with
`ck_embed_jobs_error_pair` (failed ⇔ explained); completion terminal **and total**
(`ck_embed_jobs_complete_terminal`: a `complete` row whose cursor never arrived is a lie the schema
refuses); the model/target pairing (`ck_embed_jobs_model_pair`, `ck_embed_jobs_target_pair`); chunk
strategy presence and scope (`ck_embed_jobs_strategy_required`, `ck_embed_jobs_strategy_scope`); the
consumption link (`ck_embed_jobs_usage_kind`) and **both directions of the spend law**
(`ck_embed_jobs_complete_spend`: a completed embed job must carry a usage row); and per-quest
attribution (`ck_embed_jobs_scope`: every `embed` job names a quest).

**Idempotency is a key, and a failed attempt never pins.** `uq_embed_jobs_idem_active` is a partial
unique index on `idem_key` (`WHERE state <> 'failed'`): exactly one non-failed row per key ever, and a
failed row leaves the retry legal — the retry is a NEW job row sharing the key. The keys are
caller-minted and deterministic; `Enqueue` derives six of them —
`embed:<model>:claim:quest:<qid>`, `embed:<model>:need:quest:<qid>`,
`embed:<model>:chunk:<strategy>`, `embed:<model>:chunk:<strategy>:src:<sid>`,
`chunk:<strategy>:quest:<qid>` and `chunk:<strategy>:src:<sid>` — the fetch row's key is minted by the
web-ops seam (`fetch:<user_id>:<urn>`), and the skeleton script mints its own
(`embed:<model>:<kind>:skeleton:quest:<qid>`, one ledger row per kind). The find-or-create is
conflict-tolerant: two concurrent mints of one key race the check-then-insert window, and the loser
adopts the winner's row instead of raising into a healthy chunk job.

**Three kinds, three duties.** A *fetch* row is minted `complete` by the fetch body itself — it never
rides the queue, and it records a web call, not tokens, so it carries no usage row. A *chunk* job is
local computation: it writes chunks and completes with no usage row. An *embed* job names `model_id`
and `target_kind`, and it is the only kind that spends.

**The embed body**, in order. It resolves the registry row and refuses a non-`active` one (J-RET:
history survives a retire, new work does not). It enumerates the target set deterministically
(chunks by `(source_id, ordinal)`, quest- and strategy- and source-narrowed; claims by `quest_seq`;
needs by `(opened_at, id)`), and refuses to write when the durable cursor sits past a target set that
SHRANK. Then **admission control**: any pending target whose text exceeds the model's
`input_max_chars` is **skipped** — loudly, one log line per target, the cursor advanced, no vector row
and no truncation — because one bad chunk must never doom a source's dense leg. The chunker's cap is
the primary defense; this is the independent backstop that makes the class survivable. The wire reply
is then zipped **by index** with a refusal on an out-of-range, duplicated or missing index (the wire
order is never re-sorted), each batch's vector rows and the cursor advance commit in **one
transaction**, and completion writes the terminal state and the `usage_events` row in **one
transaction** (`State.mark_complete_with_spend!`) — or fails loudly when the user→quest→phase→session
chain has no session to hang the spend on.

**What the pipeline does not do.** It never re-chunks in place and never rewrites chunk text or
offsets: embedding is read-only over `chunks.text`, so the L1 verbatim law survives end to end. It
carries no retry machinery: one pass per job, the caller's retry is a new row, and the retry classes
themselves belong to the loop
([I04 §2.6](../I04-agent-loop/DESIGN.md#26-retry-classes-layers-and-deadlines)). Single-flight
lives one layer up (the job delegate serializes queue-body execution), and an advisory-lock scheme was
tried and rejected — the gateway's Sequel connection is pooled, so lock and unlock land on different
physical connections.

**Two sweeps and one re-push.** The backfill pass (worker boot and every 60 s) does three additive
things: mint a chunk job for every source that has a quest membership and zero chunk rows under the
default strategy; heal a source that has chunks but no pending/running/complete embed row for
(model, strategy, source); and re-push `pending` embed rows older than 120 s whose enqueue was lost
(`STALE_PENDING_S`). It never mutates an existing row, never writes chunks, and never touches
sources or quests.

**Cost, in one place.** Every completed embed job links one `usage_events` row of kind `embedding`
(tenancy-pinned through `uq_usage_events_id_user`) with `input_tokens` = the run's batch total and
`cost_usd` from the provider (NULL for a local model). The quest's **token** and **spend** lines read
every usage row of the quest — `usage_events` summed with no kind filter, so embedding rows count —
and the three `quest.*` budget lines (`quest.web_call_budget`, `quest.token_budget`,
`quest.spend_budget_usd`) are **hard by default, for every quest and every mode** (BRIEF §6 L14 as
amended 2026-12-06, R-13; landed by ENTRY 4b `budget-enforcement`): `PhaseRunner#rule_mode` keys the
default on the three quest-budget columns, and a quest's own `process_config["modes"]` entry is the
only path back to `advisory`. An embedding row is therefore spend the boundary enforces, not merely
spend it reports.

**The wire contract.** `Pipeline::Wire` speaks the pure OpenAI embeddings shape: the registry's
`endpoint` is the full wire endpoint and the client POSTs `{base}/embeddings` itself, so `base_url_for`
deletes the `/embeddings` suffix and **raises** when the endpoint does not end in it (a wrong seam
404s). No streaming, no dialects, no extensions ever; sparse and multi-vector are provider-adapter
concerns, not wire extensions. The request `model` is the row's `wire_name`, the base is the row's
`endpoint`, and the key is resolved from `api_key_ref` — no kquest concept crosses the seam and no
model string lives in code.

**Sources:** v1 DESIGN §3.2, §6, §8; DR-06, DR-07, DR-12; BRIEF §6 L9, §6 L13, §6 L17, §8 D4, §8
D10; BRIEF §6 L14 (R-13).

### 2.6 Hybrid retrieval — two legs, rank fusion, one scope law

`Kquest::Queries::RetrieveHybrid` is the component's query family (a)/(b)/(c) as one object. It takes
no model parameter: the model is registry config resolved through the `EmbedBridge`, and the tool that
calls it refuses a `model` field outright (§2.8).

- **The dense leg.** Cosine (`<=>`) over the configured model's generated table, one arm per kind,
  unioned into **one rank space**: `row_number() OVER (ORDER BY cos_dist, id)` — 1-based, with the id
  tiebreak, so the ranking is deterministic. Three arms: chunks (joined to `chunks`, quest-scoped
  through `quest_sources`), claims (quest-scoped on the claim's own `quest_id`) and needs (quest-scoped
  on the need's own `quest_id`).
- **The FTS leg.** `chunks.search_tsv @@ plainto_tsquery('english', :query)` ordered by `ts_rank`,
  ranked the same way with the id tiebreak. Chunks **only**: the GENERATED tsvector exists on
  `chunks` and nowhere else, so claims and needs ride the dense leg alone. English is the day-one
  config; the multilingual question is a config item, not a schema one.
- **The fusion.** `rrf(d) = w_dense · 1/(K + rank_dense(d)) + w_fts · 1/(K + rank_fts(d))` with
  `K = 60` and both weights `1.0`; a document absent from a leg contributes **0** from that leg; the
  order is frozen as `(rrf desc, rank-sum asc, id asc)` and the caller caps the list. Fusion consumes
  **ranks only**, which is the whole point: cosine distance, `ts_rank` and any future BM25 score live
  on incomparable scales, and ranks make the fusion arithmetic independent of all of them.

**One scope law, per leg.** `user_id` is on every arm and the FTS leg's `WHERE`: tenancy is a property
of the query object, not a filter a caller remembers. The **quest** is a parameter of every leg —
the dense chunk arm exist-scopes to the session quest's staging through `quest_sources`, and the claim
and need arms filter their own `quest_id`. `cross_quest: true` is the explicit opt-in: it lifts the
quest scope, and on that path (and only that path) the object resolves each hit's provenance and the
render names a foreign hit's quest of origin. The uuid-shaped `quest` parameter is retired: it scoped
the search while the receipts stayed session-quest-local, which is a silent wrong-scope.

**The query text is embedded once.** One `EmbedBridge#vector_for(query)` per search, and the vector
rides into SQL as a parameterized literal — never interpolated from user input.

**The BM25 slot.** The lexical leg **emits `(doc_id, rank)`** and BM25 would change only how the rank
is computed *inside* the leg; the fusion would not change. The slot stands unfilled, with its two named
occupants: ParadeDB `pg_search` (real BM25 plus hybrid in one index, AGPL-3.0, at the cost of
`shared_preload_libraries`, a background worker and one index per table) and hand-rolled SQL BM25 (GIN
recall, then a BM25 rerank off a `ts_stat`-derived term-stats table that we maintain). The adoption
trigger is measured, not imagined: lexical-leg misses on identifier-style queries showing up in the
relevance metrics. The reason the slot matters at all is in the research note — on bge-m3's own MLDR
numbers the sparse leg beats dense (62.2 vs 52.5 nDCG@10, fused 64.8) and BAAI weights sparse 4:1 on
long documents, so the lexical half is the strong half for long scholarly text. Nothing in the tree
ranks by BM25 today, and the sparse/multi-vector door is a provider-adapter shape that would enter the
same fusion as one more leg — dark until a retrieval-quality case demands it.

**Sources:** v1 DESIGN §7, §7.1, §7.2; DR-08, DR-09; BRIEF §6 L17, §8 D4;
`notes/research-20261129T222041Z-chunking-parameters.md` §BLUF 3.

### 2.7 Dedup by construction — the check the model cannot skip

Claim creation runs a candidate check **before** the write, inside the tool
(`Kquest::Queries::DedupCandidates`, `CreationCommon#check_dedup`). The law it answers is BRIEF §6
L9's third clause: the first edition's *search-cap* was a skill law that synthesis phases blew through
roughly eight times — a phase-21 storm of 78 single-word searches with the cap in context and never
re-read — and when a law cannot serve the goal, models self-rescue by switching source. The structural
fix is a check the tool runs.

**Two legs, one result set.**

- **exact** — `canonical_text` byte-equality against the user's claims (the I01 generated normalizer,
  under `uq_claims_quest_canonical`), ordered `(quest_id, id)`;
- **near** — cosine neighbours in the configured model's **claim** vectors, user-scoped, ordered by
  `(distance, claim id)`, `LIMIT k`, then the floor cut: keep rows with `cosine ≥ floor` **and**
  `cos_dist < 1.0`, so an exact twin never re-surfaces as a near duplicate, and the exact leg's hits
  are excluded from the near leg's list.

**The thresholds are config data, bounded in code.** `tools.dedup_near_top_k` and
`tools.dedup_near_floor` are read per check through `Queries.config_value`, and the code refuses an
out-of-range value loudly: the floor must lie within `[0.30, 0.95]` and k must be an integer within
`[1, 50]`. The shipped values are the **calibrated** ones — **k = 2**, **floor = 0.8387** — chosen by
the 2026-11-24 recalibration: 42 pairs, 0 misclassifications, the families non-overlapping
(paraphrase 0.8387–0.9737, same-topic-distinct 0.5205–0.7995, cross-topic 0.2834–0.6071), the run
record committed at `script/dedup_calibration/record.md` and cited by the seed rows' provenance. The
published constants are data; the law is that they are read, bounded and cited.

**The outcome is asymmetric, and that is the design.** An **exact** match refuses — but only **in this
quest**: `claim_add` refuses with the frozen `duplicate-label` naming the existing `K<n>` when an exact
twin lives in the session's quest, because cross-quest exact coexistence is the hub's own law (I02
DR-16). A cross-quest twin is legal and surfaces as a candidate. A **near** match **never refuses**: it
surfaces with the frozen dedup-candidates note and the cosine, and the claim is written.

**The order of operations** is the tool's: (1) the claim text byte cap — `CLAIM_TEXT_BYTE_CAP = 2048`
bytes, checked before anything else, because a pasted passage blows the canonical btree index at the
insert; (2) the chapter resolve when `chapter_position` is given (unknown-chapter, then
chapter-retired); (3) the near-leg **probe** (one `EmbedBridge#vector_for` wire call) **outside** the
quest allocation lock, so a slow call never holds it; (4) the **exact** leg re-read **inside** the
lock, so a sibling that inserted the same canonical mid-flight refuses teachably instead of blowing the
unique constraint raw; (5) the insert, conflict-idempotent on the **named arbiter**
`uq_claims_quest_canonical` with `ON CONFLICT … DO NOTHING` and a re-read of the survivor (bare
`DO NOTHING` would swallow `quest_seq` allocation conflicts and silently drop a claim the model then
cites); (6) the claim-embed mint.

**Degradation, and the fused paths.** When no registry path is reachable the probe rescue returns
`nil` and the check runs **exact-only** — the near leg is skipped, the law still bites. The fused
creation paths run the same check for each text and carry **no** probe: they compare the texts they are
about to write and let the exact leg refuse, which is the honest shape for a batch that must be atomic.

**The candidates map onto the hub.** Each result carries `(user_id, canonical_text, terminal_type)`,
`match_kind ∈ {exact, near_dup}` and the cosine, and is looked up in `v_canonical_claims`
([I02 §2.1](../I02-cross-quest/DESIGN.md#21-the-hub--canonical-claims-as-a-derived-view)) — the same
view the exact leg reads. That mapping is the seam to I02's growth slot: near-duplicate rows are
surfaced to the tool and adjudicated in quests, and **nothing is auto-merged**. The hub is derived.

**Sources:** v1 DESIGN §9; DR-13; BRIEF §6 L9; I02 DR-16; `script/dedup_calibration/record.md`.

### 2.8 The reading tools and the serve receipts

Four tool-side surfaces belong to this component's substrate, and one thing that looks like it does
not.

**`retrieve`** takes `query`, optional `kinds` (⊆ {`chunk`, `claim`, `frontier_need`}), `limit`
(default 10) and `cross_quest`, and refuses two fields outright: a `model` field
(`model-name-refused` — retrieval takes no model, and the field is not advertised because advertising
it invited a live agent to pass it) and the retired uuid-shaped `quest` parameter
(`quest-param-refused`, which also fires for a non-boolean `cross_quest`). Its zero-hit answer is
frozen: `Texts.answer("retrieve", "no-matches", kinds: …)`, never the silent empty string —
two fresh quests' sessions were shown `""` for `kinds: ["frontier_need"]`, which reads as a broken tool
rather than as the truth that needs were never embedded. Each hit renders
`[<kind>] <id>` then, in order, ` [<urn>]` when the hit has one, ` quest=<ids>` on the cross-quest path
for a hit the session quest does not own, ` bytes <s>–<e>` for a chunk (the range below), then
` rrf=<value> — <preview>`. The chunk hit's byte coordinates are the **preview's** absolute snapshot
range (`byte_start … byte_start + preview.bytesize`), the range the model may legally copy for a
citation, while the chunk id stays the visible fetch handle. Each chunk hit writes **one serve receipt
covering the preview's range only** — citing deeper requires a read.

**`source_read`** opens a window of `limit` consecutive chunks (`DEFAULT_LIMIT = 5`) from an optional
chunk id, ordered `(byte_start, byte_end, id)` regardless of strategy, silently truncating at the
source's last chunk. Every parcel header carries the chunk's absolute byte coordinates and the chunk id.
A chunk id that belongs to another source is refused as `mismatched-chunk-owner` with the **true-owner
locate** composed from data — the real source urn plus the re-address recipe when the source is staged
here, the "staged in another quest, uncitable here" truth when it is not, and the no-chunk-row truth
for a non-id, stale or example value (the uuid shape check runs before any cast). The rendered slice
is capped at `engine.read_slice_cap_chars` (**8000**, seeded **hard**): in hard mode a longer read is
the frozen `non-sliced-read` refusal, which re-teaches the chunk-window law; an operator flip to
advisory truncates and appends the cap-continuation note with the resume point, never silently.

**`source_grep`** takes `src`, `pattern`, `ignore_case` and `context` (a **chunk** count, default 0)
and returns the chunk windows containing the matches, merged where adjacent. The pattern is a **real
Ruby `Regexp`** — not an escaped literal: the 2026-11-29 shakedown proved that a tool named grep with a
pattern parameter will receive regular expressions, and an escaped one silently returned nothing. A
per-regex `Regexp.timeout` of `REGEX_TIMEOUT = 0.25` bounds catastrophic backtracking, and a
`RegexpError`/`TimeoutError` is the `pattern-invalid` teaching refusal. Zero matches answer
`zero-matches` explicitly — a success that serves no bytes and writes **no** receipt.

**The serve door** is one construction attempt, for both read tools. `ServeDoor.ensure_chunks!` takes
the source's chunk rows on the lock-free fast path; on empty it re-queries under the per-source build
lock, and only then makes **one** inline construction attempt (`ChunkBody.construct_source!` with the
sole-row default strategy and the caller's quest/phase), logging one loud line if the attempt yields
nothing and re-querying to adopt whatever a competing writer committed. A still-empty source gets the
frozen `unchunked-source` refusal. Bound by construction: a single attempt, no loops, no timers; the
embed stage stays async (the door's mint is `push: false`, and the backfill sweep is the sanctioned
heal).

**`ServeReceipts` is the one writer** of `serve_receipts`, and the rows are `[byte_start, byte_end)`
ranges of the **snapshot** — never chunk ids, because chunk regeneration must not invalidate coverage —
quest-scoped to the session's quest and session-stamped by the caller's tenancy, never by a tool
argument. The write rides the **caller's** connection, which inside the harness is the tool's
savepoint: a refused or failed call writes no receipt, so "a refusal creates nothing" comes free. It is
bookkeeping, not a mutation — no serving tool declares `mutates?`, and the write-guard must never gate
a read. The table's two offset CHECKs (`ck_serve_receipts_start` `byte_start ≥ 0`,
`ck_serve_receipts_offsets` `byte_end > byte_start`) keep a receipt a forward range.

**`ServedRanges`** is the containment law that reads those rows: a citation is legal iff its byte range
lies inside the **union** of the ranges actually served to this quest for that source. Two reads may
jointly cover one citation (merged-interval containment), the merge includes touching intervals
(`[0,10) + [10,20)` is contiguous coverage), **any** session's receipts count (a quest's knowledge is a
quest's, not a session's), and another quest's receipts never do. `nearest_served` is the refusal's
teaching: the merged interval with the greatest overlap, else the closest by byte distance, ties to the
earliest start, and `nil` when nothing was served yet.

**And the negative fact:** `search` is **I05's** tool, not this component's. I03 supplies the query
objects and the receipts; the canonical calls, the caps and the frozen refusal dialect are the tool
surface's law ([I05 §2.2](../I05-tool-surface/DESIGN.md#22-the-reading-tools--corpus-reads-retrieval-and-the-web-tools)).

**Sources:** v1 DESIGN §7, §13; I05 §2.2, §3.3; BRIEF §6 L1, §6 L9, §6 L17, §8 D2.

## 3. Laws and invariants

The component's share of the BRIEF's laws (§3.1), the constraint inventory the schema actually carries
(§3.2), the laws no schema can see (§3.3), and the refusal classes the machine raises (§3.4). A refusal
creates nothing, and every one of them names its fix.

**Sources:** v1 DESIGN §11; BRIEF §6 L1, §6 L7, §6 L9, §6 L17.

### 3.1 The component's share of the nineteen laws

- **L1 (both clauses).** Evidence quotes byte-exact snapshot text and spans anchor against the
  snapshot, never a chunk ([I01 §2.3](../I01-core-model/DESIGN.md#23-evidence-and-edges--the-return-address));
  and **every staged source of a quest is citable** — a source's role is provenance, never a citation
  permission. This component's share is the "never a chunk" half: chunks
  are addressable byte ranges (`byte_start`, `byte_end`, `snapshot_byte_count`) and the serve receipts
  record snapshot ranges, so a chunk generation cannot move a citation. What the v2 retires in §5 is
  the first edition's contrary reading of the second clause.
- **L7 — repetition is not corroboration.** A cosine is a ranking, never a line count. The dedup check
  surfaces candidates with a cosine and never merges; the chapter linker treats the top-3 as a hint
  and records `set_by = 'model'` when a model judges; the map's currency is computed, never
  self-assigned.
- **L9 — refusals that teach, fused atomic writes, dedup by construction.** The tool-time refusals are
  frozen texts and each one writes nothing; a mutation's row, audit row and receipt ride one
  transaction; and the dedup guard is a check the tool runs, not a discipline the model is asked to
  keep (§2.7).
- **L17 — derived-ness, no blind spots.** Every vector is rebuildable from (target text, model) and a
  re-embed generation byte-compares `embedded_text` to make staleness visible; every listing surface
  here has an ordering and a cap; and "what the agent never saw" is measurable because the receipts are
  ranges, not promises.
- On the foundational side this component executes **D4** (embeddings from day one, modular; hybrid
  dense + FTS by reciprocal rank fusion), **D10** (the spend ledger, with embedding spend as real
  spend) and **D2** (the hybrid queries are named query objects behind the storage seam).

**Sources:** v1 DESIGN §11; BRIEF §6 L1, §6 L7, §6 L9, §6 L17, §8 D2, §8 D4, §8 D10.

### 3.2 The schema law — every constraint named

Every law this component states is either a named constraint in `config/db/structure.sql` (probed by
`check-constraints.sh`) or a named point in §3.3 because no schema can see it. The inventory:

| table | constraints |
|---|---|
| `embedding_models` | `ck_embedding_models_slug`, `_wire_name`, `_provider`, `_endpoint`, `_dims`, `_metric`, `_batch`, `_input_chars`, `_status`, `_retire_pair`, `_table_name`, `_slug_table`; unique `uq_embedding_models_slug`, `uq_embedding_models_table_name`, `uq_embedding_models_provider_wire`, `uq_embedding_models_id_status` |
| `embed_jobs` | `ck_embed_jobs_kind`, `_state`, `_model_pair`, `_target_pair`, `_target_kind`, `_strategy_required`, `_strategy_scope`, `_scope`, `_progress`, `_total`, `_done`, `_complete_terminal`, `_run_pair`, `_end_pair`, `_times`, `_error_pair`, `_error_note`, `_usage_kind`, `_complete_spend`, `_idem_key`; unique `uq_embed_jobs_idem_active` (partial), `uq_embed_jobs_id_user`, `uq_embed_jobs_id_quest`; FKs `fk_embed_jobs_model`, `_user`, `_quest`, `_phase`, `_source`, `_strategy`, `_usage` |
| `emb_bge_m3_1024`, `emb_minilm_ab_384` | per table: `ck_emb_<slug>_model`, `_status`, `_kind`, `_target_exactly_one`, `_target_matches_kind`, `_text_nonempty`; unique `uq_emb_<slug>_target` (NULLS NOT DISTINCT), `uq_emb_<slug>_id_user`; FKs `fk_emb_<slug>_model` (composite on `(id, status)`), `_chunk`, `_claim`, `_need`, `_job` (tenancy-pinned), plus `fk_emb_bge_m3_1024_chapter` |
| `serve_receipts` | `ck_serve_receipts_start` (`byte_start ≥ 0`), `ck_serve_receipts_offsets` (`byte_end > byte_start`); unique `uq_serve_receipts_id_quest`, `uq_serve_receipts_id_user` |
| the additive I01 keys | `uq_chunks_id_user`, `uq_claims_id_user`, `uq_frontier_id_user`, `uq_usage_events_id_user`; `chunks.search_tsv` GENERATED + GIN |

**Sources:** v1 DESIGN §3, §11; DR-03, DR-11; `artifacts/schema-i03.sql`; `config/db/structure.sql`.

### 3.3 The tool-time and query laws

The laws no schema can see, each with one named enforcement point:

- **G-REG — the registry is the only model path.** Enforced by `fk_embed_jobs_model` and
  `ck_embed_jobs_model_pair` for jobs, by `EmbedBridge`'s registry lookup and `TABLE_PATTERN` for
  queries (`retrieve` additionally refuses a `model` field), and mechanically by `check-coverage.sh`,
  which greps the seed's model strings out of `queries-i03.sql`. The generated table name is the one
  sanctioned string, and it is registry-derived and re-validated before it reaches SQL. The two readers
  outside the path are the chapter linker's `:emb_bge_m3_1024` default and the chapter seed's direct
  query of that table (§2.1); both serve the chapter target, which is 1024-dimension only (§2.3).
- **J-RET — new work is admitted against active rows only; ledger rows survive a retire.** Enforced by
  `EmbedBody#registry_model`; deliberately **not** a status pin on `embed_jobs`, which would make a
  retire require deleting audit history.
- **J-IDEM — one non-failed job per key, ever.** `uq_embed_jobs_idem_active`, with the key derivation
  owned by `Enqueue` and the conflict-tolerant read racing beside it.
- **J-SPEND — embedding spend is real spend, both directions.** `ck_embed_jobs_usage_kind`,
  `ck_embed_jobs_complete_spend` and `fk_embed_jobs_usage`, written by
  `State.mark_complete_with_spend!` in the terminal transaction.
- **H-RRF — fusion by rank with K = 60 and weights 1.0, deterministic leg ranks.** Asserted by
  `queries-i03.sql` family (c) and re-derived by `test/queries/retrieve_hybrid_test.rb`; the object is a
  named query family behind the storage seam.
- **V-KIND / V-TEN / V-ONE — the target set, the tenancy, one vector per target.** `ck_emb_<slug>_kind`,
  the three composite target FKs over `(id, user_id)`, and `uq_emb_<slug>_target`.
- **V-TEXT — the witness text.** `embedded_text` byte-matches the target's text at write time; a
  re-embed generation byte-compares it to detect drift; the fixture's seed self-verifies both
  directions.
- **D-DUP — the dedup check before the write, thresholds as bounded config.** `DedupCandidates` +
  `CreationCommon#check_dedup`, the `[1, 50]` / `[0.30, 0.95]` bounds, the calibrated seed rows.
- **The two reading laws no constraint can carry.** *Read-only over chunks*: embedding consumes
  `chunks.text` exactly as stored and no path in this component rewrites chunk text or offsets. And
  *replace, never duplicate*: every vector write is a delete-by-target then insert, so a re-embed is a
  replacement and a killed run leaves each row complete or absent — which is exactly what makes the
  cursor mean "targets embedded".
- **M-REL — mechanical relevance is computed, never self-assigned.** The carrier lands; the currency
  does not (§6).

**Sources:** v1 DESIGN §11; DR-16; BRIEF §6 L7, §6 L9, §6 L17.

### 3.4 The refused-when list

Every class the machine raises, in the order a cold reader would meet it. A refusal **creates
nothing** — no row, no receipt, no chunk, no vector — and names the fix.

| surface | class | when |
|---|---|---|
| `retrieve` | `model-name-refused` | the call carries a `model` field at all |
| `retrieve` | `quest-param-refused` | the retired uuid-shaped `quest` is supplied, or `cross_quest` is not a boolean |
| `retrieve` | `no-matches` (answer, not a refusal) | the fused list is empty — the frozen teaching answer, with the call's kinds located |
| `source_read` | `unknown-source` | the `src` token resolves to no source of this quest |
| `source_read` | `mismatched-chunk-owner` | the `chunk` id belongs to another source — with the true-owner locate |
| `source_read` | `non-sliced-read` | the rendered slice exceeds `engine.read_slice_cap_chars` in hard mode |
| `source_read` / `source_grep` | `unchunked-source` | the door's single construction attempt yielded nothing |
| `source_grep` | `pattern-required` | the pattern is empty |
| `source_grep` | `pattern-invalid` | the regex does not compile, or matching exceeds the 0.25 s bound |
| `source_grep` | `zero-matches` (answer, not a refusal) | no chunk matches — serves no bytes, writes no receipt |
| `claim_add` | `text-too-long`, `terminal-shape`, `unknown-chapter`, `chapter-retired`, `duplicate-label` | the 2048-byte cap; a malformed terminal; an unresolvable or retired chapter; an exact twin **in this quest**, named `K<n>` |
| the pipeline | `Kquest::Pipeline::Error` | a missing registry row; a non-`active` registry row; an unknown `target_kind`; a strategy row that does not exist; zero-or-many strategy rows at default resolution; a durable cursor past a **shrinking** target set; a wire reply whose indexes are out of range, duplicated or short; no session to hang spend on; a chunk job with no quest; an endpoint that does not end in `/embeddings`; `target_bytes ≤ 0` or `overlap` ≥ the cap |
| the pipeline | the **skip** (not a refusal) | a target over `input_max_chars` — logged loudly, the cursor advanced, no vector row, the job still completes |

**Sources:** v1 DESIGN §11; I05 §3.3; `lib/kquest/tools/{retrieve,source_read,source_grep,claim_add}.rb`;
`lib/kquest/pipeline/*.rb`.

## 4. Artifacts and checkers

What is machine-checked and how to run it (§4.1), the residue the design DDL does not carry (§4.2), the
traceability table (§4.3) and the entity-relationship diagram (§4.4). The `artifacts/` stay live under
this directory and are byte-identical to the base's: the checkers, the fidelity harness, CI and the
application-architecture consumption map all resolve them here, and this edition amends none of them.

**Sources:** v1 DESIGN §12; BRIEF §10; `artifacts/` (read-only this edition).

### 4.1 What is machine-checked here, and how to run it

Three checkers, all executable from a clean checkout, none of them amended by this edition:

- **`artifacts/check-coverage.sh`** proves the prose: ten traceability rows (R-028 … R-037, exactly one
  each, status `DESIGNED`), `DECISIONS.md` parsing as sequential records with non-empty
  Decision / Rationale / Alternatives, ERD↔DDL parity (the diagram's entity blocks are exactly
  `schema-i03.sql`'s four `CREATE TABLE`s and every relationship names an I01/I02/I03 table), the
  registry-only law (no seed model string in `queries-i03.sql`), and I01/I02 byte-identical to `HEAD`.
- **`artifacts/check-ddl.sh`** proves the DDL loads and records the installed pgvector version: 30
  seed-contract assertions over the fixture seeds, the typed dimensions (`format_type`) and the hnsw
  indexes with `vector_cosine_ops`.
- **`artifacts/check-constraints.sh`** proves the constraints bite: 22 negative probes plus one
  positive control, each probe a write the schema must refuse.

Beyond them: the **fidelity harness** (`script/design_fidelity_check.sh`) diffs the design DDL against
the migrations and is read by its **delta**, never its exit code (§4.2); and the **design census**
(`TEST='test/design/*_test.rb' bundle exec rake test:serial`, 35 cases) reads this corpus as ordinary
Minitest — the same coverage/DDL/constraint laws, the failure-modes evidence anchors, the fixtures'
census and the consumption map.

**What the fixture methodology proves, and what it does not.** Every vector in `seed-i03.sql` and every
query vector in `queries-i03.sql` is **synthetic and deterministic**: a sha256 hashing-trick encoder
over ≥3-character tokens that gives similar texts nearby vectors and identical texts byte-identical
ones. It proves the *machinery* — the pgvector operators, the FTS leg, the RRF arithmetic, per-user
scoping, dedup candidate generation and ordering, the relevance alignment, and every constraint above.
It proves nothing about a real model's quality: there is no semantic component, magnitudes are not
calibrated to bge-m3, and the fixture thresholds were placeholders until the 2026-11-24 recalibration
replaced them (§2.7). The seed self-verifies the determinism claim in both directions.

**Sources:** v1 DESIGN §12, §14; DR-15; `artifacts/check-{coverage,ddl,constraints}.sh`;
`script/design_fidelity_check.sh`; `test/design/*_test.rb`.

### 4.2 What the design DDL does not carry — the fidelity residue

The design DDL (`artifacts/schema-i03.sql`) still instantiates the **three-kind** shape: three target
columns, a three-value kind CHECK, a four-column target key, and no `chapter` at all. The **machine**
carries the fourth kind on the 1024-dimension table (§2.3). That gap is this component's share of
BRIEF §10's design↔migration residue: measured, the harness's mismatch set is **130 lines**, of which
**13** name this component's tables or the `chapter` kind (`BACKLOG D28 (1)`).

It is **recorded, never reconciled**. No DDL moves in this arc — no artifact is edited, no migration is
written, and the fidelity set must stay at 130 lines with a sorted-set sha256 of
`fab0b82b3d09befb4e7ee8efba92d2094e2ae0ceb946e07d133845f19708c4f1`. The known drift is the known
drift; a prose lane that "fixed" it would be a DDL change wearing a document's clothes, and the
reconciliation is the named post-arc item.

**Sources:** BRIEF §10; BACKLOG D28 (1); v1 DESIGN §11; `script/design_fidelity_check.sh`.

### 4.3 The traceability table — R-028 to R-037

| R-item | Status | Carried by | Destination |
|---|---|---|---|
| R-028 | DESIGNED | §2.1 `embedding_models` — registry rows, pinned dims/metric/endpoint/batch policy, lifecycle, register/retire/A-B as data; DR-01, DR-04 | credential resolution stays app-side (`api_key_ref` is a reference) |
| R-029 | DESIGNED | §2.2/§2.3 one table per model — the template is the generator's contract, typed dims + hnsw asserted by `check-ddl.sh`, the fourth target on the 1024-dimension table; DR-02, DR-03, DR-16 | the registrar/generator as application code |
| R-030 | DESIGNED | §2.3 the target set — chunk, claim canonical text, frontier need, chapter; evidence readings structurally excluded; DR-05 | — |
| R-031 | DESIGNED | §2.5 the ledger — three kinds, idempotent keys, durable cursor, skip-not-fail admission, spend in the terminal transaction; DR-06, DR-07, DR-12 | the job runner's topology; the retry classes are the loop's |
| R-032 | DESIGNED | §2.6 hybrid — the dense leg's one rank space, the FTS leg over `search_tsv`, `K = 60`, the frozen order, one scope law per leg; the BM25 slot named and unfilled; DR-08, DR-09 | BM25 engine choice at adoption, on data |
| R-033 | DESIGNED | §2.6 the sparse door — a provider-adapter shape entering the same fusion as one more leg; not a wire extension | dark until a retrieval-quality case demands it |
| R-034 | DESIGNED | §2.5 the wire contract — the pure embeddings shape, the `/embeddings` suffix law, index alignment, batch discipline from the registry row, no model name in code; DR-07 | the transport gem |
| R-035 | DESIGNED | §4.1 DISCHARGED LIVE — `check-ddl.sh` proves `CREATE EXTENSION vector` and records the installed version | — |
| R-036 | DESIGNED | §2.7 dedup by construction — the tool-side exact + near check before the write, hub-mapped candidates, the calibrated bounded thresholds, the asymmetric outcome; DR-13 | threshold re-calibration is the operator's, on data |
| R-037 | DESIGNED | §2.3/§6 mechanical relevance — need text against the quest's topic questions, best-question alignment, no self-assignment; DR-14 | the question carrier is the process component's; the currency swap is config |

**Sources:** v1 DESIGN §12; the requirements catalog R-028–R-037 (archived with v1).

### 4.4 The entity-relationship diagram

The diagram is the **design DDL's** shape: the four new tables and their keys, with the I01/I02 tables
they reference named as relationships. The machine's fourth target does not appear in it — that is
§4.2's residue, and an ERD that drew it would be documenting DDL nobody wrote.

```mermaid
erDiagram
  embedding_models {
    uuid id PK
    text slug UK
    text wire_name "what the provider expects"
    text provider
    text endpoint "the FULL wire endpoint"
    text api_key_ref "credential REFERENCE, never a secret"
    integer dimensions "1..2000 (the pgvector ANN cap)"
    text metric "cosine | ip | l2"
    integer batch_max_texts
    integer input_max_chars
    text status "active | retired"
    timestamptz retired_at
    text table_name UK "emb_<slug> (the generated table)"
  }
  embed_jobs {
    uuid id PK
    uuid user_id FK
    uuid quest_id FK "triggering quest (NOT NULL on embed jobs)"
    uuid phase_id FK
    text kind "fetch | chunk | embed"
    uuid model_id FK "the registry-only path (embed kind)"
    text target_kind "chunk | claim | frontier_need | chapter (embed kind)"
    uuid strategy_id FK "chunk kind; chunk-family embeds"
    uuid source_id FK "scope narrowing"
    text state "pending | running | complete | failed"
    text idem_key UK "one non-failed row per key"
    integer total_items
    integer done_items "the durable resume cursor"
    timestamptz started_at
    timestamptz ended_at
    text error_note
    uuid usage_event_id FK "embedding spend (completed embeds)"
  }
  emb_bge_m3_1024 {
    uuid id PK
    uuid model_id FK "CHECK-pinned to the registry row"
    text model_status "CHECK active (the retire gate)"
    uuid user_id FK
    text target_kind "chunk | claim | frontier_need"
    uuid chunk_id FK "exactly one target"
    uuid claim_id FK
    uuid need_id FK
    vector embedding "vector(1024) + hnsw cosine"
    text embedded_text "the exact wire input"
    uuid job_id FK "cost totality"
  }
  emb_minilm_ab_384 {
    uuid id PK
    uuid model_id FK
    text model_status
    uuid user_id FK
    text target_kind
    uuid chunk_id FK
    uuid claim_id FK
    uuid need_id FK
    vector embedding "vector(384) + hnsw cosine"
    text embedded_text
    uuid job_id FK
  }

  embedding_models ||--o{ embed_jobs : "only model path"
  embedding_models ||--o{ emb_bge_m3_1024 : "generated table pins"
  embedding_models ||--o{ emb_minilm_ab_384 : "generated table pins"
  embed_jobs ||--o{ emb_bge_m3_1024 : "produces (cost total)"
  embed_jobs ||--o{ emb_minilm_ab_384 : "produces (cost total)"
  users ||--o{ embed_jobs : "runs"
  quests |o--o{ embed_jobs : "triggers"
  phases |o--o{ embed_jobs : "hosts"
  sources |o--o{ embed_jobs : "scopes"
  chunk_strategies |o--o{ embed_jobs : "generation"
  usage_events |o--o| embed_jobs : "spend row"
  chunks ||--o{ emb_bge_m3_1024 : "target (tenancy pinned)"
  claims ||--o{ emb_bge_m3_1024 : "target (canonical text)"
  frontier_entries ||--o{ emb_bge_m3_1024 : "target (need text)"
  chunks ||--o{ emb_minilm_ab_384 : "target"
  claims ||--o{ emb_minilm_ab_384 : "target"
  frontier_entries ||--o{ emb_minilm_ab_384 : "target"
```

`emb_minilm_ab_384` is the second instantiation of the same template, repeated so that ERD↔DDL parity
stays machine-checkable. The fourth target's column lives on `emb_bge_m3_1024` in the machine and in
§2.3, not here.

**Sources:** v1 DESIGN §2.1; `artifacts/schema-i03.sql`; `config/db/structure.sql`.

## 5. Retired / superseded

Four readings of the first edition no longer stand. The verdicts are graded, never re-litigated:
DR-01 … DR-16 stand in substance, and the records are in the archive.

| the first edition's clause | verdict | authority |
|---|---|---|
| `only ANCHORING is refused there` (v1 §5:341–342, DR-05:159–160) — the agenda/citable reading; what the plan called "agenda non-citability" **and** "the citable-only predicate in retrieval" are this one clause | **retired** — a source's role is provenance, never a citation permission: every staged source of a quest is citable, and no retrieval leg, dedup leg, receipt or citation path filters by role | BRIEF §6 L1 + §9's kquest-BRIEF §5 row (retired; the R-003 amendment of 2026-11-28, DR-19 / DR-29); and the machine, which filters on `user_id` and quest membership and on nothing else |
| `Embed exactly three text families` (v1 §5, DR-05) | **amended** — the machine admits a fourth kind, `chapter`; evidence readings stay excluded; the design DDL's three-target shape is §4.2's residue | migration `20261202060000`; BACKLOG D28 (1); §2.3 |
| `defer-with-FTS day one` … `Two occupants, chosen when DATA justifies` (v1 §7.1:425–430, DR-09) | **retired as a chronology; the slot stands** — the leg emits `(doc_id, rank)` and the fusion consumes ranks only; nothing ranks by BM25; the ablation of §6 is the measurement that would fill the slot | BRIEF §8 D4; DR-09's occupant pair; §2.6; §6 |
| `fixture-tuned constants` … `explicitly ENTRY 5's job` (v1 §9, §14, DR-15) | **superseded** — the recalibration ran on 2026-11-24 (42 pairs, 0 misclassifications; k = 2, floor = 0.8387) with its record committed; the law is unchanged (thresholds are config, read per check and bounded in code) | `script/dedup_calibration/record.md`; §2.7 |

What survives unchanged and is worth saying out loud, because a cold reader will look for it: the
registry is still the only model path; one table per model is still the shape; retire still means gone;
the fusion is still rank-only with `K = 60`; and dedup is still a check the tool runs.

**Sources:** v1 DESIGN §5, §7.1, §9, §14; BRIEF §6 L1, §9; DR-05, DR-09, DR-15.

## 6. Open

Recorded, never drafted into law. Each item names what the machine has, what is missing, and whose
question it is.

- **The design↔migration fidelity residue (BRIEF §10; BACKLOG D28 (1)).** The design DDL carries three
  kinds; the machine carries four on the 1024-dimension table. This component's share is 13 of the 130
  mismatch lines. Nothing in this edition moves it: the reconciliation is a DDL change with its own
  traps, and the harness is read by its delta. *Owner: the post-arc DDL reconciliation.*
- **The `frontier_need` embedding path (BACKLOG D27 (1)).** `retrieve kinds: ["frontier_need"]` finds
  nothing on a fresh quest: needs ride the dense leg only, and no pipeline path mints a need embed job
  — `frontier_add`/`frontier_file` write the entry and stop. Since the backlog entry was written the
  machine gained `SkeletonEmbedder`, which embeds **open** needs — but only from an operator-run script,
  so the path is unpopulated by construction rather than unreachable. The repair is a pipeline change
  with a spend consequence. *Owner: a pipeline entry.*
- **The chunking ablation (BACKLOG R1).** Operator-paused on 2026-11-29. The seeded `para-800` row is a
  **default**, not a measurement: the research note's sweep is target ∈ {800 B, 1600 B, 3200 B} ×
  overlap ∈ {0, 15 %} × boundary ∈ {line-accumulate, window-slide}, scored per leg and fused on our own
  staged sources with token-level precision/recall/IoU, with the quest's real `retrieve`/`source_grep`
  transcripts as a second query source. Nothing here presumes its outcome. *Owner: the operator.*
- **Mechanical relevance as a currency (R-037 / v1 DR-14).** The question carrier landed —
  `phases.result` holds the decompose output's `topic_questions`, and the skeleton is seeded from the
  same write — but the currency was never wired: the map still spends `uncertainty × relevance` with the
  model's own 1–5 from `frontier_add`. A computed alignment exists for needs; nothing consumes it, and
  together with the need-vector gap above this is one item, not two. *Owner: the process component's
  stop-law config
  ([I06 §2.7](../I06-quest-process/DESIGN.md#27-the-stop-rules--the-catalog-as-it-runs)), once needs
  carry vectors.*
- **v1 DR-06's own revisit clause.** The first edition's record said it in the operator's words —
  *"If we were using this to enforce budgets/quotas, we'd have to revisit the design here"* — because the
  per-quest job attribution exists for reporting. The consequence is now ruled: BRIEF §6 L14 (amended
  2026-12-06, R-13) makes the three `quest.*` lines enforce for every mode, and the per-quest attribution
  question that ruling reopens is the budget entry's to answer.
  The machine now enforces (§2.5): `PhaseRunner#rule_mode` defaults the three quest-budget keys to
  `hard` and the quest's own `modes` entry is the only path back to `advisory` — `budget-enforcement`
  landed that on 2026-12-06, and this document states it.

**Sources:** BRIEF §6 L14, §10; BACKLOG D27 (1), D28 (1), R1; DR-06, DR-14;
`notes/research-20261129T222041Z-chunking-parameters.md`.
