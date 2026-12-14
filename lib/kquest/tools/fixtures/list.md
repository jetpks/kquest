## list

The capped node listing (claims then evidence, id ascending — principled
order, L15); the cold-boot overview; cap continuation teaches, never
silently truncates.

### canonical

```json
{"label": "claim"}
```

```text
K1 [urn:claim:brinson-policy-dominance] claim Long-term investment policy explained an average 93.6 percent …
K2 [urn:claim:ff-net-poor] claim Firefighter pension plans …
(capped at 50 rows — resume with after:"K50"; ordering is principled, never shuffled)
```

### refusal: unknown-label

```
REFUSAL: %{named} is not a graph label — legal labels: claim, evidence; label is a TOP-LEVEL key of the call, never a field value; open questions are not a graph label — list them with frontier_list (filed=true beside a chapter, filed=false the unfiled map)
```

EVIDENCE: /Users/eric/architect/spaces/20261110-knowledge-builder/notes/arc-run-20261121T-quest2-teaching-patch.md §preflight 2 hunk 3

### refusal: invalid-cursor

```
REFUSAL: INVALID-CURSOR: after:"%{cursor}" does not address a row this listing issued — a cursor is an id copied from the listing's own lines or its cap note: %{takes}; the letter names the listing (K claims, Q questions, E evidence, C sources) and the ordinal counts from 1
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261130T0708Z-cursor-validation-class.md §The systemic class (the live 2026-11-30 incident: a K-cursor on an evidence listing reached Sequel's offset guard raw)
