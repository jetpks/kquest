## web_fetch

Fetch + save: snapshot blob, `sources` row (content-addressed URN), and
`quest_sources` membership in ONE transaction — the source is
anchorable in the SAME session (auto-indexing; the agent never writes
corpus state). A URL the user already saved is never fetched twice: one
already staged in THIS quest refuses `duplicate-fetch` naming its C-id;
one saved in ANOTHER quest is ATTACHED from the saved snapshot —
`web_fetch: attached C<n> [kb:src:…] "<saved title>" N bytes from your
saved snapshot — no network request — anchorable now (…)` — the same
success line through the alias with `SR<n> →` in front. Address the page
by `result:"SR<n>"` (a hit exactly as a web_search line served it — a
non-blank alias wins when a url rides beside it, visibly) or `url:"…"`
— any absolute http(s) address the fetch wire can reach (a search hit, a
link followed from a fetched page, one you were given); a blank or null
value is absent.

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
REFUSAL: URL-NOT-SERVED: %{located} — %{defect}; result ids are copied from web_search lines (result:"SR<n>"), and url:"…" takes any absolute http(s) address the fetch wire can reach — a search hit, a link followed from a fetched page, one you were given: {"tool":"web_fetch","result":"SR<n>"} or {"tool":"web_fetch","url":"<an address>"}
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E28 (operator ruling 2026-12-09T07:0xZ — the served gate retires; the class keeps its ADDRESSING arms) and §E26 (attach instead of refuse across quests); notes/finding-20261208T0630Z-failed-tool-calls-first-try.md §3.3 (the never-minted result id)

### refusal: empty-fetch

```
REFUSAL: EMPTY-FETCH: %{url} returned no content to the fetch wire (%{reason}) — the page is empty, non-HTML (a raw file, a PDF, an API, an image), or behind a JS wall; do NOT guess other URL forms (a fabricated variant wastes a call): web_search for the same target and fetch a result exactly as served (result:"SR<n>") — never cite an unfetched page
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/architecture/BACKLOG.md §A H9 (the 2026-11-30 census: Kquest::Pipeline::Error "the fetch wire returned no content" — the most frequent raw class, web_fetch and agenda_stage alike — promoted to a frozen refusal teaching the alternates)

### refusal: provider-rate-limited

```
REFUSAL: PROVIDER-RATE-LIMITED: the web provider rate-limited the fetch (HTTP %{status}) — nothing was saved; wait before retrying the call once, or narrow it; meanwhile work the saved corpus: source_list, source_grep, source_read, retrieve — never cite an unfetched page
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (the I62 judge's finding F1, `build/judge/I62-verdict.md` §8 — the wire's non-2xx arm wedged the reactor and raised a raw class; a rate limit is transient: the LLM side's FM-07 vocabulary, `test/engine/retry_governor_test.rb`)

### refusal: provider-credential-rejected

```
REFUSAL: PROVIDER-CREDENTIAL-REJECTED: the web provider rejected its credential (HTTP %{status}) — an operator matter (the web provider's key), not yours; nothing was saved; every web call fails until the operator fixes the key: stop calling the web tools, work the saved corpus: source_list, source_grep, source_read, retrieve, and say so in your next line so the operator sees it
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (a provider 401 raised a raw class — L13); the plan ENTRY 1c (an auth failure → the provider rejected the credential — an operator matter, not the model's)

### refusal: provider-request-refused

```
REFUSAL: PROVIDER-REQUEST-REFUSED: the web provider refused the fetch (HTTP %{status}) — nothing was saved; the request itself is the defect: re-check that the url is exactly as served (a web_search hit's url copied verbatim, a link followed from a fetched page, one you were given) — never a re-typed or guessed variant; web_search for the target when unsure — never cite an unfetched page
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (a provider 400 raised a raw class); the plan ENTRY 1c (a bad request — the request was refused; for a fetch, the url is what to re-check)

### refusal: provider-failed

```
REFUSAL: PROVIDER-FAILED: the web provider failed or did not answer the fetch (%{status}) — nothing was saved; retry the call later; meanwhile work the saved corpus: source_list, source_grep, source_read, retrieve — never cite an unfetched page
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (a provider 5xx, a refused connection, a host that does not resolve, a reply the wire cannot read — one teaching: the provider did not answer; the LLM side's FM-08 server_error vocabulary, `test/engine/retry_governor_test.rb`); `architecture/BACKLOG.md` §A H23
