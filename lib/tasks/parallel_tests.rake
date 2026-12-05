# frozen_string_literal: true

require "etc"
require "fileutils"
require "pathname"
require "rbconfig"
require "shellwords"
require "tmpdir"
require "uri"

# The SECOND Ruby command (I29 `suite-isolation`) — workers, never a gate.
# `rake test` stays `test:serial` and THE gate; these two run the SAME suite in
# N worker PROCESSES, each on its own database clone and Redis database:
#
#   rake test:parallel   the suite's FILES, sharded by measured cost across N workers
#   rake test:sweep      every test METHOD alone in a fresh process on the fresh-prepare
#                       state (BACKLOG D31's instrument), sharded across the same workers
#
# The count equals the serial count BY CONSTRUCTION — the same files (a file that
# `require_relative`s another test file is bound to it as ONE unit, so no class
# runs twice), the same runnable methods — so no census compares anything; the
# collector sums Minitest's own summary lines and prints ONE standard summary.
#
#   PARALLEL_WORKERS=N   override N (default min(nproc, 8), capped by the free Redis indexes)
#   PARALLEL_WORKER...   (reserved; nothing reads a worker marker — a skip under a marker
#                        would break agreement with the strict serial summary)
#   SWEEP_FILTER=regex   run only the matching `Class#method` units (a shakedown, never a proof)

%w[test:parallel test:sweep].each do |name|
  desc name == "test:parallel" ? "The suite in N worker processes on per-worker DB clones (a second command — rake test stays test:serial, THE gate)" \
                               : "Every test method ALONE in a fresh process on the fresh-prepare state, sharded across N workers (D31's sweep)"
  task(name) { ParallelTests.launch(name) }
end

