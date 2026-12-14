# I03 — retrieval: DECISIONS (second edition)

Sixteen records were archived on 2026-12-06, byte-identical, at
`design-archive/v1/I03-retrieval/DECISIONS.md`. The numbering continues: each record below is a
two-line stub — the archived header, the v2 section that now states it, one pointer line back to the
archive — and new records append from DR-17 on, in the house form. Every I03 title is one physical
line, so each stub header is the archived header line with the section appended; the full record is
in the archive. The structure is machine-checked by `artifacts/check-coverage.sh`.

## DR-01 — The registry is the only model path; registry rows are global config; usage_events.model is an audit echo → v2 §2.1
**Decision:** stated at v2 §2.1. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-02 — One table per model (registry-generated), not a single wide table → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-03 — The generated-table contract: the template is the law; rows pin model, status, job, tenancy, and exactly one target → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-04 — Retire means gone: drain jobs, drop the table, flip the pair → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-05 — Embedding targets: chunk text, claim canonical_text, frontier need-text; evidence readings EXCLUDED → v2 §2.3
**Decision:** stated at v2 §2.3. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-06 — Embed spend accounting: one usage row per completed embed job; corpus-level backfill attribution → v2 §2.5
**Decision:** stated at v2 §2.5. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-07 — fast-embeddings consumer contract: pure OpenAI embeddings wire, batch discipline from the registry row → v2 §2.5
**Decision:** stated at v2 §2.5. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-08 — Lexical-leg substrate: a GENERATED tsvector column + GIN on chunks → v2 §2.6
**Decision:** stated at v2 §2.6. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-09 — BM25 slot disposition: defer-with-FTS day one; slot designed, engine data-gated → v2 §2.6
**Decision:** stated at v2 §2.6. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-10 — Chunking default and re-chunk generations: para-800 day one; re-chunk = new strategy version; embed jobs carry the strategy for chunk generations → v2 §2.4
**Decision:** stated at v2 §2.4. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-11 — Additive touches on frozen I01 tables: four composite UNIQUE keys + the generated search_tsv column → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-12 — embedded_text: capture the exact wire input; audit + the rebuild-diff duty → v2 §2.5
**Decision:** stated at v2 §2.5. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-13 — Dedup-by-construction: a tool-side check the model cannot skip; candidates mapped onto hub entries → v2 §2.7
**Decision:** stated at v2 §2.7. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-14 — Mechanical relevance: topic questions vs need-text; the question carrier is ENTRY 6's phase contract → v2 §2.3
**Decision:** stated at v2 §2.3. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-15 — Fixture-vector methodology: deterministic sha256 hashing-trick vectors; proves the machinery, NEVER model quality → v2 §4.1
**Decision:** stated at v2 §4.1. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-16 — hnsw index parameters: pgvector build defaults; ef_search is query-seam config → v2 §2.2
**Decision:** stated at v2 §2.2. **Rationale:** archived with the record (design-archive/v1/I03-retrieval/DECISIONS.md). **Alternatives considered:** archived with the record.

## DR-17 — Re-baselined under BRIEF v2: the retrieval component stated as the machine runs it, the enforced-budget landing recorded as ruled and unbuilt

**Status:** DECIDED
**Decision:** I03 retrieval is re-baselined under BRIEF v2 (ratified 2026-12-05). The first edition's
`DESIGN.md` and its sixteen decision records are archived byte-identical at
`design-archive/v1/I03-retrieval/` and are not required reading; each archived record is a two-line
stub above, naming the v2 section that now states it, and decision records append to this file from
DR-17 on. The second edition states the design as the machine runs it, and four statements are the
ones this record exists to pin.
1. **The target set is four kinds in the machine.** Migration `20261202060000` gave
   `emb_bge_m3_1024` a `chapter_id` target with its tenancy FK (v2 §2.3), widened that table's kind
   CHECK, widened its exactly-one-target and kind-matches-target CHECKs, widened
   `uq_emb_bge_m3_1024_target` to the five-column `NULLS NOT DISTINCT` key, and widened
   `embed_jobs.target_kind` — the 1024-dimension table **only**; `emb_minilm_ab_384` still carries
   three kinds and no chapter column (`config/db/structure.sql`). The reader is
   `Kquest::Queries::ChapterClaimLinker#topk` — top-3 chapters by cosine, a hint the model judges on
   (pure cosine put the report's chapter in the top 3 in 63 % of the linked truth quest's claims, so
   a similarity is a candidate and never a verdict). Evidence readings carry no vector in either
   table. The design DDL (`artifacts/schema-i03.sql`) still carries the three-kind shape; that gap is
   the fidelity residue (BACKLOG D28 (1), v2 §4.2), recorded and never reconciled — no artifact is
   touched by this edition.
