#!/usr/bin/env bash
# ============================================================================
# kquest I06 quest-process — check-transitions.sh (second edition, DR-16)
# ----------------------------------------------------------------------------
# SUBJECT: THE LAW — config/db/seeds/transitions.tsv and stop-rules.tsv, read
# only. The two copies under artifacts/ are I06's v1 RECORD (the November
# table: wildcards first, 27 rows) — not law, not required reading. They stay
# byte-identical to their I06-era bytes because three readers resolve them by
# path (test/design/transitions_census_test.rb, I07 check-coverage.sh §4, I08
# check-consumption.sh step 4); this checker pins their sha256.
#   0. The v1 record pinned: artifacts/transitions.tsv and artifacts/stop-rules.tsv
#      carry their I06-era sha256 (RED on any byte change).
#   1. Structure (the law): exact 6-column header; every row 6 fields; guard
#      non-empty; the phase kinds READ FROM THE LIVE CATALOG (ck_phases_kind in
#      config/db/structure.sql) — the four *_ENUM lines below are checked
#      against that catalog, never trusted (the census test reads them).
#   2. The first-match reorder law (I21): every any-* row BELOW every specific
#      row — the from_phase class sequence is specific rows, then wildcards.
#   3. Entry, reachability, no dead ends — the wildcard expansions are READ
#      FROM THE MACHINE (PhaseRunner::WILDCARDS in phase_runner.rb).
#   4. Guard resolution: every identifier resolves in the machine — a
#      GuardValues arm, a config key (stop-rules.tsv or a GuardValues arm), a
#      law view named in I01's DESIGN.md, a mode or kind literal.
#   5. The law as it runs (row shape): the mode hand-offs from both entries,
#      the build loops, the legacy rows unreachable for a mode-bearing quest,
#      the kind loops, the finisher, the zeros-refusal route, never-reportless.
#   6. Evidence column: non-empty; every `design-law (I0N/DR-nn)` resolves to a
#      `## DR-nn ` record of that component's live DECISIONS.md.
#      I01 DR-34 (`library-builds-the-queue`): the exit vocabulary also admits
#      the two map-building labels `survey-build` / `explore-build` — the
#      drained queue's build exit for `survey` and `explore`.
# I06_TRANSITIONS=<path> (and I06_STOP_RULES=<path>) override the SUBJECT —
# the proof run: the v1 record is RED at step 2. Exit 0 only on full success.
# macOS bash 3.2 safe.
# ============================================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
SEEDS="$ROOT/config/db/seeds"
DESIGN_TSV="$SCRIPT_DIR/transitions.tsv"
DESIGN_STOP="$SCRIPT_DIR/stop-rules.tsv"
TRANS="${I06_TRANSITIONS:-$SEEDS/transitions.tsv}"
STOP="${I06_STOP_RULES:-$SEEDS/stop-rules.tsv}"
STRUCTURE="$ROOT/config/db/structure.sql"
RUNNER="$ROOT/lib/kquest/orchestrator/phase_runner.rb"
I01DESIGN="$ROOT/design/I01-core-model/DESIGN.md"
WORK="$(mktemp -d /tmp/kquest_i06_tr.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# The v1 record's bytes (the I06-era files — never retyped, never regenerated).
DESIGN_TSV_SHA256="487822faf053496fdea1251379cfdaec00f68a41d5557e953bdff78360e150a7"
DESIGN_STOP_SHA256="34c860b0c59b87af3cac5829c97032a21c2a3c5b9872d97ae40a1d27c3186ef7"

