## evidence_add

Evidence span anchoring: a VERBATIM span from a saved source + its reading;
`supports_new` fuses the span's claims atomically (evidence + claims + edges
in ONE call — a refusal creates nothing); the span is proven byte-present in
the snapshot blob BEFORE any write (verify-or-derive: offsets alone derive
the text; offsets + span must agree); runs the dedup candidate check before
the write.

### canonical

```json
{"src": "C13", "span": "explained on average fully 93.6 per cent of the total variation in actual plan return", "reading": "Investment policy (normal weights and market index returns) explained an average 93.6 percent of the variance in actual plan returns across 91 plans.", "supports_new": [{"text": "Long-term investment policy - normal asset class weights applied to passive benchmark returns - explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data"}}]}
```

### refusal: duplicate-span

```
REFUSAL: DUPLICATE-SPAN: this exact span is already anchored in this quest (E7 on C13) — near-duplicate evidence attaches edges to the existing evidence node, never clones a row; canonical: {"src":"C13","span":"…","reading":"…","supports":["K1"]}
```

EVIDENCE: schema-law (uq_evidence_quest_span)

### refusal: unanchored-span

```
REFUSAL: UNANCHORED-SPAN: span not byte-present in the snapshot blob of C13 — spans are VERBATIM, byte-for-byte from the slice you just read (never retyped, never re-flowed); nearest fragments: "return from various periodic-cum-threshold rebalancing strategies compared to a" | "buy-and-hold strategy is only 11 basis points and that the mean difference of"; span joins lines 10–11 — take a single-line fragment exactly as printed
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-failure-taxonomy.md §1 class h

### refusal: span-beyond-snapshot

```
REFUSAL: SPAN-BEYOND-SNAPSHOT: span offsets 48112..48201 exceed the snapshot length 48000 of C13 — anchor inside the snapshot (0-based half-open character offsets into the snapshot blob, never into a chunk); read the slice first: {"tool":"source_read","src":"C13","offset":1,"limit":60}
```

EVIDENCE: schema-law (ck_evidence_span_bounded)

### refusal: span-offset-mismatch

```
REFUSAL: SPAN-OFFSET-MISMATCH: span is 264 chars but offsets 300..571 bracket 271 of C13 — the snapshot text AT the offsets is the anchor: bracket the span exactly (span_end − span_start = the span's character length, and snapshot[start...end] = the span byte-for-byte), or omit span_start/span_end and let the tool locate the span
```

EVIDENCE: schema-law (ck_evidence_span_len)

### refusal: fused-shape

```
REFUSAL: FUSED-SHAPE: supports_new must be a non-empty array of field objects, e.g. "supports_new":[{"text":"…"}] — a JSON-encoded string is coerced when it parses; this one did not; canonical: {"src":"C13","span":"…","reading":"…","supports_new":[{"text":"…"}]}
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-failure-taxonomy.md §1 class a
