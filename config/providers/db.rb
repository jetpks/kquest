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

Hanami.app.configure_provider :db do
  config.gateway :default do |gw|
    gw.connection_options(max_connections: ENV.fetch("DB_POOL", "5").to_i)
  end
end
