# frozen_string_literal: true

require "sequel"
# Process-wide: flips Sequel.current -> Fiber.current before any Sequel.connect.
# Loaded by dry-system's ProviderRegistrar before the :db provider's #prepare runs.
# Injection point: hanami-2.3.2/lib/hanami/slice.rb:959 (loads this file)
# Connect happens at: hanami-2.3.2/lib/hanami/providers/db.rb:47 (prepare_gateways)
Sequel.extension :fiber_concurrency

# `Database#table_exists?` answers from the Database's PARSED schema when it
# has one — never the `SELECT NULL AS "nil" FROM <t> LIMIT 1` probe. Boot
# parses every relation's schema (ROM infers it from the catalog) and rom-sql
# then asks, per relation, whether the table it just read exists: 39
# relations × every process bin/dev boots (16 web workers + the launcher +
# the job worker) = 702 statements of pure re-reading at the 2026-12-07 dev
# boot. A table whose schema has not been parsed still gets the probe — same
# answer, one path shorter. Registered here, before any Sequel.connect: the
# extension rides every Database this process creates.
require_relative "../../app/db/schema_cached_table_exists"
Sequel::Database.register_extension(:kquest_schema_cached_table_exists,
                                    Kquest::DB::SchemaCachedTableExists)
Sequel::Database.extension :kquest_schema_cached_table_exists

# Postgres timestamp cells decode in C — pg's native text decoders through a
# per-connection results type map — never in Ruby per cell. Registered here,
# before any connect, so EVERY Sequel Database this process creates (the ROM
# gateway's, the BootGuard's short-lived connect, every future pool member)
# carries the map. The per-value `to_application_timestamp` procs for OIDs
# 1184/1114 are removed from the gateway Database at `after(:start)` — AFTER
# ROM's pg_array/pg_range registrations (which read those procs to build
# their timestamp array/range converters) and BEFORE any app fetch. Every
# other OID keeps Sequel's own procs. The decode law, the removal, and its
# proof live in the module (app/db/pg_native_timestamps.rb) and the corpus
# test (test/db/timestamp_decode_test.rb).
require_relative "../../app/db/pg_native_timestamps"
Sequel::Database.register_extension(:kquest_pg_native_timestamps,
                                    Kquest::DB::PgNativeTimestamps)
Sequel::Database.extension :kquest_pg_native_timestamps

module Kquest
  module DB
    # THE BOOT GUARD (I68 `router-cutover`, D8 / ledger L6): the code that knows no routing
    # table must never silently serve a database that still expects one. At app boot, ANY
    # migration file under config/db/migrate/ absent from `schema_migrations` refuses the
    # boot with a frozen text naming the repair — filenames only, no table-content probe,
    # no bypass switch. Placed BESIDE the boot-time database machinery this file already
    # registers (the schema-cached table_exists extension): it rides the :db provider's
    # `before(:start)` lifecycle callback — the step app boot runs and the `hanami db` CLI
    # does NOT: the CLI's db commands call `slice.prepare :db` ONLY (measured at
    # hanami-cli-3.0.0/lib/hanami/cli/commands/app/db/utils/database.rb:136,
    # Database#sequel_migrator / #migrator, and their source resolution reads `database_urls`
    # — finalize_config only, command.rb:134), so `hanami db migrate` still repairs the very
    # state the guard refuses. The hook is dry-system's own lifecycle callback
    # (dry-system-1.2.5/lib/dry/system/provider/source.rb — callbacks instance_eval on the
    # source before the start step's first ROM connection); a bare `start do … end` here
    # would CALL the lifecycle at registration time (measured: ProviderNotFoundError on
    # `:db_logging` — the block runs inside DB#initialize), and a `self.class.prepend`
    # never fires (dry-system instance-exec's the configure block on the SOURCE INSTANCE,
    # so `self.class` there is SourceDSL).
    module BootGuard
      MIGRATIONS_DIR = File.expand_path("../db/migrate", __dir__)

      # The refusal's own class — defined HERE because this file loads before any app
      # code (the provider registers at boot; Kquest::Engine is not loaded yet).
      Refusal = Class.new(StandardError)

      # THE FROZEN TEXT — names the one remedy (the migration), names the law's home.
      PENDING_MIGRATIONS_TEXT = "the database is behind the code: migration file(s) %s absent " \
                                "from schema_migrations — run `bundle exec hanami db migrate` first " \
                                "(the routing tables are retired in code; the routing law is " \
                                "lib/kquest/routing/**)"

      class << self
        # Refuse the boot when the code carries migrations the database has not applied.
        # One check per process (the app boots several provider starts through this hook —
        # one schema read is the point, several is waste); a fresh database (no
        # schema_migrations table at all) is the most-behind case and refuses.
        # `url:` is the provider source's own default-gateway URL (the callback's self is
        # the source — its config carries the resolved gateway after finalize_config).
        def refuse_unless_migrated!(url:)
          return if @checked

          @checked = true
          pending = migration_files - applied_migrations(url)
          return if pending.empty?

          raise Refusal, format(PENDING_MIGRATIONS_TEXT, pending.join(", "))
        end

        private

        def migration_files
          Dir.children(MIGRATIONS_DIR).grep(/\A\d.*\.rb\z/).sort
        end

        def applied_migrations(url)
          Sequel.connect(url) do |db|
            db[:schema_migrations].select_map(:filename)
          rescue Sequel::DatabaseError
            [] # no schema_migrations table: every migration is pending
          end
        end
      end
    end
  end
end

Hanami.app.configure_provider :db do
  config.gateway :default do |gw|
    gw.connection_options(max_connections: ENV.fetch("DB_POOL", "5").to_i)
  end

  # The guard rides the provider's `before(:start)` lifecycle callback — app boot runs it,
  # the db CLI does not (measured: the CLI's db commands call `slice.prepare :db` only —
  # hanami-cli-3.0.0/.../db/utils/database.rb:136 — and never run the provider's start step).
  before(:start) do
    finalize_config
    url = config.gateways[:default]&.database_url
    url = ENV.fetch("DATABASE_URL") if url.nil? || url.empty?
    Kquest::DB::BootGuard.refuse_unless_migrated!(url: url)
  end

  # The decode seam's second half: after ROM's gateway setup has taken its
  # own references (pg_array/pg_range read conversion_procs[1114]/[1184] to
  # register the timestamp array/range types — deleting earlier raises
  # `Sequel::Error: no conversion proc for :subtype_oid=>1114` at the
  # connect), drop the per-value Ruby timestamp conversion from the fetch
  # path. From here on, every timestamp cell the app fetches decodes in C
  # through the connection type map (app/db/pg_native_timestamps.rb).
  after(:start) do
    target["db.gateway"].connection.remove_ruby_per_value_procs!
  end
end
