# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"

# The I20 `corroborate` schema proofs (quest restructure stage 2, ENTRY 3 —
# I01 DR-25): the LIVE database carries the depth question's substrate —
# the typed per-source independence field (`independence_kind` defaults to
# `unknown`, never `independent`; a referencing kind names its reference,
# the other two kinds do not; never the source itself; a source of the
# same user), the derivation-kind enum (`restatement` | `accumulation` |
# `synthesis` plus its provenance column), the two non-support edge
# relations (`undercuts`, `explains-away`) beside `supports` and
# `contradicts`, the phase kind `corroborate` (eight kinds, `mining` still
# refused) and the three `phase_transitions` CHECKs (the five I20 rows'
# legs admitted, unknown legs/labels refused). The migration's legacy
# backfill and its honest down are proven against the migration FILE's own
# SQL, executed inside a rolled-back transaction — never a copy. The
# chapters_schema_test chassis: OrchestratorFixtures tenancy, direct
# inserts, NO ToolRig. All keyless (the inserted transition rows are config
# data — deleted in teardown, the seeds re-heal).
class CorroborateSchemaTest < Minitest::Test
  TRANSITION_EVIDENCE = "I20 corroborate_schema_test-minted config data"
  MIGRATION = "20261203090000_add_corroborate_kind_independence_and_derivation_kind.rb"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).delete
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
    OrchestratorFixtures.cleanup(conn, user_id: @other[:user_id]) if @other
  end

  # ── fixtures ──────────────────────────────────────────────────────────

  # A second user's tenancy — the tenant law's probe.
  def other_tenancy
    @other ||= OrchestratorFixtures.mint_tenancy(conn)
  end

  def source(snapshot: "a fixture source #{SecureRandom.hex(4)}")
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: snapshot)
  end

  def claim(seq:, quest_id: @quest_id, user_id: @user_id, text: nil)
    PipelineFixtures.mint_claim(conn, user_id: user_id, quest_id: quest_id, seq: seq,
                                text: text || "a fixture claim #{seq}")
  end

  def derive(claim_id, parent_id, position:, kind: "restatement", set_by: "model")
    conn[:claim_derivations].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: claim_id, parent_claim_id: parent_id,
      position: position, kind: kind, kind_set_by: set_by
    )
  end

  # One distinct byte range per seq (uq_evidence_quest_range); the row's
  # snapshot_byte_count must equal the source's (fk_evidence_source).
  def evidence(source_id, seq:)
    conn[:evidence].insert(
      user_id: @user_id, quest_id: @quest_id, source_id: source_id, reading: "reading #{seq}",
      byte_start: seq, byte_end: seq + 1,
      snapshot_byte_count: source_row(source_id).fetch(:snapshot_byte_count)
    )
  end

  def edge(evidence_id, claim_id, relation:, position: 1)
    conn[:evidence_edges].insert(
      user_id: @user_id, quest_id: @quest_id, evidence_id: evidence_id, relation: relation,
      claim_id: claim_id, position: position
    )
  end

  def insert_transition(from:, event:, guard:, to:, exit_kind:)
    @ordinal ||= 9101
    conn[:phase_transitions].insert(
      ordinal: (@ordinal += 1),
      from_phase: from, event: event, guard: guard, to_phase: to,
      phase_kind_exit: exit_kind, evidence: TRANSITION_EVIDENCE
    )
  end

  def migration_sql(block)
    text = File.read(File.join(__dir__, "..", "..", "config", "db", "migrate", MIGRATION))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def source_row(id)
    conn[:sources].where(id: id).first
  end

  # ── the independence field ────────────────────────────────────────────

  def test_a_new_source_defaults_to_undeclared_unknown
    row = source_row(source.fetch(:id))
    assert_equal "unknown", row[:independence_kind]
    assert_nil row[:independence_of]
    assert_equal "unknown", row[:independence_set_by], "nobody declared it"
  end

  def test_the_four_kinds_are_admitted_and_the_reference_persists
    a = source.fetch(:id)
    b = source.fetch(:id)
    conn[:sources].where(id: b).update(independence_kind: "derives-from", independence_of: a,
                                       independence_set_by: "model")
    assert_equal "derives-from", source_row(b)[:independence_kind]
    assert_equal a, source_row(b)[:independence_of]
    %w[independent unknown same-sphere].zip([nil, nil, a]).each do |kind, ref|
      conn[:sources].where(id: b).update(independence_kind: kind, independence_of: ref)
      assert_equal kind, source_row(b)[:independence_kind]
    end
    conn[:sources].where(id: b).update(independence_kind: "independent", independence_of: nil)
    assert_nil source_row(b)[:independence_of]
  end

  def test_a_referencing_kind_without_its_reference_is_refused
    id = source.fetch(:id)
    %w[derives-from same-sphere].each do |kind|
      err = assert_raises(Sequel::CheckConstraintViolation) do
        conn.transaction { conn[:sources].where(id: id).update(independence_kind: kind) }
      end
      assert_includes err.message, "ck_sources_independence_of"
    end
    assert_equal "unknown", source_row(id)[:independence_kind], "the row is untouched"
  end

  def test_a_non_referencing_kind_with_a_reference_is_refused
    id = source.fetch(:id)
    other = source.fetch(:id)
    %w[independent unknown].each do |kind|
      assert_raises(Sequel::CheckConstraintViolation) do
        conn.transaction { conn[:sources].where(id: id).update(independence_kind: kind, independence_of: other) }
      end
    end
    assert_nil source_row(id)[:independence_of]
  end

  def test_a_self_reference_is_refused
    id = source.fetch(:id)
    err = assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:sources].where(id: id).update(independence_kind: "derives-from", independence_of: id) }
    end
    assert_includes err.message, "ck_sources_independence_not_self"
  end

  def test_the_reference_must_be_a_source_of_the_same_user
    own = source.fetch(:id)
    foreign = OrchestratorFixtures.mint_source(conn, user_id: other_tenancy[:user_id],
                                               quest_id: other_tenancy[:quest_id],
                                               snapshot: "another user's source")
    assert_raises(Sequel::ForeignKeyConstraintViolation) do
      conn.transaction do
        conn[:sources].where(id: own).update(independence_kind: "derives-from",
                                             independence_of: foreign.fetch(:id))
      end
    end
    assert_nil source_row(own)[:independence_of]
  end

  def test_an_unknown_independence_kind_or_provenance_is_refused
    id = source.fetch(:id)
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:sources].where(id: id).update(independence_kind: "verified") }
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:sources].where(id: id).update(independence_set_by: "system") }
    end
    assert_raises(Sequel::NotNullConstraintViolation) do
      conn.transaction { conn[:sources].where(id: id).update(independence_kind: nil) }
    end
    assert_equal "unknown", source_row(id)[:independence_kind]
  end

  # ── the derivation-kind enum ──────────────────────────────────────────

  def test_the_derivation_kind_defaults_to_restatement_and_admits_three
    parent = claim(seq: 1)
    %w[restatement accumulation synthesis].each_with_index do |kind, i|
      id = claim(seq: 2 + i)
      derive(id, parent, position: 1, kind: kind)
      row = conn[:claim_derivations].where(claim_id: id).first
      assert_equal kind, row[:kind]
      assert_equal "model", row[:kind_set_by]
    end
  end

  def test_an_unknown_derivation_kind_or_provenance_is_refused
    parent = claim(seq: 1)
    id = claim(seq: 2)
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { derive(id, parent, position: 1, kind: "guess") }
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { derive(id, parent, position: 1, kind: "restatement", set_by: "system") }
    end
    assert_empty conn[:claim_derivations].where(claim_id: id).to_a
  end

  def test_the_legacy_backfill_grades_by_parent_count
    # Pre-backfill shape: every row `restatement`, nobody declared it.
    p1 = claim(seq: 1)
    p2 = claim(seq: 2)
    one_parent = claim(seq: 3)
    two_parents = claim(seq: 4)
    derive(one_parent, p1, position: 1, kind: "restatement", set_by: "unknown")
    derive(two_parents, p1, position: 1, kind: "restatement", set_by: "unknown")
    derive(two_parents, p2, position: 2, kind: "restatement", set_by: "unknown")

    conn.run(migration_sql(:up)[/UPDATE claim_derivations d.*?>= 2;/m])

    assert_equal ["restatement"], conn[:claim_derivations].where(claim_id: one_parent).select_map(:kind)
    assert_equal %w[synthesis synthesis], conn[:claim_derivations].where(claim_id: two_parents).order(:position).select_map(:kind)
    assert_equal %w[unknown unknown], conn[:claim_derivations].where(claim_id: two_parents).order(:position).select_map(:kind_set_by),
                 "the backfill declares nothing on anybody's behalf"
  end

  # ── the edge relations ────────────────────────────────────────────────

  def test_the_edge_relation_enum_admits_the_non_support_relations
    src = source.fetch(:id)
    target = claim(seq: 1)
    %w[supports contradicts undercuts explains-away].each_with_index do |relation, i|
      edge(evidence(src, seq: i), target, relation: relation, position: i + 1)
    end
    assert_equal 4, conn[:evidence_edges].where(claim_id: target).count
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { edge(evidence(src, seq: 9), target, relation: "weakens", position: 5) }
    end
  end

  # ── the kind vocabulary ───────────────────────────────────────────────

  def test_ck_phases_kind_admits_corroborate_and_still_refuses_mining
    id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "corroborate",
                              round_no: 1, state: "pending")
    assert_equal "corroborate", conn[:phases].where(id: id).first[:kind]
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "mining",
                             round_no: 2, state: "pending")
      end
    end
  end

  def test_the_transition_checks_admit_the_five_rows_and_refuse_unknown_legs
    insert_transition(from: "briefing-init", event: "phase_complete",
                      guard: "agenda_staged AND quest_theta = depth", to: "corroborate",
                      exit_kind: "autonomy-handoff")
    insert_transition(from: "corroborate", event: "phase_complete",
                      guard: "v_corroborate_queue > 0", to: "corroborate",
                      exit_kind: "corroborate-repeat")
    insert_transition(from: "corroborate", event: "phase_complete",
                      guard: "v_corroborate_queue = 0", to: "synthesis",
                      exit_kind: "queue-drained-exit")
    insert_transition(from: "decompose", event: "phase_complete",
                      guard: "quest_theta = balanced", to: "settle", exit_kind: "autonomy-handoff")
    insert_transition(from: "decompose", event: "phase_complete",
                      guard: "quest_theta = depth", to: "corroborate", exit_kind: "autonomy-handoff")
    assert_equal 5, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count

    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "corroborating", event: "phase_complete", guard: "none",
                          to: "corroborate", exit_kind: "corroborate-repeat")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "corroborate", event: "phase_complete", guard: "none",
                          to: "accumulate", exit_kind: "corroborate-repeat")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "corroborate", event: "phase_complete", guard: "v_corroborate_queue = 0",
                          to: "synthesis", exit_kind: "corroborate-repeat-x")
      end
    end
    assert_equal 5, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count
  end

  # ── the migration is recorded, its down is honest ─────────────────────

  def test_the_migration_is_recorded_and_the_committed_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('#{MIGRATION}'),", "no longer the dump's last row since I21's migration"
    assert_includes dump, "CONSTRAINT ck_sources_independence_of"
    assert_includes dump, "CONSTRAINT ck_claim_derivations_kind CHECK"
    assert_includes dump, "'undercuts'::text, 'explains-away'::text"
    assert_includes dump, "'settle'::text, 'corroborate'::text"
  end

  def test_the_down_refuses_to_prune_a_declaration
    id = source.fetch(:id)
    conn[:sources].where(id: id).update(independence_kind: "independent", independence_set_by: "model")

    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/corroborate down: sources carry independence declarations/, err.message)
      raise Sequel::Rollback
    end

    assert_equal "independent", source_row(id)[:independence_kind], "rolled back — nothing dropped"
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
  end
end