# The event and exit vocabularies of the law; FROM_ENUM / TO_ENUM are the
# catalog's kinds plus the structural tokens (checked against ck_phases_kind).
FROM_ENUM="briefing-init any-phase any-work-phase any-finisher-phase decompose frontier-build descent synthesis verification descent-drain settle corroborate explore survey remediate"
EVENT_ENUM="phase_complete graph_invalid transcript_ceiling slow_stall_unattended retry_cap_exhausted budget_exhausted phase_cap verification_failed"
TO_ENUM="decompose frontier-build descent synthesis verification descent-drain settle corroborate explore survey remediate quest-done paused stopped"
EXIT_ENUM="autonomy-handoff counter-exit mass-floor-gate mass-decay-armed mass-decay-primary plateau-cut-backstop drained-exit descent-repeat citation-coverage-exit verification-terminal rework-pause route-to-synthesis pause-and-present stop-loud budget-done corroborate-repeat drain-entry drain-repeat explore-repeat graph-remediate queue-drained-exit remediated-return settle-repeat survey-repeat survey-build explore-build"

FAILED=0
fail() { echo "FAIL  $1"; FAILED=$((FAILED+1)); }
pass() { echo "pass  $1"; }

for f in "$TRANS" "$STOP" "$STRUCTURE" "$RUNNER" "$I01DESIGN" "$DESIGN_TSV" "$DESIGN_STOP"; do
  [ -f "$f" ] || { echo "FAIL  missing $f"; exit 1; }
done

echo "== 0. the v1 record pinned (artifacts/*.tsv never move — not law) =="
pin() { # $1 file, $2 want sha256, $3 label
  got=$(shasum -a 256 "$1" | cut -d' ' -f1)
  if [ "$got" = "$2" ]; then
    pass "$3 is byte-identical to its I06-era bytes (sha256 ${2:0:8}…)"
  else
    fail "$3 CHANGED (sha256 ${got:0:12}…, want ${2:0:12}…) — the v1 record never moves; the law of record is $SEEDS"
  fi
}
pin "$DESIGN_TSV" "$DESIGN_TSV_SHA256" "artifacts/transitions.tsv (the v1 record)"
pin "$DESIGN_STOP" "$DESIGN_STOP_SHA256" "artifacts/stop-rules.tsv (the v1 record)"

echo "== 1. structure (the law: $TRANS) =="
if [ "$(head -n 1 "$TRANS")" = "$(printf 'from_phase\tevent\tguard\tto_phase\tphase_kind_exit\tevidence')" ]; then
  pass "header is the exact 6-column law schema"
else
  fail "header mismatch: got '$(head -n 1 "$TRANS")'"
fi
tail -n +2 "$TRANS" > "$WORK/rows"
NROWS=$(wc -l < "$WORK/rows" | tr -d ' ')
[ "$NROWS" -gt 0 ] || fail "no data rows"
echo "info  $NROWS transition rows under test"

grep "CONSTRAINT ck_phases_kind " "$STRUCTURE" | grep -oE "'[a-z-]+'::text" | sed "s/'//g; s/::text//" | LC_ALL=C sort > "$WORK/kinds"
NK=$(wc -l < "$WORK/kinds" | tr -d ' ')
if [ "$NK" -ge 2 ]; then
  pass "$NK phase kinds read from the live catalog (ck_phases_kind): $(tr '\n' ' ' < "$WORK/kinds")"
else
  fail "ck_phases_kind unreadable in config/db/structure.sql ($NK kinds parsed)"
fi
# the vocabulary lines are verified against the catalog, never trusted
echo $FROM_ENUM | tr ' ' '\n' | LC_ALL=C sort > "$WORK/from_enum"
{ echo briefing-init; echo any-phase; echo any-work-phase; echo any-finisher-phase; cat "$WORK/kinds"; } | LC_ALL=C sort > "$WORK/from_want"
if cmp -s "$WORK/from_enum" "$WORK/from_want"; then
  pass "FROM_ENUM is exactly the catalog's kinds + briefing-init + the three wildcards"
else
  fail "FROM_ENUM disagrees with the live catalog: $(diff "$WORK/from_enum" "$WORK/from_want" | tr '\n' ' ') — the vocabulary line follows ck_phases_kind"
