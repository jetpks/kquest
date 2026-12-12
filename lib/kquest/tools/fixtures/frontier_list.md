## frontier_list

The frontier listing (I05 DR-16, I48 `question-tree`): every OPEN frontier
question of the quest in mass order (`mass desc, question_seq`) — one line
per question, opening with its own alias `Q<n>` (its subject claim's `K<m>`
follows when it has one), and ending with its TREE POSITION: `beside
ch.<n> "<title>" · root` when its branch is FILED (filing is the promotion
from map to queue — a filed question is owed by its chapter's next work
round), `beside ch.<n> "<title>" · descent from Q<m> (<stance>, depth <d>)`
for a child of a filed branch, `unfiled · map root`, or `unfiled · descent
from Q<m> (<stance>, depth <d>)`. `after` is the line's FIRST TOKEN — a
`Q<n>` cursor (`K<n>` still resolves the open question whose subject claim
is that K); `filed` is the boolean filter on the EFFECTIVE filing (`true`:
the questions whose branch stands beside a chapter, the queue's needs;
`false`: the map; omitted: both). `question=Q<n>` is the TRAIL mode — the
ancestry root→self plus the live descendants — and is exclusive of
`after=`/`filed=`. Capped at `ui.listing_cap.frontier` with the honest
overflow; an empty listing says so — never the silent empty string (the two
fresh quests' sessions were shown `""` for
`retrieve kinds=["frontier_need"]` after reaching for this name).

### canonical

```json
{}
```

```json
{"filed": false}
```

```json
{"question": "Q9"}
```

```text
Q12 (K12) the Bernstein (2001, CryptoBits) security argument the guide summarizes (u5 r5 mass25) [unfiled · map root]
Q3 (K3) the Chaum, Fiat & Naor (1988, CRYPTO '88) e-cash papers (u4 r5 mass20) [beside ch.2 "What do the signatures prove" · root]
(capped at 50 rows — resume with after:"Q3"; ordering is principled, never shuffled) (+7 more)
```

### refusal: filed-invalid

```
REFUSAL: FILED-INVALID: %{got} is not true or false — filed= filters the listing: filed=true lists the questions filed beside a chapter (the queue's needs), filed=false the unfiled map; omit it to list both, each line marked beside ch.<n> or unfiled
```

EVIDENCE: lib/kquest/tools/frontier_list.rb § the filed= filter boundary (I05 DR-16 — the parameter is named for what it accepts, DR-14's law)

### refusal: question-mode

```
REFUSAL: QUESTION-MODE: question=<Q-alias> is the TRAIL mode — the ancestry root→self plus the live descendants — and it does not combine with %{got}; drop the other parameter to read the trail, or drop question= to page the listing
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/notes/note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.4 (the ancestry read is what a trail is)

### refusal: unknown-question

```
REFUSAL: UNKNOWN-QUESTION: %{id} is not a question of this quest — a question is addressed by its Q-alias (Q1, Q2, …), the first token on each frontier_list line; list the frontier (frontier_list) and copy the alias, or pose the question first (frontier_add)
```

EVIDENCE: lib/kquest/queries/question_tree.rb § the Q<n> alias derivation (v_question.question_seq — the rank by opened_at, id)
