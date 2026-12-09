## web_fetch

Fetch + save: snapshot blob, `sources` row (content-addressed URN), and
`quest_sources` membership in ONE transaction — the source is
anchorable in the SAME session (auto-indexing; the agent never writes
corpus state). Never re-fetch a saved URL. Address the page by EXACTLY
ONE of `result:"SR<n>"` (a hit exactly as a web_search line served it —
the alias wins when a url rides beside it, visibly) or `url:"…"` copied
verbatim from a served line or page; an invented URL is refused before
any network call.

### canonical

```json
{"url": "https://www.jstor.org/stable/4479068", "save": true}
```

```text
web_fetch: saved C14 [kb:src:2Rf8Yk1mNc] "Determinants of Portfolio Performance" 41830 bytes — anchorable now (evidence_add src:"C14" cites byte ranges copied from a served chunk parcel)
web_calls=43/1400
```

```text
web_fetch: SR3 → saved C14 [kb:src:2Rf8Yk1mNc] "Determinants of Portfolio Performance" 41830 bytes — anchorable now (evidence_add src:"C14" cites byte ranges copied from a served chunk parcel)
web_calls=43/1400
```

### refusal: budget-exceeded

```
REFUSAL: BUDGET-EXCEEDED: the web-call budget line for this quest is exhausted (%{line}) — work the saved corpus instead: source_list, source_grep, source_read, retrieve; a budget stop routes to synthesis (the never-reportless finisher), never a silent stop
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-quest2-arc-summary.md §Organic exits were all reportless

### refusal: duplicate-fetch

```
REFUSAL: DUPLICATE-FETCH: this URL is already saved as %{src} ("%{title}") — never re-fetch a saved URL (same snapshot = same urn everywhere); read the saved snapshot: {"tool":"source_read","src":"%{src}","limit":5}
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/repos/hermit-kb/quest/skills/quest/SKILL-claim-graph.md §the corpus

### refusal: url-not-served

```
REFUSAL: URL-NOT-SERVED: %{located} was never served to you — models fabricate URLs, URL variants, and result ids; web_search for the target, then web_fetch a hit exactly as served: {"tool":"web_fetch","result":"SR<n>"} or {"tool":"web_fetch","url":"<a hit's url copied verbatim>"} — never a URL re-typed from memory
```

EVIDENCE: notes/finding-20261208T0630Z-failed-tool-calls-first-try.md §3.3 (the Qwen-class URL hallucinations: 148 of 265 EMPTY-FETCH calls had neither the URL nor its host served; operator ruling (d), §7)

### refusal: empty-fetch

```
REFUSAL: EMPTY-FETCH: %{url} returned no content to the fetch wire (%{reason}) — the page is empty, non-HTML (a raw file, a PDF, an API, an image), or behind a JS wall; do NOT guess other URL forms (a fabricated variant wastes a call): web_search for the same target and fetch a result exactly as served (result:"SR<n>") — never cite an unfetched page
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/architecture/BACKLOG.md §A H9 (the 2026-11-30 census: Kquest::Pipeline::Error "the fetch wire returned no content" — the most frequent raw class, web_fetch and agenda_stage alike — promoted to a frozen refusal teaching the alternates)
