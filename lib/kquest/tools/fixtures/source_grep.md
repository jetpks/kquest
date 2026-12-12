## source_grep

Grep-over-content: pattern → the chunk windows containing the matches ±
context chunks; the locate-first half of grep-then-read; pattern is a Ruby
regular expression (alternation, classes, anchors; ignore_case supported;
bounded — a pathological or invalid pattern refuses pattern-invalid); runs
under the tool deadline with a teaching refusal naming what ran and how to
narrow.

### canonical

```json
{"src": "C13", "pattern": "atomis[mc]|holis[mc]", "ignore_case": true, "context": 2}
```

```text
chunk 3f2a9c1e-7b4d-4e18-9f0a-2c8d5b6a1e94 src=C13 bytes [17240,17497)
<the chunk's text — the passage the byte range addresses; parcels join with one blank line>
```

### answer: zero-matches

```text
source_grep: 0 matches for /%{pattern}/ in %{src} [%{urn}] — nothing was served (no receipt); try alternate forms (a shorter fragment, ignore_case:true, a synonym or spelling), source_read for the surrounding passage, or retrieve for the idea
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261130T1930Z-chunk-ordinal-race-serve-door.md §Fix direction (the secondary observation — RULED INTO I15 by the operator at plan review 2026-11-30: a frozen explicit zero-match answer, never the silent empty string)

### refusal: unknown-source

```
REFUSAL: UNKNOWN-SOURCE: %{src} is not in this quest's corpus — resolve by C-id or source urn (kb:src:…); source_list shows the staged corpus; a source saved this session is anchorable immediately (web_fetch save:true registers it)
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/2026-11-17-descent-observation.md §incident B

### refusal: pattern-required

```
REFUSAL: PATTERN-REQUIRED: pattern is required — grep locates the passage before you read the chunk window (answer carries chunk parcels with their absolute byte ranges); a broader pattern with more context chunks narrows faster than repeated narrow greps
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/muse-20261119T-i17-tool-wedge.md §class B the quest killer

### refusal: pattern-invalid

```
REFUSAL: PATTERN-INVALID: %{pattern} is not a usable regular expression here (%{reason}) — simplify unbounded quantifiers, drop backreference traps, or run separate greps per alternative; matching is bounded to %{timeout} per chunk
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261129T222623Z-retrieval-live-diagnosis-and-lane1.md §1 the regex ruling
