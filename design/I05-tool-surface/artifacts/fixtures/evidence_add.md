## evidence_add

Evidence byte-range citation: a [byte_start, byte_end) range of a saved
source's immutable snapshot + its reading; the range must be one a serving
tool actually served to this quest (read receipts — cite what you read);
`supports_new` fuses the cited evidence + its claims + their edges in ONE
call (a refusal creates nothing — L1/L5/L6); overlapping-but-distinct ranges
are independently citable (an overlap note teaches); exact duplicate ranges
are refused.

### canonical

```json
{"src": "C13", "byte_start": 17240, "byte_end": 17497, "reading": "Investment policy (normal weights and market index returns) explained an average 93.6 percent of the variance in actual plan returns across 91 plans.", "supports_new": [{"text": "Long-term investment policy - normal asset class weights applied to passive benchmark returns - explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data"}}]}
```

### refusal: duplicate-range

```
REFUSAL: DUPLICATE-RANGE: this exact byte range is already cited in this quest (E7 on C13, bytes 17240–17497) — near-duplicate evidence attaches edges to the existing evidence node, never clones a row; canonical: {"src":"C13","byte_start":…,"byte_end":…,"reading":"…","supports":["K1"]}
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261128T2344Z-chunk-parcels.md §the duplicate law

### refusal: invalid-range

```
REFUSAL: INVALID-RANGE: byte range 17497..17240 of C13 is not a valid citation — byte_start must be ≥ 0 and precede byte_end, both inside the snapshot (0..41830 bytes), and the range must not split a multibyte character; copy byte_start/byte_end exactly from a served chunk parcel: {"tool":"source_read","src":"C13","chunk":"<chunk id>","limit":5}
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261128T2344Z-chunk-parcels.md §byte-start & byte-end

### refusal: unread-range

```
REFUSAL: UNREAD-RANGE: bytes 4010–4057 of C13 were never served to this quest — a citation covers only bytes a serving tool actually rendered (served so far: 3800–4212); cite inside a served range, or read first: {"tool":"source_read","src":"C13","chunk":"<chunk id>","limit":5} (every served chunk parcel carries the absolute byte range to copy)
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261128T2344Z-chunk-parcels.md §read receipts as the anti-hallucination guard

### refusal: fused-shape

```
REFUSAL: FUSED-SHAPE: supports_new must be a non-empty array of field objects, e.g. "supports_new":[{"text":"…"}] — a JSON-encoded string is coerced when it parses; this one did not; canonical: {"src":"C13","byte_start":…,"byte_end":…,"reading":"…","supports_new":[{"text":"…"}]}
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-failure-taxonomy.md §1 class a
