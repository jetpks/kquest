## frontier_file

File an OPEN frontier question BESIDE the chapter whose answer hinges on it
— the reader's hinge judgment, performed in-session with a reason
(provenance `model`). Filing is the PROMOTION from map to queue (I05
DR-16): the unfiled questions are the map; a filed question is owed by its
chapter's next work round — the queue's needs side IS the filed set.
`frontier_add chapter_position=` is the one-call pose-and-file form; this
tool files an entry that already exists. A move (the entry already beside another chapter) rewrites
the filing; the same chapter is refused. Address the question by exactly ONE
of `claim=` (the claim's open entry) or `question=Q<n>` (the question's own
alias). A DESCENT is refused: a branch is filed by its ROOT, and a descent
inherits its root's chapter — never a second tree position.

### canonical

```json
{"claim": "K12", "chapter_position": 3, "reason": "the chapter's claim that testimony is handled by regressive justification depends on whether this study separates trust from competence"}
```

```json
{"question": "Q9", "chapter_position": 3, "reason": "the chapter's verdict on policy dominance hinges on whether the 93.6 percent is the policy component alone"}
```

### refusal: unknown-node

```
REFUSAL: UNKNOWN-NODE: %{id} does not exist in this quest — resolve by K-alias or urn (kb:claim:…); if you meant a claim not yet created: create it first (claim_add), re-submit, or wire later with edge_add
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-arc-decompose-review.md §Q6.1

### refusal: reason-empty

```
REFUSAL: REASON-EMPTY: reason= is required — one sentence naming how the chapter's answer hinges on this question; the filing is your judgment and the reason is its audit trail (whitespace is not a reason)
```

EVIDENCE: schema-law (ck_frontier_need_nonempty)

### refusal: entry-closed

```
REFUSAL: ENTRY-CLOSED: %{alias} has no OPEN frontier entry — frontier_file files an open question beside a chapter; a closed entry is history (if the question is load-bearing, re-pose it with frontier_add first, then file that entry)
```

EVIDENCE: schema-law (ck_frontier_closure_pair)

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

### refusal: already-beside

```
REFUSAL: ALREADY-BESIDE: %{alias}'s open entry is already beside chapter %{position} ("%{title}") — nothing to do; to MOVE it, name the other chapter's position
```

EVIDENCE: config/db/migrate/20261202050000_add_frontier_chapter_provenance.rb § ck_frontier_entries_chapter_provenance

### refusal: anchor-required

```
REFUSAL: ANCHOR-REQUIRED: name exactly one question to file — either claim=<K-alias> (the claim whose open entry files) or question=<Q-alias> (the question itself); %{got} is ambiguous, and neither is a silent default
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.4 (a question is addressed by its own alias, not only by its claim)

### refusal: unknown-question

```
REFUSAL: UNKNOWN-QUESTION: %{id} is not a question of this quest — a question is addressed by its Q-alias (Q1, Q2, …), the first token on each frontier_list line; list the frontier (frontier_list) and copy the alias, or pose the question first (frontier_add)
```

EVIDENCE: lib/kquest/queries/question_tree.rb § the Q<n> alias derivation (v_question.question_seq — the rank by opened_at, id)

### refusal: descent-not-filable

```
REFUSAL: DESCENT-NOT-FILABLE: %{alias} is a DESCENT of %{root} — a branch is filed by its ROOT, and a descent inherits its root's chapter; file the root (%{root}) beside the chapter instead, or pose the question at the root with frontier_add chapter_position=
```

EVIDENCE: schema-law (ck_frontier_parent_exclusive — one tree position per question; a descent carries its parent, never a chapter)
