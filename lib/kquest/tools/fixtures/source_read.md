## source_read

CHUNK-PARCEL reads: windows of consecutive chunk parcels from the immutable
snapshot, each parcel carrying its absolute document byte range
[byte_start, byte_end) — the range to cite — and the chunk id as the fetch
handle; capped at 8,000 chars of rendered text per call
(read_slice_cap_chars).

### canonical

```json
{"src": "C13", "chunk": "<chunk id copied from a served parcel header>", "limit": 5}
```

```text
chunk 3f2a9c1e-7b4d-4e18-9f0a-2c8d5b6a1e94 src=C13 bytes [17240,17497)
<the chunk's text — the passage the byte range addresses; parcels join with one blank line>
```

### refusal: non-sliced-read

```
REFUSAL: NON-SLICED-READ: whole-snapshot reads are a context-budget error, not thoroughness — read in chunk windows: {"tool":"source_read","src":"%{src}","chunk":"<chunk id>","limit":<chunks>} (%{cap_seg}); this source's first chunk parcels: %{first_chunks}; grep first to locate the passage (source_grep), then read the chunk window that contains it
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-arc-decompose-review.md §Q5 (78% of a 79,677-token context was corpus reads)

### refusal: unknown-source

```
REFUSAL: UNKNOWN-SOURCE: %{src} is not in this quest's corpus — resolve by C-id or source urn (kb:src:…); source_list shows the staged corpus; a source saved this session is anchorable immediately (web_fetch save:true registers it)
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-descent-observation.md §incident B

### refusal: mismatched-chunk-owner

```
REFUSAL: MISMATCHED-CHUNK-OWNER: %{id} is not a chunk of %{src} %{count} — %{owner}; this source's first chunk parcels: %{first_chunks}; resolve the chunk id from a source_grep answer or a retrieve hit for %{src}, or omit chunk to read from the first parcel
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261130T0659Z-mismatched-chunk-refusal.md §candidates 1–2 (the 2026-11-30 incident: a C137 chunk id read under C134 — window-beyond-eof renamed, count-neutral)

### refusal: unchunked-source

```
REFUSAL: UNCHUNKED-SOURCE: %{src} has no chunk parcels yet — chunking is still indexing behind the fetch; retry the read shortly, or grep/retrieve once the chunks land (every served parcel carries the absolute byte range that evidence_add cites)
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261128T2344Z-chunk-parcels.md §chunk id = fetch handle
