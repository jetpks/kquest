## report_draft

THE SECTION WRITER (I61 `section-drafts`): a draft is a SECTION of the
outline with a deliverable (the prose that binds) and a working container
(notes and reasoning — kept as provenance, never bound, it cannot mint
claims); few long sections beat many small; each region under the write cap.
The SECTIONS block in a synthesis prompt lists every address and its state;
`report_bind` mints the version from the deliverables.

### canonical

```json
{"section": "2.1", "deliverable": "Brinson, Hood and Beebower attribute the overwhelming share of plan return variance to investment policy.[^13] The study decomposes …", "working": "Rival reading checked: timing vs. policy — see K41, K44; the review's defect response is noted below."}
```

```text
section 2.1 "Policy determines most of the variance" (Q5) — revision 1 written (deliverable 138 chars, working 96 chars)
```

### refusal: section-too-large

```
REFUSAL: SECTION-TOO-LARGE: the section's %{region} is %{cap} — write in SECTIONS: one section per question of the outline, few long sections beat many small; split this one at its next thread boundary and continue
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/repos/hermit-kb/quest/skills/quest/SKILL-claim-graph.md §synthesis

### refusal: version-frozen

```
REFUSAL: VERSION-FROZEN: %{version} is bound (citations resolved, standing) — bound versions never change; a section's next revision is written by its address with no version (report_draft section:"2.1" deliverable:…) and binds as a NEW version; the chain is the history
```

EVIDENCE: design/I02-cross-quest/DESIGN.md §7; BRIEF §6 L11 (a bound version is an append-only projection)

### refusal: version-not-draft

```
REFUSAL: VERSION-NOT-DRAFT: %{version} names no version of this quest — report writes carry no version: draft the section by its address (report_draft section:"<address>" deliverable:…) and report_bind mints the version; the chain is the history
```

EVIDENCE: I61 section-drafts §G4 R4 (versions are minted at the bind; the label coercion dies)

### refusal: phase-not-synthesis

```
REFUSAL: PHASE-NOT-SYNTHESIS: report sections are written from a synthesis phase — this session binds %{phase}, whose kind is not synthesis (verification never edits — BRIEF §6 L12); report writes need a synthesis-phase binding — re-open synthesis (the console's re-synthesis door) and draft from that session
```

EVIDENCE: schema-law (fk_report_versions_phase + ck_report_versions_phase_kind); BRIEF §6 L12

### refusal: empty-draft

```
REFUSAL: EMPTY-DRAFT: a section draft is section:"<an outline address>" plus at least one region — pass deliverable: (the prose that binds, [^n] ordinals only) and/or working: (the container: notes and reasoning, never bound); a revise may omit either region and keeps the one it omits
```

EVIDENCE: I61 section-drafts §G4 R1 (the call carries too little to be a draft — never the raw ArgumentError; L9: a refusal teaches)

### refusal: section-accepted

```
REFUSAL: SECTION-ACCEPTED: section %{section} "%{title}" is accepted at revision %{revision} — an accepted section is frozen for its version; it re-opens only through a defect a chapter or report review names (the downward route), never by a write; draft another section by its address
```

EVIDENCE: I64 section-review §G4 (acceptance is binding on the write — D10); BRIEF §6 L12

### refusal: section-draft-required

```
REFUSAL: SECTION-DRAFT-REQUIRED: this round drafts section %{section} "%{title}" and it carries no deliverable yet — write it (report_draft section:"%{section}" deliverable:<the prose that binds, every material claim cited [^n]> working:<the working container>), then end with a short summary; never report_bind in a section round — the accepted set binds at the quest's terminus
```

EVIDENCE: I66 continuous-acceptance §G4 (ruling R5); notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.7
