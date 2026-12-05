# I01 — core-model: DECISIONS

Numbered decision records for the core-model design. Status is DECIDED or
OPERATOR-RULING-NEEDED (options + recommendation attached; the artifact
ships the recommendation as working default until ruled). Every record names
alternatives considered. Structure is machine-checked by
`artifacts/check-coverage.sh`.

Grounds-mandated records: URL canonicalization rules (DR-03), URN scheme
parameters (DR-02, DR-06), canonical_text normalization (DR-05), frontier
mass persistence shape (DR-10), usage-ledger granularity (DR-14) — plus
records discovered mid-design (DR-07, DR-08, DR-12, DR-17, DR-18, DR-20).

---

## DR-01 — Tenancy: explicit user_id on every domain row, coherence by composite FK

**Status:** DECIDED
**Decision:** Every domain table carries `user_id NOT NULL`. Coherence
(the row's user equals its owner's user) is enforced by composite FKs to
`(id, user_id)` unique keys: quest-scoped tables pin `(quest_id, user_id) →
quests(id, user_id)`; evidence additionally pins the source; tool_calls pin
the session; usage_events pin session→phase→quest→user. Config/registry
tables (`chunk_strategies`, later the embedding registry) are global and
carry no user_id — they are code-versioned config, not tenant domain data.
**Rationale:** R-001 phrases tenancy as a LAW on every domain row; making
it a real schema law (not a convention) means cross-tenant wiring is
structurally impossible (probe C14) and the future access/visibility layer
(R-025) has one column to key on everywhere. Composite FKs are the only
pure-schema mechanism.
**Alternatives considered:** (a) derive user via join through quest, no
user_id column — rejected: the law becomes unenforceable at write time and
row-level scoping needs joins everywhere; (b) PostgreSQL RLS policies —
rejected for the core model: policies are runtime configuration, not
portable DDL law, and hide the tenancy from the schema reader; (c)
user_id only on top-level tables with trigger checks — rejected: triggers
are the DR-09-rejected mechanism class.

## DR-02 — Source URN: preimage construction and truncation pinned

**Status:** DECIDED
**Decision:** `kb:src:` + first 10 base58 (Bitcoin alphabet) characters of
`sha256( utf8(canonical_url) || utf8(lowercase-hex(sha256(snapshot_bytes))) )`.
No separator between the parts; the digest suffix is fixed-length (64 hex
chars), so preimage ambiguity would require a canonical_url ending in hex
of matching shape — harmless under SHA-256 (distinct preimages map to
distinct pseudorandom digests; a contrived collision is an identity, not a
confusion). Truncation at 10 base58 chars ≈ 58 bits — collision-safe at any
realistic corpus scale. Format enforced by `ck_sources_urn_format`; per-user
dedup by `uq_sources_user_urn`. Not parameterized: constants live in code;
a scheme change is a new namespace, not a config knob.
**Rationale:** the URN note's open question "hash/truncation specifics"
answered with one construction the whole system can re-derive; the seed
re-derives every URN through this exact algorithm in SQL (pure-SQL base58,
verified against a python reference) and fails the load on mismatch.
**Worked test vector** (normative):
`canonical_url = "https://example.org/a"`, snapshot text `"hello\n"` →
`snapshot_sha256 = 5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03`,
preimage `"https://example.org/a5891b5…6fbe03"` →
`kb:src:HQVXDAv8PP`.
**Alternatives considered:** (a) separator byte between URL and digest —
no separator is safe given fixed suffix length, and no separator char is
illegal everywhere in URLs; (b) Crockford base32 (case-insensitive
ergonomics) — +2 chars, no consumer needs it; (c) full digest (no
truncation) — unusable in prose; (d) parameterized length — configuration
surface for zero benefit.

## DR-03 — URL canonicalization rules for canonical_url

**Status:** DECIDED — operator ratified Option A (2026-11-22). Ratification
record: `notes/ratification-20261122T1457-core-model.md` in the space.
Caveat folded into the ruling: Option A sorts query parameters, which can
itself merge pages where parameter order is semantic (rare; some APIs) —
accepted; the tracking-param config list is the escape hatch if such a
domain appears (drop sorting for that host rather than weaken the default).
**Decision:** ship Option A (conservative + tracking-param strip) as the
working default; `sources.url` preserves the URL as fetched so no
information is lost and any later rule can re-derive from the row.
**Options:**
- **A — conservative + tracking strip (recommended).** Lowercase scheme and
  host; drop default port (:80/:443); drop fragment; percent-encoding
  normalization (decode unreserved, uppercase hex for reserved); remove
  dot-segments; sort query parameters; strip a fixed tracking-param list
  (`utm_*`, `fbclid`, `gclid`, `msclkid`, `mc_cid`, `mc_eid`, `ref`,
  `ref_src` — list is config, not code). NO www-stripping, NO http→https
  rewriting, NO wholesale query removal.
- **B — aggressive identity normalization.** A plus www→apex and http→https
  folding. More dedup (same page fetched via both schemes collapses) at the
  cost of false merges when a site actually serves different content per
  scheme/host-form.
- **C — no normalization.** url = canonical_url; URNs differ per fetch URL
  variant; dedup burden moves entirely to retrieval.
**Recommendation:** A. The failure mode of B (silent identity merge of
distinct content) violates the anchoring discipline for a dedup win that
matters mostly for crawl-scale corpora, not user-scale; C gives up the
"same snapshot ⇒ same ID everywhere" property the hub depends on. The seed
demonstrates A (url carries `?utm_source=newsletter`, canonical_url does
not).
**Rationale:** canonical_url feeds the content-addressed URN (DR-02), so
its rules decide when two fetches collapse to one source identity; that is
an operator-visible policy choice about false-merge risk versus dedup
yield, not an implementation detail — hence the ruling request. Shipping a
working default keeps every later artifact buildable while the question is
open.
**Alternatives considered:** the options above ARE the considered
alternatives; ruled dimensions are www/scheme folding and tracking-list
contents.

## DR-04 — Blob keys: stored columns, GENERATED from the content hash

**Status:** DECIDED
**Decision:** `sources.snapshot_blob_key`/`raw_blob_key` are STORED
generated columns: `'blobs/sha256/' || substr(sha256_hex, 1, 2) || '/' ||
sha256_hex` (content-addressed, sharded prefix; filesystem via Shrine day
one, S3-class later = config swap, D8). L10 satisfied by construction: the
key is a pure function of the hash the row already carries, so keys can
never drift and are rebuildable. Session transcripts use positional keys
(`sessions/<uuid>/transcript.jsonl`) — they are append-only logs, not
content-addressed evidence.
**Rationale:** R-002/AC7 name blob keys on sources; deriving them in DDL
keeps the stored explicit key AND the derived-ness law — no separate
"key template" state to keep in sync.
**Alternatives considered:** (a) no key column, resolve via a template at
the storage seam — rejected: AC7 wants keys on sources, and a template is
hidden state; (b) fully random keys — loses content addressing and
rebuildability; (c) sha-prefixed flat keys without sharding — fine at
fixture scale, directory-entry limits at S3/filesystem scale.

## DR-05 — canonical_text: PoC normalization as a GENERATED column

**Status:** DECIDED
**Decision:** `claims.canonical_text` = `btrim(regexp_replace(normalize(
text, NFC), '[ \t\n\r\f\v]+', ' ', 'g'), ' \t\n\r\f\v')` — exactly the PoC
schema's `normalize: nfc, collapse_ascii_ws_runs: true, strip: true`
(bracket class is ASCII-only: verified that NBSP U+00A0 does NOT match in
this database, so only ASCII whitespace collapses). Uniqueness
(`uq_claims_quest_canonical`) is enforced on the generated value, so raw
whitespace variants collide at write time.
**Rationale:** normalization is law, and law lives in the schema where
expressible — an app-side normalizer can drift or be bypassed; a generated
column cannot.
**Alternatives considered:** (a) app-computed canonical_text stored as a
plain column — bypassable, two writers can disagree; (b) normalization at
query time (functional index) — can't enforce uniqueness on read paths
cleanly and hides the rule; (c) full Unicode whitespace folding — would
DEVIATE from the proven PoC semantics (NBSP-sensitivity retained).

## DR-06 — Claim URN: quest-salted content hash

**Status:** DECIDED
**Decision:** `kb:claim:` + first 10 base58 chars of
`sha256( utf8(quest_uuid_string) || utf8(canonical_text) )`. Deterministic,
cold-boot stable, no coordination; the same canonical claim in two quests
gets two distinct URNs until the hub merge (which mints/re-addresses —
ENTRY 2). Claim-to-claim citation RENDERING is ENTRY 2 (R-026) territory.
**Rationale:** D3 makes the quest the hermetic build unit pre-merge;
quest-salting makes the quest-scope of claim identity explicit in the URN
itself instead of relying on the referencing context.
**Worked test vector (normative):** quest
`b0000000-0000-4000-8000-000000000001`, canonical text "A t-statistic is
the ratio of an estimated coefficient to its standard error." →
`kb:claim:J9KJrkkdQj`. The seed re-derives every claim URN through this
algorithm and fails on mismatch.
**Alternatives considered:** (a) unsalted global content hash — pre-wires
the hub's global identity before merge semantics exist and would collide
two quests' identical claims into a shared URN while rows remain
quest-scoped; (b) PoC-style human slugs (`urn:kb:<quest>:claim:<slug>`) —
readable but unstable under text edits and locale-limited; aliasing is a
tool-layer concern (ENTRY 5), not an identity concern.

## DR-07 — Citable-only anchoring via the anchorable discriminator FK

**Status:** DECIDED
**Decision:** `sources.anchorable` is a generated boolean
(`role = 'citable'`) participating in composite UNIQUE keys; `evidence`
carries `source_anchorable` CHECK-forced TRUE and references sources
through `(source_id, user_id, source_anchorable, snapshot_char_count)` —
so an agenda source simply has no matching unique key row and the FK
refuses (probes C02, C24). `conflict_sources` uses the 3-column variant.
The decompose-gate exclusion lives in `v_unmined_sources` SQL
(`role = 'citable'`).
**Rationale:** R-003 demands agenda exclusion "by schema, not surgery"
(the C43 lesson, bitten twice). The discriminator-FK pattern is the
standard pure-SQL conditional foreign key: write-time, zero triggers,
zero runtime policy.
**Alternatives considered:** (a) partial unique index + FK to it —
PostgreSQL does not allow FKs to partial indexes; (b) inheritance/partition
per role — splits one concept across two tables; (c) BEFORE INSERT
trigger — rejected mechanism class (see DR-09); (d) tool-time only —
precisely the "surgery" R-003 forbids.

## DR-08 — Pinned snapshot_char_count makes offset bounds write-time law

**Status:** DECIDED
**Decision:** `evidence` and `chunks` carry `snapshot_char_count`, pinned
by composite FK to the source's value; CHECKs then enforce
`span_end ≤ snapshot_char_count` (and chunk equivalents) at write time
(probes C03, C17). Byte-exact substring equality stays tool-time (blob
bytes live in object storage).
**Rationale:** L1's offsets law has a cheap schema half (bounds) and an
expensive half (byte proof against blob bytes). Pushing the cheap half
into DDL means out-of-range offsets can never exist even briefly; the
pinned copy cannot drift because the FK rejects mismatched values.
**Alternatives considered:** (a) plain FK + no pinned copy, bounds checked
tool-time — offsets could exceed the snapshot with the schema watching;
(b) storing snapshot text in PG for CHECK-able equality — violates D8
(unbounded content → blobs); (c) triggers re-reading sources — rejected
mechanism class.

## DR-09 — Cross-table laws stay out of the DDL: tool-time + phase-gate

