# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"

# The constraints census (the three check-constraints.sh batteries as
# ordinary Minitest — I29 item G), on the same I01→I02→I03 scratch chain the
# DDL census applies: the probe tables are Ruby data carried VERBATIM from
# the ratified bash (statement + the constraint name that must appear in the
# refusal); the carried table's size is checked against the bash battery's
# own probe count, parsed at run time from check-constraints.sh (never a
# frozen number). Every probe issues its statement inside Sequel::Database#
# transaction on the scratch connection — a refusal rolls back and never
# poisons the battery; a probe that is ACCEPTED, or refused by any other
# constraint, fails the case.
#
# Provisioning (ruled deviation, I29 driver 2026-12-05 —
# notes/escalation-20261205T1245Z-i29-isolation-the-wall.md): the design
# chain is BUILT ONCE per class on this class's template scratch (the
# ladder), snapshotted with `createdb -T` at each battery stage (tpl2/tpl4/
# tpl6), and every battery + the control runs on a FRESH CLONE of its own
# stage's snapshot — the same fresh per-battery state each bash battery
# provisions, copied rather than rebuilt. The template and snapshots are
# THIS class's own databases (lane prefix, dropped at process exit); every
# case still proves the full built chain it asserts against.
PROBES_I01 = [
    {name: "C01 duplicate canonical claim text per quest (L5 dedup guard, PoC unique_per_label)", expect: "uq_claims_quest_canonical", sql: "INSERT INTO claims (user_id, quest_id, quest_seq, text, urn)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 9, 'Momentum profits   persist after controlling for market beta in the fixture literature.', 'kb:claim:2222222222');"},
    {name: "C02 agenda source cited by evidence (R-003 anchorable-only)", expect: "fk_evidence_source", sql: "INSERT INTO evidence (user_id, quest_id, source_id, source_anchorable, snapshot_char_count, span_start, span_end, span_text, reading)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000005', true, 214, 0, 9, 'This agen', 'agenda source must never anchor');"},
    {name: "C03 evidence span beyond snapshot size (L1 offsets bound)", expect: "ck_evidence_span_bounded", sql: "INSERT INTO evidence (user_id, quest_id, source_id, source_anchorable, snapshot_char_count, span_start, span_end, span_text, reading)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', true, 10, 0, 24, 'The t-statistic is the', 'span claims 24 chars but snapshot pinned at 10');"},
    {name: "C04 span_text length incoherent with offsets (L1)", expect: "ck_evidence_span_len", sql: "INSERT INTO evidence (user_id, quest_id, source_id, source_anchorable, snapshot_char_count, span_start, span_end, span_text, reading)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', true, 400, 0, 5, 'The t-statistic is the ratio', 'length must equal span_end - span_start');"},
    {name: "C05 frontier uncertainty out of range (L4, PoC range 1..5)", expect: "ck_frontier_uncertainty", sql: "INSERT INTO frontier_entries (user_id, quest_id, claim_id, need, uncertainty, relevance, spawned_by_phase_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000006', 'a brand new need string for the range probe', 6, 4, 'd0000000-0000-4000-8000-000000000001');"},
    {name: "C06 duplicate frontier need per quest (distinct-needs law)", expect: "uq_frontier_need", sql: "INSERT INTO frontier_entries (user_id, quest_id, claim_id, need, uncertainty, relevance, spawned_by_phase_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000005', 'primary empirical evidence on momentum crash frequency and depth by regime', 2, 2, 'd0000000-0000-4000-8000-000000000001');"},
    {name: "C07 second OPEN frontier entry for same claim (PoC class-f re-add)", expect: "uq_frontier_open_per_claim", sql: "INSERT INTO frontier_entries (user_id, quest_id, claim_id, need, uncertainty, relevance, spawned_by_phase_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000006', 'another distinct need for the same open claim', 2, 2, 'd0000000-0000-4000-8000-000000000001');"},
    {name: "C08 frontier closed without closure_type (closure pairing law)", expect: "ck_frontier_closure_pair", sql: "UPDATE frontier_entries SET state = 'closed', closed_at = now() WHERE need LIKE 'cross-market%';"},
    {name: "C09 evidence edge to claim of another quest (D3 hermetic graphs)", expect: "fk_evidence_edges_claim", sql: "INSERT INTO evidence_edges (user_id, quest_id, evidence_id, relation, claim_id, position)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'supports', 'f0000000-0000-4000-8000-000000000011', 5);"},
    {name: "C10 derivation parent from another quest (D3)", expect: "fk_claim_derivations_parent", sql: "INSERT INTO claim_derivations (user_id, quest_id, claim_id, parent_claim_id, position)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000005', 'f0000000-0000-4000-8000-000000000011', 2);"},
    {name: "C11 derivation position collision (R-008 ordered edges)", expect: "uq_claim_derivations_positions", sql: "INSERT INTO claim_derivations (user_id, quest_id, claim_id, parent_claim_id, position)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000004', 'f0000000-0000-4000-8000-000000000001', 1);"},
    {name: "C12 terminal with empty basis (L2 basis required with type)", expect: "ck_claims_terminal_basis_nonempty", sql: "INSERT INTO claims (user_id, quest_id, quest_seq, text, terminal_type, terminal_basis, urn)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 10, 'A claim with a blank terminal basis.', 'primary-empirical', '   ', 'kb:claim:3333333333');"},
    {name: "C13 invalid terminal_type value (L2 typed terminals)", expect: "ck_claims_terminal_type", sql: "INSERT INTO claims (user_id, quest_id, quest_seq, text, terminal_type, terminal_basis, urn)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 11, 'A claim with an untyped terminal.', 'mathematical', 'made up', 'kb:claim:4444444444');"},
    {name: "C14 cross-tenant evidence (alice citing bob's source, R-001/D6)", expect: "fk_evidence_source", sql: "INSERT INTO evidence (user_id, quest_id, source_id, source_anchorable, snapshot_char_count, span_start, span_end, span_text, reading)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000006', true, 300, 0, 9, 'The fixtu', 'cross-tenant citation');"},
    {name: "C15 tool_call wired to session of another quest (L8 chain)", expect: "fk_tool_calls_session", sql: "INSERT INTO tool_calls (user_id, quest_id, session_id, seq, tool, args, result, ok)
   VALUES ('00000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000003', 'e0000000-0000-4000-8000-000000000001', 9, 'graph', '{}', '{}', true);"},
    {name: "C16 usage row with negative input tokens (D10 ledger)", expect: "ck_usage_input", sql: "INSERT INTO usage_events (user_id, quest_id, phase_id, session_id, kind, model, input_tokens, output_tokens)
   VALUES ('00000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000003', 'd0000000-0000-4000-8000-000000000003', 'e0000000-0000-4000-8000-000000000002', 'llm', 'qwen3.8-flash-next', -5, 10);"},
    {name: "C31 negative cache_read_tokens (DR-22 provider-token detail columns)", expect: "ck_usage_cache_read", sql: "INSERT INTO usage_events (user_id, quest_id, phase_id, session_id, kind, model, input_tokens, output_tokens, cache_read_tokens)
   VALUES ('00000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000003', 'd0000000-0000-4000-8000-000000000003', 'e0000000-0000-4000-8000-000000000002', 'llm', 'qwen3.8-flash-next', 10, 10, -5);"},
    {name: "C32 negative seed (DR-22 L14 audit column)", expect: "ck_usage_seed", sql: "INSERT INTO usage_events (user_id, quest_id, phase_id, session_id, kind, model, input_tokens, output_tokens, seed)
   VALUES ('00000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000003', 'd0000000-0000-4000-8000-000000000003', 'e0000000-0000-4000-8000-000000000002', 'llm', 'qwen3.8-flash-next', 10, 10, -1);"},
    {name: "C17 chunk offset beyond snapshot size (L1 offsets law)", expect: "ck_chunks_span_bounded", sql: "INSERT INTO chunks (source_id, user_id, strategy_id, ordinal, text, char_start, char_end, snapshot_char_count, source_anchorable)
   VALUES ('a0000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001', 99, 'xxxxx', 0, 5, 1, true);"},
    {name: "C18 invalid phase kind (R-012 phase set)", expect: "ck_phases_kind", sql: "INSERT INTO phases (user_id, quest_id, kind)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'mining');"},
    {name: "C19 source URN not in kb:src:base58 format (DR-02)", expect: "ck_sources_urn_format", sql: "INSERT INTO sources (user_id, url, canonical_url, urn, title, role, fetched_at, snapshot_sha256, raw_sha256, snapshot_char_count)
   VALUES ('00000000-0000-4000-8000-000000000001', 'https://fixture.example/x', 'https://fixture.example/x', 'kb:src:0OIl1l!!', 'Bad urn', 'citable', now(),
           repeat('a', 64), repeat('b', 64), 100);"},
    {name: "C20 duplicate claim quest_seq (K-alias collision)", expect: "uq_claims_quest_seq", sql: "INSERT INTO claims (user_id, quest_id, quest_seq, text, urn)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 1, 'A distinct canonical text with a colliding alias.', 'kb:claim:5555555555');"},
    {name: "C21 duplicate evidence span in one quest (PoC duplicate-span refusal)", expect: "uq_evidence_quest_span", sql: "INSERT INTO evidence (user_id, quest_id, source_id, source_anchorable, snapshot_char_count, span_start, span_end, span_text, reading)
   SELECT user_id, quest_id, source_id, source_anchorable, snapshot_char_count, span_start, span_end, span_text,
          'same span must attach edges, not clone evidence'
   FROM evidence WHERE id = '10000000-0000-4000-8000-000000000001';"},
    {name: "C22 usage session/phase mismatch (D10 chain coherence)", expect: "fk_usage_session", sql: "INSERT INTO usage_events (user_id, quest_id, phase_id, session_id, kind, model, input_tokens, output_tokens)
   VALUES ('00000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000003', 'd0000000-0000-4000-8000-000000000003', 'e0000000-0000-4000-8000-000000000001', 'llm', 'glm-5.3', 10, 10);"},
    {name: "C23 derivation self-loop (claim derives from itself)", expect: "ck_claim_derivations_no_self", sql: "INSERT INTO claim_derivations (user_id, quest_id, claim_id, parent_claim_id, position)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000004', 'f0000000-0000-4000-8000-000000000004', 9);"},
    {name: "C24 conflict citing an agenda source (R-003 never citable)", expect: "fk_conflict_sources_source", sql: "INSERT INTO conflict_sources (conflict_id, source_id, user_id, source_anchorable)
   VALUES ('50000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000005', '00000000-0000-4000-8000-000000000001', true);"},
    {name: "C25 whitespace-only claim text (PoC nonempty law)", expect: "ck_claims_text_nonempty", sql: "INSERT INTO claims (user_id, quest_id, quest_seq, text, urn)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 12, '    ', 'kb:claim:6666666666');"},
    {name: "C26 evidence with empty reading (R-007 reading required)", expect: "ck_evidence_reading_nonempty", sql: "INSERT INTO evidence (user_id, quest_id, source_id, source_anchorable, snapshot_char_count, span_start, span_end, span_text, reading)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000002', true, 500, 0, 4, 'In t', '   ');"},
    {name: "C27 tool_call ok=true with error_class set (L8 shape)", expect: "ck_tool_calls_error_shape", sql: "INSERT INTO tool_calls (user_id, quest_id, session_id, seq, tool, args, result, ok, error_class)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'e0000000-0000-4000-8000-000000000001', 9, 'graph', '{}', '{}', true, 'GRAPH_INVALID');"},
    {name: "C28 invalid session mode (L13)", expect: "ck_sessions_mode", sql: "INSERT INTO sessions (user_id, quest_id, phase_id, mode, driver, model)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000001', 'semiautonomous', 'orchestrator', 'glm-5.3');"},
    {name: "C29 quest provenance fresh but source_quest_id set (R-011 pairing)", expect: "ck_quests_provenance_pair", sql: "INSERT INTO quests (user_id, topic, provenance_kind, source_quest_id, web_call_budget, token_budget, spend_budget_usd)
   VALUES ('00000000-0000-4000-8000-000000000001', 'Bad provenance quest', 'fresh', 'b0000000-0000-4000-8000-000000000002', 10, 1000, 1.0);"},
    {name: "C30 source with empty title (R-002 title required)", expect: "ck_sources_title_nonempty", sql: "INSERT INTO sources (user_id, url, canonical_url, urn, title, role, fetched_at, snapshot_sha256, raw_sha256, snapshot_char_count)
   VALUES ('00000000-0000-4000-8000-000000000001', 'https://fixture.example/y', 'https://fixture.example/y', 'kb:src:7777777777', '  ', 'citable', now(),
           repeat('a', 64), repeat('b', 64), 100);"},

  # ── the I02 battery (carried verbatim from check-constraints.sh) ──
].freeze


PROBES_I02 = [
    {name: "X16 archive twice (archive is once-only)", expect: "uq_quest_lifecycle_archive_once", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor,
                                       verification_phase_id, claims_at_archive, evidence_at_archive,
                                       frontier_open_at_archive, graph_fingerprint, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 'complete', 'archived', 'operator', 'd0000000-0000-4000-8000-000000000016', 3, 3, 0, repeat('a', 64), now());"},
    {name: "X17 archive without a verification phase (archive AFTER verification)", expect: "ck_quest_lifecycle_archive_pair", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor,
                                       claims_at_archive, evidence_at_archive, frontier_open_at_archive,
                                       graph_fingerprint, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'complete', 'archived', 'operator', 8, 8, 2, repeat('a', 64), now());"},
    {name: "X18 archive citing a DECOMPOSE phase as its verification gate", expect: "fk_quest_lifecycle_verification", sql: "INSERT INTO quests (id, user_id, topic, state, provenance_kind, web_call_budget, token_budget, spend_budget_usd)
   VALUES ('b0000000-0000-4000-8000-0000000000e0', '00000000-0000-4000-8000-000000000001', 'Probe quest G (decompose-as-verification attempt)', 'complete', 'fresh', 10, 1000, 1.0);
   INSERT INTO phases (id, user_id, quest_id, kind, round_no, attempt_no, state, started_at, ended_at)
   VALUES ('d0000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000e0', 'decompose', 1, 1, 'complete', now(), now()),
          ('d0000000-0000-4000-8000-0000000000e2', '00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000e0', 'verification', 1, 1, 'complete', now(), now());
   INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor,
                                       verification_phase_id, claims_at_archive, evidence_at_archive,
                                       frontier_open_at_archive, graph_fingerprint, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000e0', 'complete', 'archived', 'operator',
           'd0000000-0000-4000-8000-0000000000e1', 0, 0, 0, repeat('a', 64), now());"},
    {name: "X19 archive citing a still-RUNNING verification phase (state pin)", expect: "fk_quest_lifecycle_verification", sql: "INSERT INTO quests (id, user_id, topic, state, provenance_kind, web_call_budget, token_budget, spend_budget_usd)
   VALUES ('b0000000-0000-4000-8000-0000000000f0', '00000000-0000-4000-8000-000000000001', 'Probe quest F (unverified archive attempt)', 'complete', 'fresh', 10, 1000, 1.0);
   INSERT INTO phases (id, user_id, quest_id, kind, round_no, attempt_no, state, started_at)
   VALUES ('d0000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'verification', 1, 1, 'running', now());
   INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor,
                                       verification_phase_id, claims_at_archive, evidence_at_archive,
                                       frontier_open_at_archive, graph_fingerprint, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'complete', 'archived', 'operator',
           'd0000000-0000-4000-8000-0000000000f1', 0, 0, 0, repeat('a', 64), now());"},
    {name: "X20 archive without pinned graph counts (freeze recording)", expect: "ck_quest_lifecycle_archive_counts_pair", sql: "INSERT INTO phases (id, user_id, quest_id, kind, round_no, attempt_no, state, started_at, ended_at)
   VALUES ('d0000000-0000-4000-8000-0000000000f2', '00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'verification', 1, 2, 'complete', now(), now());
   INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor, verification_phase_id,
                                       graph_fingerprint, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'complete', 'archived', 'operator',
           'd0000000-0000-4000-8000-0000000000f2', repeat('a', 64), now());"},
    {name: "X21 negative archive count (counts are nonnegative)", expect: "ck_qle_claims_nonneg", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor,
                                       verification_phase_id, claims_at_archive, evidence_at_archive,
                                       frontier_open_at_archive, graph_fingerprint, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'complete', 'archived', 'operator',
           'd0000000-0000-4000-8000-0000000000f2', -1, 0, 0, repeat('a', 64), now());"},
    {name: "X22 report version with a DECOMPOSE phase as synthesis lineage", expect: "fk_report_versions_phase", sql: "INSERT INTO report_versions (user_id, quest_id, version_seq, synthesis_phase_id, created_session_id, model, body_blob_key, body_sha256, quest_fingerprint)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 9, 'd0000000-0000-4000-8000-000000000011', 'e0000000-0000-4000-8000-000000000011', 'glm-5.3',
           'reports/b0000000-0000-4000-8000-000000000010/v9.md', repeat('b', 64), repeat('e', 64));"},
    {name: "X23 duplicate report version_seq per quest (chain order)", expect: "uq_report_versions_quest_seq", sql: "INSERT INTO report_versions (user_id, quest_id, version_seq, synthesis_phase_id, created_session_id, model, body_blob_key, body_sha256, quest_fingerprint)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 2, 'd0000000-0000-4000-8000-000000000013', 'e0000000-0000-4000-8000-000000000013', 'glm-5.3',
           'reports/b0000000-0000-4000-8000-000000000010/v9.md', repeat('b', 64), repeat('e', 64));"},
    {name: "X24 second standing report version (one standing artifact per quest)", expect: "uq_report_versions_one_standing", sql: "UPDATE report_versions SET standing = true WHERE id = 'aa000000-0000-4000-8000-0000000000b1';"},
    {name: "X25 report version session outside the pinned synthesis phase", expect: "fk_report_versions_session", sql: "INSERT INTO report_versions (user_id, quest_id, version_seq, synthesis_phase_id, created_session_id, model, body_blob_key, body_sha256, quest_fingerprint)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 9, 'd0000000-0000-4000-8000-000000000015', 'e0000000-0000-4000-8000-000000000013', 'glm-5.3',
           'reports/b0000000-0000-4000-8000-000000000010/v9.md', repeat('c', 64), repeat('e', 64));"},
    {name: "X26 bound_at without binding_pass (binding pairing)", expect: "ck_report_versions_binding_pair", sql: "UPDATE report_versions SET bound_at = now() WHERE id = 'aa000000-0000-4000-8000-0000000000b1';"},
    {name: "X27 report body blob key outside the reports/ layout (D8 placement)", expect: "ck_report_versions_body_key", sql: "INSERT INTO report_versions (user_id, quest_id, version_seq, synthesis_phase_id, created_session_id, model, body_blob_key, body_sha256, quest_fingerprint)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 9, 'd0000000-0000-4000-8000-000000000015', 'e0000000-0000-4000-8000-000000000015', 'glm-5.3',
           'blobs/sha256/ab/somewhere-else.md', repeat('d', 64), repeat('e', 64));"},
    {name: "X28 duplicate citation ordinal within a report version (binding determinism guard)", expect: "uq_report_citations_ordinal", sql: "INSERT INTO report_citations (user_id, quest_id, report_version_id, ordinal, source_id, source_anchorable, imported)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 'aa000000-0000-4000-8000-0000000000b2', 2, 'a0000000-0000-4000-8000-000000000001', true, false);"},
    {name: "X29 citation ordinal below 1 (ordinals are 1-based)", expect: "ck_report_citations_ordinal", sql: "INSERT INTO report_citations (user_id, quest_id, report_version_id, ordinal, source_id, source_anchorable, imported)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 'aa000000-0000-4000-8000-0000000000b2', 0, 'a0000000-0000-4000-8000-000000000001', true, false);"},
    {name: "X30 import citation without an origin quest (never-silent imports, R-027)", expect: "ck_report_citations_import_pair", sql: "INSERT INTO report_citations (user_id, quest_id, report_version_id, ordinal, imported_source_id, imported_source_anchorable, imported)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 'aa000000-0000-4000-8000-0000000000b2', 6, 'a0000000-0000-4000-8000-000000000007', true, true);"},
    {name: "X31 citation carrying BOTH an in-corpus and an imported source ref", expect: "ck_report_citations_resource_exactly_one", sql: "INSERT INTO report_citations (user_id, quest_id, report_version_id, ordinal, source_id, source_anchorable,
                                 imported_source_id, imported_source_anchorable, imported, import_source_quest_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 'aa000000-0000-4000-8000-0000000000b2', 6, 'a0000000-0000-4000-8000-000000000001', true, 'a0000000-0000-4000-8000-000000000007', true, true, 'b0000000-0000-4000-8000-000000000001');"},
    {name: "X32 citation anchored on an AGENDA source (R-003 never citable)", expect: "fk_report_citations_source", sql: "INSERT INTO report_citations (user_id, quest_id, report_version_id, ordinal, source_id, source_anchorable, imported)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 'aa000000-0000-4000-8000-0000000000b2', 6, 'a0000000-0000-4000-8000-000000000005', true, false);"},
    {name: "X33 imported citation anchored on an AGENDA source (import door stays citable-only)", expect: "fk_report_citations_imported_source", sql: "INSERT INTO report_citations (user_id, quest_id, report_version_id, ordinal, imported_source_id, imported_source_anchorable,
                                 imported, import_source_quest_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 'aa000000-0000-4000-8000-0000000000b2', 6, 'a0000000-0000-4000-8000-000000000005', true, true, 'b0000000-0000-4000-8000-000000000001');"},
    {name: "X34 citation wired to a report version of another quest", expect: "fk_report_citations_report", sql: "INSERT INTO report_citations (user_id, quest_id, report_version_id, ordinal, source_id, source_anchorable, imported)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'aa000000-0000-4000-8000-0000000000b2', 9, 'a0000000-0000-4000-8000-000000000001', true, false);"},
    {name: "X35 grant without a resource (source_id is the one resource column, NOT NULL)", expect: "violates not-null constraint", sql: "INSERT INTO resource_grants (owner_user_id, source_id, grantee_user_id)
   VALUES ('00000000-0000-4000-8000-000000000001', NULL, '00000000-0000-4000-8000-000000000002');"},
    {name: "X37 grant with two grantees (user AND public)", expect: "ck_resource_grants_grantee_exactly_one", sql: "INSERT INTO resource_grants (owner_user_id, source_id, grantee_user_id, is_public)
   VALUES ('00000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000002', true);"},
    {name: "X38 cross-visibility leak: bob granting alice's source (owner must own)", expect: "fk_resource_grants_source", sql: "INSERT INTO resource_grants (owner_user_id, source_id, grantee_user_id)
   VALUES ('00000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000003');"},
    {name: "X40 duplicate workspace membership", expect: "pk_workspace_members", sql: "INSERT INTO workspace_members (workspace_id, user_id)
   VALUES ('cc000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000001');"},
    {name: "X41 workspace name outside the slug format", expect: "ck_workspaces_name", sql: "INSERT INTO workspaces (name, created_by_user_id)
   VALUES ('Kquest Lab!', '00000000-0000-4000-8000-000000000001');"},
    {name: "X42 report version with a non-hex quest fingerprint (pin format law)", expect: "ck_report_versions_quest_fingerprint", sql: "INSERT INTO report_versions (user_id, quest_id, version_seq, synthesis_phase_id, created_session_id, model, body_blob_key, body_sha256, quest_fingerprint)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000010', 9, 'd0000000-0000-4000-8000-000000000015', 'e0000000-0000-4000-8000-000000000015', 'glm-5.3',
           'reports/b0000000-0000-4000-8000-000000000010/v9.md', repeat('d', 64), 'not-a-fingerprint');"},
    {name: "X43 archive row WITHOUT a graph fingerprint (presence pair, archive side)", expect: "ck_quest_lifecycle_archive_fingerprint_pair", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor,
                                       verification_phase_id, claims_at_archive, evidence_at_archive,
                                       frontier_open_at_archive, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'complete', 'archived', 'operator',
           'd0000000-0000-4000-8000-0000000000f2', 0, 0, 0, now());"},
    {name: "X44 non-archive transition CARRYING a graph fingerprint (presence pair, other side)", expect: "ck_quest_lifecycle_archive_fingerprint_pair", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor, graph_fingerprint, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'active', 'paused', 'operator', repeat('a', 64), now());"},
    {name: "X45 illegal lifecycle transition archived -> active (archive is the freeze — DR-18 opens complete, never archived)", expect: "ck_quest_lifecycle_transition", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'archived', 'active', 'operator', now());"},
    {name: "X46 re-open row carrying a verification phase (the archive pair binds archive targets only — DR-18)", expect: "ck_quest_lifecycle_archive_pair", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor, verification_phase_id, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'complete', 'active', 'operator', 'd0000000-0000-4000-8000-0000000000f2', now());"},
    {name: "X47 re-open row carrying archive counts (the counts pair binds archive targets only — DR-18)", expect: "ck_quest_lifecycle_archive_counts_pair", sql: "INSERT INTO quest_lifecycle_events (user_id, quest_id, from_state, to_state, actor, claims_at_archive, evidence_at_archive, frontier_open_at_archive, occurred_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000f0', 'complete', 'active', 'operator', 0, 0, 0, now());"},

  # ── the I03 battery (carried verbatim from check-constraints.sh) ──
].freeze


PROBES_I03 = [
    {name: "E01 embed job naming a model NOT in the registry", expect: "fk_embed_jobs_model", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, state, idem_key, total_items, done_items, started_at, ended_at, usage_event_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', gen_random_uuid(), 'claim',
           'complete', 'embed:bogus:claim:quest:b0000000-0000-4000-8000-000000000001', 1, 1, now(), now(), '70000000-0000-4000-8000-000000000021');"},
    {name: "E02 embed job with NO model at all (kind=embed must name one)", expect: "ck_embed_jobs_model_pair", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, target_kind, state, idem_key, total_items, done_items, started_at, ended_at, usage_event_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', 'claim',
           'complete', 'embed:none:claim:quest:b0000000-0000-4000-8000-000000000001', 1, 1, now(), now(), '70000000-0000-4000-8000-000000000021');"},
    {name: "E03 duplicate LIVE job with the same idem_key (idempotency)", expect: "uq_embed_jobs_idem_active", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, state, idem_key, total_items, done_items, started_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', '92000000-0000-4000-8000-000000000001', 'claim',
           'pending', 'embed:92000000-0000-4000-8000-000000000001:claim:quest:b0000000-0000-4000-8000-000000000001', 1, 0, NULL);"},
    {name: "E04 COMPLETED job whose cursor never reached the total (completion tampering)", expect: "ck_embed_jobs_complete_terminal", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, state, idem_key, total_items, done_items, started_at, ended_at, usage_event_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', '92000000-0000-4000-8000-000000000001', 'chunk',
           'complete', 'embed:92000000-0000-4000-8000-000000000001:chunk:tamper', 10, 6, now(), now(), '70000000-0000-4000-8000-000000000021');"},
    {name: "E05 progress cursor beyond the total", expect: "ck_embed_jobs_progress", sql: "UPDATE embed_jobs SET done_items = total_items + 1
   WHERE id = '91000000-0000-4000-8000-000000000006';"},
    {name: "E06 FAILED job without an error note (failure is explained)", expect: "ck_embed_jobs_error_pair", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, state, idem_key, total_items, done_items, started_at, ended_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', '92000000-0000-4000-8000-000000000001', 'claim',
           'failed', 'embed:92000000-0000-4000-8000-000000000001:claim:quest:unexplained', 8, 0, now(), now());"},
    {name: "E08 spend linked to a job that is not a COMPLETED embed job", expect: "ck_embed_jobs_usage_kind", sql: "UPDATE embed_jobs SET usage_event_id = '70000000-0000-4000-8000-000000000021'
   WHERE id = '91000000-0000-4000-8000-000000000014';"},
    {name: "E21 COMPLETED embed job with NO spend link (the completed=>spend direction, judge F1)", expect: "ck_embed_jobs_complete_spend", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, state, idem_key, total_items, done_items, started_at, ended_at)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', '92000000-0000-4000-8000-000000000001', 'claim',
           'complete', 'embed:92000000-0000-4000-8000-000000000001:claim:quest:nospend', 1, 1, now(), now());"},
    {name: "E22 chunk-family embed job with NO quest (corpus backfills are per-quest jobs — DR-06 ruled A, 2026-11-22)", expect: "ck_embed_jobs_scope", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, strategy_id, state, idem_key, total_items, done_items, started_at, ended_at, usage_event_id)
   VALUES ('00000000-0000-4000-8000-000000000001', NULL, NULL, 'embed', '92000000-0000-4000-8000-000000000001', 'chunk', 'c0000000-0000-4000-8000-000000000001',
           'complete', 'embed:92000000-0000-4000-8000-000000000001:chunk:orphan', 1, 1, now(), now(), '70000000-0000-4000-8000-000000000021');"},
    {name: "E19 embed job carrying a chunk-strategy while targeting claims", expect: "ck_embed_jobs_strategy_scope", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, strategy_id, state, idem_key, total_items, done_items, started_at, ended_at, usage_event_id)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', '92000000-0000-4000-8000-000000000001', 'claim',
           'c0000000-0000-4000-8000-000000000001', 'complete', 'embed:92000000-0000-4000-8000-000000000001:claim:strategy-misuse', 1, 1, now(), now(), '70000000-0000-4000-8000-000000000021');"},
    {name: "E20 job that ends before it starts", expect: "ck_embed_jobs_times", sql: "INSERT INTO embed_jobs (user_id, quest_id, phase_id, kind, model_id, target_kind, state, idem_key, total_items, done_items, started_at, ended_at, error_note)
   VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'embed', '92000000-0000-4000-8000-000000000001', 'claim',
           'failed', 'embed:92000000-0000-4000-8000-000000000001:claim:quest:timewarp', 8, 0, now(), now() - interval '1 hour', 'explained');"},
    {name: "E07 RETIRING a model while its vectors pin 'active' (live table)", expect: "fk_emb_probe_mod_64_model", sql: "UPDATE embedding_models SET status = 'retired', retired_at = now() WHERE id = '92000000-0000-4000-8000-0000000000e1';"},
    {name: "E15 retire flip without the retire timestamp (pair law)", expect: "ck_embedding_models_retire_pair", sql: "UPDATE embedding_models SET status = 'retired' WHERE id = '92000000-0000-4000-8000-000000000001';"},
    {name: "E16 registry row with zero dimensions", expect: "ck_embedding_models_dims", sql: "INSERT INTO embedding_models (slug, wire_name, provider, endpoint, dimensions, metric, table_name)
   VALUES ('zero-d', 'zero/d', 'tei-local', 'http://t.example/v1', 0, 'cosine', 'emb_zero_d');"},
    {name: "E17 registration whose table name violates the generated-name law", expect: "ck_embedding_models_slug_table", sql: "INSERT INTO embedding_models (slug, wire_name, provider, endpoint, dimensions, metric, table_name)
   VALUES ('mismatch', 'mis/match', 'tei-local', 'http://t.example/v1', 64, 'cosine', 'emb_something_else');"},
    {name: "E09 wrong-dims vector (384) into the 1024d generated table", expect: "expected 1024 dimensions", sql: "INSERT INTO emb_bge_m3_1024 (model_id, model_status, user_id, target_kind, claim_id, embedding, embedded_text, job_id)
   VALUES ('92000000-0000-4000-8000-000000000001', 'active', '00000000-0000-4000-8000-000000000001', 'claim', 'f0000000-0000-4000-8000-000000000001',
           ('[' || array_to_string(array_fill(0.25, ARRAY[384]), ',') || ']')::vector,
           'probe', '91000000-0000-4000-8000-000000000007');"},
    {name: "E10 target_kind names a forbidden kind (evidence readings are NOT targets)", expect: "ck_emb_bge_m3_1024_kind", sql: "INSERT INTO emb_bge_m3_1024 (model_id, model_status, user_id, target_kind, claim_id, embedding, embedded_text, job_id)
   VALUES ('92000000-0000-4000-8000-000000000001', 'active', '00000000-0000-4000-8000-000000000001', 'evidence_reading', 'f0000000-0000-4000-8000-000000000001',
           (SELECT embedding FROM emb_bge_m3_1024 LIMIT 1), 'probe', '91000000-0000-4000-8000-000000000007');"},
    {name: "E11 kind/column mismatch (target_kind=chunk but a claim column set)", expect: "ck_emb_bge_m3_1024_target_matches_kind", sql: "INSERT INTO emb_bge_m3_1024 (model_id, model_status, user_id, target_kind, claim_id, embedding, embedded_text, job_id)
   VALUES ('92000000-0000-4000-8000-000000000001', 'active', '00000000-0000-4000-8000-000000000001', 'chunk', 'f0000000-0000-4000-8000-000000000001',
           (SELECT embedding FROM emb_bge_m3_1024 LIMIT 1), 'probe', '91000000-0000-4000-8000-000000000007');"},
    {name: "E12 two target columns set at once", expect: "ck_emb_bge_m3_1024_target_exactly_one", sql: "INSERT INTO emb_bge_m3_1024 (model_id, model_status, user_id, target_kind, claim_id, need_id, embedding, embedded_text, job_id)
   VALUES ('92000000-0000-4000-8000-000000000001', 'active', '00000000-0000-4000-8000-000000000001', 'claim', 'f0000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001',
           (SELECT embedding FROM emb_bge_m3_1024 LIMIT 1), 'probe', '91000000-0000-4000-8000-000000000007');"},
    {name: "E13 CROSS-USER vector row (bob's tenancy pinning alice's chunk)", expect: "fk_emb_bge_m3_1024_chunk", sql: "INSERT INTO emb_bge_m3_1024 (model_id, model_status, user_id, target_kind, chunk_id, embedding, embedded_text, job_id)
   SELECT '92000000-0000-4000-8000-000000000001', 'active', '00000000-0000-4000-8000-000000000002', 'chunk', c.id,
          (SELECT embedding FROM emb_bge_m3_1024 LIMIT 1), c.text,
          '91000000-0000-4000-8000-000000000016'
   FROM chunks c JOIN chunk_strategies cs ON cs.id = c.strategy_id
   WHERE cs.name = 'para-400' AND c.ordinal > 2 AND c.user_id = '00000000-0000-4000-8000-000000000001' LIMIT 1;"},
    {name: "E14 second vector for the SAME (model, target) — re-embed must REPLACE", expect: "uq_emb_bge_m3_1024_target", sql: "INSERT INTO emb_bge_m3_1024 (model_id, model_status, user_id, target_kind, claim_id, embedding, embedded_text, job_id)
   SELECT '92000000-0000-4000-8000-000000000001', 'active', user_id, 'claim', claim_id, embedding, embedded_text, job_id
   FROM emb_bge_m3_1024 WHERE target_kind = 'claim' LIMIT 1;"},
    {name: "E18 job linking ANOTHER USER's usage event (spend tenancy)", expect: "fk_embed_jobs_usage", sql: "UPDATE embed_jobs SET usage_event_id = '70000000-0000-4000-8000-000000000028'
   WHERE id = '91000000-0000-4000-8000-000000000007';"},
].freeze

class ConstraintsCensusTest < Minitest::Test
  SCRATCH = "kquest_design_constraints_census_#{Process.pid}_test".freeze
  I01 = DesignCensus.iteration("I01-core-model").freeze
  I02 = DesignCensus.iteration("I02-cross-quest").freeze
  I03 = DesignCensus.iteration("I03-retrieval").freeze

  BATTERIES = {
    "I01-core-model" => [I01, PROBES_I01],
    "I02-cross-quest" => [I02, PROBES_I02],
    "I03-retrieval" => [I03, PROBES_I03]
  }.freeze

  # The three bash batteries' positive controls, carried verbatim: a lawful
  # insert MUST be accepted (I03's multi-statement control is carried at its
  # registration insert — the lawful row that proves the registry is live).
  # The three bash batteries' positive controls, carried VERBATIM (each
  # check-constraints.sh runs its control block before the probes — a lawful
  # insert MUST be accepted, and the battery's later probes consume the
  # control's persisted rows: I03's five-statement register-a-model run is
  # what E07/E08's generated-table pins bite on).
  CONTROLS = {
    "I01-core-model" => "INSERT INTO claims (user_id, quest_id, quest_seq, text, urn)
VALUES ('00000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000003', 1, 'Control claim accepted by the schema battery.', 'kb:claim:1111111111');",
    "I02-cross-quest" => "INSERT INTO claims (user_id, quest_id, quest_seq, text, urn)
VALUES ('00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001', 9, 'Control claim accepted by the schema battery.', 'kb:claim:BatteryXY9');",
    "I03-retrieval" => "INSERT INTO embedding_models (id, slug, wire_name, provider, endpoint, dimensions, metric, table_name)
VALUES ('92000000-0000-4000-8000-0000000000e1', 'probe-mod-64', 'probe/mod-64', 'tei-local',
        'http://tei-local.example/v1/embeddings', 64, 'cosine', 'emb_probe_mod_64');
CREATE TABLE emb_probe_mod_64 (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  model_id uuid NOT NULL CONSTRAINT ck_emb_probe_mod_64_model CHECK (model_id = '92000000-0000-4000-8000-0000000000e1'),
  model_status text NOT NULL CONSTRAINT ck_emb_probe_mod_64_status CHECK (model_status = 'active'),
  user_id uuid NOT NULL, target_kind text NOT NULL
    CONSTRAINT ck_emb_probe_mod_64_kind CHECK (target_kind IN ('chunk', 'claim', 'frontier_need')),
  chunk_id uuid, claim_id uuid, need_id uuid,
  embedding vector(64) NOT NULL,
  embedded_text text NOT NULL, job_id uuid NOT NULL,
  CONSTRAINT ck_emb_probe_mod_64_target_exactly_one
    CHECK ((chunk_id IS NOT NULL)::int + (claim_id IS NOT NULL)::int + (need_id IS NOT NULL)::int = 1),
  CONSTRAINT uq_emb_probe_mod_64_target UNIQUE NULLS NOT DISTINCT (target_kind, chunk_id, claim_id, need_id),
  CONSTRAINT uq_emb_probe_mod_64_id_user UNIQUE (id, user_id),
  CONSTRAINT fk_emb_probe_mod_64_model FOREIGN KEY (model_id, model_status)
    REFERENCES embedding_models (id, status),
  CONSTRAINT fk_emb_probe_mod_64_job FOREIGN KEY (job_id, user_id) REFERENCES embed_jobs (id, user_id),
  CONSTRAINT fk_emb_probe_mod_64_chunk FOREIGN KEY (chunk_id, user_id) REFERENCES chunks (id, user_id),
  CONSTRAINT fk_emb_probe_mod_64_claim FOREIGN KEY (claim_id, user_id) REFERENCES claims (id, user_id),
  CONSTRAINT fk_emb_probe_mod_64_need FOREIGN KEY (need_id, user_id) REFERENCES frontier_entries (id, user_id)
);
CREATE INDEX idx_emb_probe_mod_64_hnsw ON emb_probe_mod_64 USING hnsw (embedding vector_cosine_ops);
INSERT INTO embed_jobs (id, user_id, quest_id, phase_id, kind, model_id, target_kind, state, idem_key, total_items, done_items, started_at, ended_at, usage_event_id)
VALUES ('91000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001',
        'd0000000-0000-4000-8000-000000000002', 'embed', '92000000-0000-4000-8000-0000000000e1', 'claim',
        'complete', 'embed:92000000-0000-4000-8000-0000000000e1:claim:quest:b0000000-0000-4000-8000-000000000001', 1, 1, now(), now(), '70000000-0000-4000-8000-000000000021');
INSERT INTO emb_probe_mod_64 (model_id, model_status, user_id, target_kind, claim_id, embedding, embedded_text, job_id)
VALUES ('92000000-0000-4000-8000-0000000000e1', 'active', '00000000-0000-4000-8000-000000000001', 'claim', 'f0000000-0000-4000-8000-000000000001',
        ('[' || array_to_string(array_fill(0.25, ARRAY[64]), ',') || ']')::vector,
        (SELECT canonical_text FROM claims WHERE id = 'f0000000-0000-4000-8000-000000000001'),
        '91000000-0000-4000-8000-0000000000e1');"
  }.freeze

  def test_the_i01_battery_probes_are_refused_by_their_named_constraints
    run_battery("I01-core-model")
  end

  def test_the_i02_battery_probes_are_refused_by_their_named_constraints
    run_battery("I02-cross-quest")
  end

  def test_the_i03_battery_probes_are_refused_by_their_named_constraints
    run_battery("I03-retrieval")
  end

  def test_the_positive_control_a_lawful_insert_succeeds
    # Each control on ITS OWN battery stage (each bash battery provisions its
    # own scratch; the I01 control's claim collides with the I02 seed's
    # fixtures on a deeper chain).
    use_stage_clone(2, "ctl-i01")
    begin
      run_control("I01-core-model")
    ensure
      drop_battery_scratch
    end
    use_stage_clone(4, "ctl-i02")
    begin
      run_control("I02-cross-quest")
    ensure
      drop_battery_scratch
    end
    use_stage_clone(6, "ctl-i03")
    begin
      run_control("I03-retrieval")
    ensure
      drop_battery_scratch
    end
  end

  # One battery's control block: every statement must be ACCEPTED (a
  # statement-level transaction each — successes persist exactly as the
  # shell battery's autocommit leaves them).
  def run_control(iteration)
    statements(CONTROLS.fetch(iteration)).each do |statement|
      begin
        self.class.db.transaction { self.class.db << statement }
      rescue Sequel::DatabaseError => e
        flunk "#{iteration}: the positive control was REFUSED (environment or schema broken): #{e.message[0, 120]}"
      end
    end
  end

  private

  def run_battery(iteration)
    dir, table = BATTERIES.fetch(iteration)
    chain_stage = {I01 => 2, I02 => 4, I03 => 6}.fetch(dir)
    # Each bash battery provisions its OWN scratch database — the probes'
    # surviving statements accumulate within one battery, so every battery
    # (and the control) starts from a FRESH CLONE of its own stage's chain
    # snapshot (the ruled provisioning; see the class comment).
    use_stage_clone(chain_stage, iteration)
    shell_count = File.read(File.join(dir, "artifacts", "check-constraints.sh")).scan(/^probe /).size
    assert_equal shell_count, table.size,
                 "the carried #{iteration} probe table (#{table.size}) must equal the bash battery's own count (#{shell_count})"
    begin
      run_control(iteration)
      probes_against_the_built_chain(dir, table)
    ensure
      drop_battery_scratch
    end
  end

  def probes_against_the_built_chain(dir, table)
    table.each do |probe|
      # The bash battery runs each probe through one psql whose statements
      # autocommit as they succeed — later probes consume earlier probes'
      # surviving inserts. Mirror that exactly: each statement of the probe
      # runs inside its OWN transaction (a failure rolls its savepoint back
      # and the connection stays clean); the expected constraint names the
      # statement that must refuse.
      error = nil
      statements(probe[:sql]).each do |statement|
        begin
          self.class.db.transaction { self.class.db << statement }
        rescue Sequel::DatabaseError => e
          error = e
          break
        end
      end
      assert error, "#{probe[:name]} — ACCEPTED (expected refusal by #{probe[:expect]})"
      assert_includes error.message, probe[:expect],
                      "#{probe[:name]} — refused, but not by #{probe[:expect]}: #{error.message[0, 160]}"
    end
  end

  # Split a carried probe's SQL into its statements — a split on `;` outside
  # single-quoted literals (the carried statements carry no doubled quotes).
  def statements(sql)
    out = []
    buffer = +""
    in_quote = false
    sql.each_char do |ch|
      buffer << ch
      if ch == "'"
        in_quote = !in_quote
      elsif ch == ";" && !in_quote
        out << buffer.strip
        buffer = +""
      end
    end
    out << buffer.strip unless buffer.strip.empty?
    out
  end

  # The scratch chain (identical steps to DdlCensusTest's; this census keeps
  # its own scratch db — two classes share the process, not the database).
  CHAIN = [
    [1, File.join(I01, "artifacts", "schema.sql")],
    [2, File.join(I01, "artifacts", "seed.sql")],
    [3, File.join(I02, "artifacts", "schema-i02.sql")],
    [4, File.join(I02, "artifacts", "seed-i02.sql")],
    [5, File.join(I03, "artifacts", "schema-i03.sql")],
    [6, File.join(I03, "artifacts", "seed-i03.sql")]
  ].freeze

  class << self
    def applied_stage = @applied_stage || 0

    attr_writer :applied_stage

    # ONE Sequel connection per process (re-created only with the scratch db);
    # the at_exit cleanup disconnects it before the drop.
    def db = @db

    attr_writer :db
  end

  # Build the template ladder up to `stage` (snapshotting EVERY battery stage
  # as the ladder passes it — a snapshot is only correct at the moment the
  # ladder reaches that stage), then hand the battery a FRESH CLONE of the
  # stage's snapshot — a new database per battery, never shared.
  def use_stage_clone(stage, unit)
    snapshot = stage_snapshot(stage)
    scratch = "#{SCRATCH}_#{unit}_test"
    self.class.db.disconnect if self.class.db
    self.class.db = nil
    system("dropdb", "--if-exists", scratch, out: File::NULL, err: File::NULL)
    raise "could not clone #{snapshot} → #{scratch}" unless system("createdb", "-T", snapshot, scratch, out: File::NULL)

    self.class.instance_variable_set(:@battery_scratch, scratch)
    self.class.db = Sequel.connect("postgres:///#{scratch}")
  end

  def drop_battery_scratch
    scratch = self.class.instance_variable_get(:@battery_scratch)
    return unless scratch

    self.class.db.disconnect if self.class.db
    self.class.db = nil
    system("dropdb", "--if-exists", scratch, out: File::NULL, err: File::NULL)
    self.class.instance_variable_set(:@battery_scratch, nil)
  end

  def stage_snapshot(stage)
    ensure_chain(stage)
    snapshot = "#{SCRATCH}_tpl#{stage}_test"
    raise "stage #{stage}'s snapshot is missing — the ladder snapshots every stage it passes" unless database_exists?(snapshot)

    snapshot
  end

  SNAPSHOT_STAGES = [2, 4, 6].freeze

  def ensure_chain(stage)
    ensure_db! unless database_exists?(SCRATCH)
    CHAIN.each do |no, path|
      next if no <= self.class.applied_stage
      break if no > stage

      psql_file!(path)
      self.class.applied_stage = no
      next unless SNAPSHOT_STAGES.include?(no)

      snapshot = "#{SCRATCH}_tpl#{no}_test"
      next if database_exists?(snapshot)

      raise "could not snapshot #{SCRATCH} → #{snapshot}" unless system("createdb", "-T", SCRATCH, snapshot, out: File::NULL)

      register_snapshot(snapshot)
    end
  end

  def ensure_db!
    system("dropdb", "--if-exists", SCRATCH, out: File::NULL, err: File::NULL)
    raise "could not create scratch db #{SCRATCH}" unless system("createdb", SCRATCH, out: File::NULL)

    register_cleanup_once
    system("psql", "-X", "-v", "ON_ERROR_STOP=1", "-q", "-d", SCRATCH, "-c", "CREATE EXTENSION vector") ||
      raise("CREATE EXTENSION vector failed on #{SCRATCH}")
    self.class.applied_stage = 0
  end

  def database_exists?(name)
    system("psql", "-X", "-q", "-d", name, "-c", "SELECT 1", out: File::NULL, err: File::NULL)
  end

  def psql_file!(path)
    system("psql", "-X", "-v", "ON_ERROR_STOP=1", "-q", "-d", SCRATCH, "-f", path) ||
      raise("the design DDL step failed: #{path}")
  end

  def register_cleanup_once
    return if self.class.instance_variable_get(:@cleanup_registered)

    self.class.instance_variable_set(:@cleanup_registered, true)
    klass = self.class
    scratch = SCRATCH
    klass.instance_variable_set(:@snapshot_list, [])
    at_exit do
      # at_exit runs with a different self — capture the class and names now.
      klass.db.disconnect if klass.db
      (klass.instance_variable_get(:@snapshot_list) || []).each do |name|
        system("dropdb", "--if-exists", name, out: File::NULL, err: File::NULL)
      end
      system("dropdb", "--if-exists", scratch, out: File::NULL, err: File::NULL)
    end
  end

  def register_snapshot(name)
    self.class.instance_variable_get(:@snapshot_list) << name
  end
end
