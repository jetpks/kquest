# I02 — cross-quest: DECISIONS

Numbered decision records for the cross-quest design. Status is DECIDED,
OPERATOR-RULING-NEEDED (options + recommendation attached; the artifact
ships the recommendation as working default until ruled), or SUPERSEDED
(record kept for history; the superseding record names the ruling). Every
record names alternatives considered. Structure is machine-checked by
`artifacts/check-coverage.sh`. I01's records are cited as "I01 DR-xx";
bare DR-xx references are this file's.

Grounds-mandated records: cross-quest canonicalization scope (DR-02),
merge-reversibility mechanics (DR-05) — plus records discovered mid-design
(DR-09, DR-13, DR-15).

**Amendment 2026-11-22 (operator ratification
`notes/ratification-20261122T1550-cross-quest.md`)**: DR-01…DR-07 are
SUPERSEDED by DR-16/DR-17 — the hub is demoted to a derived view and
archive-immutability is replaced by the fingerprint mechanism. The records
below are kept verbatim for history.

---

## DR-01 — Canonical hub ownership: per-user rows, global URN identity

**Status:** SUPERSEDED (superseded by DR-16/DR-17 per operator ruling
2026-11-22; table-era record kept for history)
**Decision:** `canonical_claims` rows carry `user_id NOT NULL` exactly like
sources (I01 DR-01 posture): one hub per user, deduped within it by
`uq_canonical_claims_user_text`. The URN is the unsalted content hash of the
canonical text (DR-03), so two users' hubs CAN hold rows with the same URN
(different ids, different membership) — global identity is the URN string,
not a global row. Visibility grants (DR-14) are the only cross-user read
path, exactly as D6 phrases it for sources.
**Rationale:** D6 makes sharing an access layer over owner-scoped rows; a
globally-owned hub table would be the first non-tenant domain table in the
system and would force an authz model before ENTRY 8 exists. Per-user rows
keep the tenancy law uniform (every domain row answers "whose is this"),
while the shared URN keeps "same claim" meaningful across users the moment
a grant makes it visible.
**Alternatives considered:** (a) global canonical claims owned by nobody —
breaks the tenancy law and makes the first merge a global mutation any user
could propose; (b) per-user URNs (salting the hub hash with the owner) —
destroys the cross-user "same text ⇒ same identity" property the sharing
door needs; (c) hub rows only materialized cross-user (single-user quests
keep quest-scoped claims only) — the hub must exist per-user for dedup
WITHIN a user's quests, which is the primary case (lineage, grafts).

## DR-02 — Cross-quest canonicalization scope: exact canonical-text, same-user, near-dup as slot

**Status:** SUPERSEDED (superseded by DR-16/DR-17 per operator ruling
2026-11-22 — the ruling APPROVED option A: exact canonical-text is the
view's derivation, near-dup remains the designated growth slot; carried
into DR-16)
**Decision:** ship exact canonical-text matching, same-user, with near-dup
as the designated slot (working default until ruled): a quest claim merges
with a canonical claim iff their `canonical_text` values are BYTE-EQUAL
(the I01 DR-05 generated normalization — so "exact" is exact-on-normalized:
raw whitespace variants collapse in the core model before the hub ever
sees them). `match_kind='exact'`. Near-duplicates (different wording, similar meaning)
are `match_kind='near_dup'` with a similarity score — the DESIGNATED SLOT:
schema surface exists now, candidate generation lands with the embedding
registry (ENTRY 3, R-036). Merges are same-user only (M-TEN schema law);
cross-user merges are deferred behind visibility grants and need both a
ruling and ENTRY 8 authz.
**Rationale:** exactMatch is the D3 word; the frozen normalizer answers the
"normalized?" question without a second normalization to drift; near-dup
without embeddings would be a hand-rolled similarity nobody validated;
cross-user merges change the trust model (whose operator approves?) and so
are a ruling, not a default.
**Options:**
- **A — exact canonical-text only, same-user (recommended, shipped).**
  Zero false merges; every approved merge is mechanically verifiable; the
  near-dup door is designed but dark until ENTRY 3.
- **B — exact + alias tables (operator-asserted synonyms merge).** More
  recall; introduces human-asserted equivalence with no mechanical check —
  the hub stops being auditable by text equality alone.
- **C — normalized folding beyond DR-05 (casefold, punctuation strip).**
  More dedup yield; silently merges claims whose difference is load-bearing
  ("net of costs" vs "gross of costs" survives, but "US equities" vs
  "global equities" variants would not); violates the exactMatch wording.
- **Cross-user dimension:** defer (recommended — grants + authz first) vs
  allow-now (hub rows become shared objects with two-user consent surfaces
  that do not exist yet).
**Alternatives considered:** the options above ARE the considered
alternatives; the ruled dimensions are matching breadth (exact vs alias vs
folding) and merge scope (same-user vs cross-user).
**Recommendation:** A + cross-user deferred. The failure mode of B/C
(silent identity merge of distinct claims) is the same class DR-03 Option B
was rejected for in I01; the yield question can be revisited with real
embedding scores on record (ENTRY 3 gives the data to rule with).

## DR-03 — Canonical claim URN: unsalted content hash (cashing I01 DR-06's re-addressing promise)

