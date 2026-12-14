# frozen_string_literal: true

# NO NEW v4 UUID, EVER (I52 `report-identity`; plan-20261127-v3-arc-2 ENTRY 3,
# §S2; note-20261207T0414Z §2.9's UUIDv7 paragraph).
#
# The base mints every uuid PK with `gen_random_uuid()` — v4, whose bits carry
# no order at all, so "which of these two rows came first" is a question the
# schema cannot answer and every listing re-answers with a `created_at` tie. The
# note rules the v7 default because a v7's leading 48 bits ARE the unix
# millisecond: a row's identity sorts by mint order, and a rebuild of a derived
# row lands in the same place (BRIEF §6 L17 — anything derivable is
# rebuildable, so an identity column should be derivable from the clock).
#
# PostgreSQL 18.7 has `uuidv7()` natively (measured: `select uuidv7()` →
# `01a24fa4-8a1d-73a7-…`, version nibble 7, leading 48 bits reading as unix
# milliseconds). No extension, no pgcrypto, no app change.
#
# THE ENUMERATION IS THE CATALOG'S, NOT A HAND LIST. §S2 is explicit and this
# migration obeys it: read every `pg_attrdef` whose expression is exactly
# `gen_random_uuid()`, rewrite each, then RE-READ and assert the set is empty.
# A hand list rots the first time a table is added; an enumeration that stops
# matching reads as zero and looks like success, which is why the assertion is
# `count = 0` against the same predicate and not a count of rows changed.
#
# THE IDENTITY MIGRATION (20261211100000) DROPS ONE OF THESE DEFAULTS BACK OFF:
# `report_versions.id` becomes a text handle and can carry no uuid default, so
# of the base's 34 `gen_random_uuid()` defaults 33 become `uuidv7()` and the
# 34th disappears with its type. §AC7 therefore states the law as an IDENTITY —
# the number of `uuidv7()` defaults EQUALS the number of uuid-typed columns that
# carry a default — never as a frozen 33 or 34.
#
# THE `down` IS HARMLESS AND DOES NOT REFUSE. No handle, no name and no address
# depends on a v7 default: it is a mint strategy, not a stored fact, so the
# rollback restores `gen_random_uuid()` and nothing else. (The identity
# migration's `down` is the one that must refuse — a name cannot be un-minted.)
#
# PROVENANCE: BRIEF §6 L17 (derived identity is rebuildable; a listing surface
# has principled ordering); notes/note-20261207T0414Z-arc-2-briefing-co-editing.md
# §2.9 (the handle grammar and the v7 paragraph); notes/plan-20261127-v3-arc-2
# ENTRY 3 §S2/§AC7; `config/db/migrate/20261210090000_session_purpose.rb` (the
# house style: raw SQL, an honest `down`, the ruling named above the DDL).
#
# `config/db/structure.sql` is the dump of `hanami db prepare` FROM AN EMPTY
# database; this migration moves it once and it is a fixed point afterwards.
# The enumerations live in a NAMED module, fully qualified at every use: a
# constant assigned inside Sequel's migration block lands in the block's
# lexical scope (the file's top level), so a bare `V4_DEFAULTS` there would be
# an `Object` constant — one namespace collision away from a migration that
# reads the wrong table list. `||=` because Sequel `load`s a migration file
# twice per run (version resolution, then apply) and a plain assignment warns
# "already initialized constant" on every prepare.
module KquestUuidV7Defaults
  # The ONE predicate both arms and the assertion read — a hand list and this
  # enumeration cannot disagree, because there is only one of them.
  V4_DEFAULTS ||= <<~'SQL'
    SELECT c.relname AS relname, a.attname AS attname
      FROM pg_attrdef d
      JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
      JOIN pg_class c ON c.oid = a.attrelid
     WHERE pg_get_expr(d.adbin, d.adrelid) = 'gen_random_uuid()'
     ORDER BY c.relname, a.attname
  SQL

  V7_DEFAULTS ||= <<~'SQL'
    SELECT c.relname AS relname, a.attname AS attname
      FROM pg_attrdef d
      JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
      JOIN pg_class c ON c.oid = a.attrelid
     WHERE pg_get_expr(d.adbin, d.adrelid) = 'uuidv7()'
     ORDER BY c.relname, a.attname
  SQL
end

Sequel.migration do
  up do
    targets = fetch(KquestUuidV7Defaults::V4_DEFAULTS).all
    targets.each do |row|
      run "ALTER TABLE #{quote_identifier(row[:relname])} " \
          "ALTER COLUMN #{quote_identifier(row[:attname])} SET DEFAULT uuidv7()"
    end

    leftover = fetch(KquestUuidV7Defaults::V4_DEFAULTS).all
    unless leftover.empty?
      raise "UUID-V7-DEFAULTS-INCOMPLETE: #{leftover.size} gen_random_uuid() default(s) survived " \
            "the rewrite (#{leftover.map { |r| "#{r[:relname]}.#{r[:attname]}" }.join(', ')}) — " \
            "an enumeration that stops matching reads as success; refusing"
    end
  end

  down do
    fetch(KquestUuidV7Defaults::V7_DEFAULTS).all.each do |row|
      run "ALTER TABLE #{quote_identifier(row[:relname])} " \
          "ALTER COLUMN #{quote_identifier(row[:attname])} SET DEFAULT gen_random_uuid()"
    end
  end
end
