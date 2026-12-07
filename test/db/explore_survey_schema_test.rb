# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# The I21 `explore-survey` schema proofs (quest restructure stage 2, ENTRY 4
# — I01 DR-26): the LIVE database carries the two budget-terminated kinds
# (`explore`, `survey` — ten kinds, `mining` still refused) and their three
# `phase_transitions` legs (the new rows' legs and labels admitted, unknown
# legs/labels refused), and the three-valued filed note: `frontier_entries`
# admits the two VERDICT closures (`undetermined`, `not-checkable`) beside
# the three mechanism closures, carries `closure_note`, and its biconditional
# CHECK requires a non-blank note for exactly the two verdict closures (a
# blank note is no note; a mechanism closure carries none). The migration's
# honest down is proven against the migration FILE's own SQL, executed
# inside a rolled-back transaction — never a copy. The corroborate_schema_test
# chassis: OrchestratorFixtures tenancy, direct inserts, NO ToolRig. All
# keyless (the inserted transition rows are config data — deleted in
# teardown, the seeds re-heal).
class ExploreSurveySchemaTest < Minitest::Test
  TRANSITION_EVIDENCE = "I21 explore_survey_schema_test-minted config data"
  MIGRATION = "20261203100000_add_explore_survey_kinds_and_file_note_closures.rb"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).delete
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def insert_transition(from:, event:, guard:, to:, exit_kind:)
    @ordinal ||= 9201
    conn[:phase_transitions].insert(
      ordinal: (@ordinal += 1),
      from_phase: from, event: event, guard: guard, to_phase: to,
      phase_kind_exit: exit_kind, evidence: TRANSITION_EVIDENCE
    )
  end

  # I01 DR-34 and I30 (I01 DR-32) run FIRST in every down case that completes
  # — the real rollback order (newest first): DR-34's down removes its own four
  # seeded rows and restores the 24-label exit list, then I30's down removes
  # its seven seeded rows and restores the I21-era CHECKs, so the I21 down's
  # narrowed CHECKs can be re-added on a SEEDED database exactly as this test
  # always has.
  MIGRATION_DR34 = "20261206090000_add_survey_build_and_explore_build_exits.rb"
  MIGRATION_I30 = "20261205140000_add_remediate_phase_kind.rb"

  def migration_sql(block, migration = MIGRATION)
    text = File.read(File.join(__dir__, "..", "..", "config", "db", "migrate", migration))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def constraint_def(name, table)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ? AND conrelid = ?::regclass",
               name, table).first.fetch(:def)
  end

  def phase(kind)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: 1)
  end

  def claim(seq: 1)
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "a filed-note fixture claim ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
  end

  # An OPEN need on the claim, spawned by a planted phase — the filed note's
  # subject.
  def open_need(spawned_by:, claim_id:)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: "a posed question #{SecureRandom.hex(3)}", uncertainty: 3,
                                   relevance: 3, state: "open", spawned_by_phase_id: spawned_by)
  end

  def close(entry_id:, type:, note: :omit)
    row = {state: "closed", closed_at: Time.now, closure_type: type}
    row[:closure_note] = note unless note == :omit
    conn[:frontier_entries].where(id: entry_id).update(row)
  end

  # ── the phase kinds and the transition legs ───────────────────────────

  def test_the_two_kinds_are_admitted_and_the_catalog_has_eleven_kinds
    %w[explore survey].each { |k| refute_nil phase(k) }
    assert_raises(Sequel::CheckConstraintViolation) { conn.transaction { phase("mining") } }
    kinds = constraint_def("ck_phases_kind", "phases").scan(/'([a-z0-9-]+)'::text/).flatten
    assert_equal %w[decompose frontier-build descent synthesis verification descent-drain settle corroborate
                    explore survey remediate], kinds, "I30 (I01 DR-32) added remediate last"
  end

  def test_the_transition_checks_admit_the_new_legs_and_refuse_unknown_ones
    insert_transition(from: "explore", event: "budget_exhausted", guard: "none", to: "quest-done",
                      exit_kind: "budget-done")
    insert_transition(from: "survey", event: "phase_complete", guard: "v_survey_queue > 0", to: "survey",
                      exit_kind: "survey-repeat")
    insert_transition(from: "explore", event: "phase_complete", guard: "v_explore_queue > 0", to: "explore",
                      exit_kind: "explore-repeat")
    insert_transition(from: "briefing-init", event: "phase_complete", guard: "none", to: "explore",
                      exit_kind: "autonomy-handoff")
    insert_transition(from: "decompose", event: "phase_complete", guard: "none", to: "survey",
                      exit_kind: "autonomy-handoff")
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "explore", event: "phase_complete", guard: "none", to: "gather",
                          exit_kind: "explore-repeat")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "explore", event: "phase_complete", guard: "none", to: "explore",
                          exit_kind: "budget-finished")
      end
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction do
        insert_transition(from: "forage", event: "phase_complete", guard: "none", to: "explore",
                          exit_kind: "autonomy-handoff")
      end
    end
    assert_equal 5, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count
  end

  # ── the filed note: the two verdict closures carry it, the mechanism
  #    closures do not ────────────────────────────────────────────────────

  def test_a_verdict_closure_with_a_note_is_admitted
    spawned = phase("decompose")
    claim_id = claim
    %w[undetermined not-checkable].each do |type|
      entry = open_need(spawned_by: spawned, claim_id: claim_id)
      close(entry_id: entry, type: type, note: "not-diagnostic: checked X, Y; nothing bears on it")
      assert_equal type, conn[:frontier_entries].where(id: entry).first[:closure_type]
    end
    assert_equal 2, conn[:frontier_entries].where(quest_id: @quest_id, state: "closed").count
  end

  def test_a_verdict_closure_without_a_note_is_refused
    spawned = phase("decompose")
    entry = open_need(spawned_by: spawned, claim_id: claim)
    assert_raises(Sequel::CheckConstraintViolation) { conn.transaction { close(entry_id: entry, type: "undetermined") } }
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { close(entry_id: entry, type: "not-checkable", note: nil) }
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { close(entry_id: entry, type: "undetermined", note: "   ") }
    end
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { close(entry_id: entry, type: "undetermined", note: "\t\n") }
    end
    assert_equal "open", conn[:frontier_entries].where(id: entry).first[:state],
                 "every refused close left the entry untouched"
  end

  def test_a_mechanism_closure_with_a_note_is_refused_and_without_one_admitted
    spawned = phase("decompose")
    claim_id = claim
    %w[fetch internal refusal].each do |type|
      entry = open_need(spawned_by: spawned, claim_id: claim_id)
      assert_raises(Sequel::CheckConstraintViolation) do
        conn.transaction { close(entry_id: entry, type: type, note: "a note a mechanism closure may not carry") }
      end
      close(entry_id: entry, type: type)
      assert_nil conn[:frontier_entries].where(id: entry).first[:closure_note]
    end
    entry = open_need(spawned_by: spawned, claim_id: claim_id)
    assert_raises(Sequel::CheckConstraintViolation) { conn.transaction { close(entry_id: entry, type: "probably") } }
    assert_equal "open", conn[:frontier_entries].where(id: entry).first[:state]
  end

  def test_the_open_row_carries_no_closure_and_no_note_the_null_hole_is_closed
    # An OPEN row's closure_type is NULL: without COALESCE the biconditional
    # would read NULL = false → NULL, which a CHECK treats as satisfied.
    spawned = phase("decompose")
    entry = open_need(spawned_by: spawned, claim_id: claim)
    assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { conn[:frontier_entries].where(id: entry).update(closure_note: "a stray note on an open entry") }
    end
    assert_nil conn[:frontier_entries].where(id: entry).first[:closure_note]
    assert_includes constraint_def("ck_frontier_closure_note", "frontier_entries"), "COALESCE"
  end

  def test_the_closure_pair_and_type_laws_are_the_widened_ones
    assert_includes constraint_def("ck_frontier_closure_type", "frontier_entries"),
                    "'fetch'::text, 'internal'::text, 'refusal'::text, 'undetermined'::text, 'not-checkable'::text"
    note = constraint_def("ck_frontier_closure_note", "frontier_entries")
    assert_match(/closure_note IS NOT NULL/, note)
    assert_match(/closure_note ~ '\\S'/, note)
    assert_match(/undetermined/, note)
    columns = conn.fetch("SELECT column_name, data_type FROM information_schema.columns WHERE table_name = 'frontier_entries' AND column_name = 'closure_note'").to_a
    assert_equal [{column_name: "closure_note", data_type: "text"}], columns
  end

  # ── the migration is recorded, its down is honest ─────────────────────

  def test_the_migration_is_recorded_and_the_committed_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('#{MIGRATION}'),", "no longer the dump's last row since DR-27's migration (20261204020000, token_budget bigint)"
    assert_includes dump, "CONSTRAINT ck_frontier_closure_note CHECK"
    assert_includes dump, "closure_note ~ '\\S'::text"
    assert_includes dump, "closure_note text,"
    assert_includes dump, "'undetermined'::text, 'not-checkable'::text"
    assert_includes dump, "'corroborate'::text, 'explore'::text, 'survey'::text, 'remediate'::text]))",
                    "I30 (I01 DR-32) appended the eleventh kind after survey"
    assert_includes dump, "'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text"
  end

  def test_the_down_refuses_to_delete_an_explore_or_survey_phase
    phase("explore")

    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/explore-survey down: 1 phase row\(s\) of kind explore\/survey exist/, err.message)
      raise Sequel::Rollback
    end

    assert_equal 1, conn[:phases].where(quest_id: @quest_id, kind: "explore").count
  end

  def test_the_down_refuses_to_prune_a_filed_note
    spawned = phase("decompose")
    entry = open_need(spawned_by: spawned, claim_id: claim)
    close(entry_id: entry, type: "not-checkable", note: "not-diagnostic: nothing readily available bears on it")

    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/explore-survey down: 1 filed note\(s\) exist/, err.message)
      raise Sequel::Rollback
    end

    assert_equal "not-checkable", conn[:frontier_entries].where(id: entry).first[:closure_type],
                 "rolled back — the note was never pruned"
  end

  def test_the_down_removes_exactly_the_eight_seeded_rows_and_keeps_the_rest
    seeded = conn[:phase_transitions].where(Sequel.like(:evidence, "%design-law (I01/DR-26)%")).count
    assert_equal 8, seeded, "the eight I21 seed rows carry the DR-26 citation"

    conn.transaction do
      conn.run(migration_sql(:down, MIGRATION_DR34)) # DR-34 first — 62 → 58
      conn.run(migration_sql(:down, MIGRATION_I30)) # then I30 — 58 → 51
      conn.run(migration_sql(:down))
      remaining = conn[:phase_transitions].to_a
      # 62 − 4 (I01 DR-34's down, run first) − 7 (I30's down) − 8 = 43: the 39
      # base rows + the I01 DR-29 report-mode repeat row + the two I01 DR-31
      # coverage repeat rows + ENTRY 4b's build budget-pause row, which are
      # not this migration's and survive its down.
      assert_equal 43, remaining.size, "the eight seeded I21 rows removed; every other row remains"
      assert remaining.none? { |r| r[:from_phase] == "explore" || r[:to_phase] == "survey" }
      raise Sequel::Rollback
    end
    assert_equal 62, conn[:phase_transitions].count,
                 "rolled back — the table is whole (51 + I30's seven + I01 DR-34's four)"
  end

  def test_the_down_refuses_to_delete_an_operator_authored_row_on_the_new_legs
    insert_transition(from: "explore", event: "phase_complete", guard: "none", to: "explore",
                      exit_kind: "explore-repeat")

    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/not the seeded I21 rows/, err.message)
      raise Sequel::Rollback
    end
    assert_equal 1, conn[:phase_transitions].where(evidence: TRANSITION_EVIDENCE).count
  end

  def test_the_down_restores_the_i20_era_law_when_nothing_would_be_pruned
    conn.transaction do
      conn.run(migration_sql(:down, MIGRATION_DR34)) # DR-34 first — the rollback order
      conn.run(migration_sql(:down, MIGRATION_I30)) # then I30
      conn.run(migration_sql(:down))
      kinds = constraint_def("ck_phases_kind", "phases").scan(/'([a-z0-9-]+)'::text/).flatten
      assert_equal 8, kinds.size
      refute_includes kinds, "explore"
      assert_equal %w[fetch internal refusal],
                   constraint_def("ck_frontier_closure_type", "frontier_entries").scan(/'([a-z-]+)'::text/).flatten
      refute_includes constraint_def("ck_phase_transitions_phase_kind_exit", "phase_transitions"), "budget-done"
      columns = conn.fetch("SELECT count(*) AS n FROM information_schema.columns WHERE table_name = 'frontier_entries' AND column_name = 'closure_note'").first.fetch(:n)
      assert_equal 0, columns
      # the up, re-run inside the same rolled-back transaction, re-derives the I21 law
      conn.run(migration_sql(:up))
      assert_equal 10, constraint_def("ck_phases_kind", "phases").scan(/'([a-z0-9-]+)'::text/).flatten.size
      raise Sequel::Rollback
    end
    # the live database carries I30's eleventh kind (I01 DR-32)
    assert_equal 11, constraint_def("ck_phases_kind", "phases").scan(/'([a-z0-9-]+)'::text/).flatten.size
  end
end
