# Seed data — data-preserving (insert-if-absent / UPDATE-heal), run by
# `hanami db prepare` on EVERY prepare (self-healing: the db always mirrors
# the seed files below, so a mutated seed value is healed at the next
# prepare and the seed-contract gate bites; no seeds statement deletes a
# row quest data can FK-reference — config rows re-heal by key, the D4
# model row and the para-800 strategy row heal IN PLACE, and the jobs are
# never deleted).
#
# Contracts carried here:
#   - The two I06 quest-process TSVs are CONFIG DATA — the LIVE LAW: the
#     app ships its own copies (config/db/seeds/*.tsv) and the runner reads
#     the SEEDED rows (the seeds loader re-heals them on every `hanami db
#     prepare`); the `design/I06-quest-process/artifacts/` copies are I06's
#     FROZEN RECORD, not byte-exact twins — the pre-existing line-3 drift
#     (the FM-02/DR-06 context_window_fraction flip landed in the seeds
#     copy, `9999cea`, never in the design copy) is the standing precedent:
#     the seeds TSVs move, the design artifacts stay at their I06-era bytes;
#     the rows land in `phase_transitions` / `stop_rules` in FILE ORDER,
#     nothing re-encoded, no logic beyond the header assertion + the insert.
#   - The D4 first model registration: bge-m3 via OpenRouter with the I03
#     fixture's fixed uuid `92000000-0000-4000-8000-000000000001`
#     (REQUIRED — `emb_bge_m3_1024`'s CHECK literal pins that uuid).
#     `api_key_ref` is a credential REFERENCE (`env:OPENROUTER_API_KEY` —
#     the I03 DR-07 law's own example form), never key material.
#   - The day-one chunk strategy: `para-800` (I03 §6).
#   - The I13 engine config (I04 §2.5/§7 + DR-09): the 15 loop caps/budget
#     lines with the FROZEN design default values (provenance cites the FM
#     row / design §), advisory by default (DR-09 as ruled); and the two
#     day-one `subagent_profiles` rows VERBATIM from I05 §8 (survey
#     read-only, operator the full 24-tool surface). NO `llm_providers` row
#     is seeded: provider rows are operator/session-minted config.
#   - The I14 tool config (I05 DR-09's caps + D4/I03 G-REG claim-model ref +
#     the CALIBRATED dedup constants): `tool_config` rows, one value carrier
#     per row. The two dedup rows' values are the live recalibration run's
#     chosen constants — provenance cites the committed run record
#     (script/dedup_calibration/record.md); I05 DR-07 ruling A made the
#     pre-calibration values (k=5 / floor 0.6) provisional.
#   - The I15 orchestrator rows (arc ENTRY 4, Part 12): the five phase-kind
#     task texts (the phase prompt's first part — transcribed from the I06
#     §9 Task lines, provenance citing the §), `verification.spot_check_n`
#     (I07 DR-02 ruling A) and `assurance.poll_interval_s` (I08 §3.4
#     default). No engine_config change; no seeded provider rows (tests +
#     scripts upsert their own — the standing law).
#   - The ONE existing-seed-line change (I05 DR-04 operator ruling A,
#     amending I04 DR-09 for this single line): `engine.read_slice_cap_chars`
#     ships mode=hard — the frozen `non-sliced-read` refusal is the
#     hard-mode shape; every other line stays advisory.
#   - NO `web_providers` row is seeded: no live web provider exists day one;
#     the web tools refuse loudly naming the `tools.web_provider` config key
#     until an operator mints a row.

config_dir = File.expand_path(__dir__)
seeds_dir  = File.join(config_dir, "seeds")

require "json" # subagent_profiles.tools / tool_config are jsonb-adjacent inserts

# The calibrated dedup constants (I05 DR-07 ruling A / I14 Part 6): the values
# the live recalibration run chose — see the committed run record
# script/dedup_calibration/record.md (the seeds' provenance cites it).
# Live run 2026-11-24: floor 0.8387 (0 misclassifications over the 42-pair
# dataset, families non-overlapping), k 2.
CALIBRATED_K = 2
CALIBRATED_FLOOR = 0.8387

conn = Kquest::App["db.gateway"].connection

# --- phase_transitions (77 rows, file order = ordinal 1..77; every any-* row is
# --- written BELOW every specific row — the first applicable row fires, so a
# --- kind-specific budget row must sit above the wildcard; I21 reorder law) ---
transitions_header = %w[from_phase event guard to_phase phase_kind_exit evidence]
transitions_lines  = File.readlines(File.join(seeds_dir, "transitions.tsv"), chomp: true)
header = transitions_lines.shift&.split("\t", -1)
unless header == transitions_header
  raise "config/db/seeds/transitions.tsv header drift: #{header.inspect} (expected #{transitions_header.inspect})"
end

conn.transaction do
  conn[:phase_transitions].delete
  transitions_lines.each_with_index do |line, i|
    from_phase, event, guard, to_phase, phase_kind_exit, evidence = line.split("\t", -1)
    conn[:phase_transitions].insert(
      ordinal:         i + 1,
      from_phase:      from_phase,
      event:           event,
      guard:           guard,
      to_phase:        to_phase,
      phase_kind_exit: phase_kind_exit,
      evidence:        evidence
    )
  end
end

# --- stop_rules (19 rows, file order = rule_id order) ------------------------
stop_rules_header = %w[rule_id scope metric default operator action provenance config_key]
stop_rules_lines  = File.readlines(File.join(seeds_dir, "stop-rules.tsv"), chomp: true)
header = stop_rules_lines.shift&.split("\t", -1)
unless header == stop_rules_header
  raise "config/db/seeds/stop-rules.tsv header drift: #{header.inspect} (expected #{stop_rules_header.inspect})"
end

conn.transaction do
  conn[:stop_rules].delete
  stop_rules_lines.each do |line|
    rule_id, scope, metric, default, operator, action, provenance, config_key = line.split("\t", -1)
    conn[:stop_rules].insert(
      rule_id:    rule_id,
      scope:      scope,
      metric:     metric,
      default:    default,
      operator:   operator,
      action:     action,
      provenance: provenance,
      config_key: config_key
    )
  end
end

# --- the D4 first model registration (insert-if-absent / UPDATE-heal) -------
# Data-preserving (the 2026-11-30 FK blow): the old delete+insert re-seed
# raised PG::ForeignKeyViolation against a LIVE db — the quest's own embed
# jobs and vectors FK-reference this row (fk_embed_jobs_model,
# fk_emb_bge_m3_1024_job, fk_emb_bge_m3_1024_model), and deleting the
# referencing jobs first would have destroyed quest data: a seeds block
# never deletes a row quest data can reference. Orphan job cleanup, if
# ever needed, is an operator tool that names what it destroys — the jobs
# are never deleted here. The row is healed IN PLACE: when present, UPDATE
# the D4 law columns ONLY — never status, retired_at, or registered_at
# (lifecycle state: the fk_emb_bge_m3_1024_model FK pins status against
# the live embeddings, ck_emb_bge_m3_1024_status freezes them at
# 'active'); when absent, INSERT exactly as the seed contract pins.
conn.transaction do
  model_id = "92000000-0000-4000-8000-000000000001"
  law = {
    slug:            "bge-m3-1024",
    wire_name:       "bge-m3",
    provider:        "openrouter",
    endpoint:        "https://openrouter.ai/api/v1/embeddings",
    api_key_ref:     "env:OPENROUTER_API_KEY",
    dimensions:      1024,
    metric:          "cosine",
    batch_max_texts: 64,
    input_max_chars: 8192,
    table_name:      "emb_bge_m3_1024"
  }
  if conn[:embedding_models].where(id: model_id).first
    conn[:embedding_models].where(id: model_id).update(law)
  else
    conn[:embedding_models].insert(law.merge(id: model_id, status: "active"))
  end
end

