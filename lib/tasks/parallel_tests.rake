# frozen_string_literal: true

require "etc"
require "fileutils"
require "pathname"
require "rbconfig"
require "shellwords"
require "uri"

# The parallel test gate (the 2026-11-29 ask): `rake test` runs the suite in
# N worker PROCESSES, each against its OWN database — a fresh clone of the
# prepared test DB — and its OWN redis database. The suite's shared-state
# seams make thread-level parallelism unsafe inside one process (config
# tables are delete+insert re-seeded per test; census tests assert whole-
# table state), so the isolation unit is the worker process with a
# per-worker DATABASE_URL — the same law live_receipt.sh uses for scratch
# receipts, and the reason `createdb -T` (kquest_test must be prepared and
# connection-free for the template clone) is the provisioning step.
#
#   rake test               # parallel (the AGENTS.md gate — same command)
#   rake test:serial        # the single-process suite (CI/debug/one-file;
#                           # the classic Rake::TestTask, defined in Rakefile)
#   PARALLEL_WORKERS=1 ...  # parallel path, one worker (isolation, no split)
#
# Balance: round-robin over files sorted by size (a runtime-free proxy —
# the heavy files spread across workers first). Output is captured per
# worker and printed whole as each worker lands, so a worker's summary and
# failure details stay coherent lines, never interleaved mid-report.

desc "Run the test suite in parallel worker processes (per-worker isolated databases)"
task :test do
  ParallelTests.exec!
end

