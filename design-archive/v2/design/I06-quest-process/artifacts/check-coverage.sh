#!/usr/bin/env bash
# ============================================================================
# kquest I06 quest-process — check-coverage.sh (second edition, DR-16)
# ----------------------------------------------------------------------------
# Validates design/I06-quest-process/ against its second-edition law:
#   1. Traceability: DESIGN.md's traceability table covers R-056..R-065
#      exactly once each, status DESIGNED or DEFERRED; a DEFERRED row names a
#      destination (ENTRY 6–8 or the implementation arc).
#   2. DECISIONS.md structure (the R-2 stub shape): DR-01.. sequential and
#      unique; every record is either a two-line stub (the archived header +
#      " → v2 §<section>", then ONE pointer line with Decision / Rationale /
#      Alternatives considered) or a full record (Status DECIDED or
#      OPERATOR-RULING-NEEDED with the three fields; a ruling-needed record
#      carries Options + Recommendation). The stubs DR-01..DR-15 are the
#      archive's own headers; the re-baseline record (DR-16) is a full record.
#      The six REQUIRED records are present by header token.
#   3. The LAW's stop-rule catalog — config/db/seeds/stop-rules.tsv, read
#      only: structure (the exact 8-column schema, sequential unique rule ids,
#      unique config keys, the enums, no empty cells) and every default's
#      provenance anchored in a PoC-path citation (R-018). The copy under
#      artifacts/ is I06's v1 record — not the subject; it is sha256-pinned by
#      check-transitions.sh.
#   3b. The four calibrations the PoC never measured stay named in the live
#      DECISIONS.md and the v2 DESIGN.md (ruled 2026-11-22; archived with
#      DR-02, DR-07, DR-09).
#   4. Config keys: every config_key of the LAW's catalog is named in
#      DESIGN.md; every dotted key named in DESIGN.md and the LAW's
#      transitions.tsv (the stop-rule namespaces) is a real key — a stop-rule
#      config_key or a quoted key of the machine (config/db/seeds.rb,
#      lib/kquest/orchestrator/*.rb).
#   5. Prior-law immutability: design/I01-core-model/, I02-cross-quest/,
#      I03-retrieval/, I04-agent-loop/ AND I05-tool-surface/ are byte-identical
#      to their committed state (git diff empty vs HEAD, no untracked
#      additions, all tracked files present).
# Exit 0 only on full success. macOS bash 3.2 safe.
# ============================================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
DESIGN="$SCRIPT_DIR/../DESIGN.md"
DECISIONS="$SCRIPT_DIR/../DECISIONS.md"
ARCHIVE_DECISIONS="$ROOT/design-archive/v1/I06-quest-process/DECISIONS.md"
STOP="$ROOT/config/db/seeds/stop-rules.tsv"
TRANS="$ROOT/config/db/seeds/transitions.tsv"
SEEDS_RB="$ROOT/config/db/seeds.rb"
ORCHESTRATOR_DIR="$ROOT/lib/kquest/orchestrator"
WORK="$(mktemp -d /tmp/kquest_i06_cov.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

FAILED=0
fail() { echo "FAIL  $1"; FAILED=$((FAILED+1)); }
pass() { echo "pass  $1"; }

for f in "$DESIGN" "$DECISIONS" "$ARCHIVE_DECISIONS" "$STOP" "$TRANS"; do
  [ -f "$f" ] || { echo "FAIL  missing $f"; exit 1; }
done

echo "== 1. traceability: R-056..R-065 in DESIGN.md =="
i=56
while [ $i -le 65 ]; do
  rid=$(printf 'R-%03d' $i)
  n=$(grep -c "^| $rid |" "$DESIGN" 2>/dev/null)
  n=${n:-0}
  if [ "$n" -ne 1 ]; then
    fail "$rid appears $n times in the traceability table (expected exactly 1)"
    i=$((i+1)); continue
  fi
  row=$(grep "^| $rid |" "$DESIGN")
  status=$(echo "$row" | awk -F'|' '{ gsub(/ /, "", $3); print $3 }')
  case "$status" in
    DESIGNED) pass "$rid DESIGNED" ;;
    DEFERRED)
      if echo "$row" | grep -qE 'ENTRY [6-8]|implementation arc'; then
        pass "$rid DEFERRED -> $(echo "$row" | grep -oE 'ENTRY [6-8]|implementation arc' | head -1)"
      else
        fail "$rid DEFERRED but names no destination ENTRY 6..8 / implementation arc"
      fi ;;
    *) fail "$rid has unrecognized status '$status' (want DESIGNED or DEFERRED)" ;;
  esac
  i=$((i+1))
done

