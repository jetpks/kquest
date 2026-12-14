## web_search

Query the web for candidate sources; every hit is minted as `SR<n>`
(quest-global, monotonic — fetch it with `result:"SR<n>"` exactly as
served) and the ledger remembers every hit; a hit whose page is already
saved marks `saved as C<n>`; every result carries the frozen
budget echo (advisory lines teach); when the web-call budget line is
HARD and exhausted, the call is refused before the wire.

### canonical

```json
{"query": "Brinson Hood Beebower 1986 Determinants of Portfolio Performance Financial Analysts Journal", "max_results": 5}
```

```text
web_search: SR1 https://jstor.org/… "Determinants of Portfolio Performance II…" — the study's own data …
web_calls=42/1400
```

### refusal: budget-exceeded

```
REFUSAL: BUDGET-EXCEEDED: the web-call budget line for this quest is exhausted (%{line}) — work the saved corpus instead: source_list, source_grep, source_read, retrieve; a budget stop routes to synthesis (the never-reportless finisher), never a silent stop
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261122T-quest2-arc-summary.md §Organic exits were all reportless

### refusal: provider-rate-limited

```
REFUSAL: PROVIDER-RATE-LIMITED: the web provider rate-limited the search (HTTP %{status}) — no hit was minted; wait before retrying the call once, or narrow the query; meanwhile work the saved corpus: source_list, source_grep, source_read, retrieve
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (the I62 judge's finding F1, `build/judge/I62-verdict.md` §8 — the wire's non-2xx arm wedged the reactor and raised a raw class; a rate limit is transient: the LLM side's FM-07 vocabulary, `test/engine/retry_governor_test.rb`)

### refusal: provider-credential-rejected

```
REFUSAL: PROVIDER-CREDENTIAL-REJECTED: the web provider rejected its credential (HTTP %{status}) — an operator matter (the web provider's key), not yours; no hit was minted; every web call fails until the operator fixes the key: stop calling the web tools, work the saved corpus: source_list, source_grep, source_read, retrieve, and say so in your next line so the operator sees it
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (a provider 401 raised a raw class — L13); the plan ENTRY 1c (an auth failure → the provider rejected the credential — an operator matter, not the model's)

### refusal: provider-request-refused

```
REFUSAL: PROVIDER-REQUEST-REFUSED: the web provider refused the search (HTTP %{status}) — no hit was minted; the request itself is the defect: reword the query and call again (a well-formed, specific query — names, year, venue); meanwhile work the saved corpus: source_list, source_grep, source_read, retrieve — never cite an unfetched page
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (a provider 400 raised a raw class); the plan ENTRY 1c (a bad request — the request was refused, with what to check)

### refusal: provider-failed

```
REFUSAL: PROVIDER-FAILED: the web provider failed or did not answer the search (%{status}) — no hit was minted; retry the call later; meanwhile work the saved corpus: source_list, source_grep, source_read, retrieve — never cite an unfetched page
```

EVIDENCE: notes/ledger-20261208T0805Z-tech-debt-post-arc-4.md §E33 (a provider 5xx, a refused connection, a host that does not resolve, a reply the wire cannot read — one teaching: the provider did not answer; the LLM side's FM-08 server_error vocabulary, `test/engine/retry_governor_test.rb`); `architecture/BACKLOG.md` §A H23