**Status:** DECIDED
**Decision:** The PoC laws that need to see OTHER rows — closure
satisfy_one (terminal ∨ derives_from ∨ open frontier), terminal XOR
derives_from, evidence edge_min (≥1 edge), conflicts ≥2 floor — are NOT
expressed as triggers/constraint triggers. They live in the constraint
catalog with two enforcement points: tool-time (the fused atomic graph ops
refuse at the call — L5) and phase-gate (boundary sweeps over
`v_claim_closure` and Q1V).
**Rationale:** PostgreSQL CHECKs cannot contain subqueries; constraint
triggers CAN but reintroduce hidden write-path magic the PoC deliberately
moved away from (write-time refusal at a named tool surface, refusal text
as spec). The catalog keeps every law visible with a named enforcement
point and destination artifact; the DDL keeps only laws a single row can
prove about itself (plus FK/UNIQUE across rows).
**Alternatives considered:** (a) DEFERRABLE constraint triggers for each
law — works mechanically, rejected for transparency and refusal-quality
(a trigger error is not a refusal that teaches); (b) app-level sweep only,
no tool-time refusal — the PoC's I08 lesson: boundary-only discovery is
the failure mode, not the fix.

## DR-10 — Frontier persistence: one table + retained history; mass snapshotted on phases

**Status:** DECIDED
**Decision:** Single `frontier_entries` table; closed rows never deleted
(they carry `closed_at` + `closure_type`); per-phase mass is persisted as
`phases.frontier_open`/`phases.frontier_mass` boundary snapshot columns
(paired by `ck_phases_mass_pair`), not as a separate history table. Live
mass reads from `v_frontier_mass`.
**Rationale:** phase rows are already an append-only, per-round timeline —
attaching the boundary snapshot to them gives mass history, decay queries,
and floor checks with zero new tables and zero deletion paths; a separate
`frontier_mass_history` table would duplicate the phase timeline's key
space. (I20's shadow instrumentation becomes structural.)
**Alternatives considered:** (a) separate mass-history table — rejected as
duplicate timeline; (b) recompute mass from frontier history at query time
only — leaves no durable per-phase record of what the transition law
actually saw (mass floors must be auditable against the state that drove
them); (c) mass on the frontier rows themselves (entry-level snapshotting)
— wrong grain, mass is a queue property.

## DR-11 — Frontier ordering: the PoC order, owned by a view, matched by an index

**Status:** DECIDED
**Decision:** The one listing order is `uncertainty*relevance DESC,
claim_seq ASC, entry_id ASC` (PoC `order: uncertainty*relevance DESC,
claim ASC`, tiebreak made total). `v_frontier_open` owns it; partial index
`idx_frontier_open_order` covers its leading keys (quest_id, u×r DESC); the
`quest_seq`/id tiebreaks resolve in the view's per-quest sort (the index's
third key is `claim_id`, a random uuid — prefix match, not a full match).
Callers (tool layer) apply caps.
**Rationale:** L15 demands principled ordering on every listing surface —
principled means defined once; a view + a prefix-covering index keeps every reader
consistent and the order explainable in one place.
**Alternatives considered:** (a) order in each caller's query — drift
factory; (b) rank column maintained on write — derived data (L10 violation)
plus write-path contention; (c) float mass — u,r are integers 1..5; integer
mass is exact, ordered, and sum-safe.

## DR-12 — One OPEN frontier entry per claim (schema); one ACTIVE WRITER per quest (deferred to ENTRY 4)

**Status:** DECIDED
**Decision:** Two different uniqueness laws, two different homes. (1)
Re-posing a currently-open claim is refused by partial unique index
`uq_frontier_open_per_claim` (`WHERE state = 'open'`) — kills the PoC
class-f re-add storm at the storage layer while leaving closed history and
future re-entry rounds free. (2) One-active-writer-per-quest (D5) is NOT a
schema constraint here: a partial unique on unfinished sessions would also
refuse the cold-boot successor session (killed sessions leave unfinished
rows until reaped — L7 conflict). It is enforced by the orchestrator's
launch path + reaper, specified in ENTRY 4 (R-043).
**Rationale:** the two laws look symmetric but fail differently under kill
semantics; the schema takes the one that cannot be violated legitimately.
**Alternatives considered:** (a) partial unique index on sessions
`WHERE ended_at IS NULL` — blocks cold-boot resume (L7 violation, the
whole reason it is rejected); (b) advisory locks — runtime state, not
durable law; invisible to ops.

## DR-13 — Sessions always belong to a phase attempt (phase_id NOT NULL)

**Status:** DECIDED
**Decision:** `sessions.phase_id` is NOT NULL and pinned to the quest by
composite FK. Work that precedes the first "real" phase (interactive
briefing, topic decomposition) runs as decompose round 1, attempt 1.
**Rationale:** D10's ledger chain session→phase→quest→user must be TOTAL —
a nullable phase would punch a hole in cost attribution exactly for the
human-in-the-loop sessions that are most interesting to attribute.
**Alternatives considered:** (a) nullable phase_id with NULL-propagating
ledger rows — cost rollups silently lose the briefing; (b) a synthetic
"phase 0" kind — more enum surface for the same effect; decompose round 1
already is the initiation phase in the ENTRY 6 shape.

## DR-14 — Usage ledger granularity: one row per API call

**Status:** DECIDED
**Decision:** `usage_events` gets exactly one row per LLM/embedding API
call (not per request batch, not per token bucket, not per session): kind,
model, input_tokens, output_tokens, cost_usd nullable (NULL = local/free;
seeded example present). Retries and failed-but-billed attempts each get
their own row. The chain columns (session, phase, quest, user) are pinned
by composite FKs; budget checks are rollups over this table (L10: used
counters are never stored).
**Rationale:** the call is the atomic billing event every provider reports;
any coarser grain loses the retry/failure economics ENTRY 7's closure-cost
metrics need; any finer grain (per-chunk) is provider-invisible.
**Alternatives considered:** (a) per-session aggregates — loses retry
economics and model swaps mid-session; (b) per-request rows with token
arrays — nested data nobody queries without unnesting anyway; (c) also
storing cumulative spend on quests — derived (L10) and racy under
concurrent sessions.

## DR-15 — UUID primary keys + per-quest claim ordinal (quest_seq)

**Status:** DECIDED
**Decision:** uuid PKs (`gen_random_uuid()`) everywhere; claims additionally
carry `quest_seq` (dense per-quest ordinal, UNIQUE) — the K-alias source
and the frontier ordering's `claim ASC` key. Alias minting and any
model-facing "K12" rendering are tool-layer concerns (ENTRY 5).
**Rationale:** uuids are graft/merge-safe (no renumbering when ENTRY 2
copies or merges across quests — the PoC's per-store integer ids forced
re-keying on `--from-corpus`) and insertable without coordination;
quest_seq keeps the human/agent-facing ordering stable and cheap.
**Alternatives considered:** (a) bigserial ids — global sequence contention
and renumbering pain at graft time; (b) random base58 short ids as PK —
same graft benefits as uuid with worse index locality and no native type;
(c) urn AS primary key — hashes make terrible clustered keys and identity
would then be mutable if the scheme ever versions.

## DR-16 — Edges as two typed tables with position ordering

**Status:** DECIDED
**Decision:** `evidence_edges` (evidence→claim, relation
supports/contradicts, ordered by position) and `claim_derivations`
(claim→claim, ordered by position) — separate tables, no polymorphic edge
table. Positions are unique per (source node, relation) —
`uq_evidence_edges_positions`, `uq_claim_derivations_positions` — mirroring
the PoC's ordered `edge_out` arrays.
**Rationale:** the two edge classes have different endpoints, different
laws (edge_min applies to evidence only; exclusion applies to derivations
only), and different canonical queries; one table would need nullable
endpoints + CHECK labyrinths and still couldn't express either law cleanly.
**Alternatives considered:** (a) single `edges` table with kind + nullable
from/to — weaker typing, laws become CHECK soup; (b) adjacency arrays on
the node rows (PoC shape) — set semantics awkward in SQL, position
updates rewrite rows, and cross-row FK integrity disappears; (c) JSONB
edge lists — unqueryable by the canonical queries without unnesting
everything.

## DR-17 — Conflicts: junction table for sources; ≥2 floor at tool-time

**Status:** DECIDED
**Decision:** `conflict_sources` junction (PK `(conflict_id, source_id)`
gives distinctness + FK integrity; agenda sources refused via the
citable-only discriminator FK). The ≥2 floor is enforced by the
conflict-creation path (detector-owned tool code), because SQL cannot
count children in a CHECK, and sweep-checked at phase boundaries.
**Rationale:** R-010 says "≥2 distinct by construction" — the construction
is code; the schema keeps what rows exist honest (FKs, uniqueness, roles)
and the floor lives where the construction lives.
**Alternatives considered:** (a) `source_ids uuid[]` array with a
cardinality CHECK — loses referential integrity (no array FKs) and
distinctness needs non-CHECK-able logic anyway; (b) constraint trigger
counting children — rejected mechanism class (DR-09); (c) denormalized
source_count column + CHECK ≥2 — drifts, and CHECK can't prove it equals
the junction.

## DR-18 — quest_sources: quest corpus membership is an explicit junction

