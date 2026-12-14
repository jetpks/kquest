# frozen_string_literal: true

require "hanami/db/relation"
require "set"

module Kquest
  module DB
    # Every kquest relation's schema inferrer. The app reads Sequel datasets
    # directly (`Kquest::App["db.gateway"].connection`); the ROM relations
    # are the template's declared schema surface — pinned by the slice
    # tests, queried by nothing in production. Hanami's db provider loads
    # them in EVERY process at boot, and ROM's default inferrer reads the
    # catalog THREE times per relation to build one schema: the columns,
    # then the indexes, then the foreign keys — the last two only to mark
    # attributes with index/FK metadata no kquest code consults. This
    # inferrer keeps the column read (the attributes ARE the schema) and
    # skips the other two: ONE catalog statement per relation per process
    # (2026-12-07 dev boot: 39 relations × 18 processes → 702 statements
    # instead of 2,106). A relation that ever needs ROM's index/FK metadata
    # declares it in its schema block (`index :col`, `foreign_key :col`) —
    # the attribute-side arms below still honour declarations.
    class SchemaInferrer < ROM::SQL::Schema::Inferrer
      # The database-side index arm: nothing read, nothing marked.
      def indexes_from_database(*) = Set.new

      # The database-side foreign-key arm: nothing read, nothing marked.
      def foreign_keys_from_database(*) = Set.new
    end

    class Relation < Hanami::DB::Relation
      schema_inferrer SchemaInferrer.new.freeze
    end
  end
end