# --- engine_config (18 frozen design defaults, I04 §2.5/§7 + DR-09 + I11) ----
# {key => [value, provenance, mode]} — mode present ONLY for the read_slice
# line (I05 DR-04 ruling A: the ONE hard line); every other line advisory.
ENGINE_CONFIG_DEFAULTS = {
  "engine.transport_retry_cap"           => [3, "FM-05/06/15 (I04 §2.5 L1)"],
  "engine.transport_drain_s"            => [45, "the 2026-11-28 overnight concurrency finding: the gem client and the gateway's per-model pool are one-stream-at-a-time (tart's shape); a fresh-seed retry fired into a still-draining original truncates/hangs behind it — the drain window lets the mid-flight generation finish and release the pool"],
  "engine.rate_limit_retry_cap"          => [5, "FM-07 (I04 §2.5 L1/L3)"],
  "engine.server_error_retry_cap"        => [3, "FM-08 (I04 §2.5 L1)"],
  "engine.stream_retry_cap"              => [2, "FM-13 (I04 §2.5 L1)"],
  "engine.phase_attempt_cap"             => [3, "FM-01 (the PoC's discovered RETRY_CAP=3)"],
  "engine.tool_timeout_s"                => [120, "FM-04 (I04 §2.5 wedge guards)"],
  "engine.subagent_timeout_s"            => [1800, "FM-20 (I04 §6 spawn discipline)"],
  "engine.subagent_status_poll_s"        => [30, "FM-20 (I04 §6 spawn discipline)"],
  "engine.unknown_tool_alert_at"         => [3, "FM-12 (consecutive unknown-tool wedge guard)"],
  "engine.tool_leak_teach_cap"          => [3, "FM-27 (2026-11-29): kept_tool_calls (the tensorfold dialect's unoffered/malformed tool-call leak signal) teaches in-session — corrective user message + audit + alert; past the cap it escalates through the phase-attempt machinery (the FM-01 shape, never silent)"],
  "engine.dropped_chunk_alert_threshold" => [3, "FM-14 (tolerant inbound stream)"],
  "engine.slow_stall_bytes"              => [100, "FM-18 (SLOWSTALL alert, StreamWatch)"],
  "engine.slow_stall_window_s"           => [1200, "FM-18 (SLOWSTALL alert, StreamWatch)"],
  "engine.unattended_pause_s"            => [3600, "FM-18 (unattended window → pause, never kill)"],
  "engine.read_slice_cap_chars"          => [8000, "FM-22 (ContextBudgeter accounting cap; the read-tool refusal is I05 R-052; mode HARD per I05 DR-04 operator ruling A)", "hard"],
  "engine.embed_retry_cap"               => [3, "FM-23 (the shared embed retry classes)"],
  "engine.inference_busy_backoff_cap_s"  => [180, "I11 inference-multiplex (2026-11-30): the gateway's `at_capacity` 429 means waiting, not failing — busy retries are UNBOUNDED, jittered backoff flattened at this cap (busy_backoff_s = rand · min(cap, 0.5 · 2^attempt)); never banked, never paused, never a phase attempt burned (FM-07 untouched: a bare 429 without the code still pauses at the hosted-quota cap)"]
}.freeze

conn.transaction do
  ENGINE_CONFIG_DEFAULTS.each do |key, (value, provenance, mode)|
    conn[:engine_config].where(key: key).delete
    conn[:engine_config].insert(key: key, value: value, mode: mode || "advisory", provenance: provenance)
  end
end

# --- tool_config (the I05 tool caps + the claim-model ref + the CALIBRATED
# --- dedup constants; values from the committed recalibration record) -------
# {key => [num_value, text_value, provenance]} — exactly one value carrier.
TOOL_CONFIG_DEFAULTS = {
  "tools.cap_search_rows"          => [20, nil, "I05 DR-09 (tart's measured caps: search 20 rows / 120-char snippets)"],
  "tools.cap_search_snippet_chars" => [120, nil, "I05 DR-09 (tart's measured caps: search 20 rows / 120-char snippets)"],
  "tools.cap_list_rows"            => [50, nil, "I05 DR-09 (list 50 rows; source_list 50 rows)"],
  "tools.cap_neighbors"            => [50, nil, "I05 DR-09 (neighbors 50 aliases)"],
  "tools.cap_paths_depth"          => [128, nil, "I05 DR-09 (paths depth 128, tart §PATHS_DEPTH_CAP)"],
  "tools.cap_source_list_rows"     => [50, nil, "I05 DR-09 (source_list 50 rows)"],
  "tools.cap_report_section_chars" => [20_000, nil, "I05 DR-09 / fixtures (section-too-large: bodies capped at 20000 chars)"],
  "tools.claim_embedding_model"    => [nil, "92000000-0000-4000-8000-000000000001",
                                       "D4 first model registration + I03 G-REG (the registry is the only model path)"],
  "tools.chunk_embedding_model"    => [nil, "92000000-0000-4000-8000-000000000001",
                                       "plan-20261129T052210Z-chunk-chain ENTRY 1 (the chunk-embed mint at chunk " \
                                       "completion) + I03 G-REG (the registry is the only model path)"],
  "tools.dedup_near_top_k"         => [CALIBRATED_K, nil,
                                       "I05 DR-07 ruling A + I03 DR-15 — CALIBRATED against the real registry model; " \
                                       "run record: script/dedup_calibration/record.md"],
  "tools.dedup_near_floor"         => [CALIBRATED_FLOOR, nil,
                                       "I05 DR-07 ruling A + I03 DR-15 — CALIBRATED against the real registry model; " \
                                       "run record: script/dedup_calibration/record.md"]
}.freeze

conn.transaction do
  TOOL_CONFIG_DEFAULTS.each do |key, (num_value, text_value, provenance)|
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: num_value, text_value: text_value,
                              provenance: provenance)
  end
end

