## dispose

Dispose of ONE staged row — the operator's verb, and only the operator's.
Address it by exactly one of `position=<chapter position>` (a staged root
chapter) or `question=<Q-alias>` (a staged question); its `Q` was minted the
moment the row existed, so a staged question is addressable before it is
accepted.

`disposition=accept` flips the row to the state it was always going to have —
a chapter `proposed → active`, a question `proposed → open` — and changes
nothing else: the title, the intent, the position, the stance and the `Q`
alias are the proposal's. `disposition=reject` DELETES the staged row: a
staged row never became anything, so there is nothing to retire, and the
audit row is the record.

At accept the operator may OVERRIDE the stance — `expansion=` with
`reason=` — on the three shapes that carry one: a root CHAPTER
(`chapters.expansion_*`), a DESCENT (`frontier_entries.expansion_*` with
`parent_id`), and — since I56 — a ROOT FILING (`chapter_id` SET with
`parent_id` NULL, whose proposer's stance rides the same triple). The columns
then say `expansion_set_by=operator` with the operator's own why. A read never
rewrites it, and a later `edit` of an unrelated field leaves it alone. A MAP
ROOT — `parent_id` and `chapter_id` both NULL — has no edge to carry a stance,
so an override there is refused: accept it as it was proposed — the CHECK's
first arm gives the map root no triple, and nothing hangs from it yet.

`disposition=retire` takes an ACCEPTED chapter to `retired` and
`disposition=restore` takes it back to `active`. A retired chapter is NOT owed
and NOT a section of the accepted scope: the outline counts it `out_of_scope`,
every queue of its questions stops asking, and the rows under it keep their
state — the DOWNWARD ROUTING of a retired chapter is not built yet, so the reply
names what stands under it (the filed questions, the linked claims) before you
retire it. A QUESTION has no retirement door in this arc: its lifecycle is
`accept | reject`.

A staged row that something already points at is refused, not deleted: a filed
need, a linked claim, a build declaration or a built-for claim naming it would
vanish from under whatever holds it. Accept it instead — the row was evidently
wanted.

### canonical

```json
{"position": 5, "disposition": "accept"}
```

```json
{"question": "Q14", "disposition": "accept", "expansion": "rival", "reason": "the operator judges it an alternative explanation, not a narrower cut"}
```

```json
{"position": 6, "disposition": "reject"}
```

```json
{"position": 4, "disposition": "retire"}
```

```json
{"position": 4, "disposition": "restore"}
```

### refusal: operator-only

```
REFUSAL: OPERATOR-ONLY: this session's driver is %{driver} — disposal is the OPERATOR's: the agent proposes and the operator disposes (BRIEF §6 L15); a staged row is not the agent's to accept, reject or restate
```

EVIDENCE: BRIEF §6 L15 (the agent proposes, the operator disposes)

### refusal: target-required

```
REFUSAL: TARGET-REQUIRED: %{got} names no single staged row to dispose of — pass exactly ONE of position=<chapter position> or question=<Q-alias>, AND disposition=%{disposition}; a staged root is a chapter and a staged question is a frontier entry, and one call disposes of one of them
```

EVIDENCE: BRIEF §3 (a chapter is a root and a question is a row — two tables, two addresses)

### refusal: unknown-chapter

```
REFUSAL: UNKNOWN-CHAPTER: chapter %{chapter} is not a chapter of this quest — position= takes a position from the chapter list in this prompt (1, 2, …); re-read the list and re-submit
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § uq_chapters_quest_position

### refusal: unknown-question

```
REFUSAL: UNKNOWN-QUESTION: %{id} is not a question of this quest — question= takes a Q-alias from the question list in this prompt (Q1, Q2, …); re-read the list and re-submit
```

EVIDENCE: BRIEF §3 (the tree's Q-alias is the question's address)

### refusal: not-proposed

```
REFUSAL: NOT-PROPOSED: %{target} is %{state} — dispose addresses a STAGED row (state=proposed); an accepted chapter or an open or closed question has already been disposed of, and this door cannot re-decide it: a chapter's lifecycle is accept | reject | retire | restore, and a question's is accept | reject only (question-level retirement has no door in this arc)
```

EVIDENCE: BRIEF §6 L20 (the dispose loop has one direction)

### refusal: proposal-referenced

```
REFUSAL: PROPOSAL-REFERENCED: %{target} cannot be rejected — %{held} already points at it; a staged row that something references would vanish from under it, so nothing is deleted: dispose of it by ACCEPTING it, or retract the reference first
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § fk_frontier_chapter / fk_chapter_claims_chapter

### refusal: stance-unknown

```
REFUSAL: STANCE-UNKNOWN: %{got} is not a storable stance override — a stance rides an EDGE and travels with its why: pass expansion=aspect|refinement|rival AND reason="…" on the THREE shapes that carry one (a root CHAPTER, chapters.expansion_*; a DESCENT, frontier_entries.expansion_* with parent_id; and — since I56 — a ROOT FILING, chapter_id SET with parent_id NULL), and dispose of a MAP ROOT with no expansion= and no reason= at all (parent_id and chapter_id both NULL — it has no edge, and the CHECK's first arm gives it no triple); an override with no reason records nothing, so the operator's own why is required; the three stances are %{takes}
```

EVIDENCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.3 (the stance triple: the why travels with the value)

### refusal: not-active

```
REFUSAL: NOT-ACTIVE: %{target} is %{state} — retire takes an ACTIVE chapter to retired; this chapter is not active, so there is nothing to retire: accept it first if it is staged (disposition=accept), restore it if it is already retired (disposition=restore), and leave a further_work chapter to the build
```

EVIDENCE: notes/note-20261207T0414Z-arc-2-briefing-co-editing.md §2.7 Hazard 5 (a retired chapter's downward routing is arc 4's)

### refusal: not-retired

```
REFUSAL: NOT-RETIRED: %{target} is %{state} — restore takes a RETIRED chapter back to active; this chapter is not retired, so there is nothing to restore: retire it first (disposition=retire), and a staged row is accepted, never restored (disposition=accept)
```

EVIDENCE: BRIEF §6 L3 (what is owed is derived from the ACTIVE chapters — retiring is the only way out of scope)
