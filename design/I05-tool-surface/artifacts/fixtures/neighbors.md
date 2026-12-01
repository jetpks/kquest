## neighbors

Bounded-radius cycle-safe neighborhood of one node (I01 Q3 shape),
over derivation + evidence edges, capped at 50 aliases.

### canonical

```json
{"node": "K1", "types": ["derives_from", "supports", "contradicts"], "direction": "both"}
```

### refusal: unknown-node

```
REFUSAL: UNKNOWN-NODE: %{id} does not exist in this quest — resolve by K-alias or urn (kb:claim:…); if you meant a claim not yet created: create it first (claim_add), re-submit, or wire later with edge_add
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-arc-decompose-review.md §Q6.1

### refusal: types-invalid

```
REFUSAL: TYPES-INVALID: types %{types} is not a relation filter — types is a NON-EMPTY list drawn from derives_from, supports, contradicts (an empty filter is a shape error, not "all": omit types to walk every edge type)
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/architecture/BACKLOG.md §A H4 (the 2026-11-30 census: four raw PG::SyntaxError IN () rows, every one a legal types: ["derives_from"] filter)
