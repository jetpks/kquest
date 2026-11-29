## edge_add

Ordered typed edge: `derives_from` claim→claim (a wired claim carries no
terminal — clear via claim_set first).

### canonical

```json
{"from": "K1", "type": "derives_from", "to": "K37"}
```

### refusal: unknown-node

```
REFUSAL: UNKNOWN-NODE: %{id} does not exist in this quest — resolve by K-alias or urn (kb:claim:…); if you meant a claim not yet created: create it first (claim_add), re-submit, or wire later with edge_add
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-arc-decompose-review.md §Q6.1

### refusal: duplicate-edge

```
REFUSAL: DUPLICATE-EDGE: %{from} derives_from %{to} already exists — derivation lists are ordered sets, never repeated; view the current list with node_get %{from}
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/repos/tart/lib/tart/tools/graph.rb §insert_edge (edge already exists)

### refusal: dual-arm

```
REFUSAL: DUAL-ARM: %{from} carries a typed terminal — a claim TERMINATES or DERIVES, never both; clear the terminal first (claim_set %{from} terminal: nil), or wire the edge from a claim that derives from nothing
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/incident-20261129T1130Z-graph-invalid-dual-arm.md §The seam

### refusal: self-derivation

```
REFUSAL: SELF-DERIVATION: a claim never derives from itself (%{alias} → %{alias}) — derivations bottom out at typed terminals or open frontier, not cycles; wire the claim to what GROUNDS it
```

EVIDENCE: schema-law (ck_claim_derivations_no_self)

### refusal: wrong-endpoint

```
REFUSAL: WRONG-ENDPOINT: derives_from requires a claim target, %{got} — wire claim-to-claim; evidence links to claims through evidence_add (supports/contradicts), not edge_add
```

EVIDENCE: design/I01-core-model/DESIGN.md §3.10
