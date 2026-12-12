# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/identity_fixtures"
# The migration's own constants — required, never copied (§S7.3). `Sequel.migration`
# at the file's foot is a no-op here; the module is the point.
require_relative "../../config/db/migrate/20261211100000_report_identity_handles"

# `hanami db prepare` FROM AN EMPTY DATABASE never exercises the backfill: the
# test database holds zero report versions, so migration 40's data phase rewrites
# nothing. This file is therefore the ONLY proof that a PRE-EXISTING row becomes
# a minted NAME (I52 `report-identity`; §AC5, §S7.3).
#
# THE METHOD, because the property is otherwise unprovable: replay the migration
# INSIDE a rolled-back transaction, on a schema this file drives itself —
#
#   down (no rows)  → the base schema, byte-exactly
#   insert          → a quest with NO handle, a report version with a KNOWN uuid
#                     and the base's `reports/<uuid>/v1.md`, and a citation
#   DDL_BEFORE → Backfill.run! → DDL_AFTER   (the migration's own phases)
#   assert          → the ids are the PINNED derivations, the body key follows,
#                     the citation followed its parent, a second run changes
#                     nothing, a forced collision retries
#   rollback        → the suite's database is unchanged
#
# It reads the migration's OWN `DDL_BEFORE`/`DDL_AFTER`/`DDL_DOWN` constants —
# never a copy of the SQL — so a lane that edited the migration cannot pass by
# also editing a transcription here.
#
# THE VECTORS ARE FROZEN (§AC5.3): one uuid in, one handle out, byte-equal. They
# are what makes the handle MINTED rather than FABRICATED — a lane that derived
# by truncation, by a hex tail or by a base58 prefix of the uuid breaks them.
class ReportIdentityMigrationTest < Minitest::Test
  MIGRATIONS = %w[20261211090000_uuid_v7_defaults.rb
                  20261211100000_report_identity_handles.rb].freeze
  BASE = "47e4ba8".freeze

  QUEST_UUID = "11111111-2222-4333-8444-555555555555".freeze
  VERSION_UUID = "66666666-7777-4888-8999-aaaaaaaaaaaa".freeze
  OTHER_VERSION_UUID = "88888888-9999-4aaa-8bbb-cccccccccccc".freeze
  QUEST_HANDLE = "quest-G5ckf7XvT9".freeze
  REPORT_HANDLE = "report-Ep9k5ceBf3".freeze

  BASE_BODY_KEY = "reports/#{VERSION_UUID}/v1.md".freeze
  BASE_BODY_REGEX = "CHECK ((body_blob_key ~ '^reports/[0-9a-f-]{36}/v[0-9]+\\.md$'::text))".freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def repo_root = File.expand_path("../..", __dir__)

  # ── 0. the suite's database is empty, so the replay is the only proof ────

  def test_the_prepared_database_holds_no_report_version_for_the_migration_to_rewrite
    assert_equal 0, conn[:report_versions].count,
                 "a teardown leak would make every arm below measure the wrong rows"
  end

  # ── 1. the refusal arm ──────────────────────────────────────────────────

  def test_the_down_refuses_loudly_while_a_report_version_exists
    conn.transaction(rollback: :always) do
      # The realistic shape: a fully migrated schema holding a MINTED handle.
      replay

      error = assert_raises(Sequel::DatabaseError) { conn.run(KquestReportIdentity::DDL_DOWN_REFUSAL) }
      assert_includes error.message, "REPORT-IDENTITY-DOWN-REFUSED"
      assert_includes error.message, "1 report version(s)"
      assert_includes error.message, "will not fabricate one"
    end
  end

  # ── 2. the base is restored byte-exactly ────────────────────────────────

  def test_the_down_restores_the_base_schema_byte_exactly
    conn.transaction(rollback: :always) do
      drop_section_drafts_fk
      conn.run(KquestReportIdentity::DDL_DOWN)

      assert_equal "uuid", column_type("report_versions", "id")
      assert_equal "gen_random_uuid()", column_default("report_versions", "id")
      assert_equal "uuid", column_type("report_citations", "report_version_id")
      assert_equal BASE_BODY_REGEX, constraint_def("ck_report_versions_body_key")
      assert_nil constraint_def("ck_report_versions_id"), "the handle CHECK is gone"
      assert_nil conn.fetch("SELECT indexdef FROM pg_indexes WHERE indexname = ?",
                            "uq_report_versions_id_lower").first, "the case-law index is gone"
      assert_nil conn.fetch("SELECT indexdef FROM pg_indexes WHERE indexname = ?",
                            "uq_quests_handle_lower").first
      assert_equal 0, conn.fetch("SELECT count(*) AS n FROM information_schema.columns " \
                                 "WHERE table_name = 'quests' AND column_name = 'handle'").first[:n],
                   "quests.handle (with its CHECK and index) is dropped"
      assert_includes viewdef, "NULL::uuid AS report_version_id", "the view's second arm is uuid again"

      %w[ck_report_versions_body_key uq_report_versions_id_quest report_versions_pkey
         uq_report_citations_ordinal uq_report_citations_id_version
         fk_report_citations_report].each do |name|
        assert_equal base_constraint_def(name), constraint_def(name),
                     "#{name} is restored BYTE-EXACTLY to #{BASE}'s definition"
      end
    end
  end

  # ── 3–5. the replay ─────────────────────────────────────────────────────

  def test_a_pre_existing_row_becomes_a_minted_handle_and_the_body_key_follows
    conn.transaction(rollback: :always) do
      drop_section_drafts_fk
      conn.run(KquestReportIdentity::DDL_DOWN)
      mint_base_scenario

      # The schema is the base's: a version with NO handle and the base's key.
      assert_equal BASE_BODY_KEY, conn[:report_versions].where(id: VERSION_UUID).get(:body_blob_key)

      conn.run(KquestReportIdentity::DDL_BEFORE)
      Kquest::Identity::Backfill.run!(conn)
      conn.run(KquestReportIdentity::DDL_AFTER)

      assert_equal REPORT_HANDLE, conn[:report_versions].first[:id],
                   "the version id is the PINNED derivation of the uuid it replaced"
      assert_equal QUEST_HANDLE, conn[:quests].where(id: QUEST_UUID).get(:handle),
                   "and the quest's handle is the pinned derivation of ITS uuid"
      refute_includes REPORT_HANDLE, VERSION_UUID.delete("-")[0, 8],
                      "the handle is minted, not a rendering of the uuid"

      assert_equal "reports/#{QUEST_HANDLE}/v001-#{REPORT_HANDLE}.md",
                   conn[:report_versions].first[:body_blob_key]
      assert_equal 1, conn[:report_citations].where(report_version_id: REPORT_HANDLE).count,
                   "the citation written before the rewrite names the SAME version afterwards"
      assert_equal 0, conn[:report_citations].where(report_version_id: VERSION_UUID).count

      # Idempotent: a second data phase rewrites nothing, row for row.
      before = snapshot
      Kquest::Identity::Backfill.run!(conn)
      assert_equal before, snapshot, "a second Backfill.run! changes nothing"
    end
  end

  # ── 6. a collision is a retry ───────────────────────────────────────────

  def test_a_forced_collision_yields_a_different_handle
    conn.transaction(rollback: :always) do
      drop_section_drafts_fk
      conn.run(KquestReportIdentity::DDL_DOWN)
      mint_base_scenario(second_version: true)
      conn.run(KquestReportIdentity::DDL_BEFORE)

      # The entropy source only injects into the REPORT leg (the quest backfill
      # runs first and must keep its own deterministic arm) and hands BOTH the
      # first and the second report row the SAME name — the collision the retry
      # exists for — before falling back to the deterministic derivation.
      occupied = "report-#{"2" * 10}"
      report_mints = 0
      entropy = lambda do |type, seed|
        next Kquest::Identity.seed_handle(type, seed) unless type.to_s == "report"

        report_mints += 1
        report_mints <= 2 ? occupied : Kquest::Identity.seed_handle(type, seed)
      end
      Kquest::Identity::Backfill.run!(conn, entropy: entropy)

      assert_equal 2, conn[:report_versions].count, "the row count does not move"
      assert_equal [1], conn[:report_versions].where(id: occupied).select_map(:version_seq),
                   "the first mint took the injected name"
      other = conn[:report_versions].exclude(id: occupied).first
      refute_nil other, "the colliding row was rewritten, not dropped"
      refute_equal occupied, other[:id], "the collision re-seeded into a free name"
      assert_equal 2, conn[:report_versions].select_map(:id).uniq.size
      assert_equal 3, report_mints,
                   "two rows took two mints plus one retry — the collision re-seeded once"
    end
  end

  # ── the dump carries both migrations ────────────────────────────────────

  def test_structure_sql_carries_both_migrations_and_the_migration_census_moves
    sql = File.read(File.join(repo_root, "config", "db", "structure.sql"))
    MIGRATIONS.each do |name|
      assert_includes sql, "('#{name}')", "the dump carries #{name}'s row"
    end
    # I52 landed 39 and 40; I55 `frozen-artifact` lands 41
    # (20261212090000_report_baselines.rb); I56 `stop-dial-conformance` lands
    # 42 and 43. The pin is a LITERAL on a growing directory by design, so
    # every future migration moves this line too.
    # I64 section-review re-aim: 46 → 47 — `section-defects` lands 47.
    # I65 ladder-assembly §G6 re-aim: 47 → 48 — `ladder-assembly` lands 48.
    # I66 continuous-acceptance §G6 re-aim: 48 → 49 — `continuous-acceptance`
    # lands 49 (the exit-label CHECK 44 → 45, the lane's ONE migration).
    # I68 router-cutover re-aim: 49 → 50 — `20261219090000_retire_routing_tables`
    # lands 50 (the routing tables, their seeds and their CHECKs retire).
    assert_equal 50, Dir[File.join(repo_root, "config", "db", "migrate", "*.rb")].size,
                 "the migration census reads 50 (I56 lands 42 and 43; I60 `first-try-tools` lands 44/45; " \
                 "I61 `section-drafts` lands 46; I64 `section-defects` lands 47; I65 `ladder-assembly` lands 48; I66 `continuous-acceptance` lands 49; I68 `router-cutover` lands 50)"
  end

  # I61 `section-drafts`: the drafts' bound_version FK sits ON
  # uq_report_versions_id_quest — the replay drops that UNIQUE, so the FK
  # drops first (the callers' rollback: :always transactions restore it with
  # the rest of the schema; `replay` restores it explicitly).
  def drop_section_drafts_fk
    conn.run("ALTER TABLE section_drafts DROP CONSTRAINT fk_section_drafts_bound_version")
  end

  def restore_section_drafts_fk
    conn.run("ALTER TABLE section_drafts ADD CONSTRAINT fk_section_drafts_bound_version " \
             "FOREIGN KEY (bound_version_id, quest_id) REFERENCES report_versions (id, quest_id)")
  end

  private

  # The migration's three phases over a base-schema database.
  def replay
    # I61 `section-drafts`: the drafts' bound_version FK sits ON
    # uq_report_versions_id_quest — the replay drops that UNIQUE, so the FK
    # drops first and is restored after (the replay's own scaffold, never a
    # behaviour change under test).
    drop_section_drafts_fk
    conn.run(KquestReportIdentity::DDL_DOWN)
    mint_base_scenario
    conn.run(KquestReportIdentity::DDL_BEFORE)
    Kquest::Identity::Backfill.run!(conn)
    conn.run(KquestReportIdentity::DDL_AFTER)
    restore_section_drafts_fk
  end

  # The base schema's tenancy, then a quest with NO handle, a report version with
  # a KNOWN uuid and the base's body key, and one citation pointing at it.
  def mint_base_scenario(second_version: false)
    @user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                   github_uid: "uid-#{SecureRandom.hex(4)}",
                                   username: "u#{SecureRandom.hex(6)}", name: "Replay Fixture",
                                   created_at: Time.now)
    conn[:quests].insert(id: QUEST_UUID, user_id: @user_id, topic: "the replay's quest",
                         web_call_budget: 0, token_budget: 0, spend_budget_usd: 0)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: QUEST_UUID, kind: "synthesis")
    session_id = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: QUEST_UUID,
                                               phase_id: phase_id)
    version(id: VERSION_UUID, phase_id: phase_id, session_id: session_id, version_seq: 1)
    if second_version
      version(id: OTHER_VERSION_UUID, phase_id: phase_id, session_id: session_id, version_seq: 2)
    end
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: QUEST_UUID,
                                              snapshot: "the cited source's bytes")
    conn[:report_citations].insert(user_id: @user_id, quest_id: QUEST_UUID,
                                   report_version_id: VERSION_UUID, ordinal: 1,
                                   source_id: source[:id], imported: false)
    @user_id
  end

  def version(id:, phase_id:, session_id:, version_seq:)
    conn[:report_versions].insert(
      id: id, user_id: @user_id, quest_id: QUEST_UUID, version_seq: version_seq,
      synthesis_phase_id: phase_id, created_session_id: session_id, model: "test-model",
      body_blob_key: "reports/#{id}/v#{version_seq}.md",
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64
    )
  end

  # A whole-row snapshot of the three relations the data phase may touch.
  def snapshot
    {
      quests: conn[:quests].order(:id).select_map(%i[id handle]),
      report_versions: conn[:report_versions].order(:id).select_map(%i[id quest_id version_seq body_blob_key]),
      report_citations: conn[:report_citations].order(:id).select_map(%i[id report_version_id ordinal])
    }
  end

  def base_structure
    @base_structure ||= begin
      text = `git -C #{repo_root} show #{BASE}:config/db/structure.sql`
      raise "git show #{BASE}:config/db/structure.sql failed" unless $?.success?

      text
    end
  end

  # The base's own dump is the byte source for the restore arm (the
  # `proposal_schema_test` pattern): a transcription here could agree with a
  # drifted database. Two shapes exist — an inline table constraint and an
  # `ALTER TABLE … ADD CONSTRAINT`.
  def base_constraint_def(name)
    inline = base_structure.lines.find { |line| line.start_with?("    CONSTRAINT #{name} ") }
    return inline.strip.delete_prefix("CONSTRAINT #{name} ").sub(/,\z/, "").strip if inline

    match = base_structure.match(/ADD CONSTRAINT #{Regexp.escape(name)} (.+?);\n/)
    match && match[1].strip.gsub("public.", "")
  end

  def column_type(table, name)
    conn.fetch("SELECT format_type(a.atttypid, NULL) AS t FROM pg_attribute a " \
               "WHERE a.attrelid = ?::regclass AND a.attname = ?", table, name).first&.fetch(:t)
  end

  def column_default(table, name)
    conn.fetch("SELECT pg_get_expr(d.adbin, d.adrelid) AS def FROM pg_attrdef d " \
               "JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum " \
               "WHERE a.attrelid = ?::regclass AND a.attname = ?", table, name).first&.fetch(:def)
  end

  def constraint_def(name)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
               name).first&.fetch(:def)
  end

  def viewdef
    conn.fetch("SELECT pg_get_viewdef('public.tw_fingerprint_drift'::regclass) AS d").first[:d]
  end
end

Minitest.after_run { puts "MIGRATED_ROWS_OK" }