module ParallelTests
  REDIS_DB_CAP = 8 # redis dbs 1..8 for workers (0 is dev's, never the suite's)

  # The task EXECs a disposable orchestrator in rake's place (the proven shape:
  # a task running inline in the rake process burns tens of seconds in END procs
  # after the work is done). The orchestrator EXITS HARD past any teardown it
  # might inherit; everything durable is flushed before run returns.
  def self.launch(mode)
    boot = <<~RUBY
      require "rake"
      load #{File.expand_path(__FILE__).inspect}
      status = 0
      begin
        ParallelTests.run(#{mode.inspect})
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

  # ── the orchestrator ───────────────────────────────────────────────────────

  def run(mode)
    t0 = Time.now
    assert_tools!
    # RULING 2026-12-05 (in-seat driver, notes/escalation-20261205T1130Z-i29-parallel-bytes-vs-gates.md):
    # DATABASE_URL is read from ENV ONLY — no .env.test fallback — and an unset
    # or empty URL aborts on the next line BEFORE any clone. .env.test names
    # kquest_test (the CLI's own database), which must never be cloned.
    template_url = ENV["DATABASE_URL"].to_s unless ENV["DATABASE_URL"].to_s.empty?
    abort(REFUSE_UNSET_DB) unless template_url
    template_db = db_name(template_url)
    abort(REFUSE_DEV_DB) if template_db.end_with?("development") || ENV["DATABASE_URL"].to_s.include?("development")
    assert_template_db!(template_db)
    redis_uri = URI.parse(env_value("REDIS_URL", "redis://localhost:6379/1"))
    workers = worker_count(redis_uri)
    clones = (1..workers).map { |w| worker_db(template_db, w) }

    units = mode == "test:sweep" ? sweep_units : file_units
    abort("nothing to run — no test files found under test/**/*_test.rb") if units.empty?
    groups = shard(units, workers)

    provision_clones!(template_db, clones)
    t_workers = Time.now
    results = run_workers!(mode, groups, clones, redis_uri)

    ok = collector(mode, results, workers: workers, units: units, t0: t0, t_workers: t_workers)
    exit(ok ? 0 : 1)
  ensure
    drop_clones!(clones || [])
    FileUtils.rm_rf(results.first[:scratch_dir]) if results&.first
  end

  REFUSE_UNSET_DB = "DATABASE_URL must be exported (the prepared template the workers clone) — never kquest_test, never a development database"
  REFUSE_DEV_DB = "refused: DATABASE_URL names a development database"
  REDIS_DB_RANGE_REFUSED = "PARALLEL_WORKERS exceeds the free Redis indexes: workers take dbs 1..8 except REDIS_URL's own"

  def assert_tools!
    %w[createdb dropdb psql].each do |tool|
      abort("missing #{tool} — the workers' clones are provisioned with it") unless system("command -v #{tool}", out: File::NULL)
    end
  end

  def assert_template_db!(template_db)
    out = `psql -lqt 2>/dev/null`.to_s
    return if out.split("\n").any? { |l| l.split("|").first.to_s.strip == template_db }

    abort("the prepared database #{template_db.inspect} does not exist — run `bundle exec hanami db prepare` first (the clone template)")
  end

  # Worker databases end in `_test` BY LAW: hanami's test-env database_url hook
  # appends the suffix to any path not already carrying it.
  def worker_db(template_db, worker)
    "#{template_db.sub(/_test\z/, '')}_p#{worker}_test"
  end

  # SEQUENTIAL — createdb -T refuses a template another session is touching, so
  # N concurrent clones off one template collide. dropdb first: a clone name
  # left behind by a killed run never blocks the next run.
  def provision_clones!(template_db, clones)
    clones.each do |db|
      sh!("dropdb --if-exists #{Shellwords.escape(db)}", "cleanup of #{db}")
      sh!("createdb -T #{Shellwords.escape(template_db)} #{Shellwords.escape(db)}",
          "cloning #{template_db} → #{db} (the template must be prepared and connection-free)")
    end
  end

  def drop_clones!(clones)
    clones.each { |db| system("dropdb --if-exists #{Shellwords.escape(db)}", out: File::NULL, exception: false) }
  end

  def worker_count(redis_uri)
    free = (1..REDIS_DB_CAP).to_a - [redis_uri.path.to_s.delete_prefix("/").to_i]
    requested = ENV["PARALLEL_WORKERS"]
    n = requested ? [requested.to_i, 1].max : [Etc.nprocessors, REDIS_DB_CAP].min
    abort(REDIS_DB_RANGE_REFUSED) if requested && n > free.size

    [[n, free.size].min, 1].max
  end

  # ── the workers ────────────────────────────────────────────────────────────

  # One thread per worker owns its process(es) and log; every thread joins
  # before the collector reads. A worker's whole output prints as it lands.
  def run_workers!(mode, groups, clones, redis_uri)
    dir = File.join(Dir.tmpdir, "kquest-parallel-#{Process.pid}")
    FileUtils.mkdir_p(dir)
    groups.each_with_index.map do |units, index|
      worker = index + 1
      log = File.join(dir, "worker-#{worker}.log")
      Thread.new do
        env = worker_env(clones[index], redis_url_with_db(redis_uri, worker), worker)
        statuses = run_worker(mode, env, units, log)
        {worker: worker, log: log, statuses: statuses, scratch_dir: dir}
      end
    end.map(&:value)
  end

  def worker_env(clone, redis_url, worker)
    {
      "HANAMI_ENV" => "test",
      "DATABASE_URL" => "postgres:///#{clone}",
      "REDIS_URL" => redis_url,
      "NOCOLOR" => "1",
      "PARALLEL_WORKER" => worker.to_s
    }
  end

  # `test:parallel`: ONE process per worker, its files loaded explicitly
  # (`ruby f1 f2` would run ONLY f1 — the rest ride as ARGV).
  PARALLEL_BOOT = "ARGV.each { |f| require File.expand_path(f) }"

  # `test:sweep`: ONE process per METHOD (`-n /Klass#method/`), on the
  # fresh-prepare state — the truncate + seeds reload below is exactly what
  # `hanami db prepare` leaves on a migrated database, done AFTER the boot and
  # BEFORE Minitest's autorun, so no earlier test can have registered anything.
  # The reset is guarded (`defined?(Kquest::App)` — RULING 2026-12-05,
  # notes/escalation-20261205T1150Z-i29-sweep-boot-guard.md): a test file that
  # never boots the application cannot be reset and needs no reset — it touches
  # neither the database nor Redis (test/middleware_integration_test.rb is the
  # suite's only such file); such units run on their worker's clone as-is.
  # Every file that boots the app keeps byte-for-byte the original behavior.
  SWEEP_BOOT = <<~RUBY
    file = ARGV.shift
    require File.expand_path(file)
    if defined?(Kquest::App)
      conn = Kquest::App["db.gateway"].connection
      tables = conn["select tablename from pg_tables where schemaname = 'public' and tablename <> 'schema_migrations' order by tablename"].map { |r| r[:tablename] }
      conn.run("TRUNCATE \#{tables.join(', ')} RESTART IDENTITY CASCADE")
      verbose, $VERBOSE = $VERBOSE, nil
      load File.expand_path("config/db/seeds.rb")
      $VERBOSE = verbose
    end
  RUBY

  # Returns the per-unit exit statuses (parallel: one per worker; sweep: one per method).
  def run_worker(mode, env, units, log)
    File.open(log, "w") do |io|
      case mode
      when "test:parallel"
        [[boot(env, [RbConfig.ruby, "-Itest", "-Ilib", "-e", PARALLEL_BOOT, *units.map { |u| u.fetch(:files) }.flatten], io), "the worker's files"]]
      when "test:sweep"
        units.map do |unit|
          io.puts "SWEEP_UNIT\t#{unit[:name]}"
          # ANCHORED + escaped (I29 judge-applied ruled deviation, 2026-12-05 — notes/escalation-20261205T1600Z-i29-judge-sweep-anchor-and-stage-clones.md):
          # Minitest's -n takes a REGEXP, so an unanchored /Klass#method/ also matched a
          # longer sibling name in the same file and ran TWO methods in one process
          # (ReposTest#test_users_by_github_uid ⊂ …_returns_nil_for_unknown). Every unit is
          # exactly one method now.
          [boot(env, [RbConfig.ruby, "-Itest", "-Ilib", "-e", SWEEP_BOOT, unit.fetch(:file), "-n", "/\\A#{Regexp.escape(unit.fetch(:name))}\\z/", "--seed", "1"], io),
           "#{unit[:name]} (#{unit[:file]})"]
        end
      end
    end
  end

  def boot(env, cmd, io)
    pid = spawn(env, *cmd, out: io, err: io)
    Process.wait(pid)
    $?.exitstatus
  end

  # ── the units ──────────────────────────────────────────────────────────────

  def test_files
    Dir.glob("test/**/*_test.rb").sort
  end

  # A file that `require_relative`s another TEST file binds to it: the shared
  # file's class is defined once per PROCESS, so splitting the cluster would
  # re-run it in every worker that loads one. Union-find keeps each cluster
  # whole; the unit's cost is the sum of its files'.
  def file_units
    parent = test_files.to_h { |f| [f, f] }
    find = ->(x) { x = parent[x] while parent[x] != x; x }
    union = lambda do |a, b|
      ra = find.call(a)
      rb = find.call(b)
      parent[ra] = rb unless ra == rb
    end
    test_files.each do |f|
      File.readlines(f, chomp: true).each do |line|
        rel = line[/\s*require_relative\s+"([^"]+_test)"/, 1]
        next unless rel

        target = Pathname.new(File.expand_path("#{rel}.rb", File.dirname(f))).relative_path_from(Pathname.pwd).to_s
        union.call(f, target) if parent.key?(target)
      end
    end
    test_files.group_by { |f| find.call(f) }.values.map { |files| {files: files, cost: files.sum { |f| file_cost(f) }} }
  end

  # Every runnable method, enumerated by Minitest itself in one boot (no
  # autorun): exactly what `Minitest.run` would run, so the count equals the
  # serial RUNS by construction.
  def sweep_units
    script = +<<~RUBY
      require "minitest"
      def Minitest.autorun; end # load the files, never run them (Minitest 6 autoruns unconditionally)
      Minitest.seed = 1 # Minitest 6 seeds inside runnable_methods
      ARGV.each { |f| require File.expand_path(f) }
      Minitest::Runnable.runnables.each do |k|
        k.runnable_methods.each do |m|
          file = k.instance_method(m).source_location&.first
          puts [file, "\#{k}\#\#{m}"].join("\t")
        end
      end
    RUBY
    out = IO.popen([RbConfig.ruby, "-Itest", "-Ilib", "-e", script, *test_files], &:read)
    abort("SWEEP_ENUM_FAILED — the method enumerator exited #{$?.exitstatus}") unless $?.success?
    filter = ENV["SWEEP_FILTER"] && Regexp.new(ENV["SWEEP_FILTER"])
    @enumerated = out.lines.size
    out.lines(chomp: true).map { |l| file, name = l.split("\t", 2); {file: file, name: name, cost: 1.1 + file_cost(file)} }
             .reject { |u| filter && !filter.match?(u[:name]) }
             .sort_by { |u| [-u[:cost], u[:file]] }
  end

  # The measured per-file cost (Minitest's own `Finished in` for the file solo,
  # refreshed by the operator; test/parallel_file_costs.tsv). An unknown
  # file takes the table's median; no table → 1.0 each.
  COSTS_TSV = "test/parallel_file_costs.tsv"
  def file_cost(file)
    costs = @costs ||= begin
      path = File.expand_path(COSTS_TSV)
      File.exist?(path) ? File.readlines(path, chomp: true).map { |l| l.split("\t") }.to_h { |f, c| [f, c.to_f] } : {}
    end
    @median ||= costs.values.sort[costs.size / 2] || 1.0
    costs[file] || @median
  end

  # Longest-processing-time-first onto the least-loaded worker.
  def shard(units, workers)
    groups = Array.new(workers) { [] }
    loads = Array.new(workers, 0.0)
    units.sort_by { |u| [-u[:cost], u[:files] ? u[:files].first : u[:name]] }.each do |u|
      w = loads.each_with_index.min_by(&:first).last
      groups[w] << u
      loads[w] += u[:cost]
    end
    groups
  end

  # ── the collector ──────────────────────────────────────────────────────────

  SUMMARY = /^(\d+) runs?, (\d+) assertions?, (\d+) failures?, (\d+) errors?, (\d+) skips?/

  def collector(mode, results, workers:, units:, t0:, t_workers:)
    totals = Hash.new(0)
    failed_units = []
    results.each do |r|
      text = File.read(r[:log])
      text.scan(SUMMARY).each { |runs, asserts, fails, errs, skips| %i[runs assertions failures errors skips].each_with_index { |k, i| totals[k] += [runs, asserts, fails, errs, skips][i].to_i } }
      r[:statuses].each { |status, name| failed_units << "#{r[:worker]}\t#{status}\t#{name}" unless status.zero? }
    end
    puts format("PARALLEL %s workers=%d units=%d%s wall=%.1fs (clones %.1fs · workers %.1fs)", mode, workers, units.size,
                mode == "test:sweep" ? " enumerated=#{@enumerated || units.size}#{ENV['SWEEP_FILTER'] ? ' FILTERED' : ''}" : "",
                Time.now - t0, t_workers - t0, Time.now - t_workers)
    results.each { |r| puts "worker #{r[:worker]}: #{r[:statuses].count { |s, _| s.zero? }}/#{r[:statuses].size} processes green (#{r[:log]})" }
    puts "#{totals[:runs]} runs, #{totals[:assertions]} assertions, #{totals[:failures]} failures, #{totals[:errors]} errors, #{totals[:skips]} skips"
    unless failed_units.empty?
      puts "FAILED PROCESSES (worker, exit, unit/log):"
      failed_units.each { |line| puts "  #{line}" }
      results.each { |r| puts(File.read(r[:log])[/^  1\) (?:Failure|Error):.*\z/m] || File.readlines(r[:log]).last(40).join) if r[:statuses].any? { |s, _| !s.zero? } }
    end
    totals[:failures].zero? && totals[:errors].zero? && totals[:skips].zero? && failed_units.empty?
  end

  # ── env plumbing ───────────────────────────────────────────────────────────

  # The DATABASE_URL's path segment names the database (postgres:///kquest_test).
  def db_name(url)
    name = URI.parse(url).path.to_s.delete_prefix("/")
    name.empty? ? abort(REFUSE_UNSET_DB) : name
  end

  # An EXPORTED value wins (the law: every Ruby command runs under the caller's
  # own exported REDIS_URL); .env.test is the fallback, matching dotenv's
  # no-override precedence. DATABASE_URL never passes through here — `run`
  # reads it from ENV only (the ruling above): .env.test names kquest_test,
  # the CLI's own database, which is never a clone template.
  def env_value(key, fallback)
    return ENV[key].to_s if ENV.key?(key) && !ENV[key].to_s.empty?

    line = File.readlines(".env.test").find { |l| l.start_with?("#{key}=") } if File.exist?(".env.test")
    return fallback unless line

    value = line.split("=", 2)[1].to_s.strip
    value.empty? ? fallback : value
  end

  def redis_url_with_db(uri, worker)
    free = (1..REDIS_DB_CAP).to_a - [uri.path.to_s.delete_prefix("/").to_i]
    uri.dup.tap { |u| u.path = "/#{free[worker - 1]}" }.to_s
  end

  def sh!(cmd, what)
    system(cmd, out: File::NULL) || abort("parallel provisioning failed (#{what}): #{cmd}")
  end
end