module ParallelTests
  REDIS_DB_CAP = 8 # redis db 1..8 for workers (0 is dev's, never the suite's)

  # The gate's seam against slow teardown (the 2026-11-29 hunt): a task
  # running inline in the rake process burns 50-80s AFTER completion in
  # rb_ec_exec_end_proc — END procs from the boot chain rake loads
  # (measured with phase timing + process sampling; the identical
  # orchestrator in a freshly-launched process exits the instant the
  # clones drop). So the task EXECs a disposable orchestrator process in
  # rake's place, and that process EXITS HARD past any teardown it might
  # inherit: everything durable (worker logs, clone drops, the verdict)
  # is flushed before run returns, so skipping END procs skips nothing.
  def exec!
    boot = <<~RUBY
      require "rake"
      load #{File.expand_path(__FILE__).inspect}
      status = 0
      begin
        ParallelTests.run
      rescue SystemExit => e
        status = e.status.is_a?(Integer) ? e.status : 1
      rescue StandardError => e
        warn "parallel test orchestrator failed: \#{e.class}: \#{e.message}"
        status = 1
      end
      exit!(status)
    RUBY
    Kernel.exec(RbConfig.ruby, "-e", boot)
  end

  module_function

  def run
    t0 = Time.now
    workers = worker_count
    template_db = db_name(env_value("DATABASE_URL", "postgres:///kquest_test"))
    redis_url = env_value("REDIS_URL", "redis://localhost:6379/1")
    redis_uri = URI.parse(redis_url)

    assert_tools!
    assert_template_db!(template_db)
    @phase_t0 = Time.now

    files = Dir.glob("test/**/*_test.rb").sort
    raise "no test files found under test/**/*_test.rb" if files.empty?

    groups = round_robin(files, workers)
    clones = (1..workers).map { |w| worker_db(template_db, w) }
    provision_clones!(template_db, clones)
    provisioned = Time.now

    results = run_workers!(groups, clones, redis_uri)
    elapsed = Time.now.to_f - provisioned.to_f

    puts format("\n%d workers · %d files · %.1fs wall (boot %.1fs · clones %.1fs · workers %.1fs)",
                workers, files.size, elapsed,
                @phase_t0 - t0, provisioned - @phase_t0, elapsed)
    failures = results.select { |r| r[:status] != 0 }
    if failures.empty?
      puts "PASS — all #{workers} worker suites green"
    else
      failures.each { |r| puts "FAIL — worker #{r[:worker]} exited #{r[:status]} (log: #{r[:log]})" }
      abort "parallel test run: #{failures.size} of #{workers} workers failed"
    end
  ensure
    drop_started = Time.now
    drop_clones!(clones || []) if clones
    $stderr.puts format("(rake-test: clones dropped in %.1fs — task total %.1fs)",
                        Time.now - drop_started, Time.now - t0)
  end

  module_function :exec!

  # ── provisioning ────────────────────────────────────────────────

  # Worker databases end in `_test` BY LAW: hanami's test-env database_url
  # hook (Hanami::DB::Testing.database_url) appends the suffix to any path
  # not already carrying it — kquest_p1_test passes through unchanged,
  # kquest_test_p1 would silently become kquest_test_p1_test and the
  # worker would die on a missing database.
  def worker_db(template_db, worker)
    "#{template_db.sub(/_test\z/, '')}_p#{worker}_test"
  end

  # A fresh clone per run: schema drift is impossible (the clone is always
  # the prepared template's exact image) and no worker DB accumulates cruft
  # across runs. `createdb -T` requires zero live connections to the
  # template — asserted by the clone succeeding. The TRUNCATE makes the
  # clone HERMETIC regardless of the template's own leftovers: a killed
  # serial run strands tenancy rows (users still referenced by quests),
  # and the suite's own setup discipline — ReposTest wipes `users` blind —
  # dies on the FK if a clone inherits them. `users` is the unified tenant
  # root (G2), so one CASCADE covers every tenancy table; config tables
  # (engine_config, tool_config) have no user FK and ride through
  # untouched (the tests re-seed them anyway — the delete+insert law).
  def provision_clones!(template_db, clones)
    clones.each do |db|
      sh!("dropdb --if-exists #{Shellwords.escape(db)}", "provisioning cleanup of #{db}")
      sh!("createdb -T #{Shellwords.escape(template_db)} #{Shellwords.escape(db)}",
          "cloning #{template_db} → #{db} (run `hanami db prepare` if this fails)")
      sh!("psql -q -d #{Shellwords.escape(db)} -c 'TRUNCATE users CASCADE'",
          "hermetic tenancy reset of #{db}")
    end
  end

  def drop_clones!(clones)
    clones.each do |db|
      system("dropdb --if-exists #{Shellwords.escape(db)}", exception: false)
    end
  end

  def assert_template_db!(template_db)
    out = `psql -lqt 2>/dev/null`.to_s
    unless out.split("\n").any? { |l| l.split("|").first.to_s.strip == template_db }
      abort "the test database #{template_db.inspect} does not exist — " \
            "run `bundle exec hanami db prepare` first (the clone template)"
    end
  end

  def assert_tools!
    %w[createdb dropdb psql].each do |tool|
      abort "missing #{tool} — the parallel gate provisions per-worker clones with it" unless system("command -v #{tool}", out: File::NULL)
    end
  end

  # ── the workers ──────────────────────────────────────────────────────

  # Threads spawn worker processes (IO.popen) and own their captured logs;
  # every thread joins before the run reports. Each worker's whole output
  # prints the moment it exits — coherent per-worker reports, never
  # mid-line interleaving.
  def run_workers!(groups, clones, redis_uri)
    dir = File.expand_path("tmp/parallel_tests", Dir.pwd)
    FileUtils.mkdir_p(dir)
    groups.each_with_index.map do |files, index|
      worker = index + 1
      log = File.join(dir, "worker-#{worker}.log")
      Thread.new do
        env = {
          "HANAMI_ENV" => "test",
          "DATABASE_URL" => "postgres:///#{clones[index]}",
          "REDIS_URL" => redis_url_with_db(redis_uri, worker),
          "NOCOLOR" => "1",
          # SERIAL-ONLY marking (the guard-lock rig): a test file whose setup
          # `skip`s under KQUEST_TEST_WORKER runs ONLY in the serial suite —
          # skipped runs still count in the census, so parallel == serial
          # parity holds, and the skip is operator-visible (minitest prints it).
          "KQUEST_TEST_WORKER" => worker.to_s
        }
        status = run_worker(env, files, log)
        print_worker_report(worker, log, status)
        {worker: worker, status: status, log: log}
      end
    end.map(&:value)
  end

  # `ruby f1 f2 f3` would run ONLY f1 (the rest ride as ARGV) — the files
  # load explicitly through -e, one process per worker, minitest's autorun
  # firing once at exit over everything loaded.
  WORKER_BOOT = "ARGV.each { |f| require File.expand_path(f) }"

  def run_worker(env, files, log)
    File.open(log, "w") do |io|
      pid = spawn(env, RbConfig.ruby, "-Itest", "-e", WORKER_BOOT, *files, out: io, err: io)
      Process.wait(pid)
      $?.exitstatus
    end
  end

  def print_worker_report(worker, log, status)
    puts "\n════ worker #{worker}: #{status.zero? ? "PASS" : "FAIL"} " \
         "(#{File.read(log).to_s[/\d+ runs?, \d+ assertions?[^,]*, \d+ failures?, \d+ errors?/i] || "no summary"}) ════"
    puts File.read(log)
  end

  # ── grouping ─────────────────────────────────────────────────────────

  # Round-robin over size-sorted UNITS (the 921-vs-865 census catch): a
  # test file that other test files require (texts_test — seven requirers)
  # defines its Minitest class once per PROCESS, so spreading the cluster
  # across workers re-ran the shared tests in every worker that loaded one.
  # Union-find over require_relative *_test edges binds requirers to the
  # shared file as one atomic unit; then the heavy units (phase_runner,
  # loop_driver, operator_write) spread across workers first and the long
  # tail fills in. The split is best-effort, never a correctness surface —
  # the census (total runs == serial) is what the balance must not break.
  def round_robin(files, workers)
    units = file_units(files).sort_by { |unit| -unit.sum { |f| File.size(f) } }
    groups = Array.new(workers) { [] }
    units.each_with_index do |unit, index|
      groups[index % workers].concat(unit)
    end
    groups
  end

  def file_units(files)
    parent = files.to_h { |f| [f, f] }
    # walk to the root by REBINDING x — writing parent[x] = x instead would
    # sever every walked node from its tree (the find that returned 157
    # singletons: each union died at the group_by walk)
    find = ->(x) { x = parent[x] while parent[x] != x; x }
    union = lambda { |a, b|
      ra = find.call(a)
      rb = find.call(b)
      parent[ra] = rb unless ra == rb
    }
    files.each do |f|
      dir = File.dirname(f)
      File.readlines(f, chomp: true).each do |line|
        rel = line[/\s*require_relative\s+"([^"]+_test)"/, 1]
        next unless rel

        # require_relative carries no extension and resolves relative to
        # the requirer — normalize to the glob's relative form or the
        # union never fires. Three census-round bugs live here: the missing
        # .rb; the absolute-vs-relative key mismatch; and the un-normalized
        # "../tools/texts_test" form (the queries requirers) that left
        # texts_test running once per worker that held one — 905 runs to
        # the serial 865, eight at a time.
        target = Pathname.new(File.expand_path("#{rel}.rb", dir))
                     .relative_path_from(Pathname.pwd).to_s
        union.call(f, target) if parent.key?(target)
      end
    end
    files.group_by { |f| find.call(f) }.values
  end

  def worker_count
    requested = ENV["PARALLEL_WORKERS"]
    return [requested.to_i, 1].max if requested
    [Etc.nprocessors, REDIS_DB_CAP].min
  end

  # ── env plumbing ──────────────────────────────────────────────────────

  # The DATABASE_URL's path segment is the database name (postgres URLs
  # name the db after the leading slash: postgres:///kquest_test).
  def db_name(url)
    URI.parse(url).path.to_s.delete_prefix("/").then { |n| n.empty? ? "kquest_test" : n }
  end

  # .env.test is the config of record; a shell override (CI secrets, a
  # scratch DB) wins over it, matching hanami/prepare's dotenv precedence.
  def env_value(key, fallback)
    line = File.readlines(".env.test").find { |l| l.start_with?("#{key}=") } if File.exist?(".env.test")
    return fallback unless line

    value = line.split("=", 2)[1].to_s.strip
    value.empty? ? fallback : value
  end

  def redis_url_with_db(uri, worker)
    uri.dup.tap { |u| u.path = "/#{worker}" }.to_s
  end

  def sh!(cmd, what)
    system(cmd, out: File::NULL) || abort("parallel test provisioning failed (#{what}): #{cmd}")
  end
end
