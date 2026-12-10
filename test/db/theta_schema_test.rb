# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# THE θ DDL (I47 `theta-replaces-mode`; BRIEF §6 L5/L6, §3, §4; AC2). The ONE
# migration (`20261207120000_theta_replaces_mode.rb`) drops `quests.mode` and
# `ck_quests_mode`, adds θ / `stop` / their provenance on the quest and θ /
# its provenance on every chapter, and WIDENS the exit-label CHECK. This file
# proves the shape on the live database and, inside a ROLLED-BACK
# transaction, the migration's HONEST `down`: it restores `mode` +
# `ck_quests_mode` byte-exactly as `20261203080000` had them, and it REFUSES
# LOUDLY on a database still carrying θ-band rows (history is never pruned by
# a rollback — the operator owes a data decision first). The
# settle_kind_schema_test chassis: OrchestratorFixtures tenancy, direct
# inserts, no ToolRig.
class ThetaSchemaTest < Minitest::Test
  MIGRATION = "20261207120000_theta_replaces_mode.rb"
  # The precedent that added the retired column + CHECK (history: never pruned,
  # and the source of the DDL the honest `down` must restore).
  PRECEDENT = "20261203080000_add_settle_phase_kind_and_quest_mode.rb"
  THETA_LABELS = %w[depth balanced breadth].freeze
  STOP_LABELS = %w[scope-complete churn].freeze
  SET_BY_LABELS = %w[model operator].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def repo_root = File.expand_path("../..", __dir__)

  def migration_sql(block, migration = MIGRATION)
    text = File.read(File.join(repo_root, "config", "db", "migrate", migration))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def base_migration(block, migration)
    `git -C #{repo_root} show 739b10f:config/db/migrate/#{migration}`
      .then do |text|
        part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
        part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
      end
  end

  def constraint_def(name, table)
    row = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                     "WHERE conname = ? AND conrelid = ?::regclass", name, table).first
    row && row[:def]
  end

  def labels(name, table)
    constraint_def(name, table)&.scan(/'([a-z0-9-]+)'::text/)&.flatten || []
  end

  def column(name, table)
    conn.fetch("SELECT column_name, data_type, is_nullable, column_default FROM information_schema.columns " \
               "WHERE table_name = ? AND column_name = ?", table, name).first
  end

  def chapter(position: 1, theta: nil, set_by: nil, reason: nil)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "chapter #{position}", state: "active", source: "test",
                           theta: theta, theta_set_by: set_by, theta_reason: reason)
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  # ── the quest's four columns and their three CHECKs ───────────────────

  def test_the_quest_carries_theta_stop_and_their_provenance
    assert_equal "text", column("theta", "quests")[:data_type]
    assert_equal "NO", column("theta", "quests")[:is_nullable]
    assert_includes column("theta", "quests")[:column_default], "balanced"
    assert_includes column("stop", "quests")[:column_default], "scope-complete"
    assert_includes column("theta_set_by", "quests")[:column_default], "operator"
    assert_equal "YES", column("theta_reason", "quests")[:is_nullable]
    assert_nil column("mode", "quests"), "the retired column is gone from the live DDL"
  end

  def test_the_three_quest_checks_are_named_and_admit_exactly_their_values
    assert_equal THETA_LABELS, labels("ck_quests_theta", "quests")
    assert_equal STOP_LABELS, labels("ck_quests_stop", "quests")
    assert_equal SET_BY_LABELS, labels("ck_quests_theta_set_by", "quests")
    assert_nil constraint_def("ck_quests_mode", "quests"), "the retired CHECK is gone"
  end

  # ── the chapter's three nullable columns and the pair-consistency CHECK ─

  def test_the_chapter_carries_a_nullable_theta_with_its_provenance
    %w[theta theta_set_by theta_reason].each do |name|
      col = column(name, "chapters")
      refute_nil col, "#{name}: the column exists"
      assert_equal "YES", col[:is_nullable], "#{name}: nullable — an unset chapter inherits (a derivation)"
    end
    assert_equal THETA_LABELS, labels("ck_chapters_theta", "chapters")
    assert_equal SET_BY_LABELS, labels("ck_chapters_theta_set_by", "chapters")
    # the pair-consistency shape `ck_frontier_entries_chapter_provenance` uses,
    # plus BRIEF §6 L5's "every value carries who set it and why"
    defn = constraint_def("ck_chapters_theta_provenance", "chapters")
    assert_includes defn, "theta IS NULL", "all-or-nothing"
    assert_includes defn, "\\S", "the why must be non-blank with the value"
  end

  def test_an_unset_chapter_is_all_null_and_an_override_is_all_set
    row = chapter
    assert_nil [row[:theta], row[:theta_set_by], row[:theta_reason]].compact.first,
               "an unset chapter stores NOTHING — the quest's θ is a derivation, never a copy"

    ok = chapter(position: 2, theta: "breadth", set_by: "operator", reason: "read wide here")
    assert_equal %w[breadth operator], [ok[:theta], ok[:theta_set_by]]

    assert_raises(Sequel::CheckConstraintViolation, "a θ without a who") do
      conn.transaction { chapter(position: 3, theta: "depth") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a θ without a why") do
      conn.transaction { chapter(position: 4, theta: "depth", set_by: "operator") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a blank why is no why") do
      conn.transaction { chapter(position: 5, theta: "depth", set_by: "operator", reason: "   ") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a why without a θ") do
      conn.transaction { chapter(position: 6, reason: "orphan why") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a θ outside the dial") do
      conn.transaction { chapter(position: 7, theta: "sideways", set_by: "operator", reason: "x") }
    end
  end

  # ── the widened exit CHECK ────────────────────────────────────────────

  def test_the_exit_check_is_widened_not_narrowed
    live = labels("ck_phase_transitions_phase_kind_exit", "phase_transitions")
    # I64 section-review re-aim: 30 → 37 — the accept loop's seven labels append.
    # I65 ladder-assembly re-aim: 37 → 44 — the accept ladder's seven append after
    # the loop's (D18 — the labels are table vocabulary). I66 continuous-acceptance
    # §G6 re-aim: 44 → 45 — `section-loop` appends last (R2).
    assert_equal 45, live.size,
                 "the base's 26 + theta-band-handoff + map-promote + I56's map-empty-exit + staged-wait + I64's seven + I65's seven + section-loop"
    assert_equal %w[theta-band-handoff map-promote], live[26, 2], "I47's two, appended in that order"
    assert_equal %w[map-empty-exit staged-wait], live[28, 2], "I56's two, in their landed place"
    assert_equal %w[section-review-rearm section-escalate section-revise section-review-return
                    section-review-recheck section-revise-reenter section-review-enter],
                 live[30, 7], "I64's seven, in their landed place"
    assert_equal %w[chapter-assemble report-assemble chapter-next level-reopen
                    level-escalate level-redraft report-bind],
                 live[37, 7], "I65's seven stay in their landed place (I66's label joins after)"
    assert_equal %w[section-loop], live.last(1), "I66's ONE label appends last, in that order"
    %w[budget-done explore-build survey-build].each do |retired|
      assert_includes live, retired, "#{retired}: still ADMITTED — a CHECK cannot be narrowed under live history"
    end
  end

  def test_phases_kind_does_not_move
    base = `git -C #{repo_root} show 739b10f:config/db/structure.sql`.lines
                                                                    .find { |l| l.include?("CONSTRAINT ck_phases_kind CHECK") }
    live = File.read(File.join(repo_root, "config/db/structure.sql")).lines
                                                                     .find { |l| l.include?("CONSTRAINT ck_phases_kind CHECK") }
    assert_equal base, live, "no new phase kind lands in this iteration (AC12)"
  end

  # ── the honest down, inside a rolled-back transaction ─────────────────

  def test_the_down_refuses_loudly_while_theta_band_rows_remain
    conn.transaction do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/ck_phase_transitions_phase_kind_exit/, err.message,
                   "the narrowed 26-label CHECK cannot be re-added over θ-band rows")
      raise Sequel::Rollback
    end
    assert_equal 45, labels("ck_phase_transitions_phase_kind_exit", "phase_transitions").size,
                 "no DDL landed — the refusal is atomic" # I64 re-aim 30 → 37; I65 re-aim 37 → 44; I66 §G6 re-aim 44 → 45
    assert_nil column("mode", "quests")
  end

  def test_the_down_restores_mode_and_its_check_byte_exactly
    conn.transaction do
      # the data decision a rollback owes: the θ-band rows are the operator's
      # to re-seed, so a rollback proof clears them first (inside the same
      # rolled-back transaction — nothing lands). I56's two labels ride the
      # same decision one widening later — the 26-label CHECK cannot re-add
      # over THEM either.
      # I64's loop-labelled rows ride the same decision one widening later,
      # I65's ladder-labelled rows one after that, and I66's section-loop
      # rows one after THAT (the 26-label CHECK cannot re-add over THEM
      # either)
      conn[:phase_transitions].where(phase_kind_exit: %w[theta-band-handoff map-promote
                                                              map-empty-exit staged-wait
                                                              section-review-rearm section-escalate
                                                              section-revise section-review-return
                                                              section-review-recheck
                                                              section-revise-reenter
                                                              section-review-enter
                                                              chapter-assemble report-assemble
                                                              chapter-next level-reopen
                                                              level-escalate level-redraft
                                                              report-bind
                                                              section-loop]).delete
      conn.run(migration_sql(:down))

      assert_equal "report", column("mode", "quests")[:column_default].delete("'").delete(":").sub("text", ""),
                   "mode returns with its v2 default"
      assert_equal "NO", column("mode", "quests")[:is_nullable], "NOT NULL, as 20261203080000 had it"
      assert_equal %w[report depth breadth library], labels("ck_quests_mode", "quests"),
                   "ck_quests_mode returns with its four v2 values"
      %w[theta stop theta_set_by theta_reason].each { |c| assert_nil column(c, "quests"), "#{c} dropped" }
      %w[theta theta_set_by theta_reason].each { |c| assert_nil column(c, "chapters"), "#{c} dropped" }
      assert_equal 26, labels("ck_phase_transitions_phase_kind_exit", "phase_transitions").size,
                   "the base's 26-label list, restored"

      # and the up re-derives every part of the law inside the same transaction
      conn.run(migration_sql(:up))
      assert_nil column("mode", "quests")
      assert_equal THETA_LABELS, labels("ck_quests_theta", "quests")
      assert_equal 28, labels("ck_phase_transitions_phase_kind_exit", "phase_transitions").size
      raise Sequel::Rollback
    end
    assert_nil column("mode", "quests"), "rolled back — the live DDL is untouched"
  end

  def test_the_down_block_carries_the_precedents_own_mode_ddl
    precedent_up = base_migration(:up, PRECEDENT)
    mine_down = migration_sql(:down)
    [%q{ALTER TABLE quests ADD COLUMN mode text NOT NULL DEFAULT 'report';},
     %q{ADD CONSTRAINT ck_quests_mode CHECK ((mode = ANY (ARRAY['report'::text, 'depth'::text, 'breadth'::text, 'library'::text])));}].each do |stmt|
      assert_includes precedent_up, stmt, "the precedent's own statement"
      assert_includes mine_down, stmt, "the honest down restores it VERBATIM (#{stmt[0, 40]}…)"
    end
  end

  def test_the_migration_is_recorded_and_the_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(repo_root, "config/db/structure.sql"))
    assert_includes dump, "('20261207120000_theta_replaces_mode.rb'),",
                    "the iteration's own migration row is in the dump (I48's question_tree follows it)"
    assert_includes dump, "CONSTRAINT ck_quests_theta CHECK"
    assert_includes dump, "CONSTRAINT ck_chapters_theta_provenance CHECK"
    refute_includes dump, "ck_quests_mode", "the committed dump carries no retired CHECK"
    refute_includes dump, "mode text DEFAULT 'report'", "the committed dump carries no retired column"
  end
end

Minitest.after_run { puts "THETA_SCHEMA_OK" }
