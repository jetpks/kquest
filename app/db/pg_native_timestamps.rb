# frozen_string_literal: true

require "pg"

module Kquest
  module DB
    # Postgres timestamp cells decode in C (I71 `timestamp-decoding`, the
    # finding's fix 4): every connection this process creates carries a
    # `PG::TypeMapByOid` results type map, so `PG::Result#getvalue` returns
    # the decoded `Time` straight from pg's native text decoders — ZERO Ruby
    # per cell. Sequel's own path (`Database#to_application_timestamp` →
    # `Time.parse` → stdlib `force_zone!` → `Time#localtime`) ran once per
    # fetched timestamp cell and re-opened tzdata per parse in a freshly
    # forked worker (~17× slower than warm — the dev fork tax behind the
    # console page). The write path (literalization, typecasting) is
    # UNTOUCHED; every OTHER OID keeps Sequel's own conversion procs.
    #
    # The decode law is VALUE EQUIVALENCE, byte-level: the decoders' flags
    # below reproduce the landed semantics, measured (the old path's
    # `Sequel.database_to_application_timestamp` over the same server text —
    # the shipped corpus test and the probe's archived canonical lines are
    # the proof; `test/db/timestamp_decode_test.rb`):
    #
    #   OID 1184 (timestamptz) — DEFAULT flags. The text always carries the
    #     server's rendered offset (`DateStyle=ISO`, which Sequel SETs per
    #     connection), and the tz-given fast path ignores the DB/APP flags:
    #     the Time lands in the server's rendered offset, exactly what
    #     `Time.parse` produced. (The LMT `-06:59:56` seconds-in-offset arm
    #     for ancient instants rides the same text.)
    #   OID 1114 (timestamp) — `TIMESTAMP_DB_LOCAL | TIMESTAMP_APP_LOCAL`,
    #     i.e. parse the bare text process-local: `Time.parse`'s exact
    #     interpretation of offset-less text.
    #
    # One named divergence, measured and asserted by class in the corpus
    # test: `'infinity'`/`'-infinity'` used to RAISE `Sequel::InvalidValue`
    # through the old path (the whole fetch died); pg's decoder falls
    # through to the literal String. Unreachable in the app (no infinity is
    # ever stored), and a fetch that succeeds beats one that dies.
    #
    # WHY the per-value procs are removed by `remove_ruby_per_value_procs!`
    # and not at extension load: rom-sql's gateway setup extends the
    # Database with pg_array/pg_range AFTER `Database#initialize`, and those
    # registrations READ `conversion_procs[1114]`/`[1184]` to build their
    # timestamp array/range element converters (measured: deleting at
    # extension load raises `Sequel::Error: no conversion proc for
    # :subtype_oid=>1114` at the gateway connect). config/providers/db.rb
    # calls the removal from the provider's `after(:start)` — after ROM's
    # registrations hold their own proc references, before any app fetch.
    # The removal is the "type_proc nil for those OIDs" seam: with the procs
    # gone, `yield_hash_rows` passes the C-decoded value straight through.
    module PgNativeTimestamps
      TIMESTAMPTZ_OID = 1184
      TIMESTAMP_OID = 1114

      # The results type map, built once — coders are immutable, the map is
      # shared read-only by every connection in the process.
      TYPE_MAP = PG::TypeMapByOid.new.tap do |map|
        map.add_coder(PG::TextDecoder::Timestamp.new(oid: TIMESTAMPTZ_OID))
        map.add_coder(PG::TextDecoder::Timestamp.new(
                        oid: TIMESTAMP_OID,
                        flags: PG::Coder::TIMESTAMP_DB_LOCAL | PG::Coder::TIMESTAMP_APP_LOCAL))
      end

      # Remove the Database's per-value Ruby conversion procs for the two
      # timestamp OIDs, so the fetch path's `type_proc` is nil for them and
      # the C-decoded value passes through with zero Ruby per cell. Idempotent
      # (the extension is applied to every Database the process creates; the
      # gateway's removal is called once from the provider's `after(:start)`).
      # A non-postgres Database (none exists in this app) has no such procs
      # and is left exactly as it was.
      def remove_ruby_per_value_procs!
        return unless respond_to?(:conversion_procs, true)

        procs = conversion_procs
        procs.delete(TIMESTAMPTZ_OID)
        procs.delete(TIMESTAMP_OID)
        nil
      end

      private

      # Every connection this Database creates carries the type map — set
      # here, at creation, so results from ANY statement (dataset fetch,
      # prepared statement, cursor page, migration query) decode natively.
      # A driver without results type maps (none exists here) is left raw.
      def connect(server)
        conn = super
        conn.type_map_for_results = TYPE_MAP if conn.respond_to?(:type_map_for_results=)
        conn
      end
    end
  end
end
