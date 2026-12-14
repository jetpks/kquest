# frozen_string_literal: true

require_relative "../test_helper"
require "open3"

# THE BOOT GUARD (I68 `router-cutover` §D8 / ledger L6) — the code that knows no routing
# table must never silently serve a database that still expects one. Two arms, on a SCRATCH
# database dropped/recreated and restored from the BASE structure.sql (one migration BEHIND
# the code: the 49 base ledger rows, the retiring migration unapplied):
#   (a) THE REAL `bundle exec hanami db migrate` still runs and repairs it — the ledger
#       returns to 50 and an app boot on the repaired database then SUCCEEDS;
#   (b) app boot REFUSES with the frozen text on stderr and a non-zero exit BEFORE any quest
#       work — the refusal raises inside the guard's own `before(:start)` hook
#       (config/providers/db.rb), the raise SITE names it, and the scratch holds no quest
#       rows after the refused boot.
# No bypass switch exists: the guard takes no switch, reads no env toggle.
class RoutingBootGuardTest < Minitest::Test
  RUN_RESULTS = []
  ARMS = {}

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && ARMS[:repairs]
      puts "MIGRATE_REPAIRS_OK"
      puts "BOOT_GUARD_OK refuses=yes repairs=yes" if ARMS[:refuses]
      $stdout.flush
    end
  end

  ROOT = File.expand_path("../..", __dir__)
  SCRATCH = ENV.fetch("DATABASE_URL").sub(%r{\Apostgres:///}, "").sub(/_test\z/, "_boot_test")
  MIGRATIONS_DIR = File.join(ROOT, "config/db/migrate")
  # the migration the one-behind database is missing — the tip's newest migration file,
  # read from the filesystem (never hand-listed)
  RETIRING = Dir.children(MIGRATIONS_DIR).grep(/\.rb\z/).max
  # the guard's own frozen text, loaded with the app (config/providers/db.rb)
  REFUSAL = format(Kquest::DB::BootGuard::PENDING_MIGRATIONS_TEXT, RETIRING)

  def test_the_boot_guard_refuses_a_one_migration_behind_database_before_any_quest_work
    build_scratch_database
    out, err, status = boot_the_app
    refute status.success?, "app boot refuses a one-migration-behind database"
    assert_includes err, REFUSAL, "the frozen refusal text is on stderr (unmodified)"
    # the boot died AT the guard's own raise — inside the provider's before(:start) hook,
    # before any quest work could run
    assert_includes err, "Kquest::DB::BootGuard.refuse_unless_migrated!",
                    "the raise site is the guard itself (no quest work ran first)"
    # and nothing was written behind the refusal: the scratch holds no quest rows
    conn = Sequel.connect("postgres:///#{SCRATCH}")
    assert_equal 0, conn[:quests].count, "no quest work ran (no quest row exists)"
    conn.disconnect
    ARMS[:refuses] = true
  ensure
    teardown_scratch
  end

  def test_the_real_migrate_dispatch_repairs_a_one_migration_behind_database
    build_scratch_database
    # the REAL dispatch: `bundle exec hanami db migrate` (with --no-dump: the migrator's
    # repair is the subject, never a worktree structure.sql rewrite)
    out, err, status = Open3.capture3(
      {"DATABASE_URL" => "postgres:///#{SCRATCH}", "HANAMI_ENV" => "test"},
      "bundle", "exec", "hanami", "db", "migrate", "--no-dump"
    )
    assert status.success?, "hanami db migrate repairs the one-behind database (#{err[0, 400]})"
    conn = Sequel.connect("postgres:///#{SCRATCH}")
    assert_equal 50, conn[:schema_migrations].count, "the ledger is back to 50 migrations"
    refute conn.tables.include?(:stop_rules), "the repair applied the cutover (the tables stay retired)"
    conn.disconnect

    # and the repaired database BOOTS: the guard's complaint is satisfied by the migration
    out, err, status = boot_the_app
    assert status.success?, "an app boot succeeds on the repaired database (#{err[0, 400]})"
    ARMS[:repairs] = true
  ensure
    teardown_scratch
  end

  private

  # the app's own provider dispatch, in a subprocess: boot, start :db, nothing else
  def boot_the_app
    Open3.capture3(
      {"DATABASE_URL" => "postgres:///#{SCRATCH}", "HANAMI_ENV" => "test"},
      "bundle", "exec", "ruby", "-e", 'require "hanami/prepare"; Hanami.app.start :db'
    )
  end

  # the scratch database, dropped/recreated and restored from the BASE structure.sql
  # (the pre-cutover pin `git show f78f7b4cb7abe34ac002ab1716070d242fcfa711:config/db/structure.sql`
  # piped into psql — reads only, no git writes)
  def build_scratch_database
    system("dropdb", "--if-exists", SCRATCH, out: File::NULL, err: File::NULL)
    assert system("createdb", SCRATCH, out: File::NULL, err: File::NULL), "createdb #{SCRATCH}"
    structure = IO.popen(["git", "show",
                          "f78f7b4cb7abe34ac002ab1716070d242fcfa711:config/db/structure.sql"],
                         err: File::NULL, &:read)
    assert_operator structure.size, :>, 10_000, "the base structure.sql was read"
    ok = IO.popen(["psql", "-q", "-v", "ON_ERROR_STOP=1", "-d", SCRATCH], "w") do |psql|
      psql.write(structure)
      psql.close
      $CHILD_STATUS.success?
    end
    assert ok, "the base structure.sql restores into the scratch database"
    conn = Sequel.connect("postgres:///#{SCRATCH}")
    assert_equal 49, conn[:schema_migrations].count,
                 "the scratch starts one migration behind the code (the base's 49)"
    conn.disconnect
  end

  def teardown_scratch
    system("psql", "-q", "-d", "postgres", "-c",
           "SELECT pg_terminate_backend(pid) FROM pg_stat_activity " \
           "WHERE datname = '#{SCRATCH}' AND pid <> pg_backend_pid()",
           out: File::NULL, err: File::NULL)
    system("dropdb", "--if-exists", SCRATCH, out: File::NULL, err: File::NULL)
  end
end