# --- the quest restructure stage 2 rows (I19 `settle`, 2026-12-03) ------------
# The SHARED PREAMBLE every kind's task text carries (prepended at the ONE
# load site, PhaseContract#task_text) + the first work kind's own question.
# The prompt is the codebook (K69; truth-report §7.7): both rows are
# versioned instruments — every edit is a logged change (I01 DR-24).
# --- the I15 orchestrator rows (additive, Part 12) ---------------------------
# The phase-kind task texts (I06 §9's Task lines, verbatim per § — the
# phase prompt's FIRST part; I06 §10.1) + the two assurance/verification
# constants (I07 DR-02 ruling A / I08 §3.4 default).
PHASE_TASK_TEXTS = {
  "phase_task_text.decompose" =>
    [nil,
     "The citable corpus starts EMPTY: you build it — in SMALL bounded " \
     "phases (each phase is ONE context window: complete the goal, the " \
     "next phase continues fresh). THIS phase: work up to %{fan_out} " \
     "direction(s) from the staged agenda sources and topic questions — the " \
     "θ band is %{theta} (%{effort} effort per direction, %{order}). START from the " \
     "UNBUILT CHAPTERS the boundary state lists — the questions no round " \
     "has worked yet — and take your directions from them; when the line " \
     "reads none, mine the UNMINED sources. For each: " \
     "web_search the primary sources (name authors/year/venue), web_fetch " \
     "the best ones, then cite byte-range evidence and claim " \
     "nodes from the FETCHED sources (a citation is the [byte_start, " \
     "byte_end) range a served chunk parcel renders) and seed the frontier " \
     "for those directions ONLY. Already-staged sources (ANY role) are " \
     "citable NOW — cite them directly with no re-fetch; web_search/web_fetch " \
     "only what is NOT yet staged. The agenda documents are likely your best " \
     "primaries. LEAVE YOUR WORK ON THE CHAPTERS (each habit names the " \
     "chapter by its position in the CHAPTERS list): mark every claim you " \
     "add with the chapter it answers (pass chapter_position=<N>); file " \
     "each need you pose beside the chapter whose answer hinges on it " \
     "(frontier_add chapter_position=<N>); at round end declare each " \
     "chapter you worked (chapter_build chapter_position=<N> note=<one " \
     "sentence>). A chapter with none of these reads UNBUILT and the next " \
     "decompose round starts there again. When your directions are mined, " \
     "END the phase with a short text summary (a text answer completes the " \
     "phase).",
     "I06 §9.1 (the decompose Task line; mode-conditioned per I06 §10.1) — " \
     "amended 2026-11-28 shakedown: the frozen line commanded anchoring to a " \
     "corpus that is empty by design with no instruction to build it — every " \
     "model refused or degenerated (correctly); amended again 2026-11-28 " \
     "(R-003): agenda sources are citable — the frontier-build phase owns " \
     "the breadth encouragement, not a citation-permission rule; amended " \
     "again 2026-11-29 (byte-citations): the citation anchor is the served " \
     "byte range, never a reproduced verbatim span; amended 2026-12-05 " \
     "by I26 coverage-gate (ENTRY 3 of notes/plan-20261204T213039Z-" \
     "skeleton-driven-build.md), a logged instrument change (I01 DR-31; " \
     "truth quest K69): the coverage-gated hand-off — the round starts from " \
     "the UNBUILT CHAPTERS and leaves its work on the chapters (the " \
     "chapter_position on claims and filings, chapter_build at round end); " \
     "the prompt names the parameter, the registry teaches the tool names " \
     "(the domain split's abstraction pin)" \
     "; amended 2026-12-07 by I47 theta-replaces-mode, a logged instrument " \
     "change (BRIEF §6 L10; BRIEF §6 L5): the hard-coded breadth setting " \
     "'pick ONE OR TWO directions' — θ ≈ 1.5 written into a prompt with no " \
     "column behind it, unreadable and unsteerable — becomes the closed " \
     "placeholder %{fan_out} plus the band sentence (%{theta} / %{effort} / " \
     "%{order}), substituted at assembly from the ONE band table " \
     "(Kquest::Queries::Theta::BAND): the fan-out is the resolved band's " \
     "CEILING (1 / 2 / 4), never a constant in a text"],
  "phase_task_text.frontier-build" =>
    [nil,
     "Enumerate the topic's clusters against the listing surface. Each " \
     "phase is ONE context window: THIS phase, cover ONE OR TWO clusters " \
     "with no open coverage. Any cluster without citable sources: FETCH " \
     "them first (web_search the primaries — authors/year/venue — then " \
     "web_fetch; fetches stage as citable corpus). From the FETCHED " \
     "sources create evidence-anchored queued claims + frontier entries " \
     "with needs naming primaries (authors/year/venue) until THOSE " \
     "clusters are covered. Already-staged sources (ANY role) are citable " \
     "NOW — anchor directly with no re-fetch; fetch only what is NOT yet " \
     "staged. The agenda documents are likely your best primaries. When " \
     "your clusters are covered, END the phase with a short text summary.",
     "I06 §9.2 (the frontier-build Task line; mass-based, not count-based) — " \
     "amended 2026-11-28 shakedown: same corpus-building instruction as " \
     "decompose (the frozen line assumed a populated corpus); amended again " \
     "2026-11-28 (R-003): agenda sources are citable"],
  "phase_task_text.descent" =>
    [nil,
     "Take the top open frontier item: resolve its descent need (from the " \
     "saved corpus when the target is already saved, else search and fetch " \
     "it), decompose the target, wire derives_from, type terminals, update " \
     "the frontier." \
     " If a genuine attempt cannot reach the primary at all, type the target claim as a residual-uncertainty terminal and close its frontier entry as a refusal — an unreachable primary is a recorded uncertainty, never a grind target.",
     "I06 §9.3 (the descent Task line) — amended 2026-11-30 (endgame-drain): one refusal-teaching sentence — an unreachable-after-genuine-attempt primary closes as a residual-uncertainty terminal + a frontier_close refusal (I06 §4.3, R-064's floor taught at the source)"],
  "phase_task_text.descent-drain" =>
    [nil,
     "ENDGAME DRAIN — the frontier plateaued with open entries remaining: this phase closes the queue, it does not grow it. Work the open frontier STRICTLY in mass order, MULTIPLE entries per session within this context window: a corpus-resolvable entry resolves from the saved corpus and closes internally; a fetch-resolvable entry fetches and closes by fetch. A primary that remains unreachable after a genuine attempt is a residual uncertainty, not a grind target: type the target claim as a residual-uncertainty terminal and close its entry with frontier_close closure_type refusal — never re-pose it. Reseed restraint: frontier_add ONLY for a load-bearing need discovered mid-drain with uncertainty ≥ 4 AND relevance ≥ 5 — never re-pose a closed need, never build the queue. END the phase with a short text summary of what closed and what remains.",
     "I06 §4.3 (ENDGAME DRAIN, R-064) + notes/plan-20261130T192112Z-endgame-drain.md ENTRY 1 (2026-11-30 operator ruling: a phase KIND; prompt-discipline enforcement only; no queue building)"],
  "phase_task_text.system-preamble" =>
    [nil,
     "THE SYSTEM (every work phase carries this preamble — read it first). " \
     "This quest builds a knowledge graph that answers its topic's questions, " \
     "chapter by chapter. A claim closes in ONE of two ways: it TERMINATES in " \
     "evidence (a typed terminal on byte ranges served from a saved source) " \
     "or it DERIVES from parent claims — never both. The frontier of open " \
     "questions is the MAP: it is honest about what is still unknown. Filing " \
     "is the PROMOTION from map to queue: a question filed beside a chapter " \
     "is owed by that chapter's next work round; a question nobody has filed " \
     "is the map (frontier_list lists the frontier, filed or unfiled). " \
     "What IS owed is the QUEUE, listed in this prompt — nothing outside the " \
     "queue is owed. What each band owes is that set filtered by what the band " \
     "does (θ is the shape of attention, read at every boundary: the boundary " \
     "state names it). In the balanced band the queue is the skeleton's owed " \
     "set — each chapter's question's FILED questions and the open claims " \
     "under it — and an unfiled question is never owed: nobody works it; it is " \
     "FILED beside a chapter to become queue. The depth band adds the LINES " \
     "whose terminal leaves reach fewer than two channels. In the breadth " \
     "band the queue is the map's posed-but-untouched questions, worked " \
     "lightly; the map proper — the never-worked, unfiled entries — is the " \
     "churn band's territory, and `stop` says whether an empty owed set ends " \
     "the quest or keeps promoting from it. " \
     "Repetition is not corroboration: a second " \
     "copy of one source is one witness, not two — weigh independence, never " \
     "count copies. When a question cannot be settled honestly, close it as " \
     "undetermined and say why — that is a result, not a failure. When a " \
     "question arises that a chapter's answer hinges on, pose it beside that " \
     "chapter in one call (frontier_add chapter_position=<chapter position>) " \
     "or pose it as an open question first and file that open entry with " \
     "frontier_file, and move on; a filed question is QUEUE, not map — the " \
     "chapter's next work round owes it. THE QUESTIONS FORM A TREE whose " \
     "roots are the chapters: a descent stands under its branch's root and " \
     "inherits its chapter, and the map holds the questions that hang under " \
     "no chapter.",
     "quest restructure stage 2, I19 settle (ENTRY 2) — the SHARED PREAMBLE " \
     "every kind's task text carries: notes/plan-20261202T021930Z-quest-" \
     "restructure.md §2 (the kinds decision; the preamble sketch) + notes/" \
     "plan-20261202T-stage2-work-phase.md §2; the prompt is the codebook " \
     "(truth quest K69; truth-report §7.7: the prompt is decisive for the " \
     "output — a versioned instrument; every edit to this row is a logged " \
     "instrument change, I01 DR-24); warrants K245/K62/K93/K23 (the queue is " \
     "derived, the map is not owed), K60 (repetition is not corroboration), " \
     "truth-report §6.2 (close as undetermined when honest), K111 + §6 " \
     "(filing is the reader's hinge judgment); amended 2026-12-03 by I21 " \
     "explore-survey (ENTRY 4), a logged instrument change (I01 DR-26): the " \
     "map/queue law is stated per MODE — breadth owes the map's " \
     "posed-but-untouched questions at light effort and library owes the " \
     "map's never-worked entries, so the never-owed and do-not-work-them " \
     "clauses are scoped to report and depth; the opening sentence and every " \
     "other clause are byte-identical; amended 2026-12-03 after the stage-2 live " \
     "observation on quest 58020251 (I01 DR-28, a logged instrument change): the " \
     "filing clause teaches the two-step — a new hinge question is POSED as an " \
     "open question first, then filed — the first fresh quest's settle found a " \
     "real hinge, tried to file it with no open entry to file, and was refused " \
     "ENTRY-CLOSED" \
     "; amended 2026-12-05 after the stage-2 live observation on quests 58020251 and b43fa9be (I05 DR-16, a logged instrument change — truth quest K69): the map/queue vocabulary corrected — FILING IS THE PROMOTION from map to queue (a filed question is owed by its chapter's next work round; the unfiled questions are the map); the old 'filed questions are the map — do not work them' clause contradicted SettleQueue, whose needs side IS the filed set, and two fresh quests' settle sessions declined to work anything; the one-call pose-and-file form (frontier_add chapter_position=) is named beside frontier_file" \
     "; amended 2026-12-07 by I47 theta-replaces-mode, a logged instrument " \
     "change (BRIEF §6 L10; BRIEF §6 L5): the map/queue paragraph is " \
     "BAND-parameterised instead of mode-parameterised — the balanced band " \
     "owes the skeleton's derived set, the depth band adds the owed LINES, " \
     "the breadth band is the map's posed-but-untouched questions worked " \
     "lightly, and the map proper (the never-worked, unfiled entries) is the " \
     "churn band's territory with `stop` deciding the terminus; the two-step " \
     "filing clause, the repetition clause and the undetermined clause are " \
     "byte-identical" \
     "; amended 2026-12-08 by I48 question-tree, a logged instrument change " \
     "(BRIEF §6 L10; BRIEF §3, §6 L20): the map/queue paragraph gains the " \
     "TREE — the questions form a tree whose roots are the chapters, a " \
     "descent stands under its branch's root and inherits its chapter, and " \
     "the map holds what hangs under no chapter " \
     "(note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md §2.4); " \
     "every other clause is byte-identical"],
  "phase_task_text.settle" =>
    [nil,
     "THE QUESTION — does this warrant P? You are the SETTLE phase (the " \
     "balanced band — %{effort} effort per question, %{order}): for each " \
     "chapter, are its claims warranted by what the sources " \
     "actually say? Work ONLY the SETTLE QUEUE listed in this prompt: close " \
     "what's filed; file what you find — the MAP (unfiled) line lists the " \
     "unfiled map, and filing is the PROMOTION from map to queue (a filed " \
     "question is owed by its chapter's next settle round); pose a new " \
     "question only when a chapter's answer hinges on it (never re-pose a " \
     "closed need). An open NEED: fetch and mine to close it " \
     "— resolve it from the saved corpus when the target is already staged, " \
     "else web_search the primary (authors, year, venue) and web_fetch it; " \
     "cite the served byte ranges as evidence, wire the claim, then close " \
     "the entry. An open CLAIM: anchor it (cite a fetched or staged source's " \
     "served byte ranges, or set a typed terminal) OR derive it (wire a " \
     "derives_from edge from parent claims) — never both. A primary " \
     "that stays unreachable after a genuine attempt is a residual " \
     "uncertainty, not a grind target: set the target claim's terminal to " \
     "residual-uncertainty and close its entry with closure_type refusal. " \
     "When a question arises that a chapter's ANSWER " \
     "hinges on, pose it beside that chapter in one call — frontier_add " \
     "claim=<K-alias> need=<the question> uncertainty=<1–5> relevance=<1–5> " \
     "chapter_position=<chapter position> — or pose it as an open question " \
     "first and file that open entry — frontier_file claim=<K-alias> " \
     "chapter_position=<chapter position> reason=<one sentence> — and move " \
     "on; a filed question is QUEUE, not map: the chapter's next settle " \
     "round owes it (frontier_file " \
     "files an existing open entry — a claim with none is refused " \
     "entry-closed). A sub-question the QUESTION's own path requires is " \
     "the work, not new scope: pose it under its parent in one call — " \
     "frontier_add parent=<Q-alias> expansion=aspect|refinement|rival " \
     "reason=<one line> need=<the sub-question> uncertainty=<1–5> " \
     "relevance=<1–5> — and it stands under that question and inherits its " \
     "chapter (the questions form a tree whose roots are the chapters). " \
     "What you cannot settle " \
     "honestly stays open — the next round sees it. END the phase with a " \
     "short text summary of what closed and what remains open.",
     "quest restructure stage 2, I19 settle (ENTRY 2) — the report-mode work " \
     "kind's task text, inheriting descent-drain's close-don't-grow " \
     "discipline (config/db/seeds.rb phase_task_text.descent-drain), never " \
     "decompose's pick-directions-and-fetch: notes/plan-20261202T-stage2-" \
     "work-phase.md §2 (the task text's shape; ruling #2 — an owed need is " \
     "fetched and mined to close it) + §7 #7 (operator, verbatim: the " \
     "important part is prompting that clearly explains the system overall " \
     "and the goal we want the phase to accomplish); warrants K245/K62/K93/" \
     "K23 (warrant is question-relative — the queue is read from the " \
     "chapter's question), K19 (the queue empty is done), K276/K279/K278 " \
     "(decomposition is itself a noise producer — audit, never grow), " \
     "K150/K36 (the boundary does not halt — the zeros are reported), " \
     "K111 (filing is the hinge judgment), truth-report §6.2 (the " \
     "asymmetric three-valued rule — close as undetermined when honest), " \
     "K69/§7.7 (the prompt is the codebook; I01 DR-24); amended at the " \
     "pre-landing re-freeze (2026-12-03), a logged instrument change: the " \
     "write verbs are taught ABSTRACTLY (cite / set the terminal / close / " \
     "derive) — the I01 domain-split prompt-text law (the registry teaches " \
     "names; config_rows_test pins the write-tool names out of every task " \
     "text; frontier_file stays named — the plan's own sketch names it); " \
     "amended 2026-12-03 after the stage-2 live observation on quest 58020251 " \
     "(I01 DR-28, a logged instrument change): the frontier_file example uses " \
     "the fields' renamed names (claim= / chapter_position=, I05 DR-14 — " \
     "named for what they accept) and teaches the two-step — a new hinge " \
     "question is POSED first, then filed — the first fresh quest's settle " \
     "followed the old example literally and was refused ENTRY-CLOSED" \
     "; amended 2026-12-05 after the stage-2 live observation on quests 58020251 and b43fa9be (I05 DR-16, a logged instrument change — truth quest K69): the map/queue vocabulary corrected — FILING IS THE PROMOTION from map to queue (a filed question is owed by its chapter's next work round; the unfiled questions are the map); the old 'filed questions are the map — do not work them' clause contradicted SettleQueue, whose needs side IS the filed set, and two fresh quests' settle sessions declined to work anything; the one-call pose-and-file form (frontier_add chapter_position=) is named beside frontier_file" \
     "; amended 2026-12-07 by I47 theta-replaces-mode, a logged instrument " \
     "change (BRIEF §6 L10; BRIEF §6 L5): the opening clause names the resolved " \
     "BAND — %{effort} effort per question and %{order}, substituted from the one " \
     "band table (Kquest::Queries::Theta::BAND) — instead of a mode" \
     "; amended 2026-12-08 by I48 question-tree, a logged instrument " \
     "change (BRIEF §6 L10; BRIEF §3, §5, §6 L20): the descent's one-call " \
     "form is taught — a sub-question the QUESTION's own path requires is " \
     "posed with frontier_add parent=<Q-alias> expansion=aspect|refinement|" \
     "rival reason=<one line>, is the work and not new scope, and inherits " \
     "its branch's chapter (note-20261207T0018Z-theta-question-tree-and-the-" \
     "accept-ladder.md §2.4/§2.5); every other clause is byte-identical"],
  "phase_task_text.corroborate" =>
    [nil,
     "THE QUESTION — what independent LINES support P? You are the " \
     "CORROBORATE phase (the depth band — %{effort} effort per question, " \
     "%{order}): for each claim in the CORROBORATE " \
     "LINES list in this prompt, find a second LINE — not a second copy. " \
     "A LINE is an independent route to the claim: a source that neither " \
     "derives from nor shares a sphere with the sources already on it. " \
     "Repetition is not corroboration: two copies of one source are one " \
     "witness, and N summaries of one document are one witness. Work " \
     "ONLY the SETTLE QUEUE and the CORROBORATE LINES listed in this " \
     "prompt — this phase closes the queue, it does not grow it. An open " \
     "NEED or open CLAIM is worked exactly as the settle phase works it: " \
     "fetch and mine to close a need; anchor or derive an open claim — " \
     "never both. An owed LINE: read for a source that is genuinely " \
     "independent of the sources already on the claim, cite the served " \
     "byte ranges as evidence and wire them to the claim — or wire a " \
     "parent claim that rests on different sources. Every time you cite " \
     "a source, say whether it is independent of the sources already on " \
     "the claim, or say you cannot tell: pass independence=independent " \
     "for a separate line; independence=derives-from or " \
     "independence=same-sphere with independence_of=<that source> when " \
     "the new source depends on or shares a sphere with one already on " \
     "the claim; independence=unknown when you cannot tell — never leave " \
     "independence to be assumed. When you wire a derived claim, declare " \
     "its kind: a restatement has ONE parent and inherits its warrant, " \
     "accumulation means independent lines onto the claim, synthesis " \
     "means a structure none of its parents asserts — pass " \
     "kind=accumulation or kind=synthesis when the second parent is " \
     "wired. When evidence refutes or undercuts a claim rather than " \
     "supporting it, say so on the edge (relation=contradicts, undercuts " \
     "or explains-away): a graph that can only support is not honest. A " \
     "claim whose second line cannot be found after a genuine attempt " \
     "stays on the list — say so in the summary and never manufacture a " \
     "copy. When a question arises that a chapter's ANSWER hinges on, " \
     "pose it beside that chapter in one call — frontier_add " \
     "claim=<K-alias> need=<the question> uncertainty=<1–5> relevance=<1–5> " \
     "chapter_position=<chapter position> — or pose it as an open question " \
     "first and file that open entry — frontier_file claim=<K-alias> " \
     "chapter_position=<chapter position> reason=<one sentence> — and move " \
     "on; a filed question is QUEUE, not map: the chapter's next work " \
     "round owes it. A sub-question the QUESTION's own path requires is the " \
     "work, not new scope: pose it under its parent in one call — " \
     "frontier_add parent=<Q-alias> expansion=aspect|refinement|rival " \
     "reason=<one line> need=<the sub-question> uncertainty=<1–5> " \
     "relevance=<1–5> — and it inherits its branch's chapter. What you " \
     "cannot close honestly stays open — the next round sees it. END the phase " \
     "with a short text summary of what gained a second line and what " \
     "remains owed.",
     "quest restructure stage 2, I20 corroborate (ENTRY 3) — the " \
     "depth-mode work kind's task text, the settle shape " \
     "(config/db/seeds.rb phase_task_text.settle): " \
     "notes/plan-20261202T082938Z-quest-restructure-stage2.md ENTRY 3 " \
     "(the depth question; find a second LINE, not a second copy; the " \
     "independence emitter sentence) + " \
     "notes/plan-20261202T021930Z-quest-restructure.md §2 (the depth " \
     "row) + §4b (the derivation-kind enum — model-proposed, default " \
     "restatement, never gated) + " \
     "notes/plan-20261202T-stage2-work-phase.md §2/§3; warrants K140 " \
     "(the mass-of-evidence model multiplies LINES onto the same " \
     "probandum, so that a defeated item removes one line and leaves the " \
     "rest standing), K60 (N derivative copies carry the weight of one " \
     "witness, never N), K164 (dependence/independence must be elicited " \
     "as an explicit typed per-item field and enforced STRUCTURALLY), " \
     "K303 (the common-sphere condition, stated in Bernheim's German: " \
     "nicht einer gemeinschaftlichen Interessen- oder Kenntnißsphäre), " \
     "K12 (the plurality may be circular; judgment is withheld on one " \
     "source), K130 (a dependent link can only attenuate, never " \
     "amplify), K106 (coherence is not an absolute but a dependent " \
     "quality), K316 (LLMs count token frequency rather than independent " \
     "corroboration), K69 (the prompt is the codebook); truth-report " \
     "§7.10 (the schema imperative), §7.5 (the minimum vocabulary); I01 " \
     "DR-25; amended 2026-12-03 after the stage-2 live observation on quest " \
     "58020251 (I01 DR-28, a logged instrument change): the frontier_file " \
     "example uses the fields' renamed names (claim= / chapter_position=, " \
     "I05 DR-14 — named for what they accept) and teaches the two-step — a " \
     "new hinge question is POSED first, then filed" \
     "; amended 2026-12-05 after the stage-2 live observation on quests 58020251 and b43fa9be (I05 DR-16, a logged instrument change — truth quest K69): the map/queue vocabulary corrected — FILING IS THE PROMOTION from map to queue (a filed question is owed by its chapter's next work round; the unfiled questions are the map); the old 'filed questions are the map — do not work them' clause contradicted SettleQueue, whose needs side IS the filed set, and two fresh quests' settle sessions declined to work anything; the one-call pose-and-file form (frontier_add chapter_position=) is named beside frontier_file" \
     "; amended 2026-12-07 by I47 theta-replaces-mode, a logged instrument " \
     "change (BRIEF §6 L10; BRIEF §6 L5): the opening clause names the resolved " \
     "BAND — %{effort} effort per question and %{order}, substituted from the one " \
     "band table (Kquest::Queries::Theta::BAND) — instead of a mode" \
     "; amended 2026-12-08 by I48 question-tree, a logged instrument change " \
     "(BRIEF §6 L10; BRIEF §5, §6 L20): the same descent sentence as settle " \
     "— a sub-question the QUESTION's own path requires is posed with " \
     "frontier_add parent=<Q-alias> expansion=aspect|refinement|rival " \
     "reason=<one line>, is the work and not new scope, and inherits its " \
     "branch's chapter " \
     "(note-20261207T0018Z-theta-question-tree-and-the-accept-ladder.md " \
     "§2.4/§2.5); every other clause is byte-identical"],
  "phase_task_text.explore" =>
    [nil,
     "THE QUESTION — what else could explain this? You are the EXPLORE phase " \
     "(the breadth band — %{effort} effort per question, %{order}): the point " \
     "is to widen the field of " \
     "rival explanations, not to settle anything. Work ONLY the EXPLORE " \
     "QUEUE listed in this prompt — the questions posed beside a chapter " \
     "that no session has touched yet, in the order they were posed — " \
     "SEVERAL per session. For " \
     "each question: read what is readily available and run the cheap " \
     "diagnosticity filters — does any source speak to it at all, and would " \
     "an answer change the chapter's? Then file its three-valued note and " \
     "move on: LIKELY or POSSIBLE — a source bears on it — close the " \
     "question with closure_type=undetermined and closure_note=<the grade, " \
     "what you found and what you did not>; NOT-DIAGNOSTIC — nothing " \
     "readily available bears on it — close it with closure_type=not-checkable " \
     "and closure_note=<the same, naming what you checked>. Attach the " \
     "sources you read as evidence on the claim (cite the served byte " \
     "ranges), but NEVER set a terminal, NEVER wire a derivation, NEVER mint " \
     "a claim from this pass: a light pass records a grade, not a verdict — " \
     "a question that fails the cheap filters says nothing for or against " \
     "the chapter's claims. If a close is refused because the claim itself " \
     "satisfies nothing, leave the question open — that is settle work, not " \
     "yours. A question that genuinely surprised you while reading, or that " \
     "the source could not answer, is posed beside the chapter whose answer " \
     "hinges on it in one call — frontier_add claim=<K-alias> " \
     "need=<the question> uncertainty=<1–5> relevance=<1–5> " \
     "chapter_position=<chapter position> — or posed as an open question " \
     "first (on the claim it bears on), then that open entry is filed — " \
     "frontier_file claim=<K-alias> " \
     "chapter_position=<chapter position> reason=<one sentence> — never " \
     "generated on purpose; a filed question is QUEUE, not map: the " \
     "chapter's next work round owes it. The map is what remains, and an " \
     "empty map is the stop: with `stop = scope-complete` the turned map " \
     "ends the work at the report every quest owes, and a budget crossing " \
     "routes to synthesis — never a reportless end (BRIEF §6 L14). " \
     "`none owed` is not a stop: the breadth " \
     "question is never fully discharged (K170) — read the staged sources " \
     "the chapters have not used, search the field for what the chapters " \
     "still lack, and pose the questions the reading raises on the claim " \
     "each bears on in one call — frontier_add claim=<K-alias> " \
     "need=<the question> uncertainty=<1–5> relevance=<1–5> " \
     "chapter_position=<chapter position> — a light pass still mints no " \
     "claim; then work the queue you built at the same light effort — a " \
     "question posed there is one the reading raised, never one invented to " \
     "fill a quota. The phase cap is not a terminus either: when it is " \
     "reached the quest pauses for the operator, who may raise the cap and " \
     "resume. END the " \
     "phase with a short text summary of what you graded, what you filed, " \
     "and what remains.",
     "quest restructure stage 2, I21 explore-survey (ENTRY 4) — the " \
     "breadth-mode work kind's task text, the settle shape " \
     "(config/db/seeds.rb phase_task_text.settle) at LIGHT effort: " \
     "notes/plan-20261202T082938Z-quest-restructure-stage2.md ENTRY 4 (the breadth question; " \
     "the three-valued filed note; NO terminal anchoring, NO derivation, NO " \
     "claim minted) + notes/plan-20261202T021930Z-quest-restructure.md §5 " \
     "(lightly is a three-valued filed note, not a depth cap) + §7 (posing " \
     "is a by-product of reading for surprise); warrants K170 (\"it is " \
     "necessary to consider all possible scenarios, lest we run the risk of " \
     "the so-called tunnel-vision\" — the obligation CAN NEVER BE FULLY " \
     "DISCHARGED; breadth is that obligation with a budget), K148 (\"the " \
     "failure of a saying or motif to satisfy the criteria\" … \"says " \
     "nothing for or against its authenticity\"; the battery TERMINATES IN " \
     "AN ASYMMETRIC, THREE-VALUED DECISION RULE, NOT IN PROOF), K75 " \
     "(\"MAKES AN ASSERTION ABOUT THE WORLD THAT IS VERIFIABLE WITH READILY " \
     "AVAILABLE EVIDENCE\" — the entry gate is checkability; importance is " \
     "\"heavily subjective, reliant on context and best left to " \
     "factcheckers\"), K309 (the grades are the manual's own output " \
     "categories: wahrscheinlich, möglich), K276/K279 (decomposition is " \
     "itself a producer of evidential noise — the remedy is an audit pass, " \
     "not more decomposition), K23/K99 (there is no method of learning to " \
     "ask questions; the remedy is engineered surprise, not more " \
     "attention), K251 (\"The decision to terminate questioning is often a " \
     "practical one\"); truth-report §5.3 (Eco's elimination and " \
     "coverage-and-resistance), §6.2 (the criteria battery as a decision " \
     "procedure), §7.1 (the answer space is three-valued), §7.2 (the entry " \
     "gate); I01 DR-26; amended 2026-12-03 after the stage-2 live " \
     "observation on quest 58020251 (I01 DR-28, a logged instrument change): " \
     "the frontier_file example uses the fields' renamed names (claim= / " \
     "chapter_position=, I05 DR-14 — named for what they accept) and teaches " \
     "the two-step — a surprise question is POSED on the claim it bears on " \
     "first, then that open entry is filed" \
     "; amended 2026-12-05 after the stage-2 live observation on quests 58020251 and b43fa9be (I05 DR-16, a logged instrument change — truth quest K69): the map/queue vocabulary corrected — FILING IS THE PROMOTION from map to queue (a filed question is owed by its chapter's next work round; the unfiled questions are the map); the old 'filed questions are the map — do not work them' clause contradicted SettleQueue, whose needs side IS the filed set, and two fresh quests' settle sessions declined to work anything; the one-call pose-and-file form (frontier_add chapter_position=) is named beside frontier_file" \
     "; amended 2026-12-06 after the live library latch on quest 5730d954 " \
     "(the boundary re-stopped in two seconds on every resume, 2026-12-05) " \
     "and the operator's ruling of 2026-12-06 (R-A, R-C, R-E — a logged " \
     "instrument change, I01 DR-34): the retracted clause 'this phase files notes, it does not build the queue (never re-pose a closed need, never generate questions)' " \
     "forbade the map's growth and contradicted the preamble's hinge-posing " \
     "law — the drained queue is now the WORK INSTRUCTION (`none owed` is " \
     "not a stop: read the staged sources the chapters have not used, search " \
     "the field for what they still lack, pose the questions the reading " \
     "raises on the claim each bears on, then work the queue you built); the " \
     "retracted clause 'the phase ends and the quest pauses for the " \
     "operator' becomes the BUILD exit (the kind mints another round of " \
     "itself at queue = 0, above the any-work-phase wildcard by the reorder " \
     "law and below the > 0 repeat row that still wins); the budget stays " \
     "the DECLARED TERMINUS (`done (budget)`); and the phase cap now PAUSES " \
     "for the operator (a kind-specific `phase_cap → paused` row, " \
     "`pause-and-present`) — the operator's 'keep digging until I say " \
     "stop' with a horizon" \
     "; amended 2026-12-07 by I47 theta-replaces-mode, a logged instrument " \
     "change (BRIEF §6 L10; BRIEF §6 L14, §6 L6): the budget-as-declared-terminus " \
     "passages leave this row with the mode — a crossing routes to synthesis " \
     "(every quest owes a report), and `stop` is the terminus axis (scope-complete " \
     "ends the work, churn keeps promoting from the map until the map is empty); " \
     "the band sentence (%{effort} / %{order}) names the shape"],
  "phase_task_text.survey" =>
    [nil,
     "THE QUESTION — what is here? You are the SURVEY phase (the map band — " \
     "%{effort} effort per entry, %{order}): " \
     "read the map's never-worked entries in the order they were produced " \
     "— the archive's own order — and work each exactly as " \
     "the settle phase works it. Work ONLY the SURVEY QUEUE listed in this " \
     "prompt, SEVERAL entries per session. An open NEED: fetch and mine to " \
     "close it — resolve it from " \
     "the saved corpus when the target is already staged, else web_search " \
     "the primary (authors, year, venue) and web_fetch it; cite the served " \
     "byte ranges as evidence, wire the claim, then close the entry (a " \
     "corpus-resolvable entry closes internally, a fetch-resolvable one by " \
     "fetch). An open CLAIM: anchor it (cite a fetched or staged source's " \
     "served byte ranges, or set a typed terminal) OR derive it (wire a " \
     "derives_from edge from parent claims) — never both. A primary that " \
     "stays unreachable after a genuine attempt is a residual uncertainty, " \
     "not a grind target: set the target claim's terminal to " \
     "residual-uncertainty and close its entry with closure_type refusal. " \
     "Documents are understood with their siblings — when a source speaks " \
     "to several entries, cite it on each. A question that genuinely " \
     "surprised you while reading, or that the source could not answer, is " \
     "posed beside the chapter whose answer hinges on it in one call — " \
     "frontier_add claim=<K-alias> need=<the question> uncertainty=<1–5> " \
     "relevance=<1–5> chapter_position=<chapter position> — or posed as an " \
     "open question first, then that open entry is filed — " \
     "frontier_file claim=<K-alias> " \
     "chapter_position=<chapter position> reason=<one sentence> — never " \
     "generated on purpose; a filed question is QUEUE, not map: the " \
     "chapter's next work round owes it. Nothing structural says the map is " \
     "complete, and nothing ever will — the map is what remains unturned, " \
     "and an empty map is churn's honest terminus: with `stop = churn` the " \
     "boundary keeps promoting from the map while it is non-empty, and a " \
     "budget crossing routes to synthesis — never a reportless end " \
     "(BRIEF §6 L14). `none owed` is not a stop: the " \
     "library question is asked of a map that is never complete — read the " \
     "staged sources the chapters have not used, search the field for what " \
     "the chapters still lack, and pose the questions the reading raises in " \
     "one call — frontier_add claim=<K-alias> need=<the question> " \
     "uncertainty=<1–5> relevance=<1–5> chapter_position=<chapter position> " \
     "— a need hangs on the claim it bears on, so mint the claim the source " \
     "warrants first; then work the queue you built — a question posed there " \
     "is one the reading raised, never one invented to fill a quota. The " \
     "phase cap is not a terminus either: when it is reached the quest pauses " \
     "for the operator, who may raise the cap and resume. " \
     "END the phase with a short text summary of what closed and what " \
     "remains.",
     "quest restructure stage 2, I21 explore-survey (ENTRY 4) — the " \
     "library-mode work kind's task text, the settle shape " \
     "(config/db/seeds.rb phase_task_text.settle) at FULL effort over the " \
     "whole map: notes/plan-20261202T082938Z-quest-restructure-stage2.md " \
     "ENTRY 4 (the library question; full " \
     "effort over the map's unexplored entries in production order; the " \
     "budget is the declared terminus) + notes/plan-20261202T021930Z-quest-" \
     "restructure.md §3 (library mode is honest, not a failure to " \
     "terminate) + §7 (posing); warrants K113 (\"Documents must remain with " \
     "their \"siblings\" in order to be understood; they come in groups\"; " \
     "\"the archive's warrant is the production order and co-occurrence with " \
     "siblings (context as evidence); the library's is the catalogue " \
     "(metadata as evidence)\"), K19 (\"viciousness is not a property of the " \
     "chain but of the QUESTION asked of it\" — the library's regress asks " \
     "only for each item), K251 (\"The decision to terminate questioning is " \
     "often a practical one\"), K332 (\"given to date\"), K252 " \
     "(\"Exhaustiveness - How much confidence is there that all plausible " \
     "explanations have been considered\" — a confidence request, never a " \
     "count), K23/K99 (posing is a by-product of reading for surprise), " \
     "K235 (the record states what was searched and what was not found); " \
     "truth-report §8.1 (the enumeration is without the claimed " \
     "exhaustiveness — cited for no criterion, never for complete), §5.3; " \
     "I01 DR-26; amended 2026-12-03 after the stage-2 live observation on " \
     "quest 58020251 (I01 DR-28, a logged instrument change): the " \
     "frontier_file example uses the fields' renamed names (claim= / " \
     "chapter_position=, I05 DR-14 — named for what they accept) and teaches " \
     "the two-step — a surprise question is POSED first, then that open " \
     "entry is filed" \
     "; amended 2026-12-05 after the stage-2 live observation on quests 58020251 and b43fa9be (I05 DR-16, a logged instrument change — truth quest K69): the map/queue vocabulary corrected — FILING IS THE PROMOTION from map to queue (a filed question is owed by its chapter's next work round; the unfiled questions are the map); the old 'filed questions are the map — do not work them' clause contradicted SettleQueue, whose needs side IS the filed set, and two fresh quests' settle sessions declined to work anything; the one-call pose-and-file form (frontier_add chapter_position=) is named beside frontier_file" \
     "; amended 2026-12-06 after the live library latch on quest 5730d954 " \
     "(the boundary re-stopped in two seconds on every resume, 2026-12-05) " \
     "and the operator's ruling of 2026-12-06 (R-A, R-C, R-E — a logged " \
     "instrument change, I01 DR-34): the retracted clause 'this phase closes entries, it does not build the queue (never re-pose a closed need, never generate questions)' " \
     "forbade the map's growth and contradicted the preamble's hinge-posing " \
     "law — the drained queue is now the WORK INSTRUCTION (`none owed` is " \
     "not a stop: read the staged sources the chapters have not used, search " \
     "the field for what they still lack, pose the questions the reading " \
     "raises on the claim each bears on, then work the queue you built); the " \
     "retracted clause 'the phase ends and the quest pauses for the " \
     "operator' becomes the BUILD exit (the kind mints another round of " \
     "itself at queue = 0, above the any-work-phase wildcard by the reorder " \
     "law and below the > 0 repeat row that still wins); the budget stays " \
     "the DECLARED TERMINUS (`done (budget)`); and the phase cap now PAUSES " \
     "for the operator (a kind-specific `phase_cap → paused` row, " \
     "`pause-and-present`) — the operator's 'keep digging until I say " \
     "stop' with a horizon" \
     "; amended 2026-12-07 by I47 theta-replaces-mode, a logged instrument " \
     "change (BRIEF §6 L10; BRIEF §6 L14, §6 L6): the budget-as-declared-terminus " \
     "passages leave this row with the mode — a crossing routes to synthesis " \
     "(every quest owes a report), and `stop` is the terminus axis (scope-complete " \
     "ends the work, churn keeps promoting from the map until the map is empty); " \
     "the band sentence (%{effort} / %{order}) names the shape"],
  "phase_task_text.synthesis" =>
    [nil,
     "Write the report FROM THE GRAPH (question-shaped chapters — the facet " \
     "law, mode-conditioned; every material claim cited with the quest's " \
     "corpus ordinals [^n] — n is the source's C<n> staging ordinal exactly " \
     "as source_list lists it (the source_list order IS the citation index: " \
     "one quest-wide table, never a per-section count and never an evidence " \
     "E<n>); imports explicitly marked, never silent, R-026/R-027). " \
     "The report is written PER SECTION of the outline (a section is a " \
     "surviving question — BRIEF §6 L21/L22): report_draft section:\"<the " \
     "outline's dotted address>\" deliverable:<the prose that binds> " \
     "working:<the working container — notes and reasoning, kept as " \
     "provenance, never bound; it cannot mint claims>; the SECTIONS block " \
     "below lists every address and its state; a revise omits the region it " \
     "keeps. " \
     "SECTION ROUND when the prompt carries a SECTION TO DRAFT or SECTION TO " \
     "REVISE block: this round writes or revises exactly THAT section " \
     "(report_draft section:\"<its address>\" deliverable:… working:…) and " \
     "ends with a short summary — the round's artifact is that section's " \
     "draft; never report_bind here (the accepted set binds at the quest's " \
     "terminus). UNSCOPED ROUND (no section block) — FINISH CONDITION: this " \
     "phase ENDS only with a STANDING BOUND version — report_bind binds the " \
     "ACCEPTED set (the sections accepted in their own rounds; a drafted " \
     "section binds never), and only then end with your summary; do not " \
     "draft here to fill — a section whose questions are still open is the " \
     "labelled frontier; a text-only ending before a version is bound is " \
     "refused in-turn.",
     "I06 §9.4 (the synthesis Task line; context is CONSTRUCTED, never " \
     "inherited — I02 DR-11) — amended 2026-12-04 (I02 DR-19, a logged " \
     "instrument change: the prompt is a versioned instrument, truth quest " \
     "K69): the old text said “local ordinals” while the binder resolves " \
     "[^n] as the n-th source of the quest's citation index (I02 §9 steps " \
     "1 and 4 — the source_list C<n> order); two fresh quests' syntheses " \
     "followed the text — per-section counts, evidence aliases — so the " \
     "row now names the convention and points at source_list; amended " \
     "2026-12-08 by I56 stop-dial-conformance, a logged instrument change " \
     "(BRIEF §6 L10, §6 L14; notes/finding-20261207T1016Z-depth-synthesis-" \
     "died-without-a-bound-report.md — the finish condition was taught " \
     "nowhere, so the correct refusal landed only after the attempt could " \
     "no longer be saved): the FINISH CONDITION sentence names binding a " \
     "standing version as the condition of finishing — every other clause " \
     "is byte-identical; amended 2026-12-09 by I61 section-drafts, a logged " \
     "instrument change (BRIEF §6 L21, L22, L25; θ note §2.7, §7.7): the " \
     "report is drafted per section of the outline with the two regions L25 " \
     "names — the free-form “## <key>” whole-report draft is gone; every " \
     "other clause is byte-identical; amended 2026-12-10 by I66 " \
     "continuous-acceptance, a logged instrument change (BRIEF §6 L10, L14, " \
     "L24; θ note §2.7 — continuous acceptance: build question → accept " \
     "section → next question): the section round is named (a round with a " \
     "section block writes THAT section and ends with a summary — its " \
     "artifact is the draft); the FINISH CONDITION is the UNSCOPED round's " \
     "and names the accepted set as what binds; every other clause is " \
     "byte-identical"],
  "phase_task_text.verification" =>
    [nil,
     "SECTION REVIEW when the prompt carries a SECTION UNDER REVIEW block: this " \
     "round judges exactly that section's draft and edits nothing — read the " \
     "deliverable, the working container (where the rivals-addressed reading " \
     "lives), the intent and the WARRANTING CLAIMS line; the MECHANICAL CHECKS " \
     "line is the machine's typed list (citations resolve; every assertion " \
     "carries a warranting claim) — never re-derive it and never list a " \
     "citation or warrant defect; then record ONE verdict: section_review " \
     "section:\"<address>\" verdict:\"accept\", or verdict:\"defects\" with " \
     "defects:[{kind, text}] over rival, intent, prose, consistency — a defects " \
     "verdict with an empty list stands when the machine's list stands. LEVEL " \
     "ASSEMBLY when the prompt carries a CHAPTER ASSEMBLY or REPORT ASSEMBLY " \
     "block: the levels assemble at the quest's terminus — sections are " \
     "accepted in the build, at band boundaries, in their own rounds, never " \
     "mid-build; this round judges the level and edits nothing — the mechanical " \
     "checks over the accepted set are the machine's (never re-derive them); " \
     "judge whether the sections cohere and none contradicts another " \
     "(consistency) and whether the chapter's question — the quest's, at the " \
     "report level — is actually answered (intent); record ONE verdict: " \
     "section_review level:\"chapter\" verdict:\"accept\" (or level:\"report\"), " \
     "or verdict:\"defects\" with defects:[{kind, text, section}] — section: " \
     "names the accepted section a defect re-opens; omit it for a gap no " \
     "accepted section owns. A round with NO SECTION UNDER REVIEW and NO LEVEL " \
     "block is the quest's closing audit: its checks are the machine's (run at " \
     "the round's end and written to the phase) — end with a short text " \
     "summary; never re-derive them.",
"I06 §9.5 (the verification Task line; I07 DR-01 ruling A cadence) — " \
     "amended 2026-11-29 (byte-citations): the mechanical spot check proves " \
     "the cited byte range against the snapshot blob, not a reproduced span; " \
     "amended 2026-12-09 by I64 section-review, a logged instrument change " \
     "(BRIEF §6 L10, L12; θ note §2.7 — the accept ladder: mechanical before " \
     "judgment, always): the section-scoped review is named — one verdict per " \
     "round, the machine's typed list, the four model kinds; the quest-level " \
     "audit clauses are byte-identical; amended 2026-12-09 by I65 " \
     "ladder-assembly, a logged instrument change (BRIEF §6 L10, L12; θ note " \
     "§2.7 — the accept ladder's chapter and report levels): the level rounds " \
     "are named with their criteria and sides; the model-judged audit sentence " \
     "is deleted — the machine's audit is never the model's to re-derive; " \
     "amended 2026-12-10 by I66 continuous-acceptance, a logged instrument change (BRIEF §6 L10, L12; " \
     "θ note §2.7): the levels' ordering sentence — sections are accepted in the build at band " \
     "boundaries, the levels assemble at the terminus; every other clause is byte-identical"],
  # I30 `remediate` (ENTRY 2 of the suite-remediate-wall plan; I01 DR-32): the
  # eleventh kind's task text — the operator's standing manual recovery step
  # (a repair session over the refused graph) automated as ONE bounded round,
  # taught in the tools' own words (texts.rb's BARE_NOTE / UNREFERENCED_NOTE;
  # the three fixes in THREE_ZERO_DEFINITIONS' vocabulary). The cap row rides
  # beside it: the orchestrator's constants live in this hash (the I15
  # precedent — verification.spot_check_n, assurance.poll_interval_s).
  "phase_task_text.remediate" =>
    [nil,
     "REMEDIATE — the boundary's zeros sweep refused the previous " \
     "phase. THIS phase is ONE context window with ONE goal: clear the " \
     "VIOLATIONS block below honestly, and fix whatever else you find broken " \
     "while you are in the graph. K-names are the claims' quest_seq (the " \
     "status tool lists the same counts AND the offending claims; the DEFECTS " \
     "block below names each with its fix). (1) UNREFERENCED — a claim " \
     "with NO evidence anchor (claims need at least 1 evidence node before " \
     "the phase gate; derived claims too): anchor it with an evidence node " \
     "on a saved source — a reading you have READ (read or grep the passage " \
     "first), cited by its byte range, carrying a reading that SUPPORTS the " \
     "claim. NEVER attach a reading that does not support the claim to move " \
     "the count: if no saved passage supports it, say so in your summary and " \
     "pose the need on the frontier. (2) BARE — a claim that satisfies nothing " \
     "(no terminal, no derives_from edge, no open frontier entry): give it " \
     "exactly ONE of a typed terminal (its type and basis), a derives_from " \
     "edge from the parent it derives from, or an open frontier entry naming " \
     "the open question. (3) DUAL-ARM — a claim carrying BOTH a terminal and " \
     "derives_from edges: decide whether it TERMINATES or DERIVES; the " \
     "surface clears the terminal arm (set the claim's terminal to null and " \
     "it derives) and carries no edge-removal tool — a claim that should " \
     "TERMINATE keeps its terminal, and you report the edge you could not " \
     "remove. (4) UNDER-PARENTED — a claim whose derivation kind is synthesis " \
     "or accumulation carries FEWER than two derives_from parents, and the " \
     "kind asserts two or more lines: add each remaining parent (one edge per " \
     "line, the count named on the reply), or re-declare the existing edge " \
     "restatement (a restatement derives from exactly one). FIX WHAT YOU FIND with the same tools — a wrong terminal, a " \
     "mis-derived edge, a duplicate claim, a mis-cited reading; never delete " \
     "or re-word a claim only to silence a zero. END the phase with a text " \
     "REPAIR SUMMARY: what changed, claim by claim (K-name, what you did, " \
     "why), then what you could not fix and why.",
     "I01 DR-32 (I30 `remediate`, ENTRY 2 of notes/plan-20261205T0842Z-suite-" \
     "amended 2026-12-08 by I60 first-try-tools — a logged instrument change: " \
     "the sweep's fourth condition (under_parented) joins the three zeros — " \
     "operator ruling (b), arc 3 ENTRY 4. I01 DR-32 (I30 `remediate`, ENTRY 2 " \
     "of notes/plan-20261205T0842Z-suite-" \
     "remediate-wall.md) — operator rulings 2026-12-05, verbatim: \"preferably " \
     "it clears the violation by referencing the unreferenced, un-bare-ing " \
     "the bare, and fixing whatever the third one is. but we should also give " \
     "it the ability to fix errors that may have occurred.\" The three fixes " \
     "are THREE_ZERO_DEFINITIONS' vocabulary and the tools' own notes " \
     "(lib/kquest/tools/texts.rb BARE_NOTE, UNREFERENCED_NOTE); every claim " \
     "carries >= 1 evidence node, derived claims included (the truth quest " \
     "56/56, the Ruby quest 294/294 — notes/note-20261205T0700Z-kg-quest-" \
     "reopen-onto-decompose.md); the measured refusal that motivated the " \
     "kind: bare=0 unreferenced=9 dual_arm=0 at decompose r2. A logged " \
     "instrument change (truth quest K69): every edit to this row is recorded " \
     "in a DR"],
  "quest.remediate_max_rounds" =>
    [4, nil, "I01 DR-32 (I30 `remediate`) — operator ruling 2026-12-05, verbatim: " \
             "\"cap before stop-loud should be 4 consecutive remediate rounds\"; the " \
             "consecutive-round cap the transition guard v_remediate_streak < " \
             "quest.remediate_max_rounds reads (quest-local via process_config); " \
             "the code fallback REMEDIATE_MAX_ROUNDS_DEFAULT mirrors it"],
  # I64 `section-review` §G4 R3/D6 — the accept loop's OWN cap row beside the
  # remediate cap (a different loop's number, never reused): at most 3
  # consecutive defect rounds (each a synthesis revise and a verification
  # review — two context windows) before the section escalates and the quest
  # pauses for the operator (L15: a tripwire, never a silent halt).
  "quest.section_review_max_rounds" =>
    [3, nil, "I64 section-review §G4 R3 — the per-section accept loop's cap: at " \
             "most 3 consecutive defect rounds (each a synthesis revise and a " \
             "verification review — two context windows) before the section " \
             "escalates and the quest pauses for the operator (L15: a tripwire, " \
             "never a silent halt); the boundary guard v_section_defect_rounds >= " \
             "quest.section_review_max_rounds reads it (quest-local via " \
             "process_config, beside quest.remediate_max_rounds); the code " \
             "fallback SECTION_REVIEW_MAX_ROUNDS_DEFAULT mirrors it"],
  "verification.spot_check_n" =>
    [20, nil, "I07 DR-02 ruling A (fixed n = 20, seeded, stratified per " \
              "verification phase)"],
  "assurance.poll_interval_s" =>
    [30, nil, "I08 §3.4 default (the assurance_alert poller cadence)"],
  "phase_task_text.briefing" =>
    [nil,
     "Converse with the operator to decompose the quest's top-level question: " \
     "search the web with web_search and stage what you find as agenda " \
     "documents with agenda_stage (agenda sources are readable direction and " \
     "citable corpus members); propose one to three questions at a time with " \
     "propose — each with the stance that explains how it decomposes the " \
     "topic — and freeze the topic when it settles; the operator disposes of " \
     "what you stage; address the operator's messages as they arrive and let " \
     "the agenda, the questions, and the topic EMERGE from the conversation. " \
     "Your authority ends at the operator's FINALIZE, and nothing else ends " \
     "it: an ACCEPTED chapter is scope and a STAGED one is not, the operator " \
     "may edit any chapter's title, intent, θ and stance at any time and may " \
     "retire or add a chapter, and closing the session WITHOUT finalizing " \
     "leaves the quest in briefing — the build does not start until the " \
     "skeleton is accepted.",
     "I18 (the briefing chat) — the task text transcribed from I06 §8, " \
     "amended 2026-11-28 (R-003: agenda sources are citable) + the " \
     "§8 amendment (one chat surface; the agent searches through the " \
     "budgeted web tools; agenda content and topic questions EMERGE from the " \
     "conversation; operator turns ENQUEUE, the WORKER executes the agent " \
     "turns) + I50 `proposal-unit` (the `topic_questions` batch tool is " \
     "deleted: the task text names `propose`, one row at a time with its " \
     "stance, and the operator's disposal — the instrument is amended here, " \
     "never silently) + I51 `briefing-pen` (the session's authority ends at " \
     "the operator's FINALIZE, not at the sign-off: accepted-vs-staged scope, " \
     "the operator's pen at any level, and a close without Finalize leaving " \
     "the quest in briefing — note §2.6's terminus, BRIEF §6 L10's codebook " \
     "law: every seeded instrument edit is a logged change, and this is its " \
     "record) + amended 2026-12-08 by I59 `rivals`, a logged instrument change: " \
     "the pace widens 1–2 → 1–3 (operator ruling, arc 3 ENTRY 3)"]
}.freeze