**Status:** SUPERSEDED (superseded by DR-16/DR-17 per operator ruling
2026-11-22; the algorithm is preserved in this record for the ENTRY 3+
materialized-hub era)
**Decision:** `kb:cclaim:` + first 10 base58 chars of
`sha256(utf8(canonical_text))` — no salt. Quest claims keep their
quest-salted URNs forever (I01 DR-06); a merge NEVER rewrites a claim URN.
"The hub re-addresses on merge" is realized as: the canonical row holds the
global identity, and `v_canonical_members` (live approved merge events) is
the address mapping. Uniqueness is per-user on both text and URN.
**Rationale:** at the hub the row IS global-within-owner, so the reason I01
DR-06 salted (two quests may hold the same canonical claim pre-merge)
disappears; an unsalted hash makes "same canonical text ⇒ same hub URN"
true for every user simultaneously — the property cross-user sharing (and
eventual cross-user merges) keys on. Re-writing quest claim URNs on merge
would break every transcript, tool_call, and citation that ever named one
(L8 audit law); membership is immutable bookkeeping instead.
**Worked test vector (normative):** canonical text "Momentum profits
persist after controlling for market beta in the fixture literature." →
`kb:cclaim:CNXkEaVj1Z` (re-derived by seed-i02 self-verification for every
canonical row; the seed run is the executable proof).
**Alternatives considered:** (a) salt with the FIRST member's quest id —
stable but arbitrary (depends on merge order) and not derivable from text
alone; (b) sequential hub ids (cclaim:1, cclaim:2) — not content-addressed,
not cold-boot stable, leaks merge order into identity; (c) rewrite quest
claim URNs on merge — rejected above (audit-breaker).

## DR-04 — Merge event model: one row per lifecycle, propose-only audit in the row

**Status:** SUPERSEDED (superseded by DR-16/DR-17 per operator ruling
2026-11-22; merge_events excised with the table-era hub)
**Decision:** `merge_events` holds ONE row per (quest claim, canonical
claim) lifecycle with the full timeline as columns: state (candidate →
proposed → approved | rejected; approved → reversed), justification
(nonempty, at proposal), proposed_session_id (nullable, quest-pinned),
decided_by/decided_at/decision_note, reversed_by/reversed_at/reversal_note.
Named CHECKs enforce the audit pairings (undecided rows carry no decision;
decided rows must name their operator; reversal needs its own operator and
a nonempty note); `uq_merge_events_active_per_claim` keeps one ACTIVE
lifecycle per quest claim. Forward-only transitions per row are a workflow
law at the merge ops layer (catalog M-TR, ENTRY 5).
**Rationale:** R-019 asks for what/when/which session/justification — a
single self-describing row makes every merge auditable with one SELECT and
keeps "propose-only, operator-approved" as schema law (an approved row
cannot exist without decided_by — the discipline's named example). Separate
proposal/approval/reversal tables would need joins to answer "what happened
here" and would split the state machine across three uniques.
**Alternatives considered:** (a) three event tables (proposals, decisions,
reversals) — more normalized, worse audit story, three constraint surfaces
for one lifecycle; (b) mutable state on the canonical claim side (member
list column) — loses per-member history and makes reversal a rewrite;
(c) separate reversal rows referencing the approved row — append-only
purity, but then "active" membership needs NOT EXISTS logic a partial
unique cannot express, weakening the one-active law.

## DR-05 — Merge-reversibility mechanics: state flip on the row; re-merge is a new row; zero graph mutation

**Status:** SUPERSEDED (superseded by DR-16/DR-17 per operator ruling
2026-11-22; moot under the derived view — there is no membership state to
reverse)
**Decision:** reversal = UPDATE of the event row: approved → reversed, plus
reversed_by/reversed_at/reversal_note (all three required). Membership is
the set of rows with state='approved' (`v_canonical_members`), so a
reversal drops membership WITHOUT deleting history and without touching any
quest claim or canonical row. Re-merging after reversal or rejection is a
NEW candidate row — permitted because only ACTIVE lifetimes are unique.
The canonical claim row survives reversal with empty membership (audit
value; minting history is visible).
**Rationale:** D3 says reversible; the cheapest reversibility that keeps
the audit trail intact is a state flip on the event that caused the
membership. Deleting the event would falsify history (an approval DID
happen); compensating rows (reversal events) weaken the one-active
partial-unique to a query-time convention. No graph data is copied at
merge, so none needs restoring at reversal — reversibility is trivial
BECAUSE merges are pure bookkeeping (DR-07).
**Alternatives considered:** (a) delete the approved event on reversal —
audit hole, exactly what R-019's "merge events" record exists to prevent;
(b) compensating reversal rows — one-active law degrades to a view
convention (rejected in DR-04c); (c) full two-phase merges (staging table,
apply-on-commit) — the staging IS the candidate/proposed states already.

## DR-06 — Terminal reconciliation at approval: adopt-first-member; refuse on type divergence

**Status:** SUPERSEDED (superseded by DR-16/DR-17 per operator ruling
2026-11-22). **Operator ruling text (2026-11-22):** "DR-06 SUPERSEDED BY
OPERATOR RULING: hub identity = (canonical_text, terminal_type).
Exact-text matches with differing types coexist as distinct hub entries;
nothing adopted, nothing refused. Same-text-multiple-types remains a
TRIPWIRE signal (ENTRY 7); adjudication happens in the source quest (hub
is derived — L10). Driver concurrence recorded: refusal mechanics were
table-era thinking, incoherent under a view." — this supersedes the
recommendation (Option A) recorded below.
**Decision:** adopt-first-member terminals with refusal on type divergence
(working default until ruled): the canonical claim's terminal_type/basis
are adopted from its FIRST approved member. A subsequent exact member
whose terminal_type DIVERGES is refused at approval by the merge op
(cross-table law → catalog H-TERM, ENTRY 5/6). Divergent basis wording is
allowed (the type is the load-bearing part).
**Rationale:** two byte-equal claims disagreeing on their TYPED terminal is
strong evidence they are not the same claim (or one terminal is wrong) —
auto-merging would launder the disagreement into the hub silently. But
"refuse" vs "merge-and-flag" is an operator-visible policy about yield vs
safety, and terminals are new enough that no precedent exists.
**Options:**
- **A — refuse on terminal-type divergence (recommended, shipped as the
  catalog rule).** The conflict surfaces to the operator as a rejected
  proposal with the divergence named; nothing silent.
- **B — merge and keep first, flag divergence on the canonical row.** More
  yield; the hub then holds a terminal some members dispute — a
  conflict-ledger entry (I01 conflicts table is quest-scoped; hub-level
  conflicts do not exist yet and would need a home).
- **C — no terminal on canonical claims at all (hub is text+membership
  only).** Simplest; loses the hub's only typed claim about the world and
  the reconciliation question moves to every consumer.
**Recommendation:** A. It composes with the existing refusal-that-teaches
discipline (L5) and keeps the hub mechanically clean; B is the natural
upgrade path if divergence turns out common once real data flows — and the
ENTRY 7 conflict-adjudication work (R-068) would be its home.
**Alternatives considered:** the options above ARE the considered
alternatives; the ruled dimension is the approval behavior on terminal-type
divergence between byte-equal claims.

## DR-07 — Evidence reconciliation: no copies; canonical evidence is a view over members

**Status:** SUPERSEDED (superseded by DR-16/DR-17 per operator ruling
2026-11-22; the principle survives verbatim inside DR-16's view law — the
hub never owns evidence)
**Decision:** merges never touch evidence. A canonical claim's evidence
base is the union of its member quest claims' evidence (via
`v_canonical_members` ⋈ evidence_edges), computed where needed. Hub rows
carry no evidence columns.
**Rationale:** L11 (the graph is the asset) applies to the hub too: copying
evidence would fork the anchoring chain (which quest's evidence row is
authoritative?) and give reversibility a restoration problem (DR-05 relies
on merges being pure bookkeeping). Union-over-members keeps every span's
return address intact and makes cross-quest corroboration a query, not a
migration.
**Alternatives considered:** (a) copy member evidence to hub-owned evidence
rows — no quest to scope them to (evidence is quest-scoped by D3); a
"hub quest" is a reification with one row; (b) re-anchor evidence to the
canonical claim id — breaks the evidence_edges FK shape and the tenancy
law for cross-user members; (c) materialized union table — derived data
(L10 violation) with an invalidation problem.