echo "== 2. DECISIONS.md structure (the R-2 stub shape) =="
grep '^## DR-' "$DECISIONS" > "$WORK/headers" || true
grep '^## DR-' "$ARCHIVE_DECISIONS" > "$WORK/arch_headers" || true
nrec=$(wc -l < "$WORK/headers" | tr -d ' ')
narch=$(wc -l < "$WORK/arch_headers" | tr -d ' ')
if [ "$nrec" -eq 0 ]; then
  fail "no '## DR-' records found in DECISIONS.md"
else
  sed 's/^## DR-//; s/ .*//' "$WORK/headers" > "$WORK/nums"
  uniq_dupes=$(sort "$WORK/nums" | uniq -d | tr -d '\n' | sed 's/ /,/g')
  seq -w 1 "$nrec" > "$WORK/want"
  if cmp -s "$WORK/want" "$WORK/nums" && [ -z "$uniq_dupes" ]; then
    pass "DR numbering sequential DR-01..DR-$(printf '%02d' "$nrec"), all unique"
  else
    fail "DR numbering not sequential from 01 or not unique (dupes: '$uniq_dupes'): got $(tr '\n' ' ' < "$WORK/nums")"
  fi
  [ "$narch" -ge 1 ] && pass "the archive carries $narch records (design-archive/v1/I06-quest-process/DECISIONS.md)" \
                    || fail "the archive's DECISIONS.md carries no '## DR-' records"
  [ "$nrec" -gt "$narch" ] && pass "$narch stubs + $((nrec - narch)) full record(s) follow" \
                          || fail "the live file has $nrec records for $narch archived — no re-baseline record follows the stubs"

  awk -v d="$WORK" '
    /^## DR-/ { n++; close(f); f = sprintf("%s/blk_%02d", d, n); next }
    /^## /    { close(f); f = ""; next }
    f != ""  { print > f }
  ' "$DECISIONS"

  k=1
  nstub=0
  while [ $k -le "$nrec" ]; do
    dr=$(printf 'DR-%02d' $k)
    blk="$WORK/blk_$(printf '%02d' $k)"
    header=$(sed -n "${k}p" "$WORK/headers")
    if echo "$header" | grep -qE ' → v2 §[0-9]+(\.[0-9]+)?(, §[0-9]+(\.[0-9]+)?)*$'; then
      # a two-line stub: the archived header byte-identical through the title
      arch=$(sed -n "${k}p" "$WORK/arch_headers")
      base_header=$(echo "$header" | sed -E 's/ → v2 §.*$//')
      if [ -z "$arch" ]; then
        fail "$dr is a stub but the archive has no record $k"
      elif [ "$base_header" != "$arch" ]; then
        fail "$dr stub header is not the archived record's header:"; echo "      stub:    $base_header"; echo "      archive: $arch"
      fi
      nonblank=$(grep -c . "$blk")
      if [ "$nonblank" = 1 ] && grep -qE '^\*\*Decision:\*\* stated at v2 §[0-9.]+(, §[0-9.]+)*\. \*\*Rationale:\*\* archived with the record \(design-archive/v1/I06-quest-process/DECISIONS\.md\)\. \*\*Alternatives considered:\*\* archived with the record\.$' "$blk"; then
        pass "$dr stub (archived header → v2 §, one pointer line)"
      else
        fail "$dr stub body is not exactly one pointer line of the ruled form ($nonblank non-blank line(s))"
      fi
      nstub=$((nstub+1))
    else
      ok=1
      for field in "Decision" "Rationale" "Alternatives considered"; do
        marker_line=$(grep -n "\*\*${field}" "$blk" | head -1 | cut -d: -f1)
        if [ -z "$marker_line" ]; then
          fail "$dr missing a '**${field}**' field"; ok=0; continue
        fi
        rest=$(sed -n "${marker_line}p" "$blk" | sed "s/.*\*\*${field}[^*]*\*\*//")
        if [ -z "$(echo "$rest" | tr -d '[:space:]')" ]; then
          nxt=$(sed -n "$((marker_line+1))p" "$blk")
          if [ -z "$nxt" ] || echo "$nxt" | grep -q '^\*\*[A-Z]'; then
            fail "$dr field '$field' is empty"; ok=0
          fi
        fi
      done
      [ $ok -eq 1 ] && pass "$dr full record has non-empty Decision/Rationale/Alternatives"
      status_line=$(grep -m1 '\*\*Status:\*\*' "$blk" | sed 's/.*\*\*Status:\*\* *//')
      case "$status_line" in
        DECIDED*) ;;
        OPERATOR-RULING-NEEDED*)
          if grep -q '\*\*Options:\*\*' "$blk" && grep -q '\*\*Recommendation:\*\*' "$blk"; then
            pass "$dr OPERATOR-RULING-NEEDED with Options + Recommendation"
          else
            fail "$dr flagged OPERATOR-RULING-NEEDED but lacks Options/Recommendation"
          fi ;;
        "") fail "$dr has no '**Status:**' line" ;;
        *) fail "$dr has unrecognized Status '$status_line' (want DECIDED or OPERATOR-RULING-NEEDED)" ;;
      esac
    fi
    k=$((k+1))
  done
  [ "$nstub" = "$narch" ] && pass "$nstub stubs = the archive's $narch records, in order" \
                         || fail "$nstub stubs for $narch archived records (every archived DR is stubbed, in order)"

  echo "== 2b. the six REQUIRED decision records =="
  for token in "exit discipline defaults" "plateau window" "MAX_PHASES" \
               "briefing autonomy" "re-synthesis model" "phase-cap"; do
    if grep -i -q -- "$token" "$WORK/headers"; then
      pass "required record present (header token '$token')"
    else
      fail "required record MISSING (no DR header matching '$token')"
    fi
  done