# --- the I16 UI listing caps (L15: caps on EVERY listing surface) ------------
# One `ui.listing_cap.<surface>` row per capped read surface (I16 Part 0.2;
# Kquest::UI::CappedListing reads these — config is the only cap source).
# The surface NAMES are frozen in the I16 spec; the VALUES are lane-authored
# constants (provenance carries the rationale). F1 fix (I15 judgment, "next
# seeds touch"): the two dead rows named in the I15 judgment (no consumer,
# false provenance — config_rows_test.rb asserts neither) are dropped from
# the PHASE_TASK_TEXTS hash above.
UI_LISTING_CAPS = {
  "ui.listing_cap.dashboard" => [50, "I16 Part 0.2 (the dashboard's quest cards; one screen's worth)"],
  "ui.listing_cap.quest"     => [50, "I16 Part 0.2 (the quest view's ledger/sessions/phases lists)"],
  "ui.listing_cap.frontier"  => [50, "I16 Part 0.2 (the frontier inspector's entry table; mass order)"],
  "ui.listing_cap.graph"     => [50, "I16 Part 0.2 (the graph browser's node/evidence lists)"],
  "ui.listing_cap.reports"   => [50, "I16 Part 0.2 (the report view's version chain)"],
  "ui.listing_cap.costs"     => [100, "I16 Part 0.2 (the costs ledger rows; flat usage rows run long)"],
  "ui.listing_cap.alerts"    => [20, "I16 Part 0.2 (per-predicate fire sets; a longer set is the overhang story)"],
  # The I17 surfaces (Part 0.2's own law — the console's and briefing's
  # listings cap too; CappedListing raises on an unknown surface, so these
  # rows are load-bearing, not decorative):
  "ui.listing_cap.console"   => [50, "I17 Part 1 (the console's ladder/lifecycle/mute listings; one screen's worth per surface)"],
  "ui.listing_cap.briefing"  => [30, "I17 Part 3 (the briefing's agenda list; staged docs per session run short)"],
  # The I18 chat transcript tail (the reader's cap; L15 — the omitted count
  # is honest):
  "ui.listing_cap.briefing_transcript" => [200, "I18 (the chat transcript tail; L15)"],
  # The I19 dashboard workspace-admin section's FOUR lists ride the ONE
  # surface (the console precedent; L15):
  "ui.listing_cap.workspace_admin" => [50, "I19 (the dashboard's workspace-admin section lists; " \
                                            "one screen's worth per surface — the console precedent)"],
  # The shell's Quests rail (2026-11-27 UI revamp): the sidebar's live quest
  # list caps like every listing surface — config is the only cap source.
  "ui.listing_cap.sidebar"   => [8, "2026-11-27 UI revamp (the shell's Quests rail; a screen's worth of live quests)"],
  "ui.listing_cap.console_agent" => [64, "2026-11-27 UI revamp (the console's agent pane) — amended 2026-11-28: the windowed load (one visible area's worth, scroll-up pages, pinned mode GCs the top)"]
}.freeze

