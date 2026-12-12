# frozen_string_literal: true

require_relative "../test_helper"
require "bigdecimal"
require "open3"

# HONEST BY REFUSAL (I68 `router-cutover` §D4) — the retiring migration's `down` cannot
# re-create the retired law as data. On a SCRATCH database restored from the BASE
# structure.sql (the pre-cutover schema, its `schema_migrations` carrying the 49 base
# migration filenames) the down RAISES its frozen text naming BOTH remedies (deploy the
# previous revision's code with its own schema; restore the pre-cutover dump) BEFORE any
# DDL — and afterwards BOTH tables and every named CHECK are STILL there: the refusal
# changes nothing. The table names and the CHECK names are READ FROM THE MIGRATION FILE'S
# OWN TEXT (and the base structure's CREATE TABLE blocks) — never written here.
class RoutingMigrationDownTest < Minitest::Test
  RUN_RESULTS = []
  RESULT = {}

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && RESULT[:tables]
      puts "MIGRATION_DOWN_REFUSAL tables=#{RESULT[:table_names]} checks=#{RESULT[:checks]} (the refusal is the whole down)"
      puts "MIGRATION_DOWN_OK tables=#{RESULT[:tables]} checks=#{RESULT[:checks]}"
      $stdout.flush
    end
  end

  ROOT = File.expand_path("../..", __dir__)
  # the retiring migration is the tip's NEWEST migration file — read from the filesystem
  MIGRATION_PATH = Dir.children(File.join(ROOT, "config/db/migrate")).grep(/\.rb\z/).max
  SCRATCH = ENV.fetch("DATABASE_URL").sub(%r{\Apostgres:///}, "").sub(/_test\z/, "_down_test")

  def test_the_retiring_down_refuses_without_ddl_and_leaves_the_landed_schema
    build_scratch_database
    conn = Sequel.connect("postgres:///#{SCRATCH}")
    migration_text = File.read(File.join(ROOT, "config/db/migrate", MIGRATION_PATH))

    # the migration's own text names what the up would remove — the two tables and the
    # phase-kind CHECK; the base structure names every CHECK those two tables carry
    dropped_tables = migration_text.scan(/drop_table\s+:(\w+)/).flatten.uniq.sort
    dropped_checks = migration_text.scan(/\b(ck_[a-z0-9_]+)/).flatten.uniq
    named_checks = (dropped_checks + dropped_tables.flat_map { |t| table_checks(conn, t) }).uniq.sort
    assert_equal 2, dropped_tables.size, "the retiring up drops exactly two tables"

    # the scratch ledger is the BASE's: the 49 migration filenames the base structure.sql
    # itself carries, read from the pinned base's migrate tree (plus the retiring one for
    # the down run)
    base_files = `git ls-tree f78f7b4cb7abe34ac002ab1716070d242fcfa711 config/db/migrate/ --name-only`.lines
                                       .map { |l| l.strip.sub(%r{\Aconfig/db/migrate/}, "") }
                                       .select { |n| n.end_with?(".rb") }.sort
    applied = conn[:schema_migrations].select_map(:filename).sort
    assert_equal base_files, applied, "the restored ledger marks the 49 base migration filenames"
    conn[:schema_migrations].insert(filename: MIGRATION_PATH)

    # the PRE state: both tables and every named CHECK are present before the down
    pre_checks = present_checks(conn, named_checks)
    assert_empty named_checks - pre_checks, "every named CHECK exists before the down"

    # THE DOWN: the migration file's own text, evaluated as the ROM migration DSL it is,
    # its down block executed against the scratch connection — the raise must be the FIRST
    # thing the down does (the block body is the refusal alone)
    gateway = ROM::SQL::Gateway.new("postgres:///#{SCRATCH}")
    migration = ROM::SQL.with_gateway(gateway) do
      eval(migration_text, TOPLEVEL_BINDING, MIGRATION_PATH) # rubocop:disable Security/Eval
    end
    refusal = assert_raises(RuntimeError) { migration.apply(conn, :down) }
    assert_includes refusal.message, "the routing tables are retired",
                    "the frozen refusal names the retirement"
    assert_includes refusal.message, "Deploy the previous revision",
                    "the frozen refusal names remedy 1: the previous revision's code with ITS schema"
    assert_includes refusal.message, "restore the pre-cutover dump",
                    "the frozen refusal names remedy 2: the pre-cutover dump"

    # the raise came BEFORE any DDL: both tables and every named CHECK are STILL there,
    # with the same constraint sets (nothing dropped, nothing re-created)
    dropped_tables.each do |table|
      assert conn.tables.include?(table.to_sym), "#{table} still exists after the rescued raise"
    end
    assert_empty named_checks - present_checks(conn, named_checks),
                 "every named CHECK still exists after the rescued raise"
    assert_equal pre_checks, present_checks(conn, named_checks),
                 "the down changed no CHECK (the raise is the whole body)"
    # the sentinels' values, stashed for Minitest.after_run (column zero, green-run only)
    RESULT[:tables] = dropped_tables.size
    RESULT[:table_names] = dropped_tables.join(", ")
    RESULT[:checks] = named_checks.size
  ensure
    conn&.disconnect
    gateway&.disconnect if gateway.respond_to?(:disconnect)
    # the scratch's own connections end before the drop (the two handles above may lag)
    system("psql", "-q", "-d", "postgres", "-c",
           "SELECT pg_terminate_backend(pid) FROM pg_stat_activity " \
           "WHERE datname = '#{SCRATCH}' AND pid <> pg_backend_pid()",
           out: File::NULL, err: File::NULL)
    system("dropdb", SCRATCH, out: File::NULL, err: File::NULL)
  end

  private

  # the scratch database: dropped, recreated, restored from the BASE structure.sql
  # (the pre-cutover pin `git show f78f7b4cb7abe34ac002ab1716070d242fcfa711:config/db/structure.sql`
  # piped into psql — reads only, no git writes)
  def build_scratch_database
    system("dropdb", SCRATCH, out: File::NULL, err: File::NULL)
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
  end

  # the named CHECK constraints a table's CREATE TABLE block carries in the BASE structure
  # (the tip's structure.sql has the two tables gone — the base `git show` text is the one
  # that names their CHECKs)
  def table_checks(_conn, table)
    # the dump schema-qualifies its CREATE TABLE lines (CREATE TABLE public.<table>)
    block = base_structure[/CREATE TABLE (?:public\.)?#{Regexp.escape(table)} \(.*?;/m]
    assert_operator block.to_s.size, :>, 0, "the base structure names #{table}'s CREATE TABLE block"
    block.scan(/CONSTRAINT\s+(ck_[a-z0-9_]+)\s+CHECK/).flatten
  end

  def base_structure
    @base_structure ||= `git show f78f7b4cb7abe34ac002ab1716070d242fcfa711:config/db/structure.sql`
  end

  def present_checks(conn, names)
    present = conn.fetch("SELECT conname FROM pg_constraint WHERE contype = 'c'")
                  .map { |r| r[:conname] }
    names.select { |n| present.include?(n) }
  end
end