**Status:** DECIDED (discovered mid-design)
**Decision:** A quest's corpus is the explicit `quest_sources` set (staged
seeds, agenda docs, quest fetches, from_corpus inheritance). The decompose
gate (`v_unmined_sources`/`v_decompose_remaining`) is defined over it.
**Rationale:** D3/D6 make sources per-USER, not per-quest — without
membership, "unmined sources" is undefined (a user's whole library?) and
corpus inheritance (R-021) has nothing to copy. The C43 agenda-exclusion
lesson also lands here: the gate filters role inside the view.
**Alternatives considered:** (a) quest-scoped sources (PoC shape) —
contradicts D3 fetch-once-per-user sharing; (b) derive membership from
evidence citations — unmined sources would be invisible to the gate that
exists to mine them; (c) a jsonb source list on quests — no FK integrity.

## DR-19 — Enumerations as text + CHECK IN (…)

**Status:** DECIDED
**Decision:** Every enum (source role, terminal type, frontier state,
closure type, phase kind/state, session mode/driver, quest
state/provenance, usage kind, edge relation) is `text` with a named CHECK
constraint, not a PostgreSQL enum type.
**Rationale:** adding a value later (e.g. the I21 pooled-estimate terminal
type) is a one-line constraint swap instead of ALTER TYPE choreography;
CHECK names appear verbatim in refusal messages (probe C13 greps them);
text dumps/loads across PG versions without enum_oid hazards.
**Alternatives considered:** (a) native enum types — type changes are
painful, and labels-in-refusals are worse; (b) lookup tables with FKs —
real overhead (join per read) for closed vocabularies that change with
design iterations, not data.

## DR-20 — Metabolism constants as config defaults, carried by quests.process_config

**Status:** DECIDED
**Decision:** The measured constants (DESIGN §9) are CONFIG DEFAULTS
(implementation reads them from app config; quests may override via
`process_config` jsonb), never hard-coded thresholds in drivers. This
iteration fixes the names, values, and provenance; ENTRY 6's stop-rule
catalog (R-059) consumes them.
**Rationale:** R-018 asks for the constants as config defaults — the
measured numbers are defaults with provenance, overridable per quest as
live-rereadable steering (R-060), and the core model's job is to name and
carry them, not to enforce them.
**Alternatives considered:** (a) a `config_entries` key-value table now —
scaffolding with no consumer until ENTRY 6; (b) constants baked into DDL
(CHECKs on ratios) — metabolism is steering, not law; wrong layer.

## DR-21 — Source timestamps: fetched_at is fetch completion; published_at is page-claimed

**Status:** DECIDED
**Decision:** `fetched_at` = when the fetch completed server-side (NOT the
Exa-serve/proxy time); `published_at` = what the page claims (nullable —
often unknowable). Whether `fetched_at` (and which timestamp) rides the
human-facing footnote line is a rendering decision deferred to ENTRY 2
(R-026), which owns footnote format.
**Rationale:** two different facts that the PoC conflated in one open
question; separating them now costs nothing and prevents the ledger from
inheriting a proxy artifact as provenance.
**Alternatives considered:** (a) also store proxy-served-at — provider
detail, add when a consumer exists (ENTRY 3 pipeline); (b) published_at
NOT NULL — most pages do not state it honestly or at all; forcing it
invites fabrication.

## DR-22 — usage_events provider-token detail columns (AMENDMENT, ruled by operator 2026-11-22)

**Status:** DECIDED (I04 DR-12 proposal; operator ruling 2026-11-22:
"a amend as proposed")
**Decision:** (the applied patch) usage_events gains four additive
columns — `cache_read_tokens`, `cache_write_tokens`, `reasoning_tokens`
(integer NOT NULL DEFAULT 0, CHECK ≥ 0) and `seed` (integer NULL, CHECK
≥ 0). The fast-completions gem's Usage object already carries all of
these values at the call site that writes the row (I04 R-046 spend
recording); without them, cache-wall measurability (I04 FM-24) and
L14 seed audit depend on fragile derivations.
**Rationale:** the columns make the ledger honest about what providers
actually charge for (cache reads/writes, reasoning) and make every
served seed mechanically auditable per call.
**Operator caveat, recorded verbatim:** "just know that not all
providers are going to return exactly those keys. they all differ which
is why we had to make a whole dialect system in fast-completions." →
All four columns default 0/NULL; the dialect layer fills what the
provider returns; absent keys stay default (the columns record FACTS,
not obligations).
**Alternatives considered:** deriving cache/reasoning splits
post-hoc from raw wire logs — rejected: the gem discards unused keys
at parse time, so the values are either recorded at the call site or
lost; a separate usage_detail table — rejected: four scalars do not
justify a join.

## DR-23 — ck_phases_kind catches up with the migrations: descent-drain (AMENDMENT — the I12 omission repaired, stage 2 I-0)

**Status:** DECIDED (quest restructure stage 2, entry I-0 `reopen`, 2026-12-02;
repairs the design-side omission of I12 endgame-drain, merged `0504d7e`
2026-11-30)
**Decision:** `artifacts/schema.sql` `ck_phases_kind` gains `'descent-drain'`
(the six-kind list: decompose, frontier-build, descent, synthesis,
verification, descent-drain) — exactly the CHECK the migration
`20261130190000_add_descent_drain_phase_kind.rb` already put in the
database. NO migration accompanies this record: the database already
carries the value; only the design DDL moves. The three sibling enums I12
also widened (`ck_phase_transitions_from_phase`, `ck_phase_transitions_to_phase`,
`ck_phase_transitions_phase_kind_exit`) live in the migration
`20261124000007_add_quest_process_config_tables.rb`'s territory (I06
config tables), not in this file — out of scope here.
**Rationale:** I12 added the `descent-drain` phase kind the DR-19 way (a
one-line constraint swap) but never amended the design DDL — observed at
the stage-1 landing and not chased. The migration fidelity harness
(`script/design_fidelity_check.sh`) has shown it since as the one
`constraint|phases|ck_phases_kind` mismatch; repairing it here gives the
next kind amendments (stage 2 ENTRY 2–4: `settle`, `corroborate`, `explore`,
`survey`) a clean `phases` baseline under the delta gate — every later
mismatch line is then provably that entry's own. Probe C18 (`'mining'`
refused by `ck_phases_kind`) still bites on the widened list.
**Alternatives considered:** (a) leave the drift to the BACKLOG
reconciliation — rejected: ENTRY 2 amends this very CHECK, and an inherited
mismatch line cannot be told from a new one; (b) re-run the I12 constraint
swap in a new migration so that a migration accompanies every design change
— rejected: a no-op migration adds a `schema_migrations` row and a down
path for nothing; the law that matters is design == database, which this
record restores. DESIGN.md §3.13's five-kind list and I06 DESIGN.md's "Five
phase kinds" still describe the pre-I12 set — superseded on this point by
THIS record together with I12 (prose reconciliation is a named follow-up).

## DR-24 — The first work kind `settle` and the quest-level question `quests.mode` (quest restructure stage 2, I19 `settle`)

