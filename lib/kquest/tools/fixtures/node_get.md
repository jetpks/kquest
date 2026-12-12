## node_get

One node by its alias or urn — a CLAIM by K-alias or kb:claim: urn, or
ONE EVIDENCE by its E-ordinal (as list label:"evidence" prints them) —
with its edges and field values (the evidence render carries its
source, byte range, reading, and the source's declared independence).

### canonical

```json
{"node": "K1"}
```

### refusal: unknown-node

```
REFUSAL: UNKNOWN-NODE: %{id} does not exist in this quest — resolve by K-alias or urn (kb:claim:…); if you meant a claim not yet created: create it first (claim_add), re-submit, or wire later with edge_add
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-arc-decompose-review.md §Q6.1

### refusal: evidence-id

```
REFUSAL: EVIDENCE-ID: %{id} is not an evidence of this quest — node_get reads a claim by K-alias or kb:claim: urn, or ONE evidence by its E-ordinal (as list label:"evidence" prints them); list the evidence and copy the ordinal
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/architecture/BACKLOG.md §A H10 (the 2026-11-30 audit: four of eleven UNKNOWN-NODE rows passed an E-ordinal to node_get)
