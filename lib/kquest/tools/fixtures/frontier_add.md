## frontier_add

Pose a claim on the scored work queue: need (NAMES the underlying study —
authors, year, venue), uncertainty and relevance 1–5 (5 = no primary
grounding / load-bearing). The queue is computed-order
(uncertainty × relevance desc) — never re-add what is already open.
`chapter_position=` (optional) poses the question ALREADY FILED beside the
chapter whose answer hinges on it — the one-call pose-and-file form (the
same three columns `frontier_file` writes); `reason=` is that filing's
audit trail. Omitted, the entry is unfiled map (I05 DR-16).

`parent=` (optional) poses the question UNDER another question — the
agent's own promotion (a sub-question the question's path requires is the
work, not new scope) — and requires `expansion=` (aspect | refinement |
rival: how the child stands to its parent) and `reason=` (the one-line why),
recorded on the child with `expansion_set_by=model`. A descent INHERITS its
branch's chapter, so `chapter_position=` is refused with `parent=`.
`expansion=` names the edge's stance and rides BOTH edge shapes — a descent
(`parent=`) and a root filing (`chapter_position=`, with `reason=`) — and is
refused only on the map root, the one shape with no edge.
A `rival` descent is NEVER a filing: it STAGES a proposal the operator
disposes of (state='proposed'), at every theta, never owed — counted against
the propose pace (one to three per turn), beside the question it rivals,
which is why the question and its rival can be proposed in the same turn.
`claim=` is OPTIONAL: a question may be about a claim, about its parent
question, or about the chapter it stands beside — but it must hang off at
least one of the three.

### canonical

```json
{"claim": "K1", "need": "the Brinson, Hood & Beebower (1986, Financial Analysts Journal) study the guide cites", "uncertainty": 4, "relevance": 5}
```

```json
{"claim": "K12", "need": "the Chaum, Fiat & Naor (1988) e-cash papers' unforgeability proof", "uncertainty": 4, "relevance": 5, "chapter_position": 3, "reason": "the chapter's claim that signatures prove authorship depends on this proof"}
```

```json
{"parent": "Q7", "expansion": "refinement", "need": "whether the 1986 study separates policy from allocation or measures only the policy component", "uncertainty": 4, "relevance": 5, "reason": "Q7's answer changes if the 93.6 percent is the policy component alone"}
```

```json
{"parent": "Q11", "expansion": "rival", "need": "the studies reporting that active allocation DOES persist, contra Q11's premise", "uncertainty": 5, "relevance": 4, "reason": "an alternative reading wherever the parent's premise is contested"}
```

```json
{"need": "the topic's own scope question: which decades the survey covers", "uncertainty": 3, "relevance": 3}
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

### refusal: no-anchor

```
REFUSAL: NO-ANCHOR: a question must hang off something — name at least one of %{aliases}: claim= the subject claim it is about, parent= the question it descends from (with expansion= and reason=), chapter_position= the chapter whose answer hinges on it; a question anchored to nothing has no tree position
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.4 (one tree; every question has exactly one position)

### refusal: unknown-question

```
REFUSAL: UNKNOWN-QUESTION: %{id} is not a question of this quest — a question is addressed by its Q-alias (Q1, Q2, …), the first token on each frontier_list line; list the frontier (frontier_list) and copy the alias, or pose the question first (frontier_add)
```

EVIDENCE: lib/kquest/queries/question_tree.rb § the Q<n> alias derivation (v_question.question_seq — the rank by opened_at, id)

### refusal: parent-closed

```
REFUSAL: PARENT-CLOSED: %{alias} is %{state} — a closed question is history and takes no children; a descent hangs under an OPEN question only; re-pose the parent with frontier_add, or pose this question at the root (chapter_position= or claim=)
```

EVIDENCE: schema-law (ck_frontier_closure_pair — closed is closed_at + closure_type, a terminal state)

### refusal: expansion-unknown

```
REFUSAL: EXPANSION-UNKNOWN: %{got} is not an expansion stance — expansion= takes one of %{takes}: aspect (a facet of the parent's question), refinement (a sharper form of it), rival (a line that contests it); every stance is legal at every theta
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.5 (the expansion edge's three stances; rival is legal at every theta)

### refusal: expansion-reason-required

```
REFUSAL: EXPANSION-REASON-REQUIRED: a descent from %{alias} needs reason= — one line naming why this question stands under that one (which part of the parent's answer it changes); the stance records what the edge IS, the reason records why you drew it
```

EVIDENCE: schema-law (ck_frontier_expansion_provenance — since I56 the stance and its why travel with parent_id on a descent AND with chapter_id on a root filing; the reason is required wherever the triple is set)

### refusal: expansion-without-parent

```
REFUSAL: EXPANSION-WITHOUT-PARENT: expansion=%{got} names how a question stands to an EDGE — a descent (parent=Q<n> together with expansion= and reason=) or a root filing (chapter_position=N together with expansion= and reason=) — and neither was named, so the pose is a MAP ROOT, the one shape that carries no stance; drop expansion= and pose at the map root (claim=, or the unfiled map), or name an edge for the stance to ride
```

EVIDENCE: schema-law (ck_frontier_expansion_provenance — since I56 the THREE arms partition the row shapes: a map root carries no triple, a root filing carries all-null or all-set with a non-blank reason, a descent carries all-set) + note-20261207T0018Z §2.5

### refusal: parent-and-chapter

```
REFUSAL: PARENT-AND-CHAPTER: %{alias} is named as the parent AND chapter %{chapter} as the filing — a descent INHERITS its branch's chapter; name only the parent (its chapter is the root's) and let frontier_file file the ROOT; one question has exactly one tree position
```

EVIDENCE: schema-law (ck_frontier_parent_exclusive — parent_id and chapter_id are mutually exclusive)

### refusal: addition-is-a-proposal

```
REFUSAL: ADDITION-IS-A-PROPOSAL: filing a new question beside chapter %{chapter} adds scope, and in this session the agent may not — propose it instead with %{call} and let the operator dispose of it; a DESCENT under an open question (parent= with its stance and why) is still your work, and a claim-anchored pose with no chapter is still the map
```

EVIDENCE: BRIEF §6 L20 (the agent may descend inside an accepted question; it may not add a root, nor a root-level question, without a proposal the operator disposes of)
