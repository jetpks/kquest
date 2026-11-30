#!/usr/bin/env ruby
# frozen_string_literal: true

# The operator's post-landing seed-key check (I13 AC4): compare the config
# KEYS the seeds ship with the keys actually in a database, one read-only
# pass. NEVER a gate against dev — the dev form is
#   HANAMI_ENV=development bundle exec ruby script/seed_key_diff.rb
# (DATABASE_URL overrides the env's database).
#
# The seeds' key set is DERIVED, never hand-copied: a child process of this
# same file (selected by the SEED_KEY_DIFF_COLLECT env var, before any
# bundler/hanami boot) executes config/db/seeds.rb against a recording
# double — a fake Kquest::App whose datasets simulate an EMPTY database
# (every filtered read misses) — so the recorded inserts are exactly the
# rows a fresh `hanami db prepare` writes, and a seeds edit that adds or
# drops a key is reflected without touching this script. Any call shape the
# double does not model raises LOUDLY (SEED_KEY_DIFF_UNSUPPORTED, exit 2):
# never a silent mis-report.
#
# The target database is only ever READ (a select of each table's key
# column). Exit semantics:
#   0  SEED_KEY_DIFF_OK tool_config=<n> engine_config=<m>  (both sets agree)
#   1  SEED_KEY_DIFF_DRIFT missing=<a> extra=<b>           (one line per
#      drift: missing_in_db: <table>.<key> / extra_in_db: <table>.<key>)
#   2  SEED_KEY_DIFF_UNSUPPORTED (the seeds issued a call the double does
#      not model, or the child failed — the reason is on stderr)
#   64 bad usage (an unknown argument)
# `--help` prints this contract and exits 0.

USAGE = <<~USAGE
  usage: ruby script/seed_key_diff.rb [--help]

  Compares the seeded config keys with the keys in the target database.
  The seeds' key set is derived by EXECUTING config/db/seeds.rb against a
  recording double (a child process simulating an empty database), so a
  seeds edit that adds or drops a key is reflected without touching this
  script. The target database is the hanami env's database (HANAMI_ENV /
  DATABASE_URL); it is only ever read.

  Prints one line per drift — missing_in_db: <table>.<key> for a seeded
  key the db lacks, extra_in_db: <table>.<key> for a db key the seeds
  never ship — then:
    SEED_KEY_DIFF_OK tool_config=<n> engine_config=<m>  (exit 0)
    SEED_KEY_DIFF_DRIFT missing=<a> extra=<b>           (exit 1)
    SEED_KEY_DIFF_UNSUPPORTED                           (exit 2, loud)
USAGE

def usage_error
  warn USAGE
  exit 64
end

usage = ARGV.delete("--help") || ARGV.delete("-h")
usage_error if ARGV.any?
if usage
  puts USAGE
  exit 0
end

