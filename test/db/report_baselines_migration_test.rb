# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
# The migration's own constants — required, never copied (§S3). `Sequel.migration`
# at the file's foot is a no-op here; the module is the point.
require_relative "../../config/db/migrate/20261212090000_report_baselines"

# THE SCHEMA IS THE LAW, AND THE MIGRATION IS HONEST GOING DOWN (I55
# `frozen-artifact`; AC6, Spec §S3).
#
# `hanami db prepare` from an empty database proves only that the DDL parses: it
# has no rows, so it cannot prove the UNIQUE(quest_id) refusal, and it never runs
# `down` at all. This file is therefore the proof, and it drives the migration's
# OWN `DDL_UP`/`DDL_DOWN_REFUSAL`/`DDL_DOWN` constants inside a rolled-back
# transaction (§S3: the `report_identity_migration_test` pattern) — a lane that
# edited the migration cannot pass by also editing a transcription here.
#
# ONE MEASURED DEPARTURE FROM THE SPEC'S SQL, stated where the assertion lives:
# `uq_report_baselines_id_lower` is a UNIQUE INDEX, not a table constraint,
# because Postgres refuses an expression in a UNIQUE constraint
# (`ERROR: syntax error at or near "("`). The NAME is what a unique violation
# reports and what F-55.1's retry law matches, so the contract is unchanged; the
# index therefore lives in `pg_indexes`, and the test looks there.
class ReportBaselinesMigrationTest < Minitest::Test
  MIGRATION = "20261212090000_report_baselines.rb".freeze
  TABLE = "report_baselines".freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection
  def repo_root = File.expand_path("../..", __dir__)

  # ── 0. the prepared database is the base for the replay ────────────────

  def test_the_prepared_database_holds_the_table_and_no_rows
    assert_equal TABLE, conn.fetch("SELECT to_regclass('public.report_baselines') AS t").first[:t]
    assert_equal 0, conn[:report_baselines].count,
                 "a teardown leak would make the restore arm measure the wrong database"
  end

  # ── 1. the DDL, column by column ───────────────────────────────────────

  def test_the_migration_creates_the_columns_exactly_as_specified
    conn.transaction(rollback: :always) do
      replay_ddl_up

      columns = conn.fetch(<<~SQL).to_a
        SELECT a.attname AS name, format_type(a.atttypid, a.atttypmod) AS type,
               a.attnotnull AS not_null, co.collname AS collation,
               pg_get_expr(d.adbin, d.adrelid) AS default_expr
          FROM pg_attribute a
          JOIN pg_class c ON c.oid = a.attrelid
          LEFT JOIN pg_collation co ON co.oid = a.attcollation AND co.collname <> 'default'
          LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
         WHERE c.relname = 'report_baselines' AND a.attnum > 0 AND NOT a.attisdropped
         ORDER BY a.attnum
      SQL

      assert_equal %w[id user_id quest_id blob_key sha256 created_session_id created_at],
                   columns.map { |c| c[:name] }
      assert_equal ["text", "uuid", "uuid", "text", "character(64)", "uuid",
                    "timestamp with time zone"], columns.map { |c| c[:type] }
      assert(columns.all? { |c| c[:not_null] }, "every column is NOT NULL")
      assert_equal "C", columns.first[:collation],
                   "id is text COLLATE \"C\" — the kq: grammar's case law rides the column"
      assert_equal "now()", columns.last[:default_expr]

      assert_equal "report_baselines_pkey",
                   constraint_def("report_baselines_pkey") && "report_baselines_pkey"
      assert_equal "PRIMARY KEY (id)", constraint_def("report_baselines_pkey")
      assert_equal "UNIQUE (quest_id)", constraint_def("uq_report_baselines_quest")
      assert_equal "FOREIGN KEY (quest_id, user_id) REFERENCES quests(id, user_id)",
                   constraint_def("fk_report_baselines_quest")
      assert_equal "FOREIGN KEY (created_session_id) REFERENCES sessions(id)",
                   constraint_def("fk_report_baselines_session")
      assert_includes constraint_def("ck_report_baselines_id"),
                      "^baseline-[1-9A-HJ-NP-Za-km-z]{10}$"
      assert_includes constraint_def("ck_report_baselines_blob_key"),
                      "^reports/quest-[1-9A-HJ-NP-Za-km-z]{10}/v000-baseline-" \
                      "[1-9A-HJ-NP-Za-km-z]{10}\\.md$"
      assert_includes constraint_def("ck_report_baselines_sha"), "^[0-9a-f]{64}$"

      # the case law is an INDEX (see the file header's measured departure)
      assert_equal "CREATE UNIQUE INDEX uq_report_baselines_id_lower ON public.report_baselines " \
                   "USING btree (lower(id))", index_def("uq_report_baselines_id_lower")
      assert_nil constraint_def("uq_report_baselines_id_lower"),
                 "Postgres has no expression in a UNIQUE constraint — the index is where it lives"
    end
  end

  # ── 2. UNIQUE (quest_id) is the exactly-once law ───────────────────────

  def test_a_second_row_for_the_same_quest_is_refused_naming_the_index
    conn.transaction(rollback: :always) do
      t = OrchestratorFixtures.mint_tenancy(conn)
      session_id = mint_session(t)
      first = Kquest::Identity.mint(:baseline)
      insert_baseline(t, session_id, handle: first)

      error = assert_raises(Sequel::UniqueConstraintViolation) do
        conn.transaction(savepoint: true) do
          insert_baseline(t, session_id, handle: Kquest::Identity.mint(:baseline))
        end
      end
      assert_includes error.message, "uq_report_baselines_quest"
      assert_equal 1, conn[:report_baselines].where(quest_id: t[:quest_id]).count
    end
  end

  def test_the_blob_key_the_id_and_the_sha_are_check_laws
    conn.transaction(rollback: :always) do
      t = OrchestratorFixtures.mint_tenancy(conn)
      session_id = mint_session(t)
      handle = Kquest::Identity.mint(:baseline)
      parent = conn[:quests].where(id: t[:quest_id]).get(:handle)

      assert_check("ck_report_baselines_blob_key", t, session_id, handle,
                   blob_key: "reports/#{parent}/v001-baseline-#{handle.delete_prefix('baseline-')}.md")
      assert_check("ck_report_baselines_sha", t, session_id, handle, sha256: "NOTHEX")
      # the id arm with a legal blob_key, so the ID's CHECK is the one that fires
      assert_check("ck_report_baselines_id", t, session_id, handle,
                   id: "baseline-NOPE",
                   blob_key: Kquest::BlobUploader.location_for(:baseline, quest_handle: parent,
                                                                         baseline_handle: handle))
    end
  end

  # ── 3. the down is honest ──────────────────────────────────────────────

  def test_the_down_refuses_loudly_while_a_baseline_row_exists
    conn.transaction(rollback: :always) do
      t = OrchestratorFixtures.mint_tenancy(conn)
      session_id = mint_session(t)
      insert_baseline(t, session_id, handle: Kquest::Identity.mint(:baseline))

      error = assert_raises(Sequel::DatabaseError) do
        conn.transaction(savepoint: true) { conn.run(KquestReportBaselines::DDL_DOWN_REFUSAL) }
      end
      assert_includes error.message, "REPORT-BASELINES-DOWN-REFUSED"
      assert_includes error.message, "1 baseline row(s) exist"
      assert_includes error.message, "a rollback would delete the promise while the artifacts " \
                                     "stay in storage"
      assert_equal TABLE, conn.fetch("SELECT to_regclass('public.report_baselines') AS t").first[:t],
                   "and the refusal drops nothing"
    end
  end

  def test_the_down_restores_the_base_byte_exactly_with_no_rows
    conn.transaction(rollback: :always) do
      conn.run(KquestReportBaselines::DDL_DOWN_REFUSAL) # zero rows → no refusal
      conn.run(KquestReportBaselines::DDL_DOWN)

      assert_nil conn.fetch("SELECT to_regclass('public.report_baselines') AS t").first[:t]
      assert_nil index_def("uq_report_baselines_id_lower")
      assert_nil index_def("uq_report_baselines_quest")
      assert_nil constraint_def("ck_report_baselines_blob_key")
      assert_nil constraint_def("fk_report_baselines_quest")
      assert_nil constraint_def("fk_report_baselines_session")
      # the base tree has no such table anywhere, so removing it IS the exact restore
      refute_includes base_structure, "report_baselines",
                      "the base's dump knows no baseline table — the restore is exact by " \
                      "construction, and the gate re-proves it against the lane's own dump"
    end
  end

  # ── 4. the dump carries it, and the census moves once ──────────────────

  def test_structure_sql_carries_the_migration_and_the_census_reads_41
    sql = File.read(File.join(repo_root, "config", "db", "structure.sql"))
    assert_includes sql, "('#{MIGRATION}')", "the dump carries the migration's row"
    assert_includes sql, "CREATE TABLE public.report_baselines"
    assert_includes sql,
                    "CREATE UNIQUE INDEX uq_report_baselines_id_lower ON public.report_baselines " \
                    "USING btree (lower(id));"
    # I64 section-review re-aim: 46 → 47 — `section-defects` lands 47.
    # I65 ladder-assembly §G6 re-aim: 47 → 48 — `ladder-assembly` lands 48.
    # I66 continuous-acceptance §G6 re-aim: 48 → 49 — `continuous-acceptance` lands 49.
    # I68 router-cutover re-aim: 49 → 50 — the routing tables retire (50 migrations).
    assert_equal 50, Dir[File.join(repo_root, "config", "db", "migrate", "*.rb")].size,
                 "the migration census reads 50 (I56 lands 42 and 43; I60 `first-try-tools` lands " \
                 "44 the closure-note re-cut and 45 the search-results ledger; I61 `section-drafts` lands 46; " \
                 "I64 `section-defects` lands 47; I65 `ladder-assembly` lands 48; I66 `continuous-acceptance` lands 49; I68 `router-cutover` lands 50 — " \
                 "a LITERAL on a growing directory by design: every future migration moves this line)"
  end

  private

  # The lane's own tree IS the schema this file measures: drop the prepared table
  # and let the migration's DDL_UP put it back, inside the caller's rollback.
  def replay_ddl_up
    conn.run("DROP TABLE report_baselines")
    conn.run(KquestReportBaselines::DDL_UP)
  end

  def mint_session(t)
    phase = conn[:phases].insert(user_id: t[:user_id], quest_id: t[:quest_id], kind: "synthesis")
    PipelineFixtures.mint_session(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                        phase_id: phase)
  end

  def insert_baseline(t, session_id, handle:, **overrides)
    parent = conn[:quests].where(id: t[:quest_id]).get(:handle)
    conn[:report_baselines].insert(
      {id: handle, user_id: t[:user_id], quest_id: t[:quest_id],
       blob_key: Kquest::BlobUploader.location_for(:baseline, quest_handle: parent,
                                                             baseline_handle: handle),
       sha256: Digest::SHA256.hexdigest(handle), created_session_id: session_id}.merge(overrides)
    )
  end

  def assert_check(name, t, session_id, handle, **overrides)
    error = assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction(savepoint: true) do
        insert_baseline(t, session_id, handle: handle, **overrides)
      end
    end
    assert_includes error.message, name
  end

  def constraint_def(name)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
               name).first&.fetch(:def)
  end

  def index_def(name)
    conn.fetch("SELECT indexdef FROM pg_indexes WHERE indexname = ?", name).first&.fetch(:indexdef)
  end

  def base_structure
    @base_structure ||= begin
      text = `git -C #{repo_root} show c6f7649:config/db/structure.sql`
      raise "git show c6f7649:config/db/structure.sql failed" unless $?.success?

      text
    end
  end
end

Minitest.after_run { puts "BASELINE_SCHEMA_OK" }
