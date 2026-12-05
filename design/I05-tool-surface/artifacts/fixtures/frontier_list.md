## frontier_list

The frontier listing (I05 DR-16): every OPEN frontier question of the quest
in the `v_frontier_open` order (mass desc) — one line per question naming
what became of it: `beside ch.<n> "<title>"` when it is FILED (filing is
the promotion from map to queue — a filed question is owed by its chapter's
next work round) or `unfiled` (the map). `after` is the K-cursor of the
one cursor law (list's frozen line); `filed` is the boolean filter
(`true`: the questions filed beside a chapter, the queue's needs; `false`:
the unfiled map; omitted: both). Capped at `ui.listing_cap.frontier` with
the honest overflow; an empty listing says so — never the silent empty
string (the two fresh quests' sessions were shown `""` for
`retrieve kinds=["frontier_need"]` after reaching for this name).

### canonical

```json
{}
```

```json
{"filed": false}
```

```text
K12 the Bernstein (2001, CryptoBits) security argument the guide summarizes (u5 r5 mass25) [unfiled]
K3 the Chaum, Fiat & Naor (1988, CRYPTO '88) e-cash papers (u4 r5 mass20) [beside ch.2 "What do the signatures prove"]
(capped at 50 rows — resume with after:"K3"; ordering is principled, never shuffled) (+7 more)
```

### refusal: filed-invalid

```
REFUSAL: FILED-INVALID: %{got} is not true or false — filed= filters the listing: filed=true lists the questions filed beside a chapter (the queue's needs), filed=false the unfiled map; omit it to list both, each line marked beside ch.<n> or unfiled
```

EVIDENCE: lib/kquest/tools/frontier_list.rb § the filed= filter boundary (I05 DR-16 — the parameter is named for what it accepts, DR-14's law)