fi
echo "info  OPERATOR-RULING-NEEDED records: $(grep -c '\*\*Status:\*\* OPERATOR-RULING-NEEDED' "$DECISIONS")"

echo "== 3. the LAW's stop-rule catalog: $STOP =="
if [ "$(head -n 1 "$STOP")" = "$(printf 'rule_id\tscope\tmetric\tdefault\toperator\taction\tprovenance\tconfig_key')" ]; then
  pass "header is the exact 8-column law schema"
else
  fail "header mismatch: got '$(head -n 1 "$STOP")'"
fi
tail -n +2 "$STOP" > "$WORK/srows"
NSROWS=$(wc -l < "$WORK/srows" | tr -d ' ')
pass "$NSROWS stop-rule rows"
awk -F'\t' 'NF != 8 { print NR": "NF" fields" }' "$WORK/srows" > "$WORK/sbadwidth"
[ -s "$WORK/sbadwidth" ] && { fail "stop-rule rows with wrong field count:"; sed 's/^/      /' "$WORK/sbadwidth"; } || pass "every row has 8 tab-separated fields"
cut -f1 "$WORK/srows" | sed 's/^SR-0*//; s/^0*//' | awk 'BEGIN{i=0} {i++; if ($1 != i) { print "expected " i " got " $1; exit 1 }}' > "$WORK/sseq" || fail "rule_ids not sequential SR-01..SR-NN: $(cat "$WORK/sseq")"
if awk -F'\t' '{print $1}' "$WORK/srows" | sort | uniq -d | grep -q .; then
  fail "duplicate rule_id: $(awk -F'\t' '{print $1}' "$WORK/srows" | sort | uniq -d | tr '\n' ' ')"
else
  pass "rule_ids unique and sequential (SR-01..SR-$(printf '%02d' "$NSROWS"))"
fi
BADSCOPE=$(awk -F'\t' '$2 != "quest" && $2 != "phase" { print $1 }' "$WORK/srows" | tr '\n' ' ')
[ -n "$BADSCOPE" ] && fail "scope values outside {quest,phase}: $BADSCOPE" || pass "scope values all quest|phase"
BADOP=$(awk -F'\t' '$5 != ">" && $5 != ">=" && $5 != "<" && $5 != "<=" && $5 != "=" { print $1" op="$5 }' "$WORK/srows" | tr '\n' '; ')
[ -n "$BADOP" ] && fail "operator values outside the comparison enum: $BADOP" || pass "operator values all in {>,>=,<,<=,=}"
BADACT=$(awk -F'\t' '$6 != "route-to-synthesis" && $6 != "pause-and-present" && $6 != "stop-loud" && $6 != "adjust" { print $1" action="$6 }' "$WORK/srows" | tr '\n' '; ')
[ -n "$BADACT" ] && fail "action values outside the ruled enum: $BADACT" || pass "action values all in the ruled enum"
if cut -f8 "$WORK/srows" | sort | uniq -d | grep -q .; then
  fail "duplicate config_key: $(cut -f8 "$WORK/srows" | sort | uniq -d | tr '\n' ' ')"
else
  pass "config_keys unique ($NSROWS keys)"
fi
EMPTY=$(awk -F'\t' '$3 == "" || $4 == "" || $7 == "" || $8 == "" { print $1 }' "$WORK/srows" | tr '\n' ' ')
[ -n "$EMPTY" ] && fail "empty metric/default/provenance/config_key cells: $EMPTY" || pass "no empty metric/default/provenance/config_key cells"
NOPOC=$(awk -F'\t' '$7 !~ /^\/Users\/eric\/architect\/spaces\/20261110-knowledge-builder\// { print $1 }' "$WORK/srows" | tr '\n' ' ')
[ -n "$NOPOC" ] && fail "rows whose provenance carries NO PoC-path citation: $NOPOC" || pass "every default's provenance is anchored in a PoC-path citation (R-018)"