2. **Chunking's hard cap is target-derived.** A paragraph span longer than
   `CAP_FACTOR = 2 × target_bytes` is window-sliced at UTF-8 character boundaries with
   `step = cap − overlap_bytes` before accumulation, so no chunk exceeds the cap whatever the
   extraction did to the text (`lib/kquest/pipeline/chunker.rb`); the 2026-11-29 incident — a
   10,801-byte unbroken PDF-extracted line standing alone, whose whole embed job failed and left a
   source permanently dense-dead — is the law's origin. The embed body's per-target skip is the
   independent backstop: an over-`input_max_chars` target is skipped loudly, the cursor advances, the
   vector row stays absent, and the job still completes
   (`lib/kquest/pipeline/embed_body.rb`). The model's window and its `input_max_chars` are truncation
   backstops, never a chunking recommendation.
3. **The dedup thresholds are calibrated config data.** `tools.dedup_near_top_k` and
   `tools.dedup_near_floor` are read per check and bounded in code (k an integer within [1, 50],
   floor within [0.30, 0.95]); the shipped values are **k = 2** and **floor = 0.8387** from the
   2026-11-24 recalibration (42 pairs, 0 misclassifications, families non-overlapping), whose run
   record `script/dedup_calibration/record.md` is committed and cited by the seed rows. The law is
   unchanged — a mechanical similarity in data, never a fixture constant — and the first edition's
   placeholders are superseded; the exact match refuses in this quest while a near match never does.
4. **The pipeline's ledger and its spend.** Per-source chunk-embed idem keys, skip-not-fail
   admission, one transaction per batch, and the terminal state committed in the SAME transaction as
   its `usage_events` row; the quest's token and spend lines sum every usage row of the quest,
   embedding rows included (`lib/kquest/queries/status_snapshot.rb`). The three `quest.*` budget
   lines are **advisory by default** today (`lib/kquest/orchestrator/phase_runner.rb#rule_mode`);
   BRIEF §6 L14 (amended 2026-12-06, R-13) rules that they enforce for every mode, and the operator's
   2026-12-06 ruling lands that in the entry after this edition — the v2 states the machine and the
   ruled direction and never asserts enforcement as already running. The pipeline mints chunk and
   claim vectors only, so `retrieve kinds: ["frontier_need"]` answers `no-matches` on a fresh quest
   (v2 §6, BACKLOG D27 (1): recorded, not repaired).
**The agent-loop anchor, carried on purpose (the I32/DR-33 device).** The I04 failure-modes census
requires every evidence cell to resolve, and FM-23's cell cites this file at the section it calls
`the agent loop's retry classes` — a first-edition DR-07 body phrase the stub shape above deletes. So
the phrase is carried here, verbatim, with the machine's own law beside it: the wire call is ONE
attempt per call (`Pipeline::Wire.client_for` carries no retry machinery), the retry belongs to the
loop's shared retry classes (`Kquest::Engine::RetryGovernor`, `site: :embed` reading
`engine.embed_retry_cap`, default 3, jittered exponential backoff), and a failed attempt leaves a legal
retry row because `uq_embed_jobs_idem_active` excludes `state = 'failed'` — the retry is a NEW job row
sharing the idem key (J-IDEM, unchanged).
**Rationale:** the BRIEF is the authority and the machine is the last word where prose and machine
disagree (BRIEF §11). A second edition that kept the first edition's three-kind target set, its
fixture-tuned dedup constants or its "retire means gone with no fourth target" reading would assert
what neither the BRIEF nor the schema says; the fourth target, the calibrated thresholds and the
target-derived chunk cap all landed after the November ratification, each with its own evidence, and
the prose must follow them rather than the reverse. The budget posture is the one place the ruling
has moved ahead of the machine: L14 rules enforcement and no code enforces yet, so the edition names
the direction and leaves the landing to the entry that owns it — a design document that claimed
enforcement would be asserting law that does not run.
**Alternatives considered:** (a) keep the first edition's text and rely on the stubs — REJECTED: the
stubs point at sections, and a section stating a superseded law misleads a cold reader who holds the
BRIEF and this one file; (b) reconcile `artifacts/schema-i03.sql` with the migrated schema while the
file is at hand — REJECTED: a DDL reconciliation is a distinct job with its own traps and is the
named post-arc item (BACKLOG D28, BRIEF §10); this edition touches no artifact and the fidelity set
must stay at its measured count; (c) mint the need embed job from the frontier write path so
`frontier_need` retrieval returns hits — REJECTED: that is a pipeline change with a spend
consequence, it is not a documentation lane's to make, and the machine's shape (the operator script
is the only producer) is what the edition must state; (d) amend `artifacts/check-coverage.sh` to
demand a per-record **Status:** line like I05's — REJECTED: measured unnecessary (this checker never
carried that law), and it would change a checker's law under a documentation lane for no reader's
benefit.
