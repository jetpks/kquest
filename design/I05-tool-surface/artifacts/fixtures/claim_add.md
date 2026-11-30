## claim_add

Claim creation: the claim's text + its optional typed terminal; runs the
dedup candidate check BEFORE the write (exact → refuse, near → the frozen
note, never a refusal); stamps urns (never supplied); a successful creation
mints the quest-level idem-keyed claim embed job.

### canonical

```json
{"text": "In Brinson, Hood & Beebower's study of 91 large U.S. corporate pension plans (1974-1983), long-term investment policy explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data (Table II)"}}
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
REFUSAL: TERMINAL-SHAPE: terminal must be an object {"type":T,"basis":"…"} with T one of definitional-mathematical, primary-empirical, residual-uncertainty — a JSON-encoded string that parses is coerced and the PARSED object is stored (you will see "coerced terminal:string→object" on the success line); basis belongs INSIDE terminal
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-teaching-patch.md §STRING-COERCION LAYER live-risk note 1 (the cold-verifier bomb)