**Status:** DECIDED (quest restructure stage 2, ENTRY 2 — I19 `settle`,
2026-12-03; parent plan `notes/plan-20261202T021930Z-quest-restructure.md`
§2, stage-2 note `notes/plan-20261202T-stage2-work-phase.md` §2 and §7
rulings 6, 7, 9, 10)
**Decision:** `phases.kind` gains the report-mode work kind `settle`
(the seven-kind list: decompose, frontier-build, descent, synthesis,
verification, descent-drain, settle), and `quests` gains the column it
answers by: `mode text NOT NULL DEFAULT 'report'` with
`ck_quests_mode CHECK (mode IN ('report', 'depth', 'breadth', 'library'))`
— the four modes are the four QUESTIONS a quest can ask (parent §2: report
— *does this warrant P?*; depth — *what independent LINES support P?*;
breadth — *what else could explain this?*; library — *what is here?*), each
one phase kind (ruling 6, operator verbatim: *"it seems like what we really
want is just multiple new phases. an additional mode on a phase called so
generically 'work' doesn't make a ton of sense."*). The mode is read exactly
ONCE per entry — the transition row `briefing-init → settle` on
`agenda_staged AND quest_mode = report` (ruling 10 (b): the column lands
with the row that reads it); switching mode is pause → set → resume, so no
repeat row consults it. The three `phase_transitions` CHECK enums widen in
the SAME migration (`settle` on the from/to legs; `settle-repeat` and
`queue-drained-exit` in the exit enum); those three have no design-side DDL
(DR-23's clause — I06 config-table territory), so this record is their
design-side law. The migration is
`config/db/migrate/20261203080000_add_settle_phase_kind_and_quest_mode.rb`
(raw SQL, honest up AND down). The re-open door (`POST /quests/:id/reopen`,
I02 DR-18) needs no change: its kind is read from the live `ck_phases_kind`.
**Rationale:** Warrant is question-relative — the truth quest's own report
(K245: *"one cannot talk about a fixed reliability of a historical source
because its value depends on the questions posed"*; K62; K93; K23: *"the
logic of the human sciences is a logic of the question"*; truth-report §6.3:
the undeclared question is "the mechanism by which an interpretive procedure
can manufacture its own confirmation"). The mode is therefore a column of
the QUEST — the question the whole quest asks — and the kind is its phase
machine. Done is a property of the question (K19): the report-mode queue
empty is done, so `settle → synthesis` fires on `v_settle_queue = 0`. The
prompt is the codebook (K69; truth-report §7.7): the shared preamble is ONE
seeded, versioned row (`phase_task_text.system-preamble`) prepended at the
ONE load site for every kind — every edit to either task-text row is a
logged instrument change under this record. The per-kind boundary contract
(ruling 9 (a)): `settle` does not halt on the three zeros — the sweep runs
at `evaluate_boundary` step (1) before any row is consulted, so the
exemption is a property of the KIND (`PhaseRunner::ZEROS_EXEMPT_KINDS`),
read by the ONE boundary reader (`boundary_read`'s `zeros_ok`) and by the
prompt's zero-laws block; the zeros stay computed and reported (status
line, preview payloads); every other kind is byte-identical (K150: *"they
sometimes lack the stamina to criticize its contents"* — the stamina
failure that halted 343 claims for one; K36: confirmability lives in the
audit trail). SR-01 (the phase cap) is untouched — the backstop for a loop
that could fail to converge (ruling 5). The old entry row
`briefing-init → decompose` (`autonomy-handoff`, guard `agenda_staged`) is
RETIRED in the same seeds change: with a NOT NULL mode there is no quest it
can lawfully serve (report enters `settle`; the other modes must fall
through to the runner's loud no-row outcome — never silently into the old
flow). Quests already past the entry edge stay on the old kinds and their
rows unchanged; the rest of the old rows retire in stage 4.
**Alternatives considered:** (a) a generic `work` kind with a mode
parameter — rejected by ruling 6 (the runner would grow `if mode ==`
branches); (b) omitting the three-zeros clause from the `settle` rows alone
— rejected: a no-op, the sweep precedes the table; (c) a per-row exemption
flag — rejected: the exemption is the kind's contract and must be read by
one list in one place; (d) keeping the old `autonomy-handoff` entry row —
rejected: it would route every mode that has no kind yet silently into
`decompose`; (e) a Ruby kind list in the door or the prompt — rejected: the
catalog and the seeded rows are the law (I18 G10(e), I06 §10.1). The
`DESIGN.md` prose that lists six kinds (I01 §3.13, I06:54) is superseded on
that point by this record together with the migration; its reconciliation
is a named follow-up.

**Amendment (I20 `corroborate`, quest restructure stage 2 ENTRY 3,
2026-12-03 — BACKLOG D14, the I19 judge's design gap):** the mode has THREE
readers, one per entry path, and is still read exactly once per entry:
(i) the `briefing-init` entry rows on the no-phase path
(`briefing-init → settle` on `report`, `briefing-init → corroborate` on
`depth` — DR-25); (ii) the post-agenda hand-off rows on the create-door
path — `open_session!` mints the `decompose` round-one binding phase
unconditionally (DR-13), the quest runs exactly ONE agenda round, then
`decompose → settle` on `quest_mode = report` / `decompose → corroborate`
on `quest_mode = depth` hands off to the mode's kind (placed above the old
decompose rows, so the self-loop becomes one round — K276/K279's remedy;
the old rows retire in stage 4; a quest already past the hand-off keeps its
old kinds); (iii) `OperatorWrite::REOPEN_KIND_BY_MODE` on the re-open door
(`report → settle`, `depth → corroborate`; a mode whose kind has not landed
yields nil — the console says so). Recorded carve-out (I19 Verdict J-6):
`frontier_file` is named in the seeded instruments (the preamble and each
work kind's text) by the plan's own direction — a rename is a logged
instrument change under this record, the no-migration law's declared
exception.

**Amendment (I21 `explore-survey`, quest restructure stage 2 ENTRY 4,
2026-12-03 — DR-26 completes the mode → kind table):** the THREE readers
above now name all FOUR modes, and no mode falls through anywhere:
(i) `briefing-init → explore` on `quest_mode = breadth` and `briefing-init
→ survey` on `quest_mode = library` join the entry rows; (ii) the
post-agenda hand-off gains `decompose → explore` on `quest_mode = breadth`
and `decompose → survey` on `quest_mode = library` beside the report and
depth rows — so every quest runs exactly ONE agenda round and enters its
kind, the legacy decompose self-loop and its `frontier-build` / `descent`
exits are unreachable from the agenda round for every mode (the old rows
stay in the table; stage 4 retires them; a re-open onto an old kind still
reaches them); (iii) `REOPEN_KIND_BY_MODE` carries `breadth → explore` and
`library → survey` — a value outside the four modes still yields nil. A
FOURTH reader joined with the create door: `create_quest.rb` validates the
form's `mode` against the LIVE `ck_quests_mode` catalog
(`OperatorWrite.quest_modes`, the `phase_kinds` twin) — never a Ruby list.
The shared preamble was amended in the same lane as a logged instrument
change: its map/queue law is stated per mode (report and depth: the map is
never owed; breadth: the map's posed-but-untouched questions, lightly;
library: the map's never-worked entries) — the I19 text's "never owed" and
"do not work them" clauses were report-mode law stated as if universal.

## DR-25 — The depth question's substrate: the typed independence field, the derivation-kind enum, the non-support edge relations, and the work kind `corroborate` (quest restructure stage 2, I20 `corroborate`)

**Status:** DECIDED (quest restructure stage 2, ENTRY 3 — I20 `corroborate`,
2026-12-03; stage-2 plan `notes/plan-20261202T082938Z-quest-restructure-stage2.md`
ENTRY 3; parent plan `notes/plan-20261202T021930Z-quest-restructure.md` §2,
§4b, §14 and §15 — operator, verbatim: *"i largely agree with the provided
criticism and analysis"* … *"agreed, let's write those amendments into the
two notes"*; the cut ruling, verbatim: *"on the independence schema --
largely moot since no quests will run until both 2a and 2b are landed. the
separation is just to avoid overloading the builder with too much work."*)
**Decision:** Four schema objects and one phase kind, in ONE migration
(`config/db/migrate/20261203090000_add_corroborate_kind_independence_and_derivation_kind.rb`,
raw SQL, honest up AND down), each carried identically in
`artifacts/schema.sql`.
(1) `sources` gains the typed independence field — `independence_kind text
NOT NULL DEFAULT 'unknown'` with `ck_sources_independence_kind`
(independent | derives-from | same-sphere | unknown), `independence_of uuid`
(NULL unless a referencing kind names its reference —
`ck_sources_independence_of`: `(kind IN ('derives-from', 'same-sphere')) =
(independence_of IS NOT NULL)`; `ck_sources_independence_not_self`: never
the source itself; `fk_sources_independence_of`: the reference is a source
of the SAME user — the tenant law, DR-01), and `independence_set_by text NOT
NULL DEFAULT 'unknown'` (unknown | model | operator). The DEFAULT is
`unknown`, never `independent`. Who sets it (parent §14 "Independence
elicitation", frozen here): the MODEL proposes at `evidence_add`
(`independence=`, `independence_of=`; provenance `model` — I05 DR-12), the
operator disposes on a later surface (provenance `operator` — the grade
view, ENTRY 5); a structural cross-check (shared canonical URL ancestry,
`derives-from` chains) is a FLAG on a grade, never a refusal — K164's
*"enforced STRUCTURALLY"* means the COUNT collapses channels, not that a
write is refused. An omitted argument never clobbers a declaration.
(2) `claim_derivations` gains the derivation-kind enum — `kind text NOT NULL
DEFAULT 'restatement'` with `ck_claim_derivations_kind` (restatement |
accumulation | synthesis) and `kind_set_by` (the same three provenance
words). Every row of one claim carries the claim's kind. The parent-count
law `(kind = 'restatement') = (exactly one parent)` is TOOL-time, not a row
CHECK: a CHECK cannot see a claim's sibling rows (the DR-09 cross-row
precedent) — `edge_add` refuses `lines-required` (a first parent declared
accumulation or synthesis) and `restatement-one-parent` (a second parent
left a restatement); a re-declaration rewrites the claim's rows (one verb,
one audit trail). The legacy backfill grades by the one structural fact the
existing rows carry — exactly one parent → `restatement`, two or more →
`synthesis` (the conservative multi-parent grade: comparative only, never
independent-attested), `kind_set_by = 'unknown'` (nobody declared them) —
so every pre-existing row satisfies the parent-count law on the day it
lands.
(3) `ck_evidence_edges_relation` gains `undercuts` and `explains-away`
beside `supports` and `contradicts`; `supports` stays the default and every
existing call is byte-identical.
(4) `phases.kind` gains the depth-mode work kind `corroborate` (the
eight-kind list: decompose, frontier-build, descent, synthesis,
verification, descent-drain, settle, corroborate); the three
`phase_transitions` CHECK enums widen in the same migration (`corroborate`
on the from/to legs; `corroborate-repeat` in the exit enum —
`queue-drained-exit` and `autonomy-handoff` exist). The depth queue is
`v_corroborate_queue` = the settle queue (`Kquest::Queries::SettleQueue`)
plus the owed LINES (`Kquest::Queries::CorroborateQueue`, the ONE reader):
claims under ACTIVE chapters that close by derivation
(`v_path_status.path_closed` — read, never re-typed), whose kind is
`accumulation` or `synthesis`, and whose terminal leaves reach FEWER THAN 2
CHANNELS — a channel is a set of sources connected through
`independence_of` in either direction (a `derives-from`/`same-sphere` member
collapses into the channel of what it references; a cycle is one channel; a
source with no reference is its own channel, whatever its kind; only
`supports` edges on terminal leaves reach sources). A `restatement` is never
owed — it inherits its one parent's lines. Filed entries enter the queue
only when the model files them beside a chapter (`frontier_file`, I05
DR-11) — never by a computed promotion. The boundary contract is
`settle`'s (`PhaseRunner::ZEROS_EXEMPT_KINDS`). Budget in depth is a
checkpoint (parent §3): the kind-specific `paused` row waits for the ENTRY
4 wildcard reorder; until then the `any-work-phase budget_exhausted →
synthesis` row fires for `corroborate` exactly as for `settle` — the
declared interim.
**Rationale:** The graph this engine produced is monotone-positive and
counts repetition as corroboration by construction — the truth quest's own
report says of its producing machine: *"Do not ship the pipeline until the
schema can express linked vs convergent, refute, explain-away, and
dependence; if it cannot, the topology silently asserts a proof theory you
did not choose"* (truth-report §7.10) and names the warrant-bearing middle
— dependence representation and non-support edges — as what *"must be
built, not inherited"* (§8.3 Q7); §7.5's minimum vocabulary is
support/refute/explain-away edges, linked-vs-convergent typing, and
screen/dependence/lineage marks; §2.4's remedies are representational
(K45: *"the classic chart notation cannot even REPRESENT dependence"*).
Independence is the unit of weight, never count (K60: *"carry the weight of
one witness, never N"*; *"Item-counting is the measurable error that
manufactures fake convergence"*; K303: *"the common-sphere condition"* —
sources must not spring from *"einer gemeinschaftlichen Interessen- oder
Kenntnißsphäre"*; K3: *"should never be a default assumption"*; K314:
*"agreement counts only where non-derivation is demonstrated"*; K316: *"LLMs
count token frequency rather than independent corroboration"*). The default
is `unknown` because independence is a claim about how each witness could
err (K80: *"three scales whose balances are similarly false will give the
same reading"*; *"all reasoning relies upon an analysis of the mechanics of
error"*). The field is elicited and typed because verifiers recognise
independence but do not act on it (K164: *"dependence/independence must be
elicited as an explicit typed per-item field and enforced STRUCTURALLY"*;
*"never trusted to emerge from a verdict prompt"*). The derivation kinds
are lines, not links (K140: *"the atomistic model multiplies links within
one line and inherits its weakest link; the mass-of-evidence model
multiplies LINES onto the same probandum, so that a defeated item removes
one line and leaves the rest standing"*): a `restatement` adds no warrant
(K130: *"a dependent link can only attenuate, never amplify"* — and K130 is
itself a one-parent derived claim on the truth quest), an `accumulation` is
K12's plurality (*"the plurality may be circular"*; *"judgment is
withheld"* on one source; independent attestation *"places the burden of
proof upon those who would argue against the authenticity"*), a `synthesis`
is coherence over parents — *"not an absolute but a dependent quality"*
(K106) — and testimony cannot carry a totality (K64: *"historical facts"*,
never *"notional totalities"* — *"otherwise long chains will appear to
certify exactly the claims they cannot carry"*). `v_path_status` is
untouched (L2): `has_terminal` and `path_closed` stay syntactic; the enum
GRADES what closes, it never re-types it. The prompt is the codebook (K69;
truth-report §7.7): the `corroborate` task text is a versioned instrument
carrying the independence emitter sentence.
**Alternatives considered:** (a) a per-CLAIM kind column on `claims` —
rejected: the parent plan and the fidelity delta name
`claim_derivations.kind`, and a derived claim's kind is a property of its
derivation (the rows ARE the derivation); (b) the parent-count law as a DB
CHECK or a constraint trigger — rejected: a row CHECK cannot see sibling
rows, and a trigger would surface as a raw failure unless the tool
pre-refused anyway (the DR-09 tool-time precedent for cross-row law); (c)
counting `unknown` sources as zero channels — rejected: the plan's queue
rule counts `independent` or `unknown` each as a channel (a declaration is
the model's to make at `evidence_add`; the queue owes lines, not grades);
(d) refusing a write a structural cross-check contradicts — rejected by the
frozen elicitation shape (a flag on the grade, never a refusal); (e)
backfilling every legacy row `restatement` — rejected: it would make the
truth quest's 35 two-to-fifteen-parent claims restatements on the day the
parent-count law lands; (f) a `corroborate budget_exhausted → paused` row
now — rejected: the wildcard sits above every specific row until ENTRY 4's
reorder (the first applicable row fires), so the row could never fire and
would only mask the gap; (g) widening `neighbors`' relation vocabulary to
traverse `undercuts`/`explains-away` — deferred: a read-side follow-up
outside this entry's may-touch (the new relations are writable and `node_get`
names each edge's relation).

## DR-26 — The budget-terminated kinds `explore` and `survey`, the three-valued filed note, and the transition-table reorder law (quest restructure stage 2, I21 `explore-survey`)

**Status:** DECIDED (quest restructure stage 2, ENTRY 4 — I21
`explore-survey`, 2026-12-03; parent plan `notes/plan-20261202T021930Z-quest-restructure.md`
§2 (the breadth and library rows), §3 (the budget is the declared
terminus), §5 (the three-valued filed note), §7 (posing); stage-2 note
`notes/plan-20261202T-stage2-work-phase.md` §7 rulings 12 (d) and 14 (f);
the operator's evening ruling: *"the important part is that we setup either
the mode or additional phases with prompting that clearly explains the
system overall and the goal we want the phase to accomplish."*)
**Decision:** Four laws, one migration (`20261203100000`), one lane.
(a) **Two kinds.** `explore` is the breadth question *"what else could
explain this?"* (K170: *"it is necessary to consider all possible scenarios,
lest we run the risk of the so-called tunnel-vision"* — the obligation CAN
NEVER BE FULLY DISCHARGED; breadth is that obligation WITH a budget);
`survey` is the library question *"what is here?"* (K113: *"Documents must
remain with their "siblings" in order to be understood; they come in
groups"*; *"the archive's warrant is the production order and co-occurrence
with siblings (context as evidence); the library's is the catalogue
(metadata as evidence)"*). Both join the four CHECK enums and the runner's
work-kind seams exactly as `settle` and `corroborate` did (`WILDCARDS`,
`ZEROS_EXEMPT_KINDS`, the `v_explore_queue` / `v_survey_queue` `when`s, the
contract's listing).
(b) **The queues (ruling (f), the "unexplored" predicate — frozen).** An
OPEN need is UNTOUCHED iff no WRITE-tool call names its claim (by K-alias
or urn, in any argument slot: `claim_set`, `edge_add`, `frontier_close`,
`evidence_add`, `frontier_add`) in a session of a LATER phase than the one
that posed it, landing at or after the pose. A refused call counts (an
attempt is work); a read does not; a file-beside-chapter does not (a map
edit — else every filed question would leave the queue the moment it was
filed); the posing round's own calls do not; a close of the claim's
earlier entry before a re-pose does not. The audit trail is the one source
(`tool_calls`, I05 DR-10 — every write is tool-mediated).
`v_survey_queue` = every untouched open entry on the map, production order
(the spawning phase's order, then `opened_at`); `v_explore_queue` = the
same predicate bounded to the entries FILED BESIDE A CHAPTER (the reader's
hinge judgment — the SettleQueue needs bound), so `v_explore_queue ≤
v_survey_queue` always. A filed-beside-chapter need a session touched is
the map (settle's work), not breadth's.
(c) **The reorder law.** `evaluate_transition` fires the FIRST applicable
row in `:ordinal` order; the `any-*` rows sat at the TOP of the table, so
`any-work-phase budget_exhausted → synthesis` fired for every work kind
before a kind-specific budget row could. The fix is DATA: every `any-*`
row is written BELOW every specific row (`config/db/seeds/transitions.tsv`,
ordinals 41–47), and `explore budget_exhausted → quest-done` /
`survey budget_exhausted → quest-done` (exit `budget-done`) sit above the
wildcard. The move is behavior-preserving for every kind and mode that
existed: for every base kind × event the base applicable sequence survives
in order once the eight new rows are removed, and every inserted row's
guard names a mode that had no applicable row at base (the
`transition_reorder_census_test`, 62 pairs compared, 50 wildcard-led, none
competing). `fire_transition` already routed `quest-done` to
`complete_quest!`; the lifecycle note is now written per row shape — the
`budget-done` row's note says *"done (budget) — <rule> at phase N (<kind>):
the budget is the declared terminus …"* and carries the map's remaining
counts through the same GuardValues the guards read — NEVER `paused`, never
the verification note. The budget IS the declared terminus for breadth and
library (K251: *"The decision to terminate questioning is often a practical
one"*; K332: *"given to date"*; K252: *"Exhaustiveness - How much confidence
is there that all plausible explanations have been considered"* — a
confidence request, never a count; truth-report §8.1 flags the enumeration
as without the claimed exhaustiveness). Report and depth keep the wildcard
(→ `synthesis`, the never-reportless finisher) — the I19/I20 interim,
unchanged. The design copy `design/I06-quest-process/artifacts/transitions.tsv`
does NOT move: it is I06's ratified 27-row artifact, already behind the
seeds since I12 (I19 and I20 did not amend it either); the I06 checker
reads it for config-key parity only (unchanged) and pins I01–I05 against
HEAD, never its own TSV.
(d) **The filed note.** Breadth works LIGHTLY (K276/K279: decomposition is
itself a producer of evidential noise — the remedy is an audit pass, not
more decomposition): read, run the cheap diagnosticity filters, file a
three-valued note — likely / possible / not-diagnostic (K148: the failure
*"says nothing for or against its authenticity"*; the battery *"TERMINATES
IN AN ASYMMETRIC, THREE-VALUED DECISION RULE, NOT IN PROOF"*; truth-report
§7.1: the answer space is three-valued; K309's *wahrscheinlich*, *möglich*),
sources attached, NO terminal anchoring, NO derivation, NO claim minted.
The note is a NEED closure with two new `closure_type` values —
`undetermined` (likely / possible: recorded with its grade) and
`not-checkable` (not-diagnostic: K75's entry gate, *"MAKES AN ASSERTION
ABOUT THE WORLD THAT IS VERIFIABLE WITH READILY AVAILABLE EVIDENCE"*) —
and a new `frontier_entries.closure_note` column with the biconditional
`ck_frontier_closure_note`: a verdict closure carries a non-blank note
(`closure_note ~ '\S'` — `btrim()` trims spaces only), a mechanism closure
(fetch | internal | refusal) carries none, and `COALESCE(…, false)` closes
the NULL hole an OPEN row's NULL closure_type would open (a CHECK treats
NULL as satisfied). Both refinements of the plan's literal expression are
proven from the defect's side by `explore_survey_schema_test`.
**Rationale:** Done is a property of the question (K19: *"viciousness is not
a property of the chain but of the QUESTION asked of it"* — the library's
regress asks only for each item, so the budget IS the honest terminus,
parent §3); the modes are questions, not effort levels (parent §2); the
output of a light pass is a grade, never a verdict (parent §5); posing is a
by-product of reading for surprise (K23/K99 — the texts never say
"generate questions"); saturation is structural and NOT a terminator (parent
§8 — K80/K88: agreement is not convergence).
**Alternatives considered:** (a) a runner branch on the kind for the budget
exit — rejected: the parent plan's own quagmire test ("if stage 2 starts
growing `if mode ==` branches in the runner, that's the quagmire"); the
rows are the law. (b) A `paused (budget_exhausted)` exit for breadth and
library — rejected: parent §3 names it the mislabel (a failure state for an
honest end). (c) "Listed in a later phase's boundary" as the work trace —
rejected: degenerate on both live fixtures (every open need on the truth
quest was listed by a later descent round; 307 of 308 on the Ruby quest),
and the listing is capped, so "listed" is not even reconstructible; the
audit trail is. (d) An `undetermined` closure without a note column —
rejected: the note IS the output (K148, K235). (e) Removing the legacy
decompose rows now that they are unreachable — rejected: stage 4's work
(the old kinds are still reachable by a re-open onto them). (f) A
`survey → quest-done` that writes a report — rejected: the §9 view is
ENTRY 5; until it lands the quest completes with the prose report untouched
and the map as what remains.
**Consequences declared:** an explore or survey round whose queue is EMPTY
while budget remains matches no row and takes the loud unmatched pause (the
operator terminus — "never by shape"); SR-01 (phase cap) still routes the
new kinds to synthesis through the wildcard (the backstop, unchanged); the
five legacy-arc tests I20 re-homed under `mode = breadth` were re-homed or
re-stated again (the I21 Grounds enumerate each); the I19/I20 migrations'
`down` blocks cannot run on a SEEDED database (their narrowed transition
CHECKs reject the seeded rows) — the I21 `down` removes exactly its eight
seeded rows first and RAISES on any operator-authored row on the new legs.

## DR-27 — `quests.token_budget` widened to bigint; the budget ceilings are the columns' own types (operator ruling 2026-12-03, post stage-2 shakedown)

**Status:** DECIDED (operator ruling, 2026-12-03, verbatim: *"i used almost
500m tokens on the ruby quest alone. 2 billion is not nearly enough for a
limit"* — on the first live try of the stage-2 machine, worked inline; the
ruling and the incident are recorded in the space note
`notes/note-20261204T0211Z-stage2-shakedown-model-flip-and-create-500.md`).
**Decision:** ONE column's type, carried identically in three places —
`artifacts/schema.sql` (this file's law), the migration
`config/db/migrate/20261204020000_widen_quests_token_budget_to_bigint.rb`
(raw SQL, honest up AND down), and `DESIGN.md`'s ERD and column table —
so the migration fidelity harness stays byte-identical.
(1) `quests.token_budget` is `bigint` (int8, ceiling
9,223,372,036,854,775,807); its CHECK (`>= 0`) is unchanged. The ceiling
that surfaced the ruling was live, not theoretical: the Ruby quest's own
ledger stands at ~500M tokens for ONE quest, and `POST /quests → 500`
(`PG::NumericValueOutOfRange: integer out of range` at the INSERT,
2026-12-03 19:02:54) was the operator typing past the int4 wall.
(2) `quests.web_call_budget` STAYS `integer`: the SR-02 default is 1,400
calls and the int4 ceiling is not a wall anyone has met — widening it
would be symmetry, not need.
(3) The ACTION layer's budget ceilings are read from the LIVE catalog,
never a Ruby list (the `quest_modes` precedent, DR-26): a budget past its
column's ceiling is the teaching 422 — the upper-bound twin of the I17
Part 8 ruling ("a negative budget is the 422's teaching line, never a DB
CHECK 500", judge Finding 8) — on the create door and on the shared
steering override-param law (`ConsoleOverrideParams#validate`). The
form inputs carry the same `max` as a hint; the server is the law.
**Rationale:** the ceiling was a live wall, not a theoretical one — the
Ruby quest's own ledger stands at ~500M tokens for ONE quest, and the
operator met the int4 ceiling on the first try of a fresh quest (the
500 at 19:02:54). A budget column's job is to hold the operator's
number; a 32-bit ceiling on a token budget for a quest engine that
spends hundreds of millions per quest is a bug wearing a type. bigint is
PostgreSQL's own answer (no numeric conversion, no app-side casting, the
SUM guard already speaks it). Reading the ceiling from the catalog
(rather than a Ruby constant) is the `quest_modes` law applied once more:
the schema is the truth and the action layer quotes it, so the next
widening is a migration and a design edit, never a third place to forget.
**Alternatives considered:** (a) `numeric(12,4)` like `spend_budget_usd` —
rejected: tokens are integers, and every consumer compares them with
integer sums from `usage_events`; a numeric would buy nothing and cost a
cast on every read. (b) widen `web_call_budget` too, for symmetry —
rejected: the SR-02 default is 1,400 calls and the int4 ceiling is two
billion; nobody has met it, and a type change without a wall behind it is
noise in the design corpus. (c) a hardcoded `INT8_MAX` in the actions —
rejected: a Ruby list the schema could drift from, exactly the shape
DR-26 retired for `quest_modes`. (d) a `CHECK (token_budget <= N)` with a
sane N (say 10^13) instead of the type as the bound — rejected: the
harness would carry it, but it invents a policy number the operator never
ruled; the type is the honest ceiling and the 422 names it.
**Consequences declared:** every consumer compares or renders the value
and none stores it in an int4 — the SR-03 budget guard (`tokens_used >
quest.token_budget`, a SUM over usage_events, already bigint), the
console's budget gauge, the only-raise resume law — so no reader changes.
The migration's `down` REFUSES to narrow while any quest's budget exceeds
the int4 ceiling (a rollback never clamps an operator's number). The
`design/I01-core-model/artifacts/check-constraints.sh` probes insert small
budgets and are untouched.

## DR-28 — The skeleton is seeded when the briefing records its questions
(`topic_questions` → `ChapterSeed#seed!(resync:)`); the filing clause of five
task-text rows teaches the two-step with the renamed fields; `frontier_file`
resolves the chapter before the entry (the stage-2 live observation on quest
58020251, operator rulings A and B)

**Status:** DECIDED (operator rulings, 2026-12-03 evening, verbatim: *"as i
understood it… the idea was to turn the agenda questions into chapters. so if
we had agenda questions from the briefing, they should have become chapters
right then. 'running a script' is not a viable user experience."* … *"do we
really want claims and evidence being chapter-centric during the build
though?… i kind of think that association shouldn't be built until
synthesis."* — worked inline after the first fresh quest's synthesis failed
and the quest paused; the observation and the rulings are recorded in the
space note
`notes/note-20261204T0317Z-stage2-live-observation-skeleton-and-tool-naming.md`
§3–§4).

**Decision:** (1) The skeleton has a producer. The `topic_questions` tool's
ONE audited write now also calls `Kquest::Queries::ChapterSeed#seed!(resync:
true)` in the same transaction, so one chapter per question exists the moment
the briefing records them (ruling A — "right then", not at a freeze point and
not by a script). `resync:` is revision-aware: the conversation may record its
questions more than once before the agenda freezes (quest 58020251 did, twice
— 10 questions, then 11), so a revised agenda REPLACES the prior seeds — but
only while every chapter is an untouched active seed (`source ~
topic_questions[i]`) that nothing references (no filed entry, no
`chapter_claims` row, no embedding); otherwise the chapters are the operator's
and the call skips (`:operator_owned` / `:referenced`). An identical plan is
`:unchanged` (no churn); an empty plan never deletes. Without the flag the
seeder stays idempotent-only — the backfill script's call is unchanged. The
tool's answer ends with a `skeleton:` line saying what became of the chapters.

(2) Ruling B closes the "attach claims to chapters during work" idea:
`chapter_claims` is synthesis's write (the report's sections cite claims,
`set_by='model'`), never a work-phase tool's; during a fresh build settle's
queue is needs-side only — a need is a question and a chapter is a question,
so the hinge is knowable at posing time (`frontier_file`). No code change: the
decision is recorded so no stage re-opens it; stage 1's "pre-report linker"
deferral is CLOSED by ruling, not by a build. The synthesis-side write is the
vocabulary plan's sibling, not this DR's.

(3) The filing clause — a logged instrument change (DR-24's law) in FIVE
task-text rows (`config/db/seeds.rb`: the shared preamble, settle,
corroborate, explore, survey). The old example read `frontier_file
entry=<K-alias> beside=<chapter position>` and the first fresh quest's settle
followed it literally — a claim with no open entry, a chapter that did not
exist — and was refused ENTRY-CLOSED. The amended clause teaches the two-step
(a hinge question is POSED as an open question first, then that open entry is
filed beside the chapter) and the example carries the renamed fields (`claim=`
/ `chapter_position=`, I05 DR-14). In explore the posing is "on the claim it
bears on" (a need rides a claim — `frontier_add` requires one; the row's own
NEVER-mint-a-claim law, DR-26, is untouched and not restated). The preamble
names no field — the I01 domain-split prompt-text law holds
(`config_rows_test` pins the write-tool names out of every task text;
`frontier_file` stays the plan's own named exception). Survey carried the same
example split across two string literals; the live `tool_config` showed four
rows with it, not three.

(4) `frontier_file` resolves the chapter BEFORE the entry: `unknown-chapter`
and `chapter-retired` precede `entry-closed`. The chapter is the structural
referent; when it is missing that is the first thing wrong — the observation's
compounding cause ii: a model refused ENTRY-CLOSED for a chapter that did not
exist was sent to re-pose a question that had nowhere to file. Every refusal
still precedes the write.

**Rationale:** every stage did what it said and the gap between them was
invisible until a fresh quest ran. The seeder was a backfill under stage 1's
"inline, zero behaviour change" posture; ENTRY 2's settle was tested against
the one fixture that HAD chapters (the hand-seeded truth quest, seeded after
its synthesis); stage 3 presumes chapters exist. For a fresh quest the runner
goes decompose → settle in one second, so settle's queue was 0 by construction
— the question was never declared as a chapter. Seeding at the
`topic_questions` write is the earliest moment the questions exist (the
Frontier page shows the skeleton DURING the briefing), and revision-awareness
is what makes it safe: `agenda_staged?` flips on the first role-agenda SOURCE,
before any question exists, and the agenda's freeze is the operator session's
end — a one-shot hook at either seam would have left a stale 10-chapter
skeleton on a quest that recorded 11. The refusal order and the example were
compounding causes of the same lost hinge judgment (K111 happened in the
model's reasoning and survived only as transcript text and flag I-1); the
field names were the third (I05 DR-14).

**Alternatives considered:** (a) seed at the `agenda_staged` flip — rejected:
the flip precedes the questions and the briefing may revise. (b) seed at the
agenda's freeze (the operator session's end) — rejected: the skeleton is
invisible during the briefing, and the hook rides a session-end seam rather
than the write that produces the questions. (c) an optional `chapter_position`
on `frontier_add` so posing-and-filing is one call — NOT taken: needs-side
only, so consistent with ruling B, but it is a tool-surface change the
operator has not ruled (the note marks it the operator's call). (d) a
pre-report claim linker writing `chapter_claims` during work — WITHDRAWN by
ruling B. (e) fix only the refusal order and leave the example — rejected: the
example itself taught the wrong one-step, and the rows would be amended twice
(once with the old names, again after the vocabulary plan). (f) deleting and
re-inserting the seeds on every re-record — rejected: the `:unchanged` /
`:operator_owned` / `:referenced` guards keep the operator's and the graph's
work, and chapter ids stay stable on an identical agenda.

**Consequences declared:** `test/queries/chapter_seed_test.rb` pins the
re-sync contract (replace untouched seeds; never an operator-owned or
referenced chapter; unchanged on an identical plan; never delete on an empty
plan; idempotent-only without the flag); `test/tools/topic_questions_test.rb`
pins the same-write seed, the re-seed, the unchanged case and the
operator-owned skip; `test/tools/frontier_file_test.rb` pins the
chapter-before-entry order. Quest 58020251 (briefed before this change) has NO
skeleton — the idempotent backfill script
`script/seed_chapters_from_topic_questions.rb` remains for it and for the old
fixtures; running it on the live DB is the operator's call. Stage 3's editing
contract, now load-bearing: an operator-edited chapter sets `source` to
`operator` so the briefing's re-sync can never replace it. The amended rows
reach a model at its NEXT session start and only after `hanami db seed
--skip-test-db` re-seeds `tool_config` (the rows are delete + insert); the
seeds' key census is unchanged (38). The tool-surface vocabulary plan still
owns every other field name (I05 DR-14 takes only `frontier_file`).

## DR-29 — The decompose gate counts every staged source, and the report-mode build loops before the hand-off (the second fresh quest's premature synthesis, operator ruling 2026-12-04)

**Status:** DECIDED (operator, 2026-12-04, verbatim on the diagnosis: *"agreed on a,b,c,d. here's what i'd like to do -- i'd like to do the minimum necessary to get the crypto quest running in a looped decompose pattern so that it can run over night and i can go to bed. then, i'd like to do a,b,c,d properly and fix the chapter 4 title bug"* — worked inline the same night; the diagnosis is the space note
`notes/note-20261204T0855Z-crypto-quest-premature-synthesis-diagnosis.md`).

**Rationale:** Quest `b43fa9be` (the second fresh quest on the stage-2 machine, the first on DR-28's cut) reached `synthesis` after **1m43s of zero-write `settle`** with the skeleton present. Four causes, each verified (note §3): (i) `SettleQueue`'s two joins — `frontier_entries.chapter_id` and `chapter_claims` — are empty by construction on a fresh quest (nothing files decompose's needs; `chapter_claims` is synthesis's by ruling B), so the derived queue had no producer; (ii) no prompt lists the skeleton and no read tool enumerates the open frontier, so the one phase that could file could not see a single need; (iii) the hand-off row `decompose → settle` on `quest_mode = report` carried no condition but the mode, so the build was ONE "one or two directions" round — three of six chapters had zero claims; (iv) coverage was not a queue side. Underlying (iii): `v_unmined_sources` still carried the pre-amendment filter `s.role = 'citable'` and read `decompose_remaining = 0` with 15 of 27 staged sources untouched, so the counter the legacy repeat row reads was blind. The stop-side philosophy (the map is never owed) had no start side.

**Decision:** This DR lands the two instruments the overnight loop needs; the rest of the note's §9 cut — (a) the skeleton shown to every work phase, (b) `frontier_add` filing in one call + the unfiled map listed for `settle`, (d) the coverage-gated hand-off proper — follows as its own change.
1. **The view.** `v_unmined_sources` counts every staged source: `WHERE s.role IN ('citable', 'agenda')` — role is provenance (the R-003 amendment), never a citation permission; the decompose task text already teaches "Already-staged sources (ANY role) are citable NOW". Migration `20261204090000_widen_v_unmined_sources_to_every_staged_role` (up widens; down restores the pre-amendment filter — honest, no data touched). The design `schema.sql` carries the same predicate and comment.
2. **The row.** `decompose phase_complete quest_mode = report AND v_decompose_remaining > 0 → decompose (counter-exit)` — ONE new row, ordinal 16, directly ABOVE the report hand-off (the I21 row is byte-identical; the census's base rows are untouched). In report mode the hand-off to `settle` is reached only at `v_decompose_remaining = 0`; while any staged source is unmined the decompose round REPEATS. It names report ONLY — the depth, breadth and library hand-offs are unchanged (their kinds work the whole map). No zeros clause (the boundary's sweep owns the zeros for `decompose`; I21's law for new rows). It reuses the `counter-exit` label — it IS the counter's exit; no CHECK change. Seeds `transitions.tsv` is the law source (47 → 48 rows); the design TSV `design/I06-quest-process/artifacts/transitions.tsv` is unchanged, as I19–I21 left it.

**Alternatives considered:** rejected — Re-roling the live quest's agenda sources to `citable` (one UPDATE, no code) — `PhaseRunner#agenda_staged?` reads `role = 'agenda'`, so the briefing hand-off's own guard would have broken; and it hid the defect instead of fixing it. Editing the hand-off row's guard in place — breaks the census's byte-identical base rows and the I20/I21 tests that find the row by its exact guard. Gating on `v_frontier_open = 0` — decompose OPENS needs, never closes them: an infinite loop. Letting the legacy counter-exit do the looping with no new row — impossible: the unconditional hand-off sits above it.

**Consequences declared:** `test/db/transition_reorder_census_test.rb`: the row is the NINTH declared new row (the one that can fire for a base mode — the census admits exactly its guard), 48 rows, wildcards at ordinals 42..48, a new test pins its position directly above the report hand-off. `test/db/seed_contract_test.rb` and `test/slices/quest_test.rb`: 48 / 41 / 42. `test/orchestrator/phase_runner_test.rb` and `test/orchestrator/corroborate_phase_test.rb`: the I21 tests that pinned "hands off EVEN WHILE SOURCES REMAIN UNMINED" are re-stated — repeat while unmined, hand off at zero (both halves proven). `test/integration/briefing_exchange_test.rb`: the rig sets aside the FIVE-row hand-off family and mines the staged primer on the scripted round's behalf (the legacy arc's counter would otherwise loop decompose forever — the rig's own comment says why). `test/db/explore_survey_schema_test.rb`: the I21 down keeps 40 (39 + this row). NEW `test/db/unmined_sources_view_test.rb`: agenda and citable count alike, mining drops the count, the down restores the filter. Serial **1512 / 9549 / 0 / 0 / 0**. Live: the operator runs `hanami db migrate` + `hanami db seed --skip-test-db` on dev; no restart (no Ruby change — the runner re-reads transitions at every boundary, the view is the DB's). **Known limit, declared:** "every staged source has ≥1 evidence row" is a proxy for coverage, not coverage — a chapter can be touched by one anchor and still be unanswered; the note's (d) replaces the predicate with the skeleton's own. The loop's backstops are the phase cap and the budget (wildcards → `synthesis`).

## DR-30 — Ruling B amended (B′): the builder records two production-time facts — `claims.built_for_chapter_id` (β) and `chapter_builds` (γ); the design DDL gains the stage-1 chapter objects (operator ruling 2026-12-04)

**Status:** DECIDED (operator, 2026-12-04, verbatim: *"i do think we should amend the B ruling and actually do all three options: α, β, and γ. we can leave the existing quests in their current state until all of this lands."* — on the proposal to amend ruling B; and on the coverage combinator, *"agree"* — a chapter is built iff ANY of the four signals. Ruling B verbatim, 2026-12-03: *"do we really want claims and evidence being chapter-centric during the build though? usually we have a whole topic to cover and claims/evidence might be relevant to several chapters. further, we might not even know about those relationships until the analysis phase… i kind of think that association shouldn't be built until synthesis."*)

**Rationale:** Ruling B keeps its subject — the chapter↔claim ASSOCIATION (`chapter_claims`) is analysis-time and synthesis's. But two PRODUCTION-TIME facts only the builder witnesses were left with no owner, and the record showed the cost: on both fresh quests (`58020251`, `b43fa9be`) the skeleton had NO shape during the build (`chapter_claims` = 0 by construction; the queue's two joins empty; `settle` made zero writes in four sessions), the hand-off fired with three of six chapters carrying zero claims, and a needs-only "untouched" rule would loop a fully-answered chapter to the phase cap. Which question a claim was minted for (β) and which questions a round worked (γ) are the builder's to record — provenance, never the association.

**Decision:**
1. **β — `claims.built_for_chapter_id`** (uuid NULL; `fk_claims_built_for_chapter` composite → `chapters(id, quest_id)`; the partial index `idx_claims_built_for_chapter`). Written ONLY by `claim_add chapter_position=<N>` (optional; the chapter resolved and validated BEFORE the dedup probe and the insert — `unknown-chapter`, then `chapter-retired`); omitted → NULL, byte-identical to before. Rendered by `node_get` (`built for ch.N "<title>"`). NEVER the association: nothing writes `chapter_claims` during the build.
2. **γ — `chapter_builds`** `{id, user_id, quest_id, chapter_id, phase_id, note NOT NULL, created_at}`; `uq_chapter_builds_chapter_phase` (one declaration per chapter per PHASE — a round's re-declaration is idempotent-legal, the note NOT rewritten; the append-only history is per round); `ck_chapter_builds_note`; composite FKs to chapters and phases; `fk_chapter_builds_quest` pins tenancy. Written ONLY by the tool `chapter_build chapter_position=<N> note=<one sentence>` = "this round worked question N" — a K36 process note, appended, never overwritten. A declared chapter is BUILT for the gate even when the round minted nothing (the note says so).
3. **The design DDL carries the stage-1 chapter objects** (this file's `artifacts/schema.sql`): `chapters`, `chapter_claims` — verbatim from migration `20261202040000_add_chapters.rb` (stage 1 never wrote them here) — the `claims` column + composite FK + partial index, `chapter_builds`, AND `frontier_entries`'s chapter adjacency (`chapter_id` / `chapter_set_by` / `chapter_reason`, their two CHECKs and `fk_frontier_entries_chapter` — verbatim from `20261202040000` / `20261202050000`): the plan's delta declared `fk_frontier_entries_chapter` RESOLVED by this entry, which is true only with those columns. `chapters` precedes `claims` (the FK), `chapter_claims` / `chapter_builds` follow it. **Measured** (the fidelity harness, dry-run before the freeze): side A APPLIES; the mismatch set is **130 lines** (136 before), sha256 `fab0b82b3d09befb…` — exactly SIX lines resolved (the three `frontier_entries` chapter columns, their two CHECKs, `fk_frontier_entries_chapter`) and NO new line; `> constraint|emb_bge_m3_1024|fk_emb_bge_m3_1024_chapter|…` does NOT resolve (side A's `emb_bge_m3_1024` has no `chapter_id` — I03's design file, out of bounds; BACKLOG reconciliation). `law_tables` is NOT extended. The plan's "exactly the two fk lines" is an erratum corrected by the measurement (P23: a count comes from a command).
4. **ONE reader — `Kquest::Queries::ChapterCoverage`**: `signals` (the four per chapter), `unbuilt` / `count` (the predicate: ACTIVE chapters with none — the NEXT entry's gate reads it and may not re-derive it), `effective_links` (`chapter_claims ∪ built_for`, the link wins — no double count). `ChapterMap#map` and `ClaimGrade#by_chapter` read `effective_links`, so the Frontier page's per-chapter line shows the claims DURING the build; `ChapterSeed#referenced?` returns true for a `chapter_builds` row or a `built_for` claim (a revised agenda cannot replace a chapter the build worked). `chapter_build`'s answer ends with the coverage reading (`built: yes — declared ×N · built-for claims ×N · filed needs ×N · chapter_claims links ×N`).
5. **Migration** `20261205010000_add_build_provenance` — raw-SQL `up` AND honest `down` (both objects new; backfills nothing; drops in FK order); `config/db/structure.sql` regenerated under the TEST template law (I11). The live `kquest_development` is never touched by a lane — the operator's dev `db prepare` + `bin/dev` restart is the post-landing step.

**Alternatives considered:** rejected — writing `chapter_claims` during the build (ruling B's subject; the operator kept it synthesis's). A `built_for` that survives a link (double-counting a claim under two chapters): the link is the analysis verdict and wins. One declaration per chapter per QUEST: a multi-round build re-works chapters — the history must be per round. A DB view for the effective association: the predicate is a query object, not a law view; `law_tables` untouched. Carrying only `chapters` + `chapter_claims` into the design (the plan's literal list): measured — resolves NOTHING (the two fk lines need the referencing columns too).

**Consequences declared:** I01's `check-ddl.sh` / `check-constraints.sh` / `check-coverage.sh` PASS against the amended design (the ERD gains the three entities); the I03–I08 `check-coverage.sh` tripwires RED in-lane on the I01 (and I05) drift lines (GREEN on the integrated tree is the driver's post-integrate step). NEW tests: `test/db/build_provenance_schema_test.rb`, `test/tools/claim_add_chapter_test.rb`, `test/tools/chapter_build_test.rb`, `test/tools/node_get_built_for_test.rb`, `test/queries/chapter_coverage_test.rb`, `test/queries/chapter_seed_referenced_test.rb`. The truth quest's numbers are UNCHANGED (every linked claim already counts). The two paused quests are never touched (operator ruling).

## DR-31 — The coverage-gated hand-off: the build loops until every question has been worked (`v_unbuilt_chapters`, the skeleton's own predicate, OR over the four signals) — DR-29's proxy superseded, the row kept (operator rulings (2) and (3), 2026-12-04)

**Status:** DECIDED (operator, 2026-12-04, verbatim — on the coverage combinator: *"i do think we should amend the B ruling and actually do all three options: α, β, and γ. we can leave the existing quests in their current state until all of this lands."*; the combinator is **OR** — a chapter is built iff ANY of {a `chapter_builds` declaration, a `built_for` claim, a filed need, a `chapter_claims` link} — *"agree"*; on *depth gets the coverage loop; breadth/library don't* — *"agree"* — their terminus is the budget; `survey` reads the unfiled map regardless. Worked as I26 `coverage-gate`, ENTRY 3 of `notes/plan-20261204T213039Z-skeleton-driven-build.md`.)

**Rationale:** DR-29 declared its own limit: *"every staged source has ≥1 evidence row" is a proxy for coverage, not coverage — a chapter can be touched by one anchor and still be unanswered; the note's (d) replaces the predicate with the skeleton's own.* On the crypto quest the proxy read 0 with three of six questions never worked, because nothing in the build carried a chapter. Ruling B′ (DR-30) gave the builder two production-time facts to leave on the skeleton (β the claim's `built_for_chapter_id`, γ the `chapter_builds` declaration), α filing was always production-time, and `chapter_claims` is synthesis's — four signals, and ONE reader (`Kquest::Queries::ChapterCoverage`, landed by I25). What remained was the gate: the hand-off `decompose → settle` / `→ corroborate` still consulted only the mode and the unmined counter, so a report quest reached `settle` with unbuilt questions and a depth quest reached `corroborate` after one agenda round. The knowledge-graph quest's shape (no skeleton until the backfill) must never loop: a quest with NO chapters reads zero.

**Decision:**
1. **The predicate is the ONE reader's, never re-derived.** `v_unbuilt_chapters` = `ChapterCoverage#count(quest_id:)` — the ACTIVE chapters with none of the four signals (position order via `unbuilt`). `lib/kquest/queries/chapter_coverage.rb` is byte-identical to the bytes I25 landed (read-only for this entry). A `further_work` / `retired` chapter is never unbuilt; a quest with no chapters reads 0 (declared — the pre-backfill shape hands off, it does not loop).
2. **The guard variable** is one `when` in `GuardValues#value` (`lib/kquest/orchestrator/phase_runner.rb`) plus its reader, the `v_settle_queue` pattern: `when "v_unbuilt_chapters" then unbuilt_chapters`, where `unbuilt_chapters` calls the ONE reader. `evaluate_guard` / `evaluate_clause` / `evaluate_transition` / `fire_transition` / `enter_phase!` are untouched — the guard evaluator stays AND-of-ORs with no parentheses, and `quest_mode = <mode> AND v_unbuilt_chapters > 0` is expressible in it.
3. **The rows (ruling (3))** in `config/db/seeds/transitions.tsv` (the law source — 48 → **50** rows; the `any-*` block moves ordinals 42..48 → 44..50): `decompose | phase_complete | quest_mode = report AND v_unbuilt_chapters > 0 | decompose | counter-exit` at **ordinal 16**, directly above the report hand-off (now 17) and BELOW DR-29's unmined row, which STAYS at ordinal 15; and `… quest_mode = depth AND v_unbuilt_chapters > 0 …` at **ordinal 18**, directly above the depth hand-off (now 19). Every base row is byte-identical in its relative order. No zeros clause (the boundary's sweep owns the zeros for `decompose` — I21's law); `counter-exit` is reused (it IS a counter's exit — no CHECK change). **The order against DR-29's row is immaterial, proven:** both repeat rows fire `→ decompose (counter-exit)`, so whichever a state reaches first, the outcome is the same — repeat while unbuilt OR unmined, hand off when both are zero. **Depth's loop is coverage-only** (declared): DR-29's unmined row names report alone and is untouched, so a depth quest with every chapter built hands off to `corroborate` even with unmined sources — exactly as before this DR. **Breadth and library have NO coverage row** — their hand-offs (ordinals 20, 21) are byte-identical and fire unchanged with unbuilt chapters (their terminus is the budget; the I21 battery is untouched).
4. **The prompt.** `PhaseContract#boundary_state` for `decompose` renders `UNBUILT CHAPTERS (N): <position> "<title>", …` after the `UNMINED:` line — the SAME reader's `unbuilt` list, position order, capped at a fixed 12 with the honest `(+N more)` (the listing caps, never the count); `UNBUILT CHAPTERS: none` when zero — never silence. Decompose ONLY: no other kind's prompt changes. The decompose task-text row (`config/db/seeds.rb`) gains *"START from the UNBUILT CHAPTERS the boundary state lists"* and the three habits — mark each claim with the chapter it answers (`chapter_position=<N>`), file each need beside the chapter whose answer hinges on it (`frontier_add chapter_position=<N>`), declare the worked chapters at round end (`chapter_build chapter_position=<N> note=<one sentence>`) — a logged instrument change (truth quest K69). The row names NO census write tool (`claim_add` / `evidence_add` / `claim_set`): the domain split's abstraction pin stands — the prompt names the parameter, the registry teaches the name.
5. **No migration, no tool, no schema.** The predicate is a query; the rows are seed data. The live `kquest_development` is never touched by a lane: the rows reach dev when the operator runs `hanami db seed --skip-test-db` (48 → 50 rows; the decompose task-text row moves with it), and `bin/dev` is restarted for the Ruby — operator steps, recorded, never gates.

**Alternatives considered:** rejected — *Editing the hand-off rows' guards in place* (`quest_mode = report AND v_unbuilt_chapters = 0`): breaks the census's byte-identical base rows and every test that finds a hand-off by its exact guard, and hides the repeat behind a hand-off row. *One combined row* (`quest_mode = report OR quest_mode = depth AND v_unbuilt_chapters > 0` — expressible in the AND-of-ORs form, sitting above both hand-offs): the same outcome, but the plan ruled TWO rows each directly above its own hand-off — a row per mode keeps every hand-off adjacent to its own repeat, the way DR-29's is, and keeps the census's declared set one row per mode. *Placing the report row ABOVE DR-29's*: equivalent by Decision 3 (both fire → decompose); keeping DR-29's at 15 leaves the backstop first in the table, where the record can find it. *A coverage row for breadth and library*: ruled out by the operator (ruling (3)) — their kinds work the whole map under a budget. *A DB view or a column for the predicate*: a view or a column is a schema change this entry does not need — the ONE reader is a query object (DR-30). *Naming `claim_add chapter_position=` in the prompt text*: the domain split's no-migration law (prompt text abstract of the tool surface) — the row names the parameter. *A config row for the listing cap*: the decompose prompt's assembly would newly require a `tool_config` key; a fixed cap (like `FRONTIER TOP`'s 5) keeps the prompt's dependencies unchanged.

**Consequences declared:** `test/db/transition_reorder_census_test.rb`: the two rows are the TENTH and ELEVENTH declared new rows (both CAN fire for a base mode — the census admits exactly their guards beside DR-29's), 50 rows, wildcards at ordinals 44..50, DR-29's repeat now two above the report hand-off with the coverage repeat between. `test/db/seed_contract_test.rb` and `test/slices/quest_test.rb`: 50 / 43 / 44. `test/db/explore_survey_schema_test.rb`: the I21 down keeps 42 (39 + DR-29's + these two). `test/integration/briefing_exchange_test.rb`: the rig's `quest_mode =%` hand-off family is SEVEN rows (the count is the five-minute-hang tripwire — a new such row fails the count loudly before the worker starts); the rig runs under breadth with the family set aside, so neither coverage row can fire there (the rig mints evidence, not a claim — the plan's "leave the fixture chapter built" premise is moot; the prototype proved no hang). NEW tests: `test/db/coverage_rows_test.rb` (the rows, the guard variable, the order's immateriality), `test/orchestrator/coverage_gate_test.rb` (the hand-off both ways on the real runner — the four signals each alone, built-but-unmined, depth, breadth/library unchanged, retired, no chapters, the phase-cap backstop), `test/orchestrator/unbuilt_chapters_line_test.rb` (the line, its cap, zero-delta, the three habits, the abstraction pin). The DR-29 re-stated tests in `phase_runner_test.rb` / `corroborate_phase_test.rb` are byte-identical: their fixtures carry no skeleton, so the coverage rows are guard-false and "repeat while unmined, hand off at zero" still holds. The I02–I08 `check-coverage.sh` tripwires are RED in-lane on this file alone (measured: 7 checkers × 1 `M` line); GREEN on the integrated tree is the judge's post-integrate step. The I06 design TSV copy (`design/I06-quest-process/artifacts/transitions.tsv`, 27 rows) is UNCHANGED, as I19–I21 and DR-29 left it: it predates the mode rows entirely, the I06 `check-coverage.sh` does not pin it against the seeds (it reads it for config-key parity only), and the seeds are the law source. **The record at a date (read-only, 2026-12-05, under this predicate):** the crypto quest `b43fa9be` reads `UNBUILT CHAPTERS (6)` — six active chapters, zero declarations, zero built-for claims, zero filed needs, zero links — so a re-open onto the builder loops decompose until the build works them (the operator's post-landing step, after the DR-29 overlay's retirement; the chapter-4 title resync was run by the operator on 2026-12-05, read-only confirmed: the title is whole, 0 declarations); the knowledge-graph quest `58020251` has no skeleton and reads 0; the truth quest reads 0. The loop's backstops are unchanged: the phase cap and the budget (the wildcards → `synthesis`).

## DR-32 — The `remediate` phase kind: the three-zeros refusal routes to a bounded remediate round and returns to a NEW round of the refused kind (the stop-loud becomes the cap's fallback) — I30 `remediate`, operator rulings 2026-12-05

**Status:** DECIDED (operator, 2026-12-05, verbatim — *"every time we've previously hit a three zeroes violation, all I do is open a recovery session and ask the agent to fix it. we don't have to pause the whole quest for this, we can just automate the step i always take anyway."*; *"preferably it clears the violation by referencing the unreferenced, un-bare-ing the bare, and fixing whatever the third one is. but we should also give it the ability to fix errors that may have occurred."*; the five rulings — **"1. remediate 2. cap before stop-loud should be 4 consecutive remediate rounds 3. return should be a new round of the refused kind 4. should be end-and-route 5. finishers cap riding to 128 yes"** (4 and 5 are the turn-cap entry's). Amended in-seat by the driver on the route's family (`notes/escalation-20261205T1357Z-i30-route-reaches-the-finishers.md`): the route row is `any-phase`, so the FINISHERS route too. Worked as I30 `remediate`, ENTRY 2 of `notes/plan-20261205T0842Z-suite-remediate-wall.md`.)

**Rationale:** The knowledge-graph quest's `decompose r2` was cut by the turn cap mid-anchoring with nine unanchored claims (K42–K50); the boundary's three-zeros sweep read `bare=0 unreferenced=9 dual_arm=0`, refused, and `graph_invalid → stopped` — the operator would have opened a repair session by hand (`notes/note-20261205T0700Z-kg-quest-reopen-onto-decompose.md`). The sweep runs BEFORE the transition table for every kind outside `ZEROS_EXEMPT_KINDS` (`settle corroborate explore survey`), so decompose, the legacy kinds AND the finishers all halted on a routine graph-hygiene condition. The operator's manual step is ONE bounded session over the full operator surface that fixes the zeros and whatever else is broken; automating it as a phase KIND needs no tool, no surface and no stop-rule change — only a kind, two guard values, seven transition rows and a task text.

**Decision:**
1. **The eleventh kind.** `remediate` joins `ck_phases_kind` (last, after `survey`) and the transition CHECKs' from/to legs and exit enum (`graph-remediate`, `remediated-return`) in ONE migration (`20261205140000_add_remediate_phase_kind.rb`, the I19–I21 shape); its `down` is honest — it RAISES on a `remediate` phase row (atomic, before any DDL), removes exactly its own seven seeded rows (every one cites `design-law (I01/DR-32)`), and RAISES on an operator-authored row on the new legs. The design DDL (`artifacts/schema.sql`) moves with it. `remediate` joins BOTH wildcard lists of `PhaseRunner::WILDCARDS` (`any-phase`, `any-work-phase`) — a work phase (the budget, phase-cap and retry backstops route from it), never a finisher. `ZEROS_EXEMPT_KINDS` is byte-unchanged: remediate is NOT exempt — its own boundary is swept, and the in-session turn-end remediation (`terminal_remediation`, cap `phase.repair_teach_cap`) applies to it like every non-exempt kind.
2. **Routing is DATA, and the stop-loud becomes the cap's fallback.** Seven rows in `config/db/seeds/transitions.tsv` (50 → **57**): six return rows `remediate | phase_complete | resumes_kind = <kind> | <kind> | remediated-return` at ordinals 44..49 for the six non-exempt kinds; and the route row `any-phase | graph_invalid | v_remediate_streak < quest.remediate_max_rounds | remediate | graph-remediate` at **ordinal 50**, directly ABOVE the byte-unchanged stop-loud row (now 51). **Amendment to I06 §3's law (driver ruling 2026-12-05T13:57Z):** `graph_invalid` stop-loud — "the ONE stop that cannot route" — is now the FALLBACK when the consecutive-round streak reaches the cap; row 45 is byte-unchanged and still first-match-reachable. The route row's family is `any-phase` because `graph_invalid` has exactly ONE firing site in non-test code — the sweep at `evaluate_boundary` step (1), which runs only for non-exempt kinds — so on that event `any-phase` means exactly "any non-exempt kind's boundary with zeros red": decompose, the legacy kinds AND the finishers route (the plan's literal `any-work-phase` token was an authoring defect — it contradicted the sentence it sits in, the objective, item 4's six return rows and item 7's twins). **Loud-but-routed holds for every routed kind (the drain precedent):** `fire_event` → `fire_stop!` writes the four parts — the stderr line, the `result.stop` marker on the REFUSED phase row (`route: graph-remediate`), the `quest.stop` publish, the `assurance_alert` (`boundary_crossing`, `rule_id: graph_invalid`) — and then the ordinary dispatch mints the round; the quest stays `active`, no lifecycle row is written, the refused row stays `complete` with its marker (the carried-stop-marker provenance rides the remediate prompt). The console's stop-loud menu keys on the `stopped` STATE (`console_menus.rb`), so a routed quest shows no stop-loud menu — the menu law is untouched.
3. **The cap (ruling 2): four CONSECUTIVE rounds.** `v_remediate_streak` = the number of trailing `remediate` rows in the quest's phase sequence (the runner's own `latest_phase` order — created_at, round_no — walked from the newest): 0 right after a refused work phase, n after n refused remediate rounds, reset by any other kind. `quest.remediate_max_rounds` resolves through `GuardValues#config_value` (quest-local `process_config` first), is seeded at **4** in `config/db/seeds.rb` (the I15 orchestrator rows' hash — `verification.spot_check_n` / `assurance.poll_interval_s` precedent; NOT a stop-rules row: a stop rule is swept and `rule_value` has no arm for it), and the code fallback `GuardValues::REMEDIATE_MAX_ROUNDS_DEFAULT = 4` carries the ruled cap when no row exists (the `phase.repair_teach_cap` / `descent.drain_rounds_max` precedent; a test pins the two agree). The fifth refusal in a row reads `4 < 4` false and falls to row 51 → `stopped` → the operator's repair session remains the escalation.
4. **The return (ruling 3): a NEW round of the refused kind, through the gate's own value.** `resumes_kind` is a guard value: the boundary phase's kind when it is a refused work phase, else the `result.resumes_kind` the remediate row's mint wrote (the chain keeps the ORIGINAL refused kind, never `remediate`). `enter_phase!` writes it at the mint when the target is `remediate` — through the SAME `GuardValues#resumes_kind` the return rows read, so the mint and the gate cannot disagree. The new round is `count + 1` by the landed law, so at ITS boundary the refused kind's own rows decide (decompose: DR-29's row 15 / DR-31's row 16 loop, row 17 hands off; synthesis: the bound-report requirement; verification: `verification_clean`) — exactly what the manual end-and-resume does. A remediate row with no refused kind (an operator re-open onto `remediate` — the door reads the live catalog and is untouched) matches no return row → the loud fallback pause, unchanged.
5. **The round's prompt** — the four-part assembly, nothing else: (a) `phase_task_text.remediate` (a logged instrument — truth quest K69) teaches the three fixes in the tools' own words (`texts.rb`'s `UNREFERENCED_NOTE` / `BARE_NOTE`): *unreferenced* → `evidence_add` with a reading you have READ that supports the claim (derived claims too — every claim carries ≥ 1 evidence node), NEVER a reading that does not support it; *bare* → ONE of a typed terminal (`claim_set`), a `derives_from` edge (`edge_add`), an open frontier entry (`frontier_add`); *dual-arm* → TERMINATES or DERIVES, decide — the surface clears the terminal arm (`claim_set terminal=null`) and carries no edge-removal tool, so a claim that should TERMINATE keeps its terminal and the round reports the edge it could not remove; plus FIX WHAT YOU FIND (a wrong terminal, a mis-derived edge, a duplicate, a mis-cited reading) and a closing text REPAIR SUMMARY (what changed, claim by claim, why; then what could not be fixed and why); (b) no overlay unless a quest configures one; (c) the status surface with the DEMANDING zero-laws line; (d) the boundary state's `VIOLATIONS` block — each zero's claims by K-name (quest_seq), the counts the STATUS line's own (`StatusSnapshot#zero_violations` reads the same three datasets the counts read — ONE definition of the zeros' membership), capped at 12 per zero with the honest `(+N more)` (the UNBUILT CHAPTERS shape), `none` at zero — plus `RESUMES: <kind>` (`RESUMES: none — …` for a kindless row) and the carried stop markers. No other kind's prompt changes.
6. **No tool, no surface, no stop-rule change.** `OPERATOR_SURFACE` (25 registered tools) is byte-unchanged — the full surface is already what every autonomous session gets; `lib/kquest/tools/**`, `lib/kquest/engine/**`, the stop-rules TSV, the repair-session doors, the resume doors and the I06 design TSV copy are untouched. The reopen door is untouched (it reads the live catalog, so `remediate` is re-openable by construction — a kindless round, Decision 4).

**Alternatives considered:** rejected — *A route row on `any-work-phase`* (the plan's literal): dead return rows for the two finishers and the finishers still stopping on the hygiene condition the entry exists to fix — ruled an authoring defect (driver, 2026-12-05T13:57Z). *A stop-rules row for the cap*: every `stop_rules` row is swept by `collect_stop_crossings`, whose `rule_value` has no arm for a non-SR id — a cap is not a stop rule. *A `phases` column or a view for the streak*: a schema change the entry does not need; the streak is the sequence's own shape. *Encoding the refused kind in the runner*: the table is first-match DATA (P-PRIO); the mint writes a VALUE the guard reads. *An edge-removal tool for dual-arm claims*: a tool/surface change outside this entry — the prompt teaches what the surface can do and the round reports what it cannot; the cap escalates the rest. *A remediate-specific listing in the prompt's part 4 for every kind*: zero-delta — only `remediate`'s prompt changes.

**Consequences declared:** the live `kquest_development` is never touched by a lane: the operator runs `hanami db migrate` (33 migrations), `hanami db seed --skip-test-db` ONCE (57 transitions, +2 `tool_config` rows: `phase_task_text.remediate`, `quest.remediate_max_rounds`), restarts `bin/dev`, THEN resumes the knowledge-graph quest (`stopped → active`): its newest row is `decompose r2` complete with the marker → the boundary reads zeros red → `remediate r1` anchors K42–K50 → `decompose r3`. A finisher's zeros-red now routes instead of stopping (DECLARED — the driver's ruling); its new round's own laws are unchanged (the complete guard, the I13 turn-cap classification). Tests: NEW `test/db/remediate_schema_test.rb` (the kind, the legs, the seeded-DB down — 57 → 50, the refusal, the restore + re-derive), NEW `test/orchestrator/remediate_phase_test.rb` (the route from every refuseable kind, the return, the finisher twins through the real runner, the cap, the chain, the streak reset, the cap's three homes, the exempt kinds, the kindless fallback, the backstops, the turn-end teach), NEW `test/orchestrator/remediate_prompt_test.rb` (the assembly, the demanding law, the VIOLATIONS block, RESUMES, the marker, zero-delta, the seed rows); AMENDED `test/db/seed_contract_test.rb` (57 / 49 / the pair at 50–51), `test/db/transition_reorder_census_test.rb` (57; eighteen declared rows; the graph_invalid pair of every base kind), `test/db/explore_survey_schema_test.rb` (the I21 down runs after I30's — the rollback order; eleven kinds), `test/db/coverage_rows_test.rb` (57), `test/slices/quest_test.rb` (57), `test/slices/quest_console_reopen_test.rb` (eleven kinds in the catalog and the teaching line), `test/design/transitions_census_test.rb` (the live extensions), `test/orchestrator/phase_runner_test.rb` and `test/orchestrator/terminal_guard_test.rb` (the zeros-refused boundary now routes). The I06 design TSV copy is UNCHANGED (I19–I21 and DR-29/31's precedent).