fi
echo $TO_ENUM | tr ' ' '\n' | LC_ALL=C sort > "$WORK/to_enum"
{ cat "$WORK/kinds"; printf 'quest-done\npaused\nstopped\n'; } | LC_ALL=C sort > "$WORK/to_want"
if cmp -s "$WORK/to_enum" "$WORK/to_want"; then
  pass "TO_ENUM is exactly the catalog's kinds + quest-done, paused, stopped"
else
  fail "TO_ENUM disagrees with the live catalog: $(diff "$WORK/to_enum" "$WORK/to_want" | tr '\n' ' ') — the vocabulary line follows ck_phases_kind"
fi
echo $EVENT_ENUM | tr ' ' '\n' | LC_ALL=C sort > "$WORK/ev_enum"
echo $EXIT_ENUM | tr ' ' '\n' | LC_ALL=C sort > "$WORK/ex_enum"

awk -F'\t' 'NF != 6 { print NR": "NF" fields" }' "$WORK/rows" > "$WORK/badwidth"
[ -s "$WORK/badwidth" ] && { fail "rows with wrong field count:"; sed 's/^/      /' "$WORK/badwidth"; } || pass "every row has 6 tab-separated fields"

cut -f1 "$WORK/rows" | sort -u > "$WORK/from_vals"
cut -f4 "$WORK/rows" | sort -u > "$WORK/to_vals"
cut -f2 "$WORK/rows" | sort -u > "$WORK/ev_vals"
cut -f5 "$WORK/rows" | sort -u > "$WORK/ex_vals"
BADENUM=0
for val in $(cat "$WORK/from_vals"); do
  grep -qxF "$val" "$WORK/from_want" || { fail "from_phase value '$val' not in the catalog's kinds + briefing-init + any-*"; BADENUM=1; }
done
for val in $(cat "$WORK/to_vals"); do
  grep -qxF "$val" "$WORK/to_want" || { fail "to_phase value '$val' not in the catalog's kinds + quest-done/paused/stopped"; BADENUM=1; }
done
for val in $(cat "$WORK/ev_vals"); do
  grep -qxF "$val" "$WORK/ev_enum" || { fail "event value '$val' not in EVENT_ENUM"; BADENUM=1; }
done
for val in $(cat "$WORK/ex_vals"); do
  grep -qxF "$val" "$WORK/ex_enum" || { fail "phase_kind_exit value '$val' not in EXIT_ENUM"; BADENUM=1; }
done
[ "$BADENUM" -eq 0 ] && pass "from_phase/event/to_phase/phase_kind_exit values all in their vocabularies"

awk -F'\t' '$3 == "" { print NR": empty guard" }' "$WORK/rows" > "$WORK/badguard"
[ -s "$WORK/badguard" ] && { fail "empty guard cells:"; sed 's/^/      /' "$WORK/badguard"; } || pass "no empty guard cells"

echo "== 2. the first-match reorder law (I21): every any-* row BELOW every specific row =="
awk -F'\t' '{ printf "%s", ($1 ~ /^any-/) ? "W" : "S" } END { print "" }' "$WORK/rows" > "$WORK/classes"
FIRST_ANY=$(awk -F'\t' '$1 ~ /^any-/ { print NR; exit }' "$WORK/rows")
LAST_SPECIFIC=$(awk -F'\t' '$1 !~ /^any-/ { n = NR } END { print n+0 }' "$WORK/rows")
if [ -n "$FIRST_ANY" ] && [ "$LAST_SPECIFIC" -ge 1 ] && [ "$FIRST_ANY" -gt "$LAST_SPECIFIC" ]; then
  pass "specific rows 1..$LAST_SPECIFIC precede every any-* row $FIRST_ANY..$NROWS (class sequence $(cat "$WORK/classes"))"
else
  fail "reorder law violated: first any-* row=${FIRST_ANY:-none}, last specific row=$LAST_SPECIFIC (the first applicable row fires — every any-* row must sit BELOW every specific row; class sequence $(cat "$WORK/classes"))"
