# frozen_string_literal: true

module Kquest
  module DB
    # `Database#table_exists?` answers TRUE for a table whose schema this
    # process has already parsed — the parse (`Database#schema`) raises on a
    # missing table, so a cached schema IS an existing table — and falls back
    # to Sequel's own probe (`SELECT NULL AS "nil" FROM <t> LIMIT 1` in a
    # savepoint) for anything it has not parsed. The same law Sequel's
    # columns_introspection applies to `Dataset#columns`: never re-read what
    # the process just read.
    #
    # Why it exists: rom-sql checks existence once per relation immediately
    # after inferring that relation's schema from the catalog
    # (`rom/sql/relation.rb`, the `configuration.relations.schema.set` hook:
    # `if db.table_exists?(table) then select(*schema.qualified_projection)`).
    # Hanami's db provider loads every relation in every process at boot, so
    # at the 2026-12-07 dev boot that was 39 relations × 18 processes (16 web
    # workers + the launcher + the job worker) = 702 statements asking the
    # catalog whether tables it had just read exist. Registered process-wide
    # in config/providers/db.rb, before any connect.
    module SchemaCachedTableExists
      def table_exists?(name)
        # The literal renders under Sequel's own lock — take the lock for the
        # hash read alone, never around the render.
        key = schema_utility_dataset.literal(name)
        schemas = Sequel.synchronize { @schemas }
        return true if schemas && Sequel.synchronize { schemas[key] }

        super
      end
    end
  end
end