conn.transaction do
  UI_LISTING_CAPS.each do |key, (num_value, provenance)|
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: num_value, text_value: nil,
                              provenance: provenance)
  end
end

conn.transaction do
  PHASE_TASK_TEXTS.each do |key, (num_value, text_value, provenance)|
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: num_value, text_value: text_value,
                              provenance: provenance)
  end
end

# --- subagent_profiles (the two day-one profiles, I05 §8 verbatim) ----------
SURVEY_TOOLS = %w[status mass node_get neighbors search list paths
                  source_read source_grep source_list retrieve].freeze
OPERATOR_TOOLS = %w[claim_add evidence_add claim_set node_get edge_add frontier_add frontier_close
                    status search list paths mass neighbors source_read source_grep
                    source_list web_search web_fetch retrieve report_draft report_bind
                    harness quest_status subagent_spawn subagent_status].freeze

conn.transaction do
  {
    "survey"   => SURVEY_TOOLS,
    "operator" => OPERATOR_TOOLS
  }.each do |name, tools|
    conn[:subagent_profiles].where(name: name).delete
    conn[:subagent_profiles].insert(
      name: name, tools: JSON.generate(tools),
      provenance: "I05 §8 / I04 DR-08 (profiles are config data; the registration IS the restriction)"
    )
  end
