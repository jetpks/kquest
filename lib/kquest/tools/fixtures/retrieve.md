## retrieve

Hybrid retrieval over chunks/claims/frontier needs: dense + PG FTS legs,
RRF fusion (K=60), per-user AND per-quest scoped — the SESSION's quest by
default (per-quest addressing: K/C/E ordinals and read receipts are
quest-local, so a foreign hit is uncitable here); cross_quest: true is
the explicit opt-in whose foreign hits name their quest of origin; the
uuid-shaped quest parameter is RETIRED (refused). NO model parameter
EVER — the embedding registry is the only model path and kquest resolves
it (I03 G-REG, R-054).

### canonical

```json
{"query": "evidence on asset allocation impact vs stock selection", "kinds": ["chunk", "claim", "frontier_need"], "limit": 10}
```

```json
{"query": "evidence on asset allocation impact vs stock selection", "cross_quest": true, "limit": 5}
```

### answer: no-matches

```text
retrieve: no matches among %{kinds} in this quest — nothing was served (no receipt); widen or reword the query, or use the listing tools: frontier_list for open questions (they are listed, never retrieved), list for claims and evidence, source_grep for a passage
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/plan-20261204T213039Z-skeleton-driven-build.md §Standing context finding 2 (the four sessions shown the empty string for kinds=["frontier_need"] — I05 DR-16: the source_grep zero-matches law, I15)

### refusal: model-name-refused

```
REFUSAL: MODEL-NAME-REFUSED: retrieval takes no model — the embedding registry is the only model path and kquest resolves it; resubmit without the model field; queries name WHAT to find, never HOW it is embedded
```

EVIDENCE: design/I03-retrieval/DECISIONS.md §DR-01

### refusal: quest-param-refused

```
REFUSAL: QUEST-PARAM-REFUSED: %{got} is not a retrieve scope — retrieve is scoped to THIS quest's corpus by default (per-quest K/C/E ordinals and session-quest read receipts make a foreign hit uncitable here); omit the parameter for this quest, or pass "cross_quest":true (a JSON boolean) for a deliberate cross-quest sweep whose foreign hits name their quest of origin
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261130T0704Z-retrieve-cross-quest-scoping.md §candidate 3 (the operator's 2026-11-30T07:10Z ruling: the default flips to the session's quest)