fi

echo "== 3. entry, reachability, no dead ends (the wildcard expansions read from the machine) =="
awk '/^[[:space:]]*WILDCARDS = \{/ { inb = 1; next }
     inb && /\}\.freeze/ { inb = 0 }
     inb && match($0, /"[a-z-]+" => %w\[[a-z -]+\]/) {
       s = substr($0, RSTART, RLENGTH)
       name = s; sub(/" =>.*/, "", name); gsub(/"/, "", name)
       words = s; sub(/^.*%w\[/, "", words); sub(/\].*$/, "", words); gsub(/[[:space:]]+/, " ", words)
       print name "\t" words
     }' "$RUNNER" > "$WORK/wildcards"
NWILD=$(wc -l < "$WORK/wildcards" | tr -d ' ')
if [ "$NWILD" -eq 3 ]; then
  pass "PhaseRunner::WILDCARDS read from phase_runner.rb ($NWILD expansions: $(cut -f1 "$WORK/wildcards" | tr '\n' ' '))"
else
  fail "PhaseRunner::WILDCARDS unreadable in lib/kquest/orchestrator/phase_runner.rb ($NWILD expansions parsed, want 3)"
fi
expand() { # from_phase value -> the concrete set the machine's WILDCARDS gives it (space-separated)
  line=$(grep "^$1"$'\t' "$WORK/wildcards" | head -1)
  if [ -n "$line" ]; then printf '%s\n' "${line#*$'\t'}"; else printf '%s\n' "$1"; fi
}
# adjacency: only edges between machine nodes count for reachability
{ echo briefing-init; cat "$WORK/kinds"; } > "$WORK/nodes"
: > "$WORK/edges"
while IFS=$'\t' read -r f e g t x ev; do
  for src in $(expand "$f"); do
    if grep -qxF "$t" "$WORK/nodes"; then echo "$src $t" >> "$WORK/edges"; fi
  done
done < "$WORK/rows"
sort -u "$WORK/edges" -o "$WORK/edges"
# the entry kinds: briefing-init is the start; decompose is the build cycle's
# entry (a fresh quest's first phase row — the briefing binds decompose round 1)
printf 'briefing-init\ndecompose\n' > "$WORK/reached"
changed=1
while [ "$changed" -eq 1 ]; do
  changed=0
  while read -r s t; do
    if grep -qx "$s" "$WORK/reached" && ! grep -qx "$t" "$WORK/reached"; then
      echo "$t" >> "$WORK/reached"
      changed=1
    fi
  done < "$WORK/edges"
  sort -u "$WORK/reached" -o "$WORK/reached"
done
UNREACH=""
for k in $(cat "$WORK/kinds"); do
  grep -qx "$k" "$WORK/reached" || UNREACH="$UNREACH $k"
done
[ -z "$UNREACH" ] && pass "every catalog kind is reachable from the entry kinds (briefing-init, decompose)" \
                  || fail "catalog kinds NOT reachable from the entry kinds:$UNREACH (dead law)"
if grep -qxF "quest-done" "$WORK/to_vals"; then
  pass "quest-done appears as a to_phase target (terminal)"
else
  fail "quest-done never targeted — the machine has no completion"
fi
for k in briefing-init $(cat "$WORK/kinds"); do
  if grep -qx "$k" "$WORK/from_vals"; then pass "$k has outbound rows (no dead end)"
  else fail "$k has NO outbound row (dead end)"; fi
done
for t in quest-done paused stopped; do
  if grep -qx "$t" "$WORK/from_vals"; then
    fail "$t appears as from_phase — it is terminal-by-law (I02 lifecycle owns its continuation)"
  else
    pass "$t never appears as from_phase (terminal-by-law)"
  fi
done