# --- the recording double (child phase: no bundler, no hanami, no db) ------
if ENV["SEED_KEY_DIFF_COLLECT"]
  require "json"

  # Records the keys the seeds INSERT into the compared tables. Deletes and
  # updates record nothing: the shipped key set is what a fresh prepare
  # inserts, and a delete-only key would otherwise be mis-reported as
  # missing forever. An update on a COMPARED table raises (a heal that
  # ships a key without inserting it is unmodelable — loud, never guessed).
  class SeedKeyDouble
    class UnsupportedCall < StandardError; end

    # Tables compared, each with its key column — adding a third (e.g. a
    # name-keyed profile table) is one line here, nothing else moves.
    KEY_COLUMNS = { "tool_config" => :key, "engine_config" => :key }.freeze

    attr_reader :keys

    def initialize
      @keys = Hash.new { |h, t| h[t] = [] }
    end

    def transaction
      yield
    end

    # The seeds resolve the gateway, then its connection.
    def connection
      self
    end

    def [](table)
      Dataset.new(self, table.to_s)
    end

    class Dataset
      def initialize(recorder, table)
        @recorder = recorder
        @table = table
      end

      # The empty-db simulation: every filtered read misses, so every
      # insert-if-absent branch takes its insert arm.
      def where(*_conditions)
        self
      end

      def first
        nil
      end

      def delete
        0
      end

      def update(*_changes)
        if SeedKeyDouble::KEY_COLUMNS.key?(@table)
          raise UnsupportedCall,
                "an update on a compared table (#{@table}) cannot be keyed by " \
                "the double — extend it loudly instead of guessing"
        end
        0 # a heal on an uncompared table (e.g. the model row) records nothing
      end

      def insert(row = {})
        key_col = SeedKeyDouble::KEY_COLUMNS[@table]
        return 0 if key_col.nil? # a table this script does not compare

        unless row.key?(key_col)
          raise UnsupportedCall,
                "an insert into #{@table} without the key column #{key_col.inspect}"
        end
        @recorder.keys[@table] << row.fetch(key_col)
        1
      end

      def method_missing(name, *)
        raise UnsupportedCall,
              "the seeds issued an unmodeled dataset call (#{@table}##{name})"
      end

      def respond_to_missing?(*)
        false
      end
    end
  end

  # The seeds file needs exactly one thing from the app: the connection.
  module Kquest
    module App
      DOUBLE = SeedKeyDouble.new

      def self.[](key)
        return DOUBLE if key == "db.gateway"

        raise SeedKeyDouble::UnsupportedCall,
              "the seeds resolved an unmodeled app component (#{key.inspect})"
      end
    end
  end

  begin
    load File.expand_path("../config/db/seeds.rb", __dir__)
  rescue SeedKeyDouble::UnsupportedCall => e
    warn "seed_key_diff: #{e.message}"
    exit 2
  end
  puts JSON.generate(Kquest::App::DOUBLE.keys.transform_values(&:sort))
  exit 0
end

# --- parent: boot the app, read the target, diff ---------------------------
require "bundler/setup"
require "hanami/prepare"
require "json"

# Run the child phase of this same file (stderr passes through, so an
# unmodeled seeds call explains itself before the loud marker).
out = IO.popen([{ "SEED_KEY_DIFF_COLLECT" => "1" }, RbConfig.ruby, __FILE__], "r") do |io|
  io.read
end
if !$?.success?
  warn "seed_key_diff: the seeds could not be executed against the recording " \
       "double (child rc=#{$?.exitstatus})"
  puts "SEED_KEY_DIFF_UNSUPPORTED"
  exit 2
end
begin
  seeded = JSON.parse(out)
rescue JSON::ParserError
  warn "seed_key_diff: the recording double produced unreadable output"
  puts "SEED_KEY_DIFF_UNSUPPORTED"
  exit 2
end
unless seeded.is_a?(Hash) && (%w[tool_config engine_config] - seeded.keys).empty?
  warn "seed_key_diff: the recording double did not report every compared table"
  puts "SEED_KEY_DIFF_UNSUPPORTED"
  exit 2
end

conn = Kquest::App["db.gateway"].connection
tables = { "tool_config" => :key, "engine_config" => :key }
in_db = {}
tables.each do |table, key_col|
  in_db[table] = conn[table.to_sym].select_map(key_col) # READ-ONLY by construction
end

missing = 0
extra = 0
tables.each_key do |table|
  (seeded.fetch(table) - in_db[table]).sort.each do |key|
    puts "missing_in_db: #{table}.#{key}"
    missing += 1
  end
  (in_db[table] - seeded.fetch(table)).sort.each do |key|
    puts "extra_in_db: #{table}.#{key}"
    extra += 1
  end
end

if missing.zero? && extra.zero?
  puts "SEED_KEY_DIFF_OK tool_config=#{seeded.fetch('tool_config').size} " \
       "engine_config=#{seeded.fetch('engine_config').size}"
  exit 0
end
puts "SEED_KEY_DIFF_DRIFT missing=#{missing} extra=#{extra}"
exit 1
