# frozen_string_literal: true

require_relative "../test_helper"
require "fast/completions"
require_relative "../support/pipeline_fixtures"
require_relative "../support/tool_rig"

# The attach rig (I10, ENTRY 3): the gate for the evidence-attach path — the
# duplicate-range refusal's promise made exactly true. An edges-requesting
# already-cited call (exact, contained, or overlapping-but-distinct range)
# ATTACHES its edges to the EXISTING evidence node in ONE audited call —
# never inserts, never clones — while a no-edges call stays in the byte-
# preserved world (exact → the amended frozen refusal; overlapping-but-
# distinct → the create path + the §3.9 note). The rig drives the REAL
# evidence_add through the REAL ToolHarness#invoke (the dedup-idempotency
# rig's pattern — no LLM wire): real harness over the app gateway connection,
# real TranscriptLedger, engine defaults, the REAL supervisor.write_guard_for
# — never a stub guard; the session is claimed into the liveness registry.
# Planted corpus rows are DIRECT fixture inserts on the test connection (the
# write-funnel rig's planted-row pattern — a rig that planted its corpus
# through the tool under test would pass vacuously).
#
# It runs under BOTH suites with NO skip marking of any kind: the attach
# outcomes are deterministic (the target rows are committed-visible before
# the call). The scenario test re-runs the K33–K41 live repair shape
# (transcript turns 9–22): ≥6 planted evidence rows pre-edged to other
# claims, ≥6 stranded claims with ZERO evidence edges, each stranded claim
# attached in ONE sequential call — the evidence row count UNCHANGED across
# the whole scenario (the no-clone law; the byte-shaving workaround the live
# agent refused is made unnecessary).
#
# GREEN = every captured outcome inspected (no escape), zero
# Sequel::SerializationFailure / PG::TRDeadlockDetected / UniqueViolation
# anywhere (outcomes AND audit rows), every refusal render BYTE-IDENTICAL
# through Texts.refusal/assert_refusal with the target-derived slots, every
# audit row landed with a unique seq (gaps legal — the ledger's law), and
# the refusal-creates-nothing row counts asserted. A raw violation, a lost
# call, or a cloned row is a rig FINDING — never a tolerance to loosen.
class EvidenceAttachTest < Minitest::Test
  # evidence_attach — concurrent attach fibers each hold their own connection (nfields/cmd_tuples for nil)
  non_transactional! "concurrent attach fibers each hold their own connection (nfields/cmd_tuples for nil)"

  include ToolRig

  def setup
    mint
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    guard = @supervisor.write_guard_for(@session)
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config, write_guard: guard)
  end

  def teardown
    # The never-raw sweep (I15 G1, BACKLOG H0 — the operator-ruled I15 fold-in):
    # this teardown predates ToolRig's and never called `super`, so the
    # suite-wide sweep did not run in this rig. BEFORE the deletes.
    assert_never_raw_audit(conn[:tool_calls].where(user_id: @user_id, ok: false).to_a) if @user_id

    return unless @user_id

    # the tenancy's rows first (fk order — the dedup-idempotency rig's own
    # teardown law: evidence references sources, cleanup drops sources; the
    # report rows FK onto quests/sessions — ToolRig's own teardown deletes
    # them before the sweep's quests/users deletes)
    conn[:report_citations].where(user_id: @user_id).delete
    conn[:report_versions].where(user_id: @user_id).delete
    conn[:evidence_edges].where(user_id: @user_id).delete
    conn[:evidence].where(user_id: @user_id).delete
    conn[:frontier_entries].where(user_id: @user_id).delete
    conn[:claims].where(user_id: @user_id).delete
    Kquest::Engine::SessionSupervisor.registry_clear
    PipelineFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── (i) the exact-range attach ────────────────────────────────────────

  # The live turn-9 shape: the corpus already holds the exact byte range
  # (edged to ANOTHER claim); the re-issue carries supports and must land
  # the edge on the EXISTING row — no clone, the planted edge untouched.
  def test_exact_range_attach_lands_the_edge_on_the_existing_node
    source = staged_source
    k1 = mint_stranded_claim(1, "the claim the evidence already supports")
    k2 = mint_stranded_claim(2, "the claim the repair attaches")
    planted = plant_evidence(source, byte_start: 5_000, byte_end: 6_000,
                             reading: "the planted reading", claim_id: k1)

    outcome = attach_call(byte_start: 5_000, byte_end: 6_000, supports: ["K2"])

    assert_instance_of String, outcome, "the attach lands, never refuses: #{outcome.inspect}"
    assert_includes outcome, "E1 attached on C1 supports K2"
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count,
                 "the evidence row count is UNCHANGED — never a clone"
    edges = conn[:evidence_edges].where(evidence_id: planted).order(:position).to_a
    assert_equal [k1, k2], edges.map { |e| e[:claim_id] }, "the planted edge is untouched"
    assert_equal [1, 2], edges.map { |e| e[:position] }, "the new edge allocates max+1"
    assert_equal "supports", edges[1][:relation]

    rows = audit_rows
    assert_equal 1, rows.size
    assert rows[0][:ok], "the attach audits ok: true — #{rows.inspect}"
    refute_raw_outcomes(outcome)
    assert_audit_clean(rows)
  end

  # ── (ii) the contained-range attach ───────────────────────────────────

  # A range strictly inside an already-cited one attaches to the containing
  # node — the byte-shaved shape the live agent refused to take is now just
  # an attach.
  def test_contained_range_attach_lands_on_the_containing_node
    source = staged_source
    mint_stranded_claim(2, "the contained-citation claim")
    plant_evidence(source, byte_start: 0, byte_end: 1_000,
                   reading: "the planted wide reading")

    outcome = attach_call(byte_start: 100, byte_end: 200, supports: ["K2"])

    assert_instance_of String, outcome, "the attach lands: #{outcome.inspect}"
    assert_includes outcome, "attached on C1 supports K2"
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count,
                 "the contained citation attaches — never a clone"
    assert_audit_clean(audit_rows)
  end

  # ── (iii) the overlapping-but-distinct attach + the no-edges control ──

  # A widening range carrying supports attaches to the node it overlaps
  # (never a clone); the SAME range re-cited with NOTHING to attach lands as
  # a NEW row with the §3.9 overlap note byte-identical — the byte-preserved
  # no-edges world in the same test, and the deepest no-clone proof: the
  # attach inserted no row for the attached range, so the range itself stays
  # independently citable. (Builder latitude, recorded in the report: the
  # contract's literal [2500,3500) control cannot intersect the 0–1000 row
  # its own expected note names — the §3.9 predicate makes 2500 < 1000 false
  # — so the control re-cites the attach range, pinning the same laws.)
  def test_overlapping_distinct_attach_and_the_no_edges_control
    source = staged_source
    mint_stranded_claim(2, "the overlapping-citation claim")
    plant_evidence(source, byte_start: 0, byte_end: 1_000,
                   reading: "the planted base reading")

    attached = attach_call(byte_start: 500, byte_end: 1_500, supports: ["K2"])
    assert_instance_of String, attached, "the overlap attaches: #{attached.inspect}"
    assert_includes attached, "attached on C1 supports K2"
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count,
                 "the overlapping citation attaches — never a clone"

    control = attach_call(byte_start: 500, byte_end: 1_500, supports: [])
    assert_instance_of String, control, "the no-edges citation lands: #{control.inspect}"
    assert_includes control,
                    Kquest::Tools::Texts.overlap_note("E1, bytes 0–1000"),
                    "the §3.9 note names the lowest-E-ordinal intersecting row, byte-identical"
    assert_includes control, "E2 created on C1"
    assert_equal 2, conn[:evidence].where(quest_id: @quest_id).count,
                 "the no-edges control ingests as a NEW row — the byte-preserved world"
    assert_audit_clean(audit_rows)
  end

  # ── (iv) the exact-range refusal without edges ────────────────────────

  # Ruling 3: the refusal fires only when there is nothing to attach — a
  # no-supports re-issue refuses the runtime-parsed AMENDED duplicate-range
  # line, byte-matched, audits its census rule-id, and creates nothing.
  def test_exact_range_refusal_without_edges_byte_matched
    source = staged_source
    plant_evidence(source, byte_start: 0, byte_end: 1_000, reading: "the planted reading")

    # the harness-driven leg: the in-band refusal lands its audit census row
    outcome = Sync do
      @harness.invoke(build_tool("evidence_add"), audit_name: "evidence_add",
                      src: "C1", byte_start: 0, byte_end: 1_000, reading: "the re-issue")
    end
    assert_instance_of Hash, outcome
    assert_equal [:error], outcome.keys, "the no-edges re-issue refuses in-band"
    assert_equal Kquest::Tools::Texts.refusal("evidence_add", "duplicate-range",
                                              located: "E1 on C1, bytes 0–1000"),
                 outcome.fetch(:error),
                 "byte-matched against the runtime-parsed AMENDED fixtures/evidence_add.md line"

    # the assert_refusal convention over the raw tool (the fixture law's own
    # shape — the raw leg writes no audit row; the harness owns the audit):
    assert_refusal("evidence_add", "duplicate-range",
                   slots: {located: "E1 on C1, bytes 0–1000"}, planted: ["E1", "C1"]) do
      execute_tool(build_tool("evidence_add"), src: "C1",
                   byte_start: 0, byte_end: 1_000, reading: "the re-issue")
    end

    # refusal-creates-nothing: the planted row is the only evidence row, and
    # no claim or edge was minted by either refusing leg
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count
    assert_equal 0, conn[:claims].where(quest_id: @quest_id).count
    assert_equal 0, conn[:evidence_edges].where(quest_id: @quest_id).count

    rows = audit_rows
    assert_equal 1, rows.size, "exactly the harness-driven leg audits"
    assert_equal false, rows[0][:ok]
    assert_equal "DUPLICATE-RANGE", rows[0][:error_class],
                 "the refusal row carries its census rule-id"
    refute_raw_outcomes(outcome)
    assert_audit_clean(rows)
  end

  # ── (v) the idempotent re-attach ──────────────────────────────────────

  # Ruling 4: an edge that already exists is SKIPPED, never re-minted (no
  # pair arbiter exists — the skip plus the funnel is the duplicate-edge
  # law), and the answer NAMES the pre-existing target — never a silent
  # no-op (the I07 duplicate-fetch lesson).
  def test_idempotent_reattach_skips_existing_edges_and_names_them
    source = staged_source
    k1 = mint_stranded_claim(1, "the pre-edged claim")
    k2 = mint_stranded_claim(2, "the twice-attached claim")
    plant_evidence(source, byte_start: 0, byte_end: 1_000,
                   reading: "the planted reading", claim_id: k1)

    first = attach_call(byte_start: 0, byte_end: 1_000, supports: ["K2"])
    assert_instance_of String, first
    assert_includes first, "E1 attached on C1 supports K2"

    second = attach_call(byte_start: 0, byte_end: 1_000, supports: ["K2"])
    assert_instance_of String, second, "the re-attach lands: #{second.inspect}"
    assert_includes second, "(already attached: K2)",
                   "the pre-existing edge is named, never a silent no-op"
    refute_includes second, " supports ",
                    "no newly-wired segment when nothing new landed"

    edges = conn[:evidence_edges].where(quest_id: @quest_id, relation: "supports")
                                 .order(:position).to_a
    assert_equal [[k1, 1], [k2, 2]], edges.map { |e| [e[:claim_id], e[:position]] },
                 "exactly ONE edge per pair — no duplicates, positions stable"
    assert_audit_clean(audit_rows)
  end

  # ── (vi) the fused attach ─────────────────────────────────────────────

  # Ruling 8: the fused leg on an attach creates its claims through the
  # converted create_claim! exactly as the create path, then attaches their
  # edges to the EXISTING node — the claim count moves, the evidence count
  # does not.
  def test_fused_attach_creates_the_claim_on_the_existing_node
    source = staged_source
    k1 = mint_stranded_claim(1, "the pre-edged claim")
    planted = plant_evidence(source, byte_start: 0, byte_end: 1_000,
                             reading: "the planted reading", claim_id: k1)

    outcome = Sync do
      @harness.invoke(build_tool("evidence_add"), audit_name: "evidence_add",
                      src: "C1", byte_start: 0, byte_end: 1_000,
                      reading: "the fused re-issue",
                      supports_new: [{"text" => "a brand-new fused claim from the attach re-issue"}])
    end

    assert_instance_of String, outcome, "the fused attach lands: #{outcome.inspect}"
    assert outcome.start_with?("E1 attached on C1 claims K2"),
           "the frozen answer segments: #{outcome.inspect}"
    assert_equal 1, conn[:evidence].where(quest_id: @quest_id).count,
                 "the evidence row count is UNCHANGED"
    assert_equal 2, conn[:claims].where(quest_id: @quest_id).count,
                 "the fused claim was CREATED"
    edges = conn[:evidence_edges].where(evidence_id: planted).order(:position).to_a
    assert_equal 2, edges.size
    assert_equal k1, edges[0][:claim_id]
    refute_equal k1, edges[1][:claim_id]
    assert_equal planted, edges[1][:evidence_id],
                 "the new claim's edge attaches from the EXISTING node"
    assert_audit_clean(audit_rows)
  end

  # ── (vii) the K33–K41 repair scenario ─────────────────────────────────

  # The live post-deadlock discipline (transcript turns 9–22): ≥6 planted
  # evidence rows each pre-edged to an "other" claim (the E107→K30 shape),
  # ≥6 stranded claims with ZERO evidence edges (asserted pre-repair — the
  # live unreferenced state); then SEQUENTIALLY, one call per claim, each
  # planted row's exact range re-issued with supports. Every call succeeds;
  # the evidence row count is UNCHANGED across the WHOLE scenario (the
  # no-clone law — the byte-shaving refusal made true); every stranded claim
  # carries ≥1 supports edge at the end.
  def test_repair_scenario_six_stranded_claims_attach_without_cloning
    source = staged_source
    other = mint_stranded_claim(1, "the other claim the evidence already supports")
    stranded = (2..7).map { |seq| mint_stranded_claim(seq, "the stranded repair claim #{seq}") }
    ranges = [[1_000, 2_000], [3_000, 4_000], [5_000, 6_000],
              [7_000, 8_000], [9_000, 10_000], [11_000, 12_000]]
    ranges.each { |s, e| plant_evidence(source, byte_start: s, byte_end: e,
                                        reading: "the planted repair reading #{s}",
                                        claim_id: other) }
    before = conn[:evidence].where(quest_id: @quest_id).count
    assert_equal 6, before
    stranded.each do |cid|
      assert_equal 0, conn[:evidence_edges].where(claim_id: cid).count,
                   "pre-repair: the stranded claim carries ZERO evidence edges"
    end

    stranded.each_with_index do |cid, i|
      s, e = ranges.fetch(i)
      outcome = attach_call(byte_start: s, byte_end: e, supports: ["K#{i + 2}"])
      assert_instance_of String, outcome,
                   "repair call #{i + 1} succeeds (one call per claim): #{outcome.inspect}"
      assert_includes outcome, "attached on C1 supports K#{i + 2}"
    end

    assert_equal before, conn[:evidence].where(quest_id: @quest_id).count,
                 "the evidence row count is UNCHANGED across the WHOLE scenario — no clones"
    stranded.each do |cid|
      assert conn[:evidence_edges].where(claim_id: cid, relation: "supports").count >= 1,
             "every stranded claim carries ≥1 supports edge at the end"
    end

    rows = audit_rows
    assert_equal 6, rows.size, "one audited call per stranded claim"
    assert rows.all? { |r| r[:ok] }, "every repair call audited ok: #{rows.inspect}"
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size, "unique seq values (gaps legal)"
    refute_raw_outcomes(*rows.map { |r| r[:error_class] })
    assert_audit_clean(rows)
  end

  private

  # A staged source whose whole snapshot was served to this quest (the
  # receipts the containment guard demands) — big enough for every range
  # this rig cites.
  def staged_source
    # ASCII-only: the rig cites raw byte offsets, and an ASCII snapshot makes
    # every byte boundary character-aligned (the invalid-range law can't fire).
    snapshot = "the attach rig plants its corpus rows directly. " * 400
    source = mint_source(snapshot: snapshot)
    mint_receipts(source, [[0, snapshot.bytesize]])
    source
  end

  def mint_stranded_claim(seq, text)
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq, text: text)
  end

  # A DIRECT fixture insert (the write-funnel rig's planted-row pattern —
  # never a call through the tool under test), optionally pre-edged to a
  # claim the way the live corpus's stranded evidence rows are. The source
  # is always the caller's staged one — a second staged source here would
  # strand the planted row on a source the C1 citation never addresses.
  def plant_evidence(source, byte_start:, byte_end:, reading:, claim_id: nil)
    id = conn[:evidence].insert(
      user_id: @user_id, quest_id: @quest_id, source_id: source.fetch(:id),
      snapshot_byte_count: source[:text].bytesize,
      byte_start: byte_start, byte_end: byte_end, reading: reading,
      created_session_id: @session.fetch(:id), created_at: Time.now
    )
    if claim_id
      conn[:evidence_edges].insert(
        user_id: @user_id, quest_id: @quest_id, evidence_id: id,
        relation: "supports", claim_id: claim_id, position: 1
      )
    end
    id
  end

  # The one-call attach surface: evidence_add through the REAL harness.
  def attach_call(byte_start:, byte_end:, supports:)
    Sync do
      @harness.invoke(build_tool("evidence_add"), audit_name: "evidence_add",
                      src: "C1", byte_start: byte_start, byte_end: byte_end,
                      reading: "the re-issued reading", supports: supports)
    end
  end

  # The session's audit rows for these calls.
  def audit_rows
    conn[:tool_calls].where(session_id: @session.fetch(:id)).order(:seq).all
  end

  # The zero-raw-class law over the captured outcomes: no serialization
  # failure, deadlock, or unique violation anywhere in what the calls
  # captured (or in the audit error_classes passed straight through).
  def refute_raw_outcomes(*outcomes)
    refute_match(/SerializationFailure|TRDeadlockDetected|UniqueViolation/i,
                 JSON.generate(outcomes))
  end

  # The zero-raw-class law: no serialization failure, deadlock, or unique
  # violation class anywhere in the audit rows — a raw class here is a rig
  # FINDING about the attach path, never a tolerance to loosen.
  def assert_audit_clean(rows)
    assert_equal rows.size, rows.map { |r| r[:seq] }.uniq.size,
                 "every audit row landed with a unique seq (gaps legal — the ledger's law)"
    rows.each do |row|
      refute_match(/Unique|Serialization|Deadlock/i, row[:error_class].to_s,
                   "audit row #{row[:seq]} carries a raw error class — the attach owns in-band")
    end
    refute_match(/SerializationFailure|TRDeadlockDetected|UniqueViolation/i,
                 JSON.generate(rows))
  end
end
