# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# The I21 `explore-survey` schema proofs (quest restructure stage 2, ENTRY 4
# — I01 DR-26): the LIVE database carries the two budget-terminated kinds
# (`explore`, `survey`) and the three-valued filed note: `frontier_entries`
# admits the two VERDICT closures (`undetermined`, `not-checkable`) beside
# the three mechanism closures, carries `closure_note`, and its biconditional
# CHECK requires a non-blank note for exactly the two verdict closures (a
# blank note is no note; a mechanism closure carries none). The three
# the transition legs and their labels are RETIRED as schema by I68
# `router-cutover` — the legs are `Kquest::Routing::RULES`, the vocabularies
# `Kquest::Routing::Vocabulary` — code, proven in this file's legs test. The
# migration's honest down is proven against the migration FILE's own SQL,
# executed inside a rolled-back transaction — never a copy. The
# corroborate_schema_test chassis: OrchestratorFixtures tenancy, direct
# inserts, NO ToolRig.
class ExploreSurveySchemaTest < Minitest::Test
  MIGRATION = "20261203100000_add_explore_survey_kinds_and_file_note_closures.rb"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  # I01 DR-34 and I30 (I01 DR-32) run FIRST in every down case that completes
  # — the real rollback order (newest first) — see the down tests below.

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
    # I68 `router-cutover`: the CHECK is dropped — the kind vocabulary is CODE
    # (`Kquest::Routing::Vocabulary::PHASE_KINDS`): the two kinds are admitted,
    # `mining` still is not, eleven kinds in the landed order.
    assert_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "explore")
    assert_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "survey")
    refute_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "mining")
    assert_equal(
      %w[decompose frontier-build descent synthesis verification descent-drain settle corroborate
         explore survey remediate], Kquest::Routing::Vocabulary::PHASE_KINDS,
      "I30 (I01 DR-32) added remediate last"
    )
  end

  # The retired transition CHECK's I21 legs survive as RULES (I68: the routing
  # law is code) — the briefing-init→explore hand-off and the explore/survey
  # repeat legs, each a landed rule's from/event/to/exit inside the
  # vocabularies; and the labels the retired exit CHECK admitted but no landed
  # rule carries any more stay in `EXIT_LABELS` (its superset law).
  def test_the_i21_legs_survive_as_rules_inside_the_vocabulary
    legs = [
      [23, "briefing-init", "phase_complete", "explore", "autonomy-handoff"],
      [25, "explore", "phase_complete", "explore", "explore-repeat"],
      [35, "survey", "phase_complete", "survey", "survey-repeat"]
    ]
    legs.each do |ordinal, from, event, to, exit|
      rule = Kquest::Routing::RULES.find { |r| r.ordinal == ordinal }
      assert_equal([from, event, to, exit], [rule.from, rule.event, rule.to, rule.exit],
                   "I21's leg #{from} → #{to} survives as rule #{ordinal}")
      assert_includes(Kquest::Routing::Vocabulary::FROM_PHASES, rule.from)
      assert_includes(Kquest::Routing::Vocabulary::TARGETS, rule.to)
      assert_includes(Kquest::Routing::Vocabulary::EXIT_LABELS, rule.exit)
    end
    %w[budget-done explore-build survey-build].each do |label|
      assert_includes(Kquest::Routing::Vocabulary::EXIT_LABELS, label,
                      "#{label} stays in the vocabulary (its superset law)")
    end
  end

  # The I21 kinds ride the WORK-phase wildcards (the sweep's budget and
  # phase-cap routes cover them), the two retired mint rows' replacements
  # route to synthesis (the drained explore/survey bands owe the report),
  # the retired mint labels name NO live rule (the vocabulary keeps them as
  # a superset — nothing routes through them), and the two map-building
  # kinds' cap checkpoint pauses stand (I01 DR-34).
  def test_the_i21_kinds_ride_the_wildcards_and_the_retired_mint_labels_name_no_rule
    %w[explore survey].each do |kind|
      assert_includes(Kquest::Routing::WILDCARDS.fetch("any-phase"), kind,
                      "#{kind} rides the any-phase wildcard")
      assert_includes(Kquest::Routing::WILDCARDS.fetch("any-work-phase"), kind,
                      "#{kind} is a work phase — the sweep's work-phase routes cover it")
      assert_includes(Kquest::Routing::Vocabulary::FROM_PHASES, kind,
                      "#{kind} is a from-phase (the retired CHECK's list)")
    end
    [31, 41].each do |ordinal|
      rule = Kquest::Routing::RULES.find { |r| r.ordinal == ordinal }
      assert_equal("queue-drained-exit", rule.exit,
                   "rule #{ordinal}: the drained band's terminus (the mint row is retired)")
      assert_equal("synthesis", rule.to, "rule #{ordinal}: the report is owed")
    end
    assert_empty(
      Kquest::Routing::RULES.select { |r| %w[budget-done explore-build survey-build].include?(r.exit) },
      "the three retired mint labels name no live rule — the superset keeps them, nothing routes"
    )
    [33, 43].each do |ordinal|
      rule = Kquest::Routing::RULES.find { |r| r.ordinal == ordinal }
      assert_equal("paused", rule.to, "rule #{ordinal}: the map-building cap pauses")
      assert_equal("pause-and-present", rule.exit, "rule #{ordinal}: pause and present")
    end
    assert_equal(%w[explore survey],
                 [33, 43].map { |o| Kquest::Routing::RULES.find { |r| r.ordinal == o }.from },
                 "the cap checkpoint rows cover the two map-building kinds (I01 DR-34)")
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

  # FLIPPED by I60 `first-try-tools` (ruling (a) — a mechanism closure MAY
  # carry an optional note; a BLANK note stays unrepresentable, and a
  # verdict still requires its non-blank one).
  def test_a_mechanism_closure_with_a_note_is_admitted_and_a_blank_one_refused
    spawned = phase("decompose")
    claim_id = claim
    %w[fetch internal refusal].each do |type|
      entry = open_need(spawned_by: spawned, claim_id: claim_id)
      conn.transaction { close(entry_id: entry, type: type, note: "a note a mechanism closure may now carry") }
      assert_equal "a note a mechanism closure may now carry",
                   conn[:frontier_entries].where(id: entry).first[:closure_note],
                   "the note is stored on the mechanism closure (ruling a)"
      entry = open_need(spawned_by: spawned, claim_id: claim_id)
      assert_raises(Sequel::CheckConstraintViolation) do
        conn.transaction { close(entry_id: entry, type: type, note: "   ") }
      end
      close(entry_id: entry, type: type)
      assert_nil conn[:frontier_entries].where(id: entry).first[:closure_note],
                 "a blank note stores none (the blank-but-non-null shape stays unrepresentable)"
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
    # the retired `ck_phases_kind`/exit-CHECK fragments are NOT asserted —
    # the kind/leg vocabulary is `Kquest::Routing::Vocabulary` now (the legs
    # test above), never the dump's bytes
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
end
