## claim_add

Claim creation: the claim's text + its optional typed terminal; runs the
dedup candidate check BEFORE the write (exact → refuse, near → the frozen
note, never a refusal); stamps urns (never supplied); a successful creation
mints the quest-level idem-keyed claim embed job. `chapter_position=`
(optional; I01 DR-30 — ruling B′) records WHICH QUESTION the builder was
answering when it minted the claim — provenance (`built_for_chapter_id`),
never the analysis association; the chapter is resolved BEFORE the write.

### canonical

```json
{"text": "In Brinson, Hood & Beebower's study of 91 large U.S. corporate pension plans (1974-1983), long-term investment policy explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data (Table II)"}}
```

```json
{"text": "In Brinson, Hood & Beebower's study of 91 large U.S. corporate pension plans (1974-1983), long-term investment policy explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data (Table II)"}, "chapter_position": 3}
```

### refusal: duplicate-label

```
REFUSAL: DUPLICATE-LABEL: a claim with this canonical text already exists in this quest (%{existing}) — never re-add it; attach evidence to %{existing} instead, or reword a genuinely distinct finding; canonical: {"text":"…"}
```

EVIDENCE: schema-law (uq_claims_quest_canonical)

### refusal: text-too-long

```
REFUSAL: TEXT-TOO-LONG: a claim is one atomic statement, not a passage — the claim text is %{bytes} bytes (cap 2048; the canonical unique index has a hard page-size bound) — split the finding into distinct claims, cite the passage as evidence with a byte range instead, and keep the claim text to the statement itself
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261130T0130Z-claim-text-byte-cap.md §Diagnosis (the live 2026-11-29 shakedown crash: PG::ProgramLimitExceeded, index row 2752 > btree v4 max 2704 on uq_claims_quest_canonical)

### refusal: terminal-shape

```
REFUSAL: TERMINAL-SHAPE: %{defect} — terminal is an object {"type":T,"basis":"…"} with T one of definitional-mathematical, primary-empirical, residual-uncertainty; a JSON-encoded string that parses is coerced, and the shorthand terminal:"<T>" with a top-level basis is coerced into the object (the PARSED object is stored; the success line says "coerced terminal:string→object")
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-teaching-patch.md §STRING-COERCION LAYER live-risk note 1 (the cold-verifier bomb)

### refusal: unknown-chapter

```
REFUSAL: UNKNOWN-CHAPTER: %{chapter} is not a chapter of this quest — chapter_position= takes a chapter position from the chapter list in this prompt (1, 2, …); re-read the list and re-submit
```

EVIDENCE: config/db/migrate/20261205010000_add_build_provenance.rb § fk_claims_built_for_chapter (I01 DR-30)

### refusal: chapter-retired

```
REFUSAL: CHAPTER-RETIRED: chapter %{position} ("%{title}") is %{state} — its question is not being asked, so nothing files beside it; file the question beside an ACTIVE chapter whose answer hinges on it
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § ck_chapters_state (active / further_work / retired)
