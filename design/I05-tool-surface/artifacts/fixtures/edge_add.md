## edge_add

Ordered typed edge: `derives_from` claim→claim (a wired claim carries no
terminal — clear via claim_set first). The optional `kind` declares the
deriving claim's derivation kind — restatement (exactly one parent),
accumulation or synthesis (two or more parents) — carried by every
derives_from row of that claim; omitted, the claim keeps its current kind
(restatement for a first parent).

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

### refusal: kind-unknown

```
REFUSAL: KIND-UNKNOWN: %{got} is not a derivation kind — kind is one of restatement, accumulation, synthesis (the deriving claim's kind, carried by every derives_from row of that claim); re-issue with kind:"restatement" for a single-parent claim, kind:"accumulation" or kind:"synthesis" for a two-or-more-parent one, or omit kind to keep the claim's current kind (restatement for a first parent)
```

EVIDENCE: schema-law (ck_claim_derivations_kind)

### refusal: lines-required

```
REFUSAL: LINES-REQUIRED: %{from} would carry exactly one parent, but kind %{kind} asserts two or more independent lines — accumulation gathers independent lines onto the claim, synthesis asserts a structure none of its parents asserts; wire the first parent first (it is a restatement — omit kind or pass kind:"restatement"), then pass kind:"%{kind}" with the second
```

EVIDENCE: schema-law (ck_claim_derivations_kind)

### refusal: restatement-one-parent

```
REFUSAL: RESTATEMENT-ONE-PARENT: %{from} would carry two or more parents, but a restatement derives from exactly one — it inherits and adds nothing; pass kind:"accumulation" (two or more independent lines onto the claim) or kind:"synthesis" (a structure none of its parents asserts) with this edge, or wire the claim to what GROUNDS it instead
```

EVIDENCE: schema-law (ck_claim_derivations_kind)
