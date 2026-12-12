## evidence_add

Evidence byte-range citation: a [byte_start, byte_end) range of a saved
source's immutable snapshot + its reading; the range must be one a serving
tool actually served to this quest (read receipts — cite what you read);
`supports_new` fuses the cited evidence + its claims + their edges in ONE
call (a refusal creates nothing — L1/L5/L6); re-issuing an already-cited
range with `supports` (or `supports_new`) attaches its edges to the existing
evidence node in ONE call — exact and overlapping ranges attach the same
way, never a cloned row (byte-shaving gains nothing: a shaved range attaches
to the node it overlaps); an overlapping-but-distinct citation with nothing
to attach is independently citable (an overlap note teaches); an exact
duplicate with nothing to attach is refused. The optional `independence`
(independent | derives-from | same-sphere | unknown — the two referencing
kinds name their source with `independence_of`) declares how the cited
source could err, on its own row; the optional `relation` (supports |
contradicts | undercuts | explains-away, default supports) is written on
every edge the call lands.

### canonical

```json
{"src": "C13", "byte_start": 17240, "byte_end": 17497, "reading": "Investment policy (normal weights and market index returns) explained an average 93.6 percent of the variance in actual plan returns across 91 plans.", "supports_new": [{"text": "Long-term investment policy - normal asset class weights applied to passive benchmark returns - explained an average 93.6 percent of the variance of each plan's total return.", "terminal": {"type": "primary-empirical", "basis": "the study's own data"}}]}
```

```json
{"src": "C13", "byte_start": 17240, "byte_end": 17497, "reading": "Investment policy (normal weights and market index returns) explained an average 93.6 percent of the variance in actual plan returns across 91 plans.", "supports": ["K1"]}
```

```json
{"src": "C13", "byte_start": 17240, "byte_end": 17497, "reading": "The second citation of the same source — the declaration was already made and an omitted independence never clobbers it.", "supports": ["K2"], "independence": "derives-from:C7"}
```

### refusal: duplicate-range

```
REFUSAL: DUPLICATE-RANGE: this exact byte range is already cited in this quest (%{located}) — re-issue this range with supports (or supports_new) to attach edges to the existing evidence node; an overlapping range attaches the same way, so never shave bytes into a clone row; canonical: {"src":"<C-id>","byte_start":…,"byte_end":…,"reading":"…","supports":["K1"]}
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261128T2344Z-chunk-parcels.md §the duplicate law

### refusal: invalid-range

```
REFUSAL: INVALID-RANGE: %{bad} of %{src} is not a valid citation — byte_start must be ≥ 0 and precede byte_end, both inside the snapshot (%{bounds}), and the range must not split a multibyte character; copy byte_start/byte_end exactly from a served chunk parcel: {"tool":"source_read","src":"%{src}","chunk":"<chunk id>","limit":5}
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261128T2344Z-chunk-parcels.md §byte-start & byte-end

### refusal: unread-range

```
REFUSAL: UNREAD-RANGE: %{cited} of %{src} were never served to this quest — a citation covers only bytes a serving tool actually rendered (%{served}); cite inside a served range, or read first: {"tool":"source_read","src":"%{src}","chunk":"<chunk id>","limit":5} (every served chunk parcel carries the absolute byte range to copy)
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261128T2344Z-chunk-parcels.md §read receipts as the anti-hallucination guard

### refusal: fused-shape

```
REFUSAL: FUSED-SHAPE: supports_new must be a non-empty array of field objects, e.g. "supports_new":[{"text":"…"}] — a JSON-encoded string is coerced when it parses; this one did not; canonical: {"src":"<C-id>","byte_start":…,"byte_end":…,"reading":"…","supports_new":[{"text":"…"}]}
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-failure-taxonomy.md §1 class a

### refusal: independence-unknown

```
REFUSAL: INDEPENDENCE-UNKNOWN: %{got} is not an independence kind — independence is one of independent, derives-from, same-sphere, unknown (a claim about how the cited source could err, declared on the cited source's own row); re-issue with independence:"independent", "derives-from", "same-sphere", or "unknown", naming the referenced source with independence_of:"<C-id>" for derives-from and same-sphere only
```

EVIDENCE: schema-law (ck_sources_independence_kind)

### refusal: independence-of-required

```
REFUSAL: INDEPENDENCE-OF-REQUIRED: independence %{kind} NAMES the source it references, and the call carries no independence_of — %{src}'s declaration must say what it derives from or shares a sphere with; re-issue with the one-argument form independence:"%{kind}:<C-id>", or the pair independence:"%{kind}" AND independence_of:"<C-id>" (the referenced source's C-id or kb:src: urn — a source of this quest, never %{src} itself)
```

EVIDENCE: schema-law (ck_sources_independence_of)

### refusal: independence-of-forbidden

```
REFUSAL: INDEPENDENCE-OF-FORBIDDEN: independence_of was given, but the call's independence names no source — %{src}'s declaration carries a reference ONLY for derives-from and same-sphere; drop independence_of when declaring independence:"independent" or "unknown", or pass independence:"derives-from" / "same-sphere" with independence_of:"<C-id>" naming what %{src} references
```

EVIDENCE: schema-law (ck_sources_independence_of)

### refusal: independence-of-invalid

```
REFUSAL: INDEPENDENCE-OF-INVALID: %{defect} — independence_of names the OTHER source (what %{src} derives from or shares a sphere with); re-issue with independence_of:"<C-id>" (the referenced source's C-id or kb:src: urn — a source of this quest, never %{src} itself), or declare independence:"independent" with no independence_of
```

EVIDENCE: schema-law (ck_sources_independence_not_self)

### refusal: relation-unknown

```
REFUSAL: RELATION-UNKNOWN: %{got} is not an evidence relation — relation is one of supports, contradicts, undercuts, explains-away (what the cited evidence does to every claim this call wires); re-issue with relation:"supports", "contradicts", "undercuts", or "explains-away", or omit relation for the default supports
```

EVIDENCE: schema-law (ck_evidence_edges_relation)

### refusal: container-not-evidence

```
REFUSAL: CONTAINER-NOT-EVIDENCE: %{ref} names a section's working container — the container is notes and reasoning kept as provenance, never a source: a claim's evidence cites a staged source's bytes (src:"C<n>" or "kb:src:…" with a reading you have READ); reference claims in the container by their K<n> alias, never as evidence
```

EVIDENCE: I61 §G4 R9 (the container cannot mint claims — θ note §8.7's two failure modes; D13: ONE predicate in the one place src is parsed)
