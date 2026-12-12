## section_review

THE SECTION VERIFIER (I64 `section-review`): the verifier's only verb — record ONE
verdict per section per round. The mechanical list (citations resolve; every
assertion carries a warranting claim) is the MACHINE's, computed before this
round's first turn and shown in the prompt: judge prose, coherence
(consistency), rivals addressed (the working container) and intent — never
re-derive a citation or warrant check. A clean mechanical list with no defect
of your own is an accept; acceptance freezes the section for its version.
With `level:"chapter"` or `level:"report"` the call records a CHAPTER's or
the REPORT's assembly verdict — one per level round — and a defect that
carries `section:` re-opens that accepted section.

### canonical

```json
{"section": "2.1", "verdict": "accept"}
```

```text
section 2.1 "Policy determines most of the variance" (Q5) accepted at revision 2 — mechanical checks: 0 citation, 0 warrant; model defects this round: none; the loop returns
```

### refusal: phase-not-verification

```
REFUSAL: PHASE-NOT-VERIFICATION: a section's draft is reviewed from a verification phase — this session binds %{phase}, whose kind is not verification (synthesis never reviews its own draft; verification never edits — BRIEF §6 L12); the draft is written in a synthesis round and judged in the section's verification round
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: mechanical-defects-open

```
REFUSAL: MECHANICAL-DEFECTS-OPEN: section %{section} carries %{n} unresolved mechanical defect(s) at revision %{revision} (%{list}) — citations must resolve and every assertion must carry a warranting claim before an accept; record verdict:"defects" instead (your list may be empty — the machine's rows stand) and the loop routes the revise
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: machine-only-defect

```
REFUSAL: MACHINE-ONLY-DEFECT: kind %{kind} is the machine's to judge — this round's mechanical checks found none, so there is no such defect to record; judge prose, coherence (consistency), rivals addressed (the working container) and intent, and list only those kinds
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: unknown-section

```
REFUSAL: UNKNOWN-SECTION: "%{section}" names no section of this outline — pass the dotted address ("2.1"), its Q<n> alias, or the question's/chapter's uuid, exactly as the round's SECTION line lists them
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: section-unplaced

```
REFUSAL: SECTION-UNPLACED: the draft under "%{section}" is UNPLACED — it names no section of the outline, so there is nothing to review; place it by writing a section's address (report_draft section:"<address>" deliverable:… — a byte-identical placed write consumes the unplaced row), then review that address
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: section-undrafted

```
REFUSAL: SECTION-UNDRAFTED: section %{section} "%{title}" has no draft yet — a review judges a draft; it is written in a synthesis round (report_draft section:"%{section}" deliverable:…), then reviewed here
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: section-accepted

```
REFUSAL: SECTION-ACCEPTED: section %{section} "%{title}" was accepted at revision %{revision} and is frozen for its version — a verdict no longer applies; it re-opens only through a defect a chapter or report review names (the downward route); review the next section
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: verdict-malformed

```
REFUSAL: VERDICT-MALFORMED: %{defect} — section_review takes verdict:"accept", or verdict:"defects" with defects:[{kind, text}] where kind is one of rival, intent, prose, consistency; a clean mechanical list with no defect of your own is an accept
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: section-revised

```
REFUSAL: SECTION-REVISED: section %{section} moved to revision %{now} after this round's mechanical checks read revision %{armed} — this round cannot judge prose it has not seen; end the phase with a text summary saying so and the boundary re-arms the review at revision %{now}
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: verdict-recorded

```
REFUSAL: VERDICT-RECORDED: this review round already recorded verdict:%{verdict} on section %{section} — one verdict per round; the next verdict belongs to the next round (the boundary routes it)
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: section-unjudged

```
REFUSAL: SECTION-UNJUDGED: this review round ends only with a verdict on section %{section} — call section_review section:"%{section}" with verdict:"accept", or verdict:"defects" and its list; a text-only ending before a verdict is refused in-turn
```

EVIDENCE: I64 section-review §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: level-round-required

```
REFUSAL: LEVEL-ROUND-REQUIRED: level %{level} is judged in its own round — this session binds a section round; the route assembles the chapter and the report once their sections are accepted (never pass level: in a section round)
```

EVIDENCE: I65 ladder-assembly §G4 (S-a); notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: level-section-not-accepted

```
REFUSAL: LEVEL-SECTION-NOT-ACCEPTED: section %{section} "%{title}" is not an accepted section of this %{level} round's material (%{why}) — a level defect re-opens an ASSEMBLED section; a gap that names no accepted section is recorded without section: and the level routes the drafting
```

EVIDENCE: I65 ladder-assembly §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: level-kind

```
REFUSAL: LEVEL-KIND: kind %{kind} is a section round's to judge — a %{level} round lists consistency (sections cohere, no cross-section contradiction) and intent (the chapter's question answered; the report answers the quest's); citation, warrant, rival and prose belong to the section's own review
```

EVIDENCE: I65 ladder-assembly §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7

### refusal: level-unjudged

```
REFUSAL: LEVEL-UNJUDGED: this %{level} round ends only with its verdict — section_review level:"%{level}" verdict:"accept", or verdict:"defects" with defects:[{kind, text, section?}] over consistency and intent; a text-only ending before a verdict is refused in-turn
```

EVIDENCE: I65 ladder-assembly §G4; notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7
