## frontier_close

Close an OPEN frontier question; closed entries stay history forever
(never deleted); refuses closes that would leave the claim satisfying
nothing. Two closure families (quest restructure stage 2, I21): the three
mechanism closures (fetch | internal | refusal) and the two verdict
closures a light pass files with a note (undetermined | not-checkable —
`closure_note` required); a mechanism closure carries no note.
Address the question by exactly ONE of `claim=` (the claim whose open entry
closes) or `question=Q<n>` (the question's own alias — the only address a
question without a subject claim has). Where the question HAS no claim the
closure contract is vacuous (there is no claim to leave unsatisfied) and the
note law above is what remains.

### canonical

```json
{"claim": "K1"}
```

```json
{"question": "Q9", "closure_type": "undetermined", "closure_note": "possible — the two studies name the effect but neither reports its size"}
```

### refusal: no-open-entry

```
REFUSAL: NO-OPEN-ENTRY: %{alias} has no open frontier entry (state=closed) — frontier_close closes an OPEN entry; closed entries are history and never deleted; a later round re-poses via frontier_add; check the queue with list/mass
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/repos/hermit-kb/quest/skills/quest/SKILL-claim-graph.md §frontier

### refusal: closure-violation

```
REFUSAL: CLOSURE-VIOLATION: closing %{alias} would leave it satisfying nothing (no terminal, no derives_from, no other open entry) — give it a terminal (claim_set terminal:{…}), wire a derivation (edge_add derives_from), or leave it open; every claim satisfies at least one arm at the gate
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-failure-taxonomy.md §1 class i

### refusal: unknown-node

```
REFUSAL: UNKNOWN-NODE: %{id} does not exist in this quest — resolve by K-alias or urn (kb:claim:…); if you meant a claim not yet created: create it first (claim_add), re-submit, or wire later with edge_add
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-arc-decompose-review.md §Q6.1 (the seventh identical copy — I14 wires frontier_close's raise site, which had no frozen section)

### refusal: closure-note-required

```
REFUSAL: CLOSURE-NOTE-REQUIRED: %{alias} closed as %{type} needs closure_note — a verdict closure IS its note: pass closure_note=<the grade (likely | possible | not-diagnostic), what you found and what you did not>; a close with no note is no filed note
```

EVIDENCE: schema-law (ck_frontier_closure_note)

### refusal: closure-type-unknown

```
REFUSAL: CLOSURE-TYPE-UNKNOWN: %{alias} closed as %{type} is not a closure type — use fetch | internal | refusal (how the need was resolved) or undetermined | not-checkable (a filed note, with closure_note)
```

EVIDENCE: schema-law (ck_frontier_closure_type)

### refusal: closure-note-forbidden

```
REFUSAL: CLOSURE-NOTE-FORBIDDEN: %{alias} closed as %{type} carries a closure_note — a mechanism closure (fetch | internal | refusal) records how the need was resolved and carries no note; drop closure_note, or close as undetermined / not-checkable to file a three-valued note instead
```

EVIDENCE: schema-law (ck_frontier_closure_note)

### refusal: anchor-required

```
REFUSAL: ANCHOR-REQUIRED: name exactly one question to close — either claim=<K-alias> (the claim whose open entry closes) or question=<Q-alias> (the question itself); %{got} is ambiguous, and neither is a silent default
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.4 (a question is addressed by its own alias, not only by its claim)

### refusal: unknown-question

```
REFUSAL: UNKNOWN-QUESTION: %{id} is not a question of this quest — a question is addressed by its Q-alias (Q1, Q2, …), the first token on each frontier_list line; list the frontier (frontier_list) and copy the alias, or pose the question first (frontier_add)
```

EVIDENCE: lib/kquest/queries/question_tree.rb § the Q<n> alias derivation (v_question.question_seq — the rank by opened_at, id)

### refusal: no-open-question

```
REFUSAL: NO-OPEN-QUESTION: %{alias} is %{state} — frontier_close closes an OPEN question; closed entries are history and never deleted; a later round re-poses it (frontier_add); list the open frontier with frontier_list
```

EVIDENCE: schema-law (ck_frontier_closure_pair — an entry is either open, or closed with a closure_type)
