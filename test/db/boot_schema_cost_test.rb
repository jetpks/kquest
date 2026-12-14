# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/statement_counter"

# The boot schema law (the 2026-12-07 dev-log triage): Hanami's db provider
# loads every relation in EVERY process at boot (16 web workers + the
# launcher + the job worker under bin/dev), so the per-relation schema cost
# is a per-PROCESS cost. ROM's default read the catalog three times per
# relation — columns, then indexes, then foreign keys — and rom-sql then
# asked, per relation, whether the table it had just read existed: 39
# relations × 18 processes × 4 = 2,808 statements in the first second of
# the dev boot, 99 % of them re-reading what the process already knew. This
# class pins the trimmed shape: the column read alone, and existence from
# the parsed schema.
class BootSchemaCostTest < Minitest::Test
  CATALOG = /"pg_attribute"|"pg_index"|"pg_constraint"|information_schema/

  def conn = Kquest::App["db.gateway"].connection

  def gateway = Kquest::App["db.gateway"]

  def corpus_slice
    Kquest::App.slices.to_a.find { |s| s.slice_name.to_s == "corpus" }
  end

  # ONE catalog read per relation: the columns (the attributes ARE the
  # schema). ROM's index and foreign-key arms read nothing — at most the one
  # column read appears, and zero when Sequel already has that table parsed.
  # Under ROM's default inferrer this is three reads, every time (indexes and
  # FKs are never cached).
  def test_a_relations_schema_is_inferred_with_the_column_read_alone
    inferrer = Kquest::DB::Relation.schema_inferrer.with(enabled: true)
    schema = ROM::SQL::Schema.define(ROM::Relation::Name[:report_baselines])

    result, statements = StatementCounter.around(conn) { inferrer.(schema, gateway) }

    catalog_reads = statements.count { |sql| sql.match?(CATALOG) }
    assert_operator catalog_reads, :<=, 1,
                    "one catalog read per relation at most (zero when the table is already parsed):\n#{statements.join("\n")}"
    assert_empty statements.grep(/indisunique|"co"\."conname"/),
                 "indexes and foreign keys are not read from the catalog"
    assert_includes result[:attributes].map(&:name), :quest_id,
                    "the column read still builds the attributes"
    assert_empty result[:indexes]
    assert_empty result[:foreign_keys]
  end

  # The loaded relations carry what the inferrer gave them: attributes, no
  # index/FK metadata — `chunks` has three indexes and two foreign keys in
  # the migrated schema, so an inferrer reading the catalog would show them.
  def test_the_loaded_relations_carry_attributes_but_no_inferred_index_or_fk_metadata
    relation = corpus_slice["db.rom"].relations[:chunks]

    names = relation.schema.attributes.map(&:name)
    assert_includes names, :source_id
    assert_includes names, :strategy_id
    assert_empty relation.schema.indexes
    assert_empty relation.schema.foreign_keys
  end

  # `table_exists?` on a parsed table is the parsed schema — no statement.
  # This is rom-sql's own per-relation question (its `configuration.relations.
  # schema.set` hook asks it right after the inference), so the parsed set is
  # exactly the set it asks about.
  def test_table_exists_on_a_parsed_table_is_the_parsed_schema_not_a_probe
    %i[users report_citations].each do |table|
      conn.schema(table)
      exists, statements = StatementCounter.around(conn) { conn.table_exists?(table) }

      assert exists, "#{table} exists"
      assert_empty statements, "#{table}: existence re-read the database"
    end
  end

  # Anything not parsed keeps Sequel's own answer — an existing table probes
  # TRUE, a missing table probes FALSE (the DatabaseError is Sequel's own
  # rescue) — so the extension narrows nothing it did not parse.
  def test_table_exists_on_an_unparsed_table_keeps_sequels_probe
    exists, statements = StatementCounter.around(conn) { conn.table_exists?(:schema_migrations) }
    assert exists
    refute_empty statements, "an unparsed table is probed"

    missing, = StatementCounter.around(conn) { conn.table_exists?(:kquest_no_such_table_test_probe) }
    refute missing
  end

  # The extension rides the gateway's own Database (it is registered process-
  # wide before any connect), not a connection opted in by hand.
  def test_the_table_exists_extension_is_loaded_on_the_gateway_database
    assert_includes conn.singleton_class.ancestors, Kquest::DB::SchemaCachedTableExists
  end
end