end

# --- the para-800 day-one chunk strategy (insert-if-absent / UPDATE-heal) ----
# Data-preserving (the 2026-11-30 FK blow): the old delete+insert re-mint
# raised PG::ForeignKeyViolation against a LIVE db — fk_chunks_strategy
# and fk_embed_jobs_strategy reference the row (18,327 chunks and 661
# embed jobs carry its id on dev), so the row is healed IN PLACE: its id
# is the quest data's reference, never re-inserted. A seeds block never
# deletes a row quest data can reference. When present, UPDATE the seed
# values (target_bytes, overlap_bytes, paragraph_aligned); when absent,
# INSERT exactly as the seed contract pins.
conn.transaction do
  strategy = {
    name:              "para-800",
    version:           1,
    target_bytes:      800,
    overlap_bytes:     0,
    paragraph_aligned: true
  }
  key = { name: strategy.fetch(:name), version: strategy.fetch(:version) }
  if conn[:chunk_strategies].where(key).first
    conn[:chunk_strategies].where(key).update(
      target_bytes:      strategy.fetch(:target_bytes),
      overlap_bytes:     strategy.fetch(:overlap_bytes),
      paragraph_aligned: strategy.fetch(:paragraph_aligned)
    )
  else
    conn[:chunk_strategies].insert(strategy)
  end
end
