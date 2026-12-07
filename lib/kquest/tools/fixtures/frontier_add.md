## frontier_add

Pose a claim on the scored work queue: need (NAMES the underlying study —
authors, year, venue), uncertainty and relevance 1–5 (5 = no primary
grounding / load-bearing). The queue is computed-order
(uncertainty × relevance desc) — never re-add what is already open.
`chapter_position=` (optional) poses the question ALREADY FILED beside the
chapter whose answer hinges on it — the one-call pose-and-file form (the
same three columns `frontier_file` writes); `reason=` is that filing's
audit trail. Omitted, the entry is unfiled map (I05 DR-16).

### canonical

```json
{"claim": "K1", "need": "the Brinson, Hood & Beebower (1986, Financial Analysts Journal) study the guide cites", "uncertainty": 4, "relevance": 5}
```

```json
{"claim": "K12", "need": "the Chaum, Fiat & Naor (1988) e-cash papers' unforgeability proof", "uncertainty": 4, "relevance": 5, "chapter_position": 3, "reason": "the chapter's claim that signatures prove authorship depends on this proof"}
```

### refusal: frontier-re-add

```
REFUSAL: FRONTIER-RE-ADD: %{alias} already has an OPEN frontier entry — the frontier is a queue, not a log: do not re-add; take the top open entry (mass order, see list/mass), resolve it, frontier_close it; closed history never blocks a later round
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-teaching-patch.md §preflight 2 hunk 5

### refusal: duplicate-need

```
REFUSAL: DUPLICATE-NEED: this need is already open in this quest (%{located}) — needs are distinct strings (duplicate needs corrupt mass ranking); attach more evidence to the existing entry's claim, or close it and re-pose with a different need
```

EVIDENCE: schema-law (uq_frontier_need)

### refusal: score-range

```
REFUSAL: SCORE-RANGE: uncertainty and relevance are integers 1–5 — 5 = no primary grounding / load-bearing; need NAMES the underlying study (authors, year, venue), it is never a placeholder
```

EVIDENCE: schema-law (ck_frontier_uncertainty + ck_frontier_relevance)

### refusal: unknown-node

```
REFUSAL: UNKNOWN-NODE: %{id} does not exist in this quest — resolve by K-alias or urn (kb:claim:…); if you meant a claim not yet created: create it first (claim_add), re-submit, or wire later with edge_add
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-arc-decompose-review.md §Q6.1

### refusal: unknown-chapter

```
REFUSAL: UNKNOWN-CHAPTER: %{chapter} is not a chapter of this quest — chapter_position= takes a chapter position from the chapter list in this prompt (1, 2, …); re-read the list and re-submit
```

EVIDENCE: config/db/migrate/20261202050000_add_frontier_chapter_provenance.rb § the frontier_entries.chapter_id FK (stage 1, step 2)

### refusal: chapter-retired

```
REFUSAL: CHAPTER-RETIRED: chapter %{position} ("%{title}") is %{state} — its question is not being asked, so nothing files beside it; file the question beside an ACTIVE chapter whose answer hinges on it
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § ck_chapters_state (active / further_work / retired)
