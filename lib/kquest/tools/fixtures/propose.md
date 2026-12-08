## propose

Stage ONE proposal — a root chapter, a root-level question beside an accepted
chapter, or a descent under an open question — as the row it will become, in
`state='proposed'`. A proposal is not scope: it is a row the operator
disposes of (accept flips it to `active`/`open`, reject deletes it), and until
then no total, no section, no queue and no prompt line sees it.

`question=` is the row's own question: a chapter proposal's `intent`, a
question proposal's `need`. The chapter TITLE is `title=` — text YOU wrote, in
the operator's own words; there is no sentence-slicing anywhere, so a
question that runs to several sentences keeps all of them as the intent and
the title is whatever you wrote.

`expansion=` and `reason=` are REQUIRED: the stance says how the new row
stands to its mover (`aspect` — the same granularity, another face;
`refinement` — strictly narrower; `rival` — an alternative explanation) and
the reason is the one line of why. Nothing refuses you for the stance you
choose: `rival` is legal at every θ, at any depth. `theta` prefers — it never
gates.

`parent=` stages a DESCENT (a child under an OPEN question — or under one you
staged in this same turn, a question and its rival proposed together).
`chapter_position=` stages a ROOT-LEVEL question beside an ACCEPTED chapter —
owed the moment it is open, which is why it is a proposal and not a
`frontier_add`. `title=` with `chapter_position=` stages a ROOT CHAPTER AT
that position (1..N+1, the end included; the chapters at and after it
renumber) — the operator named the place, so the proposal lands there by the
pen's own move law. `title=` with `parent=` is still refused: a title belongs
to a ROOT, and a chapter is a ROOT (there is no nested chapter). Propose the
question and, where a rival reading exists, its rival as its own proposal
with `expansion=rival`; a rival is never required and never owed.

One to three proposals per turn is the pace (a question plus up to two rivals
is one legal turn — each rival its own proposal, disposed on its own): the
fourth in one turn is refused unless the operator asked for more, in which
case re-submit with `operator_asked=true` — the ask is recorded verbatim in
the audit, because the machine records and does not judge. The TOTAL never
refuses: a quest may hold a hundred staged rows, and the operator's disposal
is the count.

### canonical

```json
{"question": "whether the 1986 Brinson study separates the policy component from active allocation", "title": "What the 93.6 percent actually measures", "expansion": "refinement", "reason": "the chapter's verdict on policy dominance turns on whether the number is the policy component alone", "topic": "what determines long-horizon portfolio returns"}
```

```json
{"question": "whether the D.J. Bernstein papers state four rules or five", "chapter_position": 3, "expansion": "aspect", "reason": "chapter 3's account of the rule set hinges on the count"}
```

```json
{"question": "whether the 1993 follow-up restates the 1986 result or revises it", "parent": "Q7", "expansion": "refinement", "reason": "Q7's answer changes if the follow-up revises rather than restates"}
```

```json
{"question": "the studies reporting that active allocation DOES persist", "parent": "Q11", "expansion": "rival", "reason": "a rival line is owed wherever the parent's premise is contested", "operator_asked": true}
```

The proposal records WHO staged it: `actor=model` (the default — the agent's
own hand) or `actor=operator` (the operator's). It is an explicit argument
because at the briefing the agent runs INSIDE the operator session, so the
session's driver cannot tell the two writers apart. The row carries it —
`expansion_set_by` and `chapters.source` (`propose` versus `propose:operator`) —
and the operator's own proposal is not paced: their hand is not the agent's turn.

### refusal: text-blank

```
REFUSAL: TEXT-BLANK: %{field} is blank — a proposal is text you wrote, so write it: question= is the row's own question (a chapter's intent, a question's need), title= is the operator-facing title of a root chapter, and topic= is the agreed topic; whitespace is not a proposal
```

EVIDENCE: schema-law (ck_chapters_title, ck_frontier_need_nonempty)

### refusal: shape-ambiguous

```
REFUSAL: SHAPE-AMBIGUOUS: %{got} names no single proposal shape — %{shapes}; exactly one shape per call, and `title` belongs to the root-chapter shape alone (a chapter is a ROOT: there is no nested chapter, and a descent inherits its branch's chapter)
```

EVIDENCE: BRIEF §3 (one tree, a chapter is a root)

### refusal: stance-required

```
REFUSAL: STANCE-REQUIRED: a proposal names how it decomposes its mover — pass expansion=aspect|refinement|rival AND reason="…" (one line: why this row exists relative to what it splits); a row staged with no stance is a row nobody can read (%{call})
```

EVIDENCE: BRIEF §6 L20 (the agent's addition is a proposal the operator disposes of)

### refusal: stance-unknown

```
REFUSAL: STANCE-UNKNOWN: %{got} is not a stance — the three are %{takes}; a stance says how the new row stands to its mover (same granularity, strictly narrower, or an alternative explanation) and nothing refuses you for the one you choose
```

EVIDENCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.4 (∀θ: rival is legal)

### refusal: unknown-chapter

```
REFUSAL: UNKNOWN-CHAPTER: chapter %{chapter} is not a chapter of this quest — chapter_position= takes a position from the chapter list in this prompt (1, 2, …); re-read the list and re-submit
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § uq_chapters_quest_position

### refusal: chapter-not-accepted

```
REFUSAL: CHAPTER-NOT-ACCEPTED: chapter %{position} ("%{title}") is %{state} — a proposal files beside an ACCEPTED chapter (state=active): a staged row is not scope and a retired or further-work chapter's question is not being asked; propose a ROOT chapter instead and let the operator dispose of it
```

EVIDENCE: BRIEF §6 L3 (what is owed is derived from the ACTIVE chapters)

### refusal: unknown-question

```
REFUSAL: UNKNOWN-QUESTION: %{id} is not a question of this quest — parent= takes a Q-alias from the question list in this prompt (Q1, Q2, …); re-read the list and re-submit
```

EVIDENCE: BRIEF §3 (the tree's Q-alias is the question's address)

### refusal: parent-not-open

```
REFUSAL: PARENT-NOT-OPEN: %{alias} is %{state} — a staged child hangs under a question the operator ACCEPTED (state=open) or one staged in this same turn (state=proposed): a question and its rival are proposed together; a closed parent cannot carry a descent, so pose it at the root or under an open question
```

EVIDENCE: BRIEF §6 L20 (a descent is inside an ACCEPTED question) + BRIEF §6 L23 as amended (a rival is its own proposal at any θ — a question and its rival are proposed together; I59 `rivals`)

### refusal: proposal-pace

```
REFUSAL: PROPOSAL-PACE: %{count} proposals are already staged in this turn (anchor %{anchor}) — one to three per turn (a question plus up to two rivals), and the operator's disposal is the count; if the operator asked for more, re-submit with operator_asked=true and the ask is recorded verbatim in the audit
```

EVIDENCE: architecture/BACKLOG.md §G V3 (1) (each rival its own proposal against the pace, the pace widens 1–2 → 1–3 — operator ruling 2026-12-08, arc 3 ENTRY 3 / I59 `rivals`; history: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.2 — one or two per turn; runaway is a signal, never a refusal on the total)

### refusal: actor-unknown

```
REFUSAL: ACTOR-UNKNOWN: %{got} is not an actor — a proposal records WHO staged it and the row must not name a hand that did not write it: pass actor=model (the agent's own, the default) or actor=operator (the operator's), and nothing else; the two are %{takes}
```

EVIDENCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.4 (the pen is shared at every level) + §2.1 (provenance is the law)