echo "== 4. guard resolution (the machine's vocabulary) =="
tail -n +2 "$STOP" | cut -f8 | sort -u > "$WORK/config_keys"
awk '/^[[:space:]]*class GuardValues/ { g = 1 }
     g && /^[[:space:]]*when / { line = $0
       while (match(line, /"[A-Za-z0-9_.]+"/)) { print substr(line, RSTART + 1, RLENGTH - 2); line = substr(line, RSTART + RLENGTH) }
     }' "$RUNNER" | sort -u > "$WORK/guard_names"
grep -E '^[[:space:]]*QUEST_MODES = %w\[' "$RUNNER" | sed -E 's/^.*%w\[//; s/\].*$//' | tr ' ' '\n' | grep . | sort -u > "$WORK/modes"
NMODES=$(wc -l < "$WORK/modes" | tr -d ' ')
[ "$NMODES" -ge 2 ] && pass "GuardValues arms + QUEST_MODES ($NMODES modes) read from phase_runner.rb" \
                   || fail "QUEST_MODES unreadable in phase_runner.rb"
NGUARD=$(wc -l < "$WORK/guard_names" | tr -d ' ')
[ "$NGUARD" -ge 10 ] || fail "GuardValues#resolve arms unreadable in phase_runner.rb ($NGUARD names parsed)"
KEYWORDS="AND OR NOT over none false true"
: > "$WORK/unresolved"
while IFS=$'\t' read -r f e g t x ev; do
  [ "$g" = "none" ] && continue
  for tok in $(echo "$g" | grep -oE '[A-Za-z_][A-Za-z0-9_.-]*'); do
    echo $KEYWORDS | tr ' ' '\n' | grep -qx "$tok" && continue
    case "$tok" in
      *.*)
        { cat "$WORK/config_keys"; cat "$WORK/guard_names"; } | grep -qxF "$tok" \
          || echo "row[$f/$e]: config key '$tok' is neither a stop-rules config_key nor a GuardValues arm" >> "$WORK/unresolved" ;;
      v_*)
        { grep -q "$tok" "$I01DESIGN" && grep -qxF "$tok" "$WORK/guard_names"; } \
          || echo "row[$f/$e]: law view '$tok' is not named in I01 DESIGN.md and resolved by GuardValues" >> "$WORK/unresolved" ;;
      *)
        { grep -qxF "$tok" "$WORK/guard_names" || grep -qxF "$tok" "$WORK/modes" || grep -qxF "$tok" "$WORK/kinds"; } \
          || echo "row[$f/$e]: identifier '$tok' resolves nowhere in the machine (not a GuardValues arm, a mode or a kind)" >> "$WORK/unresolved" ;;
    esac
  done
done < "$WORK/rows"
if [ -s "$WORK/unresolved" ]; then
  fail "unresolved guard identifiers:"; sort -u "$WORK/unresolved" | sed 's/^/      /'
else
  pass "every guard identifier resolves in the machine (GuardValues arm / config key / law view / mode or kind literal)"
fi

echo "== 5. the law as it runs (row shape) =="
MODE_KINDS=""
for m in $(cat "$WORK/modes"); do
  t1=$(awk -F'\t' -v m="$m" '$1 == "briefing-init" && $2 == "phase_complete" && $3 == "agenda_staged AND quest_mode = " m { print $4 }' "$WORK/rows" | head -1)
  t2=$(awk -F'\t' -v m="$m" '$1 == "decompose" && $2 == "phase_complete" && $3 == "quest_mode = " m { print $4 }' "$WORK/rows" | head -1)
  if [ -n "$t1" ] && [ -n "$t2" ] && [ "$t1" = "$t2" ]; then
    pass "mode $m hands off to $t1 from BOTH entries (briefing-init: agenda_staged AND quest_mode; decompose: quest_mode)"
    MODE_KINDS="$MODE_KINDS $t1"
  else
    fail "mode $m: the entry rows disagree or are missing (briefing-init → '${t1:-none}', decompose → '${t2:-none}')"
  fi
