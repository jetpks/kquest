## node_get

One CLAIM node by K-alias or urn (evidence E-ordinals are listed, never
resolved here), with its in/out edges and field values.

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
REFUSAL: EVIDENCE-ID: %{id} is an evidence ordinal, not a claim — node_get resolves CLAIMS (K-alias or kb:claim: urn); evidence nodes are listed with their byte ranges and readings: list %{route}
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/architecture/BACKLOG.md §A H10 (the 2026-11-30 audit: four of eleven UNKNOWN-NODE rows passed an E-ordinal to node_get)
