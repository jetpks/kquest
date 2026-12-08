## report_bind

The deterministic finalization pass (I02 §9): builds the citation index
(the quest's staged corpus — every role, staging order), extracts inline
ordinals `[^n]`, binds each to a `report_citations` row, renders the
footnote block, scans the body for transcribed hashes, and flips the
standing pointer — all in one transaction; same body + corpus + manifest =
same output, byte-for-byte.

### canonical

```json
{"version": "draft"}
```

```text
report_bind: version 3 bound — citations=26 ordinals dense footnote block rendered standing=true
```

### refusal: ordinal-unbound

```
REFUSAL: ORDINAL-UNBOUND: citation %{ordinal} does not resolve (first appears %{section}) — the quest's staged corpus %{corpus} and the import manifest %{imports}; cite inside that range, or stage the source first (web_fetch save:true) and re-bind
```

EVIDENCE: design/I02-cross-quest/DESIGN.md §9

### refusal: import-unmarked

```
REFUSAL: IMPORT-UNMARKED: %{ordinal} resolves to a source outside this quest's corpus (first appears %{section}) — out-of-corpus citations must ride the import manifest (minted by tooling at context assembly, never by the model); own-quest evidence or explicitly marked imports, never silent
```

EVIDENCE: design/I02-cross-quest/DESIGN.md §9

### refusal: hash-transcription

```
REFUSAL: HASH-TRANSCRIPTION: the body contains a kb: hash — the model never transcribes hashes; citations are corpus ordinals [^n] (the source's C<n> staging ordinal in source_list) and the binding pass resolves them to urns; replace the hash with its ordinal and re-bind
```

EVIDENCE: design/I02-cross-quest/DESIGN.md §9

### refusal: finish-requires-bound-version

```
REFUSAL: FINISH-REQUIRES-BOUND-VERSION: finish requires a standing bound version — draft and bind one, then finish: report_draft each section of the report, then report_bind to stand and bound it, and only then end with your summary — a synthesis phase cannot complete without a standing bound version
```

EVIDENCE: BRIEF §4 What ends a quest / §6 L14 (a crossing never produces a reportless quest); notes/finding-20261207T1016Z-depth-synthesis-died-without-a-bound-report.md (the refusal was correct and only ever emitted after the attempt could no longer be saved); I50 `proposal-unit`'s `addition-is-a-proposal` shape (the agent's fix is named in the refusal, never a raw error)
