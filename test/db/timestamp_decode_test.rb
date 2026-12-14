# frozen_string_literal: true

require_relative "../test_helper"
require "time"

# The VALUE-EQUIVALENCE proof, frozen (I71 `timestamp-decoding`): every
# timestamp cell fetched from Postgres decodes through pg's native C
# decoders (app/db/pg_native_timestamps.rb — a per-connection results type
# map), and the decode law is BYTE-LEVEL equivalence with the landed
# conversion — `Sequel.database_to_application_timestamp(<the raw server
# text>)`, the exact old path applied to the exact string the old fetch
# received (the raw text via a `::text` cast, OID 25, unmapped by the type
# map). If a value's rendering differs anywhere, the DECODER is wrong, not
# the renderer — no reader, tool, or UI code compensates.
#
# The corpus is the record's FROZEN families (AD years unless named):
# sub-second precision (0/1/3/6 digits, the .999999/.000001 edges), offset
# variety (+00 literals, the server's own -07/-06 renderings, a stored
# +05:30 instant), epoch edges, ancient edges through the server's LMT
# -06:59:56 seconds-in-offset arm, DST edges, nils, and the 1114 family
# (the `plain` column AND `tsz AT TIME ZONE 'UTC'` projections). Two named
# divergences are MEASURED, not silent: (a) 'infinity'/'-infinity' — the
# old path RAISED Sequel::InvalidValue (the whole fetch died), the new path
# fetches successfully as the literal String (asserted by class here;
# unreachable in the app); (b) 1114 + BC-era text — the old path dropped
# the era, the C decoder decodes astronomically — EXCLUDED from the corpus
# (unreachable: no 1114 column, no AT TIME ZONE in app SQL, no BC data).
#
# The corpus table is planted and dropped by THIS test (a runtime
# CREATE/DROP pair — no schema file touched, guarded with IF EXISTS).
class TimestampDecodeTest < Minitest::Test
  # [id, timestamptz literal (or nil), timestamp literal (or nil)]
  CORPUS = [
    # (1) sub-second precision — 0 / 1 / 3 / 6 digits, the .999999/.000001 edges
    [1,  "'2024-06-15 12:00:00+00'",              "'2024-06-15 12:00:00'"],
    [2,  "'2024-06-15 12:00:00.5+00'",            "'2024-06-15 12:00:00.5'"],
    [3,  "'2024-06-15 12:00:00.123+00'",          "'2024-06-15 12:00:00.123'"],
    [4,  "'2024-06-15 12:00:00.123456+00'",       "'2024-06-15 12:00:00.123456'"],
    [5,  "'2024-06-15 12:00:00.999999+00'",       "'2024-06-15 12:00:00.999999'"],
    [6,  "'2024-06-15 12:00:00.000001+00'",       "'2024-06-15 12:00:00.000001'"],
    # (2) offset variety — +00 literals, the server's own -07/-06 renderings,
    #     a stored +05:30 instant
    [7,  "'2024-01-15 12:00:00-07'",              "'2024-01-15 12:00:00'"],
    [8,  "'2024-06-01 12:00:00-06'",              "'2024-06-01 12:00:00'"],
    [9,  "'2024-01-15 09:30:00+05:30'",           "'2024-01-15 09:30:00'"],
    # (3) epoch edges — the epoch, one µs before it, 2038, the Postgres max
    [10, "'1970-01-01 00:00:00+00'",              "'1970-01-01 00:00:00'"],
    [11, "'1969-12-31 23:59:59.999999+00'",       "'1969-12-31 23:59:59.999999'"],
    [12, "'2038-01-19 03:14:07+00'",              "'2038-01-19 03:14:07'"],
    [13, "'9999-12-31 23:59:59.999999+00'",       "'9999-12-31 23:59:59.999999'"],
    # (4) ancient edges — 0001 and 4713 BC, both rendered by the server
    #     through the LMT -06:59:56 seconds-in-offset arm. The BC row is
    #     EXCLUDED from the AT TIME ZONE projections (the named divergence
    #     (b) — the old law itself is inconsistent there; unreachable).
    [14, "'0001-01-01 00:00:00+00'",              nil],
    [15, "'4713-01-01 00:00:00+00 BC'",           nil],
    # (5) DST edges — a summer instant, a winter instant, the spring-forward
    #     boundary instant
    [16, "'2024-07-01 12:00:00+00'",              "'2024-07-01 12:00:00'"],
    [17, "'2024-12-01 12:00:00+00'",              "'2024-12-01 12:00:00'"],
    [18, "'2024-03-10 02:00:00+00'",              "'2024-03-10 02:30:00'"],
    # (6) nils — both columns
    [19, nil,                                     "'2024-06-15 12:00:00'"],
    [20, nil,                                     nil],
    # one leap-day row for the calendar arm
    [21, "'2024-02-29 12:00:00+00'",              "'2024-02-29 12:00:00'"]
  ].freeze
  BC_TSZ_ID = 15 # divergence (b): 1114 + BC-era text — excluded, never compared
  INF_ROWS = [[901, "infinity"], [902, "-infinity"]].freeze
  CORPUS_SQL = <<~SQL.freeze
    SELECT id, tsz, plain,
           tsz::text AS tsz_raw, plain::text AS plain_raw,
           (tsz AT TIME ZONE 'UTC') AS utc_proj,
           (tsz AT TIME ZONE 'UTC')::text AS utc_raw
    FROM ts_decode_corpus WHERE id < 900 ORDER BY id
  SQL

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  def setup
    conn.run("DROP TABLE IF EXISTS ts_decode_corpus")
    conn.run("CREATE TABLE ts_decode_corpus(id int primary key, tsz timestamptz, plain timestamp)")
    CORPUS.each do |(id, tsz, plain)|
      conn.run("INSERT INTO ts_decode_corpus VALUES (#{id}, #{tsz || "NULL"}, #{plain || "NULL"})")
    end
    INF_ROWS.each do |(id, literal)|
      conn.run("INSERT INTO ts_decode_corpus VALUES (#{id}, '#{literal}', NULL)")
    end
  end

  def teardown
    conn.run("DROP TABLE IF EXISTS ts_decode_corpus")
  end

  # The gate markers print ONLY from a fully green run of THIS FILE (the
  # Minitest.after_run idiom of test/slices/quest_console_index_test.rb:32) —
  # never from inside one test, never at the reporter's dot-order mercy.
  RUN_RESULTS = []

  Minitest.after_run do
    next unless !RUN_RESULTS.empty? && RUN_RESULTS.all?

    if DecodeMarker.cases >= 20
      puts "DECODE_OK cases=#{DecodeMarker.cases} raw_equal=#{DecodeMarker.raw_equal}"
    end
    puts "DECODE_INF_OK infinity=String minus_infinity=String" if DecodeMarker.infinity
    if DecodeMarker.count_cells == 50_000
      puts "DECODE_COUNT cells=#{DecodeMarker.count_cells} " \
           "time_parse=#{DecodeMarker.count_time_parse} " \
           "to_application_timestamp=#{DecodeMarker.count_to_application_timestamp}"
    end
    $stdout.flush
  end

  # Every corpus cell, fetched through the production path, EQUALS the old
  # law applied to the exact string the old path received — as the
  # nine-field canonical line AND field-by-field on the readers that format
  # timestamps (iso8601, iso8601(6), utc.iso8601, the footnote block's
  # strftime("%Y-%m-%d") date, getlocal).
  def test_every_corpus_cell_equals_the_old_law
    conn.fetch(CORPUS_SQL).each do |row|
      id = row[:id]
      compare(:tsz, row[:tsz], row[:tsz_raw], id)
      compare(:plain, row[:plain], row[:plain_raw], id)
      compare(:utc_proj, row[:utc_proj], row[:utc_raw], id) unless id == BC_TSZ_ID
    end
  end

  # The named divergence (a), asserted by class: the fetch SUCCEEDS through
  # the new path and returns the literal String — the old path raised
  # Sequel::InvalidValue ("no time information"), killing the whole fetch.
  def test_infinity_fetches_as_the_literal_string
    rows = conn.fetch("SELECT id, tsz FROM ts_decode_corpus WHERE id >= 900 ORDER BY id").to_a
    assert_equal %w[infinity -infinity], rows.map { |r| r[:tsz] }
    assert_instance_of String, rows[0][:tsz]
    assert_instance_of String, rows[1][:tsz]
    # the old law, on the same strings, for the record:
    assert_raises(Sequel::InvalidValue) { Sequel.database_to_application_timestamp("infinity") }
    assert_raises(Sequel::InvalidValue) { Sequel.database_to_application_timestamp("-infinity") }
    DecodeMarker.infinity = true
  end

  # The COUNT law — a count, not a vibe: over a gated 50,000-cell
  # timestamptz fetch through the production fetch path, the prepended
  # counters read ZERO — the hot path parses nothing in Ruby. The counters
  # reset immediately before the fetch and are read immediately after; the
  # old-law derivations above (which deliberately call Time.parse) never
  # touch this scope.
  def test_the_gated_50k_cell_fetch_parses_nothing_in_ruby
    DecodeCounters.reset
    rows = conn.fetch("SELECT now() AS t FROM generate_series(1, 50000)").to_a
    assert_equal 50_000, rows.size
    assert_equal 0, DecodeCounters.time_parse,
                 "the hot path must not parse timestamps in Ruby"
    assert_equal 0, DecodeCounters.to_application_timestamp,
                 "the per-value Sequel conversion must not run at all"
    DecodeMarker.count_cells = rows.size
    DecodeMarker.count_time_parse = DecodeCounters.time_parse
    DecodeMarker.count_to_application_timestamp = DecodeCounters.to_application_timestamp
  end

  private

  def compare(column, actual, raw, id)
    if raw.nil?
      # the fetch path's own nil short-circuit: a nil cell stays nil
      assert_nil actual, "id=#{id} #{column}: a nil cell must stay nil"
      DecodeMarker.count_case
      return
    end
    expected = Sequel.database_to_application_timestamp(raw)
    context = "id=#{id} #{column} raw=#{raw.inspect}"
    assert_equal canonical(expected), canonical(actual),
                 "canonical line (#{context})"
    assert_equal expected.iso8601, actual.iso8601, "iso8601 (#{context})"
    assert_equal expected.iso8601(6), actual.iso8601(6), "iso8601(6) (#{context})"
    assert_equal expected.utc.iso8601, actual.utc.iso8601, "utc.iso8601 (#{context})"
    assert_equal expected.strftime("%Y-%m-%d"), actual.strftime("%Y-%m-%d"),
                 "strftime %Y-%m-%d (#{context})"
    assert_equal expected.getlocal.iso8601(9), actual.getlocal.iso8601(9),
                 "getlocal.iso8601(9) (#{context})"
    DecodeMarker.count_case
  end

  # Grounds §G2's nine fields, byte-level.
  def canonical(value)
    return "nil" if value.nil?

    [value.class, value.tv_sec, value.tv_nsec, value.utc_offset, value.utc?,
     value.utc.iso8601(9), value.strftime("%Y-%m-%dT%H:%M:%S.%N%:z"),
     value.to_f, value.getlocal.iso8601(9)].join("|")
  end

  # The marker's measured values, accumulated only by green comparisons.
  module DecodeMarker
    class << self
      attr_accessor :cases, :raw_equal, :infinity,
                    :count_cells, :count_time_parse, :count_to_application_timestamp

      def count_case
        @cases += 1
        @raw_equal += 1
      end
    end
    self.cases = 0
    self.raw_equal = 0
    self.infinity = false
    self.count_cells = 0
    self.count_time_parse = 0
    self.count_to_application_timestamp = 0
  end

  # The prepended count-and-call-super counters, installed ONCE (at this
  # file's load — the file is required once per process). Scoped reads make
  # the count law order-independent: reset immediately before the gated
  # fetch, read immediately after.
  module DecodeCounters
    class << self
      attr_accessor :time_parse, :to_application_timestamp

      def reset
        @time_parse = 0
        @to_application_timestamp = 0
      end
    end

    module TimeParseCounter
      def parse(*args, **kwargs, &block)
        DecodeCounters.time_parse += 1
        super
      end
    end

    module ToApplicationTimestampCounter
      def to_application_timestamp(value)
        DecodeCounters.to_application_timestamp += 1
        super
      end
    end

    Time.singleton_class.prepend(TimeParseCounter)
    Sequel::Database.prepend(ToApplicationTimestampCounter)

    reset
  end
end
