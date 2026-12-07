## edit

The operator's pen on ONE chapter — accepted (`active`) or staged
(`proposed`). `position=` is REQUIRED and addresses the chapter; any subset of
`title=`, `intent=`, `theta=` and `expansion=` is written, and every field the
call does not name is left exactly as it was.

`theta=` takes the dial's three values (`depth`, `balanced`, `breadth`) and
`expansion=` the three stances (`aspect`, `refinement`, `rival`); each needs
`reason=` — the one line saying why this value and not another — because the
value travels with its why. The columns then say `theta_set_by=operator` or
`expansion_set_by=operator`: an override is a visible disposition, never an
invisible column.

`edit` carries NO `state` and NO `position`: one door per transition. A
proposal is minted by `propose`, accepted or rejected by `dispose`, and a
chapter's `active`/`further_work`/`retired` lifecycle has no door here.

`title=` is the operator's own text. There is no sentence-slicing anywhere: a
title that runs long stays long, and the whole question stays in `intent=`.

### canonical

```json
{"position": 3, "title": "What the 93.6 percent actually measures", "intent": "whether the 1986 Brinson study separates the policy component from active allocation"}
```

```json
{"position": 3, "theta": "depth", "reason": "this chapter's answer is load-bearing for the report's verdict"}
```

```json
{"position": 5, "expansion": "rival", "reason": "the operator judges the staged cut an alternative explanation, not a narrower one"}
```

### refusal: operator-only

```
REFUSAL: OPERATOR-ONLY: this session's driver is %{driver} — the pen is the OPERATOR's: the agent proposes and the operator disposes, and a chapter's title, intent, θ and stance are the operator's to write (BRIEF §6 L20)
```

EVIDENCE: BRIEF §6 L20 (one tree, the pen is shared — the operator's half)

### refusal: unknown-chapter

```
REFUSAL: UNKNOWN-CHAPTER: chapter %{chapter} is not a chapter of this quest — position= takes a position from the chapter list in this prompt (1, 2, …); re-read the list and re-submit
```

EVIDENCE: config/db/migrate/20261202040000_add_chapters.rb § uq_chapters_quest_position

### refusal: no-fields

```
REFUSAL: NO-FIELDS: the call names none of the fields the pen writes — pass at least one of %{fields}; absent fields are untouched, so a call that names none changes nothing
```

EVIDENCE: BRIEF §6 L20 (the pen writes values; it does not rewrite the row)

### refusal: theta-unknown

```
REFUSAL: THETA-UNKNOWN: %{got} is not a θ — the dial admits %{takes}; θ is the shape of attention, never a free-form label (ck_chapters_theta is its schema)
```

EVIDENCE: config/db/migrate/20261207120000_theta_replaces_mode.rb § ck_chapters_theta

### refusal: reason-required

```
REFUSAL: REASON-REQUIRED: %{field} carries no why — a value travels with its reason (provenance is the law): pass reason="…" naming why this value and not another
```

EVIDENCE: config/db/migrate/20261209090000_proposal_unit.rb § ck_chapters_expansion_provenance
