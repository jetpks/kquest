## chapter_build

Declare the chapters this round WORKED — "this round worked question N" —
at round end (ruling B′, I01 DR-30). The declaration is the builder's
production-time fact γ: one append-only `chapter_builds` row per chapter
per round (the note is a process note, never rewritten; a second call in
the same round says so). A declared chapter is BUILT for the coverage gate
even when the round minted nothing — say that in the note. The answer's
last line is the coverage reading (declared · built-for claims · filed
needs · chapter_claims links). Pair it with the claim habit: `claim_add
chapter_position=<N>` marks each claim with the question it answers.

### canonical

```json
{"chapter_position": 3, "note": "worked question 3: minted K14 and K15 from Bernstein's scale arguments; the staged sources were silent on key-recovery cost, so no claim there — posed that as a frontier need beside the chapter"}
```

```text
chapter_build: chapter 3 ("What are DJB's strongest arguments") declared built this round — worked question 3: …
built: yes — declared ×1 · built-for claims ×2 · filed needs ×1 · chapter_claims links ×0
```

### refusal: note-empty

```
REFUSAL: NOTE-EMPTY: note= is required — one sentence saying what this round did on the chapter (even "the staged sources were silent; nothing minted" is an honest note: a declared chapter is built, the note carries the honesty); whitespace is not a note
```

EVIDENCE: schema-law (ck_chapter_builds_note)

### refusal: unknown-chapter

```
REFUSAL: UNKNOWN-CHAPTER: %{chapter} is not a chapter of this quest — chapter_position= takes a chapter position from the chapter list in this prompt (1, 2, …); re-read the list and re-submit
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § uq_chapters_quest_position (the position is unique per quest)

### refusal: chapter-retired

```
REFUSAL: CHAPTER-RETIRED: chapter %{position} ("%{title}") is %{state} — its question is not being asked, so nothing files beside it; file the question beside an ACTIVE chapter whose answer hinges on it
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § ck_chapters_state (active / further_work / retired)