done
# the legacy rows sit below every mode row, so a mode-bearing quest never reaches them
for f in briefing-init decompose; do
  last_mode=$(awk -F'\t' -v f="$f" '$1 == f && $2 == "phase_complete" && index($3, "quest_mode") { n = NR } END { print n+0 }' "$WORK/rows")
  first_legacy=$(awk -F'\t' -v f="$f" '$1 == f && $2 == "phase_complete" && !index($3, "quest_mode") { print NR; exit }' "$WORK/rows")
  if [ "$last_mode" -ge 1 ] && { [ -z "$first_legacy" ] || [ "$last_mode" -lt "$first_legacy" ]; }; then
    if [ -z "$first_legacy" ]; then
      pass "every $f phase_complete row reads the mode (no legacy row exists)"
    else
      pass "$f: every mode row ($last_mode rows) precedes the legacy rows ($first_legacy..) — unreachable for a mode-bearing quest"
    fi
  else
    fail "$f: a legacy (non-quest_mode) phase_complete row precedes a mode row (first legacy ${first_legacy:-none}, last mode $last_mode)"
  fi
done
for pair in "report v_decompose_remaining" "report v_unbuilt_chapters" "depth v_unbuilt_chapters"; do
  m=${pair%% *}; v=${pair##* }
  loop=$(awk -F'\t' -v m="$m" -v v="$v" '$1 == "decompose" && $2 == "phase_complete" && $4 == "decompose" && index($3, "quest_mode = " m) && index($3, v " > 0") { print NR; exit }' "$WORK/rows")
  hand=$(awk -F'\t' -v m="$m" '$1 == "decompose" && $2 == "phase_complete" && $3 == "quest_mode = " m { print NR; exit }' "$WORK/rows")
  if [ -n "$loop" ] && [ -n "$hand" ] && [ "$loop" -lt "$hand" ]; then
    pass "the $m build loops while $v > 0 (row $loop) ABOVE its hand-off (row $hand)"
  else
    fail "the $m build loop on $v is missing or sits below the hand-off (loop row '${loop:-none}', hand-off row '${hand:-none}')"
  fi
done
for m in breadth library; do
  n=$(awk -F'\t' -v m="$m" '$1 == "decompose" && index($3, "quest_mode = " m) && (index($3, "v_unbuilt_chapters") || index($3, "v_decompose_remaining"))' "$WORK/rows" | wc -l | tr -d ' ')
  [ "$n" = 0 ] && pass "the $m build has no coverage loop (one round, then the budget is the terminus)" \
                || fail "the $m build carries $n coverage/unmined loop rows — its terminus is the budget"
done
for k in $MODE_KINDS; do
  loop=$(awk -F'\t' -v k="$k" '$1 == k && $2 == "phase_complete" && $4 == k && index($3, "queue > 0") { print NR; exit }' "$WORK/rows")
  drain=$(awk -F'\t' -v k="$k" '$1 == k && $2 == "phase_complete" && $4 == "synthesis" && index($3, "queue = 0") { print NR; exit }' "$WORK/rows")
  budget=$(awk -F'\t' -v k="$k" '$1 == k && $2 == "budget_exhausted" && $4 == "quest-done" && $5 == "budget-done" { print NR; exit }' "$WORK/rows")
  wcover=$(awk -F'\t' '$1 == "any-work-phase" && $2 == "budget_exhausted" { print NR; exit }' "$WORK/rows")
  if [ -z "$loop" ]; then
    fail "kind $k has no self-loop row (the queue still owes work → repeat)"
  elif [ -n "$drain" ]; then
    [ "$loop" -lt "$drain" ] && pass "$k loops while its queue owes (row $loop), then queue-empty → synthesis (row $drain)" \
                            || fail "$k: the queue-empty hand-off (row $drain) precedes the loop row $loop"
  elif [ -n "$budget" ]; then
    { [ "$budget" -lt "$wcover" ] && [ "$wcover" -ge 1 ]; } && pass "$k loops while its queue owes (row $loop); its budget row → quest-done (budget-done, row $budget) sits ABOVE the wildcard (row $wcover)" \
                                                       || fail "$k: the budget-done row $budget does not sit above the any-work-phase budget row ${wcover:-none}"
  else
    fail "kind $k has neither a queue-empty → synthesis row nor a budget_exhausted → quest-done (budget-done) row"
  fi
done
if awk -F'\t' '$1 == "synthesis" && $2 == "phase_complete" && $4 == "verification" && index($3, "citation_coverage")' "$WORK/rows" | grep -q .; then
  pass "synthesis hands off to verification on citation_coverage"
else
  fail "no synthesis → verification row carries citation_coverage"
fi
if awk -F'\t' '$1 == "verification" && $2 == "phase_complete" && $4 == "quest-done" && index($3, "verification_clean")' "$WORK/rows" | grep -q .; then
  pass "verification completes the quest on verification_clean"
else
  fail "no verification → quest-done row carries verification_clean"
fi
if awk -F'\t' '$1 == "verification" && $2 == "verification_failed" && $4 == "paused"' "$WORK/rows" | grep -q .; then
  pass "verification_failed pauses for the operator (rework)"
else
  fail "no verification verification_failed → paused row"
fi
ROUTE=$(awk -F'\t' '$1 == "any-phase" && $2 == "graph_invalid" && $4 == "remediate" && index($3, "v_remediate_streak") && $5 == "graph-remediate" { print NR; exit }' "$WORK/rows")
LOUD=$(awk -F'\t' '$1 == "any-phase" && $2 == "graph_invalid" && $3 == "none" && $4 == "stopped" && $5 == "stop-loud" { print NR; exit }' "$WORK/rows")
NGRAPH=$(awk -F'\t' '$1 == "any-phase" && $2 == "graph_invalid"' "$WORK/rows" | wc -l | tr -d ' ')
if [ -n "$ROUTE" ] && [ -n "$LOUD" ] && [ "$ROUTE" -lt "$LOUD" ] && [ "$NGRAPH" = 2 ]; then
  pass "graph_invalid: the remediate route (row $ROUTE, streak under the cap) fires BEFORE the stop-loud row (row $LOUD)"
else
  fail "graph_invalid rows: route='${ROUTE:-none}' loud='${LOUD:-none}' count=$NGRAPH (want exactly two, the route above the stop-loud)"
fi
NRET=0
for k in $(cat "$WORK/kinds"); do
  n=$(awk -F'\t' -v k="$k" '$1 == "remediate" && $2 == "phase_complete" && $3 == "resumes_kind = " k && $4 == k && $5 == "remediated-return"' "$WORK/rows" | wc -l | tr -d ' ')
  NRET=$((NRET + n))
done
NREMED=$(awk -F'\t' '$1 == "remediate" && $2 == "phase_complete"' "$WORK/rows" | wc -l | tr -d ' ')
{ [ "$NRET" -ge 1 ] && [ "$NRET" = "$NREMED" ]; } && pass "$NRET remediate return rows (resumes_kind = <kind> → <kind>, remediated-return), every kind in the catalog" \
                                           || fail "remediate return rows: $NRET well-formed of $NREMED total"
NR=0
for spec in "any-work-phase budget_exhausted synthesis route-to-synthesis" "any-work-phase phase_cap synthesis route-to-synthesis" "any-finisher-phase budget_exhausted paused pause-and-present" "briefing-init budget_exhausted paused pause-and-present" "briefing-init phase_cap paused pause-and-present"; do
  set -- $spec
  n=$(awk -F'\t' -v a="$1" -v b="$2" -v c="$3" -v d="$4" '$1 == a && $2 == b && $4 == c && $5 == d' "$WORK/rows" | wc -l | tr -d ' ')
  if [ "$n" = 1 ]; then pass "$1 $2 → $3 ($4)"; NR=$((NR + 1)); else fail "want exactly one '$1 $2 → $3 ($4)' row, found $n"; fi
done
NSTOP=$(awk -F'\t' '$4 == "stopped"' "$WORK/rows" | wc -l | tr -d ' ')
NLOUD=$(awk -F'\t' '$4 == "stopped" && $5 == "stop-loud"' "$WORK/rows" | wc -l | tr -d ' ')
{ [ "$NSTOP" = "$NLOUD" ] && [ "$NSTOP" -ge 1 ]; } && pass "stopped is targeted only by stop-loud rows ($NSTOP) — every other stop routes or pauses" \
                                                       || fail "rows targeting stopped: $NSTOP, of which stop-loud: $NLOUD"
BADPAUSE=$(awk -F'\t' '$4 == "paused" && $5 != "pause-and-present" && $5 != "rework-pause" { print NR": "$5 }' "$WORK/rows" | tr '\n' ' ')
[ -z "$BADPAUSE" ] && pass "every row targeting paused carries pause-and-present or rework-pause" \
                   || fail "rows targeting paused with another exit: $BADPAUSE"
BADDONE=$(awk -F'\t' '$4 == "quest-done" && $5 != "verification-terminal" && $5 != "budget-done" { print NR": "$5 }' "$WORK/rows" | tr '\n' ' ')
[ -z "$BADDONE" ] && pass "quest-done is reached only through verification-terminal or budget-done" \
                  || fail "rows targeting quest-done with another exit: $BADDONE"
[ "$NR" = 5 ] && [ "$NSTOP" = "$NLOUD" ] && [ -z "$BADPAUSE" ] && [ -z "$BADDONE" ] \
  && pass "never-reportless: a work phase's budget or cap routes to synthesis; every other stop pauses or is the one loud stop"

echo "== 6. evidence column =="
EMPTYEV=$(awk -F'\t' '$6 == "" { print NR }' "$WORK/rows" | tr '\n' ' ')
[ -z "$EMPTYEV" ] && pass "every row carries an evidence cell" || fail "rows with an empty evidence cell: $EMPTYEV"
: > "$WORK/cit_bad"
cut -f6 "$WORK/rows" | grep -oE 'design-law \(I0[1-6]/DR-[0-9]+\)' | sort -u > "$WORK/cits"
while IFS= read -r cit; do
  [ -n "$cit" ] || continue
  comp=$(echo "$cit" | sed -E 's/^design-law \(I0([1-6])\/(DR-[0-9]+)\)$/\1/')
  dr=$(echo "$cit" | sed -E 's/^design-law \(I0[1-6]\/(DR-[0-9]+)\)$/\1/')
  case "$comp" in
    1) d="I01-core-model";; 2) d="I02-cross-quest";; 3) d="I03-retrieval";;
    4) d="I04-agent-loop";; 5) d="I05-tool-surface";; 6) d="I06-quest-process";;
  esac
  grep -q "^## $dr " "$ROOT/design/$d/DECISIONS.md" 2>/dev/null \
    || echo "evidence cites '$cit' but design/$d/DECISIONS.md carries no '## $dr ' record" >> "$WORK/cit_bad"
done < "$WORK/cits"
NCIT=$(grep -c . "$WORK/cits")
if [ -s "$WORK/cit_bad" ]; then
  fail "unresolved decision-record citations:"; sed 's/^/      /' "$WORK/cit_bad"
else
  pass "$NCIT distinct design-law (I0N/DR-nn) citations resolve to live DECISIONS.md records"
fi

if [ "$FAILED" -eq 0 ]; then
  echo "check-transitions: PASS ($NROWS rows — $TRANS)"
  exit 0
else
  echo "check-transitions: FAIL ($FAILED problems)"
  exit 1
fi