echo "== 3b. the four unmeasured calibrations stay named (ruled 2026-11-22; archived with DR-02, DR-07, DR-09) =="
for key in quest.frontier_floor_mass descent.mass_decay_cut_fraction quest.token_budget quest.spend_budget_usd; do
  if grep -qF -- "$key" "$STOP" && grep -qF -- "$key" "$DECISIONS" && grep -qF -- "$key" "$DESIGN"; then
    pass "$key is a rule of the law's catalog, named in DECISIONS.md and DESIGN.md"
  else
    fail "$key must be a config_key of the law's stop-rules.tsv AND named in the live DECISIONS.md and the v2 DESIGN.md"
  fi
done

echo "== 4. config keys: the law's catalog vs DESIGN.md + the law's transitions =="
cut -f8 "$WORK/srows" | sort -u > "$WORK/keys_stop"
{ grep -ohE '"(quest|phase|descent|engine|tools|assurance|llm_providers|verification|synthesis|session|frontier_build|decompose)\.[a-z][a-z0-9_]*"' "$SEEDS_RB" "$ORCHESTRATOR_DIR"/*.rb 2>/dev/null | tr -d '"'; } | sort -u > "$WORK/keys_machine"
echo "info  $(wc -l < "$WORK/keys_machine" | tr -d ' ') quoted config keys read from the machine (config/db/seeds.rb, lib/kquest/orchestrator/*.rb)"
: > "$WORK/keys_unnamed"
while IFS= read -r key; do grep -qF -- "$key" "$DESIGN" || echo "$key" >> "$WORK/keys_unnamed"; done < "$WORK/keys_stop"
ONLY_STOP=$(tr '\n' ' ' < "$WORK/keys_unnamed")
[ -n "$ONLY_STOP" ] && fail "config keys of the law's stop-rules.tsv never named in DESIGN.md: $ONLY_STOP" \
                   || pass "every config_key of the law's catalog ($(wc -l < "$WORK/keys_stop" | tr -d ' ')) is named in DESIGN.md"
perl -ne 'while (/(?<![\/\w-])(?:quest|phase|descent|engine|synthesis|verification|session|frontier_build|decompose)\.[a-z][a-z0-9_]*/g) { print "$&\n" }' \
  "$DESIGN" "$TRANS" | sort -u > "$WORK/keys_docs"
cat "$WORK/keys_stop" "$WORK/keys_machine" | sort -u > "$WORK/keys_real"
ONLY_DOCS=$(comm -23 "$WORK/keys_docs" "$WORK/keys_real" | tr '\n' ' ')
[ -n "$ONLY_DOCS" ] && fail "dotted keys named in DESIGN/transitions that no machine reads (stop-rules.tsv, seeds.rb, orchestrator): $ONLY_DOCS" \
                   || pass "every dotted key named in DESIGN.md + the law's transitions.tsv ($(wc -l < "$WORK/keys_docs" | tr -d ' ')) is a stop-rule key or a quoted key of the machine"

echo "== 5. prior-law immutability (I01+I02+I03+I04+I05 byte-identical) =="
if ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  fail "worktree is not a git repository — cannot verify prior-law immutability"
else
  head_sha=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)
  echo "info  worktree HEAD: $head_sha"
  for dir in design/I01-core-model design/I02-cross-quest design/I03-retrieval design/I04-agent-loop design/I05-tool-surface; do
    drift=""
    git -C "$ROOT" diff --quiet HEAD -- "$dir" || drift="diff"
    [ -n "$(git -C "$ROOT" status --porcelain -- "$dir")" ] && drift="$drift status"
    missing=""
    for tf in $(git -C "$ROOT" ls-files -- "$dir"); do
      [ -f "$ROOT/$tf" ] || missing="$missing $tf"
    done
    if [ -n "$drift" ] || [ -n "$missing" ]; then
      fail "$dir/ DRIFTED from ratified state ($drift$missing):"
      git -C "$ROOT" status --porcelain -- "$dir" | sed 's/^/      /'
      git -C "$ROOT" diff --stat HEAD -- "$dir" | sed 's/^/      /'
    else
      nfiles=$(git -C "$ROOT" ls-files -- "$dir" | wc -l | tr -d ' ')
      pass "$dir/ byte-identical to ratified state ($nfiles tracked files, diff empty, no untracked)"
    fi
  done
fi

if [ "$FAILED" -eq 0 ]; then
  echo "check-coverage: PASS"
  exit 0
else
  echo "check-coverage: FAIL ($FAILED problems)"
  exit 1
fi
