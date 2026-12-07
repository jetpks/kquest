# frozen_string_literal: true

require "sequel"

# Transactional isolation by default (I29 `suite-isolation`) — the suite's structural fix for
# order-dependence. EVERY test runs inside one connection-level transaction that rolls back
# (`rollback: :always`); the 2026-12-02 serial gate law is unchanged. The mechanism:
#
#   * `app` boots Sequel with the fiber_concurrency extension (config/providers/db.rb): the pool
#     keys a connection by Fiber.current, and `Sync do … end` runs its block in a NEW fiber —
#     so a transaction opened by the test's own fiber would be invisible to the code under
#     test. For the duration of ONE test this module re-keys Sequel.current to Thread.current
#     (a THREAD-local flag — Thread#[] is fiber-local and does not work), so every reactor
#     fiber of the test's thread shares the transaction's ONE connection.
#   * auto_savepoint: true — every nested `transaction` (the code's own, or a test's own
#     `raise Sequel::Rollback` block) is a SAVEPOINT, so an inner rollback never escapes and
#     a failing statement inside a transaction block never poisons the test's transaction.
#   * A class whose SUBJECT needs what the default removes opts OUT with a reason:
#       non_transactional! "concurrent reactor fibers each hold their own connection"
#     and gets the fresh-prepare state (reset! below) BEFORE and AFTER each of its tests.
#   * A raw negative probe (assert_raises around a bare failing INSERT) wraps its statement
#     in `conn.transaction { … }` — a savepoint here, a plain transaction elsewhere.
#
# One consequence tests must know (I29 driver ruling, 2026-12-05): a column
# whose default is `now()` stamps rows with the TRANSACTION-START time, so
# every row a test mints carries the SAME opened_at/created_at and any
# `ORDER BY` over such a column ties. A test that asserts an ordering over
# rows it minted itself must set those timestamps explicitly (e.g.
# `opened_at: Time.now - 2` on the first mint) — the transaction keeps
# everything else the default covers.
#
# There is deliberately NO environment switch that disables the default.
module TestIsolation
  THREAD_KEY = :kquest_test_isolation_thread_keyed

  class << self
    def db = Kquest::App["db.gateway"].connection

    # THREAD-local (thread_variable_*), never Thread#[] — that one is FIBER-local and
    # invisible to the reactor fibers (Sync do … end runs its block in a new fiber).
    def thread_keyed? = Thread.current.thread_variable_get(THREAD_KEY) ? true : false

    def set_thread_keyed(on)
      Thread.current.thread_variable_set(THREAD_KEY, on)
    end

    def thread_keyed
      set_thread_keyed(true)
      yield
    ensure
      set_thread_keyed(false)
    end

    # The fresh-prepare state: every public table except schema_migrations truncated, then
    # config/db/seeds.rb reloaded (exactly what `hanami db prepare` leaves on a migrated
    # database). Table names come from pg_tables at run time — never a hand list.
    #
    # RULED BODY DEVIATION (I29 driver 2026-12-05,
    # notes/escalation-20261205T1315Z-i29-isolation-reset-snapshot.md): the FIRST call of a
    # process runs the REAL truncate + seed once (so the captured state is the
    # fresh-prepare state by construction, whatever a crashed earlier run left) and
    # snapshots it — `pg_dump --data-only` of the WHOLE prepared database, every table's
    # rows and every sequence's setval, parsed in-process. Every later call runs the SAME
    # single TRUNCATE … RESTART IDENTITY CASCADE and restores the snapshot with Sequel's
    # copy_into (the dump's own topological COPY order) plus the setvals in one statement.
    # The signature, the BEFORE/AFTER call sites and the TRUNCATE law are item B verbatim;
    # the state identity after reset! is proven table-by-table (row count + whole-row
    # fingerprint, sequences, dirty round trip) in the I29 lane report.
    # RULED BODY DEVIATION, SECOND REFINEMENT (I29 driver 2026-12-05,
    # notes/escalation-20261205T1450Z-i29-isolation-delete-without-replica.md): the
    # per-call clear is NOT the TRUNCATE — it is the ordered DELETE block:
    # children-first (the REVERSE of the snapshot's own COPY order — pg_dump
    # emits tables topologically by FK dependency), one statement per round
    # trip, constraints ON, `session_replication_role` untouched (asserted
    # origin before and after in the lane report's proof). The self-
    # referential FKs (`sources.independence_of`, `quests.source_quest_id`)
    # are NO ACTION and their seed state carries no self-referencing rows, so
    # emptying the tables cannot self-violate; ON DELETE actions fire on
    # nothing because children are deleted first. The FIRST call of a
    # process still boots the ruled way (TRUNCATE + real seed + pg_dump
    # capture); signature, call sites, BEFORE/AFTER law, boot capture,
    # restore and setval paths are byte-identical to the 13:15Z form.
    def reset!
      conn = db
      if seed_snapshot.nil?
        tables = conn["select tablename from pg_tables where schemaname = 'public' and tablename <> 'schema_migrations' order by tablename"].map { |r| r[:tablename] }
        conn.run("TRUNCATE #{tables.join(', ')} RESTART IDENTITY CASCADE")
        verbose, $VERBOSE = $VERBOSE, nil
        load File.expand_path("../../config/db/seeds.rb", __dir__)
        $VERBOSE = verbose
        capture_seed_snapshot!(conn)
      else
        seed_snapshot.fetch(:copies).map { |t, _| t }.reverse.each do |t|
          conn.run("DELETE FROM #{t}")
        end
        restore_seed_snapshot!(conn)
      end
      true
    end

    # The parsed pg_dump --data-only snapshot: an ordered list of COPY blocks
    # (the dump's topological order — parents restore before children) and
    # the sequence setvals. Nil until the first reset! of the process.
    def seed_snapshot = @seed_snapshot

    private

    def capture_seed_snapshot!(conn)
      require "open3"
      require "strscan"
      dump, status = Open3.capture2e("pg_dump", "--data-only", "--dbname", conn.url)
      raise "pg_dump --data-only failed (#{status.exitstatus})" unless status.success?

      copies = []
      setvals = []
      scanner = StringScanner.new(dump)
      table = nil
      data = nil
      dump.each_line do |line|
        if table
          if line == "\\.\n"
            copies << [table, data]
            table = nil
            data = nil
          else
            data << line
          end
        elsif (m = line.match(/\ACOPY ([^ ]+) \([^)]*\) FROM stdin;\n\z/))
          # schema_migrations is excluded from reset!'s TRUNCATE by law —
          # never captured, so the restore cannot re-insert its rows.
          table = m[1].include?("schema_migrations") ? nil : m[1]
          data = table ? +"" : nil
        elsif line.start_with?("SELECT pg_catalog.setval(")
          setvals << line.chomp
        end
      end
      raise "unterminated COPY block in the seed snapshot" if table

      @seed_snapshot = {copies: copies, setvals: setvals}
    end

    def restore_seed_snapshot!(conn)
      seed_snapshot.fetch(:copies).each do |table, data|
        schema, _, name = table.rpartition(".")
        conn.copy_into(Sequel.qualify(schema.to_sym, name.to_sym), data: data.each_line.to_a) unless data.empty?
      end
      setvals = seed_snapshot.fetch(:setvals)
      conn.run(setvals.join("\n")) unless setvals.empty?
    end
  end

  module SequelThreadKeyed
    def current
      TestIsolation.thread_keyed? ? Thread.current : super
    end
  end
end

Sequel.extend(TestIsolation::SequelThreadKeyed)

module TransactionalRun
  def run
    if self.class.transactional_tests?
      TestIsolation.thread_keyed { TestIsolation.db.transaction(auto_savepoint: true, rollback: :always) { super } }
    else
      TestIsolation.reset!
      begin
        super
      ensure
        TestIsolation.reset!
      end
    end
  end
end

Minitest::Test.prepend(TransactionalRun)

class Minitest::Test
  class << self
    def transactional_tests?
      v = instance_variable_get(:@transactional_tests)
      v = superclass.transactional_tests? if v.nil? && superclass.respond_to?(:transactional_tests?)
      v.nil? || v
    end

    def non_transactional!(reason)
      raise ArgumentError, "non_transactional! needs a one-line reason naming the mechanism" if reason.to_s.strip.size < 20

      @transactional_tests = false
      @non_transactional_reason = reason
    end

    attr_reader :non_transactional_reason
  end
end