## DR-08 — Quest lifecycle: audited transition ledger; stopped is resumable, complete is terminal

**Status:** DECIDED
**Decision:** `quest_lifecycle_events` records every quest.state transition
with (from, to, actor, occurred_at); the legal pair set is a named CHECK:
active↔paused, active/paused→complete, active/paused→stopped,
stopped→active, complete/stopped→archived. complete→active is illegal —
continuations are new quests (R-022). The PoC's phase-cap restart
(llm-trading v4: MAX_PHASES stop, relaunch) is why stopped→active exists.
Keeping `quests.state` in sync with the ledger is the lifecycle op's
transaction (catalog Q-SYNC, ENTRY 6); the ledger is the record, not an
enforcement of the column.
**Rationale:** R-022's law needs an auditable state machine, not just the
I01 column CHECK; a transition table with the legal pairs as schema is the
state-diagram-as-law. Resuming a STOPPED quest is a proven operator pattern
(budget exhaustion with work remaining); re-opening a COMPLETE quest never
is (re-synthesis adds report versions; new questions get new quests —
R-022's own sentence).
**Alternatives considered:** (a) no ledger, tool-enforced transitions —
unauditable, and the archive gates lose their home; (b) ledger rows as the
ONLY state (no quests.state column) — requires a join to read state
everywhere and fights the frozen I01 schema; (c) allow complete→active —
contradicts R-022 directly.

## DR-09 — Archive gates: once-only + completed-verification FK pin + frozen counts

**Status:** DECIDED (discovered mid-design)
**Decision:** three schema gates on archive rows: `uq_quest_lifecycle_
archive_once` (partial unique); `fk_quest_lifecycle_verification` — a
composite FK over (phase id, quest id, 'verification', 'complete') using
literal DEFAULT+CHECK columns, so the pinned phase must be a verification
phase in 'complete' state; and `ck_quest_lifecycle_archive_counts_pair` +
nonneg CHECKs pinning claims/evidence/frontier_open counts at freeze (the
drift detector's baseline). Graph-mutation refusal itself is tool-time
(Q-IMM): a pinned-state composite FK on graph rows would make the archive
transition itself unrepresentable (children pin 'active'; the parent UPDATE
to 'archived' orphans them — the mirror of why I01 DR-08 works only for
IMMUTABLE parent values), and triggers are the I01-DR-09-rejected class.
**Rationale:** the working discipline requires proving the schema half with
a named probe: these three are exactly the parts of archive-immutability
that single rows can prove (once-ness, the verification gate, the
fingerprint), each bitten by named probes (X16–X21). The rest is stated as
law, catalogued, and drift-detectable forever via the pinned counts
(queries X1).
**Alternatives considered:** (a) pinned quest_state columns on graph tables
+ composite FK — kills the archive transition (analysis above); (b)
DELETE-from-writable-slot pattern (children FK a slot row deleted on
archive) — same orphan problem in the other direction; (c) archive as
separate frozen-copy tables — duplicates the whole schema per state and
makes "archived" a different database shape; (d) constraint triggers —
rejected mechanism class (I01 DR-09).

## DR-10 — Report versioning: rows about views; standing as a partial-unique flag; bodies content-hashed blobs

**Status:** DECIDED
**Decision:** `report_versions` = the version chain (per-quest dense seq,
synthesis-phase + writer-session lineage with a phase-KIND literal pin,
model, bound state); the body is an object-storage blob at
`reports/<quest>/v<n>.md` with `body_sha256` (D8 placement, matching I01
§6's reservation). The standing-artifact pointer is the `standing` boolean
under a partial unique index (one per quest); supersession never deletes.
Re-synthesis = a new synthesis ROUND (new phases row, new session, new
version, different model) over the same graph.
**Rationale:** L11 — reports are views; the durable asset is the chain of
versions + the graph they project. A standing pointer as a quests column
would be an I01 ALTER for a value derivable from the versions table; the
partial unique keeps "at most one" as schema law while the flip stays a
single-row UPDATE in the finalization transaction (atomic by construction).
Content-hashed bodies give the R-024 hygiene a mechanical check target
(synthesis contexts can be scanned against the hash set).
**Alternatives considered:** (a) standing_report_version_id on quests —
frozen-schema ALTER for derived state; flip becomes a two-table
transaction; (b) ordered-latest convention (max seq = standing) — cannot
express "re-synthesized but NOT promoted" (operator review before standing
flip is the realistic flow); (c) bodies in PG — violates D8 (unbounded).

## DR-11 — Stale-artifact hygiene: synthesis contexts are constructed, never inherited

**Status:** DECIDED
**Decision:** the law: prior report versions NEVER enter a new synthesis
session's context (R-024, the artifact-inheritance defect where v2
restructured v1's report because report.md sat in cwd). Mechanism: the
synthesis tool surface assembles context from exactly three inputs — the
graph (claims/evidence/edges via queries), the corpus (chunks/sources), and
the agenda docs — with NO report-body read affordance at any layer the
session can reach; the finalization/rendering path is the only reader of
report bodies. Superseded versions keep standing=false forever; the flip to
standing happens only at finalization of a BOUND version.
**Rationale:** the PoC fixed this environmentally (move the artifact away
before spawn; "runbook law") — an environmental fix is one forgotten `mv`
from recurrence. The structural kill is removing the READ PATH, not the
file; kquest's tool surface (ENTRY 5) makes that precise: no tool the
synthesis session can call returns report-body bytes. The seed models the
target state (v1 exists, unbound and non-standing; v2 bound and standing;
the chain visible as the stale inventory).
**Alternatives considered:** (a) runbook rule (PoC fix) — proven fragile;
(b) per-session cwd scrubbing at spawn — substrate-level, survives only
until a substrate change; (c) encrypting old bodies — absurd overhead for
an ordering problem.

## DR-12 — Citation binding pass: deterministic index + import manifest + footnote format

**Status:** DECIDED
**Decision:** ordinals are LOCAL and positional: 1..N map to the quest's
citable corpus ordered by (quest_sources.added_at, source_id) — the
citation index; ordinals beyond N are imports, assigned via the import
manifest carried on the synthesis phase's `result.imports` (ordinal, source
URN, origin quest — tool-minted, model-never-sees-hashes). The binding pass
parses `[^n]` tokens from the body, writes one `report_citations` row per
ordinal (uq per version), and renders the footnote block as
`[^n]: <urn> — <title>, <canonical_url>, fetched <YYYY-MM-DD>` (+ an
`[IMPORT from quest <uuid>]` suffix on imported lines). fetched_at = I01
DR-21's fetch-completion timestamp at date granularity — that I01 deferral
is discharged here. Determinism: same body + corpus + manifest ⇒ byte-equal
citations and footnotes (re-derived and asserted in the seed and in
queries B1).
**Rationale:** design-citation-urns (PoC) fixed the model-transcribes-
hashes problem with local ordinals; kquest's addition is making the
ordinal→source mapping itself deterministic and cold-boot stable (the PoC's
C-index was a per-corpus file; ours is a total order on quest_sources) and
giving imports a first-class slot instead of a special case. (added_at,
source_id) is a total order that recomputes identically after any crash
(L7) and never renumbers when sources are added later (append-only).
**Alternatives considered:** (a) order by source URN — stable but
meaningless to humans and re-orders when canonicalization rules change;
(b) order by first use in the body — depends on model output, so binding
would be circular; (c) per-SECTION ordinals — finer locality, more surface
for off-by-one transcription, no evidence of need at report scale;
(d) fetch-time-ordered index — fetched_at is mutable-adjacent (refetches)
and not quest-scoped.

## DR-13 — Import citations: two reference columns, citable-only both, same-user origin

**Status:** DECIDED (discovered mid-design)
**Decision:** `report_citations` carries TWO nullable source references:
`source_id` (in-corpus; conditional citable-only FK WITH the tenancy pin,
identical in shape to evidence's) and `imported_source_id` (import;
citable-only FK over (id, anchorable) WITHOUT a tenancy pin — the new
`uq_sources_id_anchorable` key exists for this). `ck_report_citations_
resource_exactly_one` forces exactly one; imports must carry
`import_source_quest_id`, same-user by composite FK. Unmarked out-of-corpus
citations are refused by the binding pass (tool-time; the schema cannot
see quest_sources membership from the citation row).
**Rationale:** imports are the sanctioned cross-quest (and, via visibility,
cross-tenant) read — the tenancy pin MUST be absent on that arm or bob's
public source could never be cited by alice's report. But dropping the pin
on a single shared column would also drop it for in-corpus citations; two
columns keep each arm exactly as strict as its law requires, and the
exactly-one CHECK keeps the shapes disjoint. Origin stays same-user (I01
§7 posture: lineage is same-user; cross-user graft is the sharing layer's
later problem) — when cross-user origins arrive they ride a ruling + a
relaxed FK, recorded here.
**Alternatives considered:** (a) one source_id column, plain FK, tenancy
dropped everywhere — weakens the law for the 99% in-corpus case;
(b) polymorphic (kind, id) columns without real FKs — rejected mechanism
class (DR-01 pattern); (c) imports as a separate table — splits the
footnote rendering and the binding pass across two tables for one
distinction a CHECK carries fine.

## DR-14 — Visibility: workspaces + one grant mechanism with exactly-one shapes

**Status:** DECIDED
**Decision:** `workspaces` (slug-named, creator) + `workspace_members` many-
to-many; `resource_grants` as the ONE sharing mechanism: exactly one
resource column (source_id XOR canonical_claim_id, each a composite FK that
pins ownership), exactly one grantee (user XOR workspace XOR public flag).
Private = no row. Effective scope per resource = public > workspace >
shared (view `v_resource_visibility`). Future kinds (reports, quests) are
additive columns in the same table with the same exactly-one law.
**Rationale:** R-025 demands one mechanism serving sources now and
canonical claims later — a single table with per-kind nullable FK columns
keeps FK integrity (each column a real reference) while the exactly-one
CHECKs prevent the polymorphic mush of a (kind, id) pair. Workspaces are
the minimal group primitive the "workspace door" names; nothing else in
the system needs to know they exist except the visibility query family.
**Alternatives considered:** (a) per-resource grant tables (source_grants,
canonical_claim_grants, …) — N identical tables, N visibility queries;
(b) a (resource_kind, resource_id) polymorphic column pair — no FK
integrity, the exact shape DR-01-style laws exist to avoid; (c) visibility
SCOPE columns on sources/canonical_claims (ALTERs on frozen tables) for
private/shared/public with a separate grants table for targets — two
mechanisms where one suffices; absence-as-private avoids the ALTER.

## DR-15 — The additive unique keys on frozen I01 tables (amended: three)

**Status:** DECIDED (amended 2026-11-22 per the operator ruling)
**Decision:** `schema-i02.sql` opens with THREE ALTER TABLE … ADD CONSTRAINT
… UNIQUE statements — `sources (id, anchorable)`, `phases (id, quest_id,
kind)`, `phases (id, quest_id, kind, state)` — and nothing else touches I01
tables. As ratified this record named FOUR keys, the fourth being
`claims (id, user_id)`; the amendment DROPS it — its only consumer was the
excised merge_events tenancy pin `fk_merge_events_claim`, and no surviving
law needs it (DR-16). The remaining three are still consumed:
`uq_sources_id_anchorable` by `fk_report_citations_imported_source`, the
phase keys by `fk_report_versions_phase` and
`fk_quest_lifecycle_verification`. These are new unique KEYS (indexes) only:
no columns added, no semantics changed, no I01 file edited; they are the
composite-FK targets this iteration's cross-table pins require (cross-user
citable-only import pin, synthesis-phase lineage
pin, archive verification gate pin). No I01 amendments are proposed by this
iteration.
**Rationale:** the boundary allows ALTERs where a DR justifies them; unique
keys are strictly additive (any query true before is true after) and are
the house pattern for conditional/pinned references (I01 DR-07/DR-08 built
theirs at table-creation time; these tables were frozen before the pins
existed).
**Alternatives considered:** (a) no pins — the covered laws (the import
citable-only pin, Q-VER, R-SEQ's phase-kind lineage) degrade to tool-time
checks;
(b) replica join-key tables — the same indexes plus sync obligations;
(c) propose I01 file amendments to add these keys inline — unnecessary:
ADD CONSTRAINT achieves the target without touching read-only files.

---

## DR-16 — The hub is a derived view: identity includes terminal_type; divergence is a tripwire, never a refusal

**Status:** DECIDED (operator ruling 2026-11-22; supersedes DR-01…DR-07's
table-era hub law — DR-02's option A and DR-06's question are both resolved
by this ruling)
**Decision:** `canonical_claims` and `merge_events` tables and the
propose/approve/reverse workflow are EXCISED. The hub is the derived view
`v_canonical_claims` over quest claims, with identity =
(user_id, canonical_text, terminal_type): exact canonical-text matches
(the I01 DR-05 generated normalization — DR-02 = A, ruled) with DIFFERING
terminal types coexist as distinct hub entries; nothing is adopted,
nothing refused. Columns: member_claim_ids (array_agg), quest_count,
first_seen/latest_seen (informational), and `type_divergent` — TRUE iff the
(user, text) carries more than one distinct NON-NULL terminal type
(computable in the one view via a FILTER window over the grouped rows; an
unterminated claim is its own entry value and is not by itself divergence).
Divergence is an ENTRY 7 tripwire SIGNAL, adjudicated in the source quest
(catalog H-DIV); the hub holds no state to fix. Near-dup remains the
designated growth slot; the growth path is to materialize identity as a
table when ENTRY 3 embeddings make near-dup real (the unsalted
`kb:cclaim:` URN algorithm is preserved in DR-03's history for that era),
at which point the canonical-claim grant kind returns to `resource_grants`
as an additive column (its FK target died with the table; the kind is
deferred, not redesigned).
**Rationale:** the operator's ruling: operator load for merge approval is
zero-value against a derived lookup; refusal mechanics were "table-era
thinking, incoherent under a view" (driver concurrence recorded in the
ratification note). A view keeps every hub answer recomputable from quest
claims (L10 — no derived data to invalidate), keeps cross-quest reads
direct (the hub is an index, never a gate), and converts terminal-type
disagreement from a blocked workflow into surfaced evidence — the
adjudication lives where the claims live, in the source quest.
**Cited authority:** operator rulings received 2026-11-22 ~16:15 in
`notes/ratification-20261122T1550-cross-quest.md` ("RULINGS RECEIVED"):
"Hub DEMOTED TO VIEW (path B)" and "DR-06 SUPERSEDED BY OPERATOR RULING".
**Alternatives considered:** (a) keep the tables with an auto-approve
workflow — still stores derived state and an approval surface with nothing
to approve; (b) view over (user, text) only, terminal dropped from
identity — silently erases the divergence the ruling wants surfaced;
(c) view plus a lightweight conflicts table for divergences — a second home
for a signal the view already computes; ENTRY 7 owns adjudication.

---

## DR-17 — Fingerprints replace archive-immutability: drift is detected, not prevented

**Status:** DECIDED (operator ruling 2026-11-22; replaces the Q-IMM law and
resolves the judge's F1 archive/merge contradiction)
**Decision:** quests get a GRAPH FINGERPRINT — sha256 over a canonical
serialization of the quest's graph+corpus state, implemented as the view
`v_quest_graph_fingerprint` (serialization spec normative in DESIGN §6:
six ordered sections — corpus, claims, evidence, edges, derivations,
frontier — netstring-encoded fields, rows ordered by each table's
quest-scoped unique key, quests.state and created_at stamps deliberately
excluded so lifecycle transitions never change the fingerprint while any
graph/corpus change does). Archive lifecycle rows RECORD the fingerprint at
freeze (`graph_fingerprint`, presence-paired with to_state='archived');
report versions PIN the fingerprint at synthesis (`quest_fingerprint`,
NOT NULL, hex64). Reworking a completed/archived quest IN PLACE is LEGAL —
the operator's revisit-in-place pattern — and drift between any pinned
fingerprint and the live graph is a visible STALENESS TRIPWIRE (catalog
Q-FP; ENTRY 7 enforcement; queries-i02.sql M3 is the inventory). What
SURVIVES of the old law: the lifecycle state machine, once-only archive,
and the completed-verification archive gate; the pinned counts remain as
history. Q-IMM and its graph-op precondition class are excised; F1
dissolves with the law (the fixture now proves post-archive rows legal:
claim d4 and report v3 land on archived quest D, and the drift is visible).
**Rationale:** the old law tried to freeze what the operator's actual usage
pattern revisits; prevention (a tool-time precondition the schema cannot
express anyway — DR-09's analysis) bought a contradiction (F1) instead of
safety. A content fingerprint turns "did this quest's graph move since X?"
into one comparison, works for ANY pinner (archive rows, report versions,
future: exports, verifications), and keeps the audited state machine as the
record of process while the fingerprint is the record of content.
**Cited authority:** operator rulings received 2026-11-22 ~16:15 in
`notes/ratification-20261122T1550-cross-quest.md`: "ARCHIVE-IMMUTABILITY
LAW REPLACED BY FINGERPRINTS … Lifecycle state machine + once-only archive
+ verification gate survive. F1 dissolves with the law. Matches the
operator's revisit-in-place usage pattern from the PoC."
**Alternatives considered:** (a) keep Q-IMM, retime the fixtures (the
"strict" F1 option) — colder archive semantics, loses post-archive
compounding, and still unverifiable in DDL; (b) counts-only drift detection
(the old Q-CNT sweep) — detects that counts moved, not WHAT; two graphs
with equal counts but different content hash differently; (c) hash chains
per row (each row hashing its predecessor) — append-only tamper-evidence
for a law that now permits appends anyway; the whole-graph fingerprint
answers the actual question (is this pin stale?) with one comparison.

---

## DR-18 — complete → active is a logged law amendment: the re-open door (operator ruling 2026-12-02; amends DR-08)

**Status:** DECIDED (operator ruling 2026-12-02; quest restructure stage 2,
entry I-0 `reopen`; amends DR-08's "complete is terminal" clause)
**Decision:** `ck_quest_lifecycle_transition` gains its tenth legal pair
`('complete','active')`. A completed quest re-opens ONLY through the
ledgered door `POST /quests/:quest_id/reopen`
(`slices/quest/actions/console_reopen.rb` → `Kquest::Ui::OperatorWrite.reopen!`):
in ONE transaction the lifecycle row (from_state complete, to_state active,
actor 'operator', verification_phase_id NULL, no archive counts, no
fingerprint), `quests.state = 'active'`, and a MINTED `pending` phase of the
kind the operator names (validated against `ck_phases_kind`; round_no =
that kind's phase count + 1 — the runner's own `enter_phase!` insert,
performed by the door because the runner is not touched). The mint is the
point: the runner's resume path evaluates `phase_complete` from the LATEST
phase, and a completed quest's latest phase is `verification`, so without a
minted phase `verification → quest-done` fires again and the quest bounces
straight back to complete. Everything else in DR-08 stands: archive is
once-only, archive requires a completed verification phase, `archived →
anything` stays illegal as a recorded transition (X45), and the archive
pairs bind archive targets only (X46/X47). Reports are never touched by
re-opening: the prose report stays bound and its versions stay pinned.
**Cited authority:** operator ruling 2026-12-02, verbatim: "complete -> active
should be a logged law amendment. the system should support the work, not
bind it, and an operator wanting to move a quest from complete to active is
valid." The warrant, from the truth quest's own report (`8d243ae9`): a
report is provisional by its own doctrine — "the decision to terminate
questioning is often a practical one" (K251); "'inference to the best
explanation' really can only mean 'inference to the best explanation given
to date'" (K332); the report says of itself it "can be shown false… and that
is the only thing it claims to be able to do" (§8.4); and whether a regress
is vicious "will depend upon the question for which we are seeking an
answer" (K19) — a new question legitimately re-opens a regress the old
question closed. Plan: quest restructure stage 2, ENTRY 1 (parent §12;
stage-2 note §7 ruling 11 (c)).
**Rationale:** DR-08 refused complete→active on the ground that
"continuations are new quests" (R-022) — a law of practice the operator has
now overruled for the re-open case: the system should support the work, not
bind it. The ledger (not the column) is the state-diagram-as-law, so the
amendment is one CHECK pair plus a door that writes the ledger row, the
state, and the phase the work resumes onto atomically — never a bare column
flip (Q-SYNC). The migration
(`20261202070000_add_complete_to_active_lifecycle.rb`) and
`artifacts/schema-i02.sql` carry the same ten pairs in the same order (the
fidelity digest deparses both sides identically). `artifacts/check-constraints.sh`
is amended in the same change: X15 (the negative probe of the old law)
becomes the positive control of the new one; X45–X47 probe what the
amendment does NOT open. DESIGN.md §3.2 ("Illegal by omission:
complete→active"), §6 schema-half item 1 and the §10 Q-TR row still cite
the pre-amendment law and the X15 of DR-08 — superseded by THIS record (the
DDL, the migration and the checkers are the law; prose reconciliation is a
named follow-up).
**Alternatives considered:** (a) keep the law and re-open by hand —
impossible: the CHECK refuses the only ledgered path, and a bare
`UPDATE quests SET state = 'active'` bounces (the orchestrator proof test
pins it); (b) a new continuation quest via graph_graft (DR-08's
recommendation) — loses the quest's ledger, report lineage and frontier;
the operator ruled the in-place re-open valid; (c) let the runner mint on
resume instead of the door — touches the orchestrator, excluded by the
one-writer law (L13) and by the plan ("the runner is NOT touched");
(d) widen the door to re-open `archived` quests too — refused: archive is
the freeze (`uq_quest_lifecycle_archive_once`) and no ruling asks for it.

---

## DR-19 — The citation index reads every staged source, and the finisher's refusals name the class, the cause and the place (the two fresh quests' unbindable reports — the R-003 amendment's residue in the binding pass)

**Status:** DECIDED (architect spec, I23 `citation-index` — ENTRY 0 of the plan
`notes/plan-20261204T213039Z-skeleton-driven-build.md`; operator rulings
2026-12-04, verbatim: *"entry 0 should ride a lane"* and, on the spec's
escalation at the freeze gate (~22:11Z), *"a -- widen the touch set in all
cases / b -- agree / c -- i) keep, ii) keep"* — (a) widened this entry's
touch set to the two frozen I05 refusal templates (I05 DR-15), (b) agreed
the declared one-hunk amendment of each existing byte-match test, (c) kept
Decision 2 (c)'s repeat-key clause and 2 (d). Amends DR-12's index
definition — "the quest's citable corpus" becomes the quest's STAGED corpus —
and DR-13's citable-only pins, which the R-003 amendment had already removed
from the schema; carries I01 DR-29's law into the binding pass.)
**Decision:**
1. **The index.** `Kquest::Queries::ReportBinding#citation_index` reads EVERY
   `quest_sources` row of the quest with NO role predicate — not
   `role IN ('citable','agenda')`: a whitelist is still a permission
   predicate, and a third role must never be un-citable by omission again.
   DESIGN §9 step 1, the §3.4 rows, the ERD labels and the §10 R-CIT row say
   the same; the `report_citations` block comment in `artifacts/schema-i02.sql`
   states the live law.
2. **The refusals.** (a) An EMPTY index refuses `ordinal-unbound`, never
   `import-unmarked`: the `%{corpus}` slot says `holds 0 sources (none
   staged in this quest yet — stage or fetch a source before citing)` — the
   landed `ordinals 1..0` pointed at a range that did not exist.
   (b) `import-unmarked` requires this quest's own index to be NON-EMPTY —
   the heuristic's premise, made true. (c) Both refusals carry the PLACE:
   a named `%{section}` slot on the two frozen I05 templates (`first appears
   %{section}` — I05 DR-15, the operator's ruling (a): widen the touch set
   rather than compose a located value into the `%{ordinal}` slot) whose
   value is the section key where the token FIRST appears (the nearest
   `## ` heading — report_draft's own line), and a key written more than
   once says that report_draft APPENDS a re-write and never replaces it; a
   body the store cannot attribute says so in one clause. (d) A graph ALIAS in citation position (`[^E37]`, `[^K12]`,
   `[^C3]`) is refused in the `ordinal-unbound` class before the pass — the
   numeric grammar skips such a marker and the numeric tokens would bind
   standing beside it, which R-027's never-silent law forbids.
3. **The codebook.** The synthesis task text says the convention: `[^n]` is
   the source's `C<n>` staging ordinal exactly as `source_list` lists it —
   one quest-wide table, never a per-section count, never an evidence
   `E<n>` (a logged instrument change, K69).
4. **What does not move.** No migration, no schema object, no new refusal
   class and no new I05 fixture section (the census stays 26 tools / 77
   refusal sections): `artifacts/queries-i02.sql` B1 (`s.role = 'citable'`),
   `seed-i02.sql` and the discriminator columns the DDL still carries are
   the ratification text — the design↔migration reconciliation owns them
   (named hand-off).
**Cited authority:** the R-003 amendment (`config/db/migrate/
20261128000002_agenda_sources_are_citable.rb`), verbatim: *"citability is a
property of the QUEST'S RELATIONSHIP to a document"* and *"`role` SURVIVES
as pure provenance (how the document entered the corpus"*. I01 DR-29,
verbatim: *"role is provenance (the R-003 amendment), never a citation
permission"*. Truth quest K69, verbatim: *"the prompt is decisive for the
output and even small variations can cause large inconsistencies"*.
**Rationale:** `citation_index` kept the pre-amendment predicate
`Sequel[:sources][:role] => "citable"` while a briefing stages every source
as `agenda` — 27 of 27 on quest `b43fa9be`, 31 of 31 on quest `58020251`
(read-only on the dev DB, 2026-12-04; the truth quest carries 148 `citable`
beside 31 `agenda`, which is why its finisher worked). On a fresh quest the
index was EMPTY while `source_list` rendered C1..Cn — two "one law" indexes
that disagreed — every `[^n]` was beyond the corpus, and the `import-unmarked`
heuristic was trivially true for any user with a second quest: the refusal
named neither the section nor the cause. The crypto synthesis
(`38ced392…`, 20m17s, turn cap) took NINE `IMPORT-UNMARKED` refusals
(tool results 50–80), re-wrote all six chapters twice into an append-only
draft, bound an empty version and a fresh name to localize it, and reasoned
correctly — *"the check is global (whole graph/draft store), not per-version"*,
*"I can't list report sections with available tools."* The knowledge-graph
synthesis (`c923e013…`, 24 min, turn cap) took its refusal at tool result
116 of 118 after drafting 24 sections — *"I used local ordinals [^1], [^2]
etc. The binder apparently interprets [^n] as a global evidence ordinal En"*.
Both drafts exist unbound (`36b94c25…`, 201 KB; `19d7227d…`). The suite
never saw the shape: every binding fixture stages `citable`
(`ToolRig#mint_source`'s default). DR-12 already settled the numbering law —
ordinals are "LOCAL and positional" over the citation index, and per-SECTION
ordinals were its rejected alternative (c) — so the task text's bare "local
ordinals" is the defect, not the design.
**Alternatives considered:** (a) `role IN ('citable','agenda')` — DR-29's
shape in a migration's view; rejected here for the reason in Decision 1;
(b) re-roling the live quests' sources — rejected in DR-29 (hides the defect,
breaks `agenda_staged?`); (c) composing the place into the
existing `%{ordinal}` slot's value (the `blank_param_locate` precedent —
this record's first shape, while `design/I05-tool-surface/**` was outside
the entry's bounds) — superseded by the operator's ruling (a), verbatim
*"widen the touch set in all cases"*: a located value in a slot named for
the token is a workaround where a proper fix needs one widened path, so the
two frozen lines gained the named `%{section}` slot, their stray `)` and
empty-corpus range were fixed, and I05 DR-15 records it; (d)
refusing EVERY non-numeric `[^…]` marker — rejected: the crypto draft itself
carries a literal `[^n]` in its front matter (an echo of the convention), a
false refusal that would cost a synthesis attempt; (e) a replace or discard
door on `report_draft` — out of scope by the plan's own ruling; the refusal
teaches the append fact where the spiral began.
**Consequences declared:** the two existing byte-match refusals
(`test/tools/report_bind_test.rb` — `ordinal-unbound`, `import-unmarked`)
are amended by one hunk each: a new `section:` slot and its `planted:` pin
carry the place; class and every other slot are byte-identical (the ruling
(b) shape). `test/tools/texts_test.rb`'s frozen-line spot check takes one
hunk for the new `%{section}` token. I06's, I07's and I08's prior-law
immutability tripwires read the I05 drift in-lane beside this directory's. The Reports page's "binding
index: N corpus source(s)" becomes the all-staged count on the two quests
with standing reports (truth 148 → 179, Ruby 643 → 680); the stored
`report_citations` rows and the bound bodies do not move — a standing
version never re-binds. The live crypto quest's chapter-4 title is the
operator's post-landing step (its six chapters are untouched seeds nothing
references — a resync replaces them; the backfill script skips a seeded
quest).
