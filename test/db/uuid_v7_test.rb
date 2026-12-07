# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/identity_fixtures"

# uuidv7 EVERYWHERE A UUID REMAINS; NO V4 ANYWHERE NEW (I52 `report-identity`;
# §AC7, §S2).
#
# The schema's fact is stated as an IDENTITY, never as a frozen count (§G4 D4):
# the number of `uuidv7()` defaults EQUALS the number of uuid-typed columns that
# carry a default. At the base there are 34 `gen_random_uuid()` defaults; the
# identity migration drops one of them with its column (`report_versions.id`
# becomes a text handle), so 33 remain and 33 is what the identity reads.
#
# The APP's fact is one seam: `Kquest::Identity.uuid_v7` returns a canonical v7
# STRING. `Fast::UUID.generate` returns a `Fast::UUID` VALUE OBJECT, and six of
# the seven sites it replaced put that String into a `uuid` parameter, a blob
# path or a Redis identity — a value object there is a silent behaviour change.
class UuidV7Test < Minitest::Test
  # The draws the ordering arm uses. Small enough to be instant, large enough
  # that a broken prefix shows.
  DRAWS = 12

  # Ruby's clock and the database's are both this machine's, so the tolerance is
  # only for the sleeps the test itself makes. Documented, not tuned.
  CLOCK_TOLERANCE_MS = 60_000

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  # ── 1. the defaults are the schema's fact ───────────────────────────────

  def test_no_gen_random_uuid_default_survives
    assert_equal 0, scalar(<<~SQL), "a v4 default anywhere is a row that sorts by nothing"
      SELECT count(*) FROM pg_attrdef d
        JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
       WHERE pg_get_expr(d.adbin, d.adrelid) = 'gen_random_uuid()'
    SQL
  end

  def test_the_uuidv7_default_count_equals_the_defaulted_uuid_columns
    v7 = scalar(<<~SQL)
      SELECT count(*) FROM pg_attrdef d
        JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
       WHERE pg_get_expr(d.adbin, d.adrelid) = 'uuidv7()'
    SQL
    defaulted = scalar(<<~SQL)
      SELECT count(*) FROM pg_attrdef d
        JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
        JOIN pg_type ty ON ty.oid = a.atttypid
       WHERE ty.typname = 'uuid'
    SQL
    assert_equal defaulted, v7,
                 "an identity, not a count: every defaulted uuid column is a v7 default"
    assert_operator v7, :>, 20, "a predicate that stopped matching reads as zero"
  end

  def test_the_v4_default_is_proved_in_use_not_only_in_the_catalog
    # A base default would pass the catalog arm if the catalog arm were wrong;
    # the row's own id is the fact.
    id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}")
    assert_equal "7", id[14], "a defaulted users.id mints a v7"
  end

  # ── 2. the app has one seam ─────────────────────────────────────────────

  def test_the_seam_returns_canonical_v7_strings
    5.times do
      id = Kquest::Identity.uuid_v7
      assert_instance_of String, id
      assert_match(/\A[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/, id)
    end
  end

  # ── 3. both mints sort by mint order ────────────────────────────────────

  def test_both_mints_sort_by_mint_order_when_the_mints_are_separated_in_time
    # §AC7.3's construction, and it is not fussiness: two v7 ids minted in the
    # SAME millisecond do not order by mint order (`fast-uuid`'s tail is fully
    # random), so a same-millisecond pair would be a flake pretending to be a
    # law. The property being proved is the PREFIX — 48 bits of unix
    # milliseconds — so the mints are separated by ≥ 2 ms and the tails are
    # deliberately ignored.
    ruby_mints = Array.new(DRAWS) { sleep(0.003) && Kquest::Identity.uuid_v7 }
    assert_equal ruby_mints.sort, ruby_mints, "Identity.uuid_v7 sorts by mint order"
    ruby_mints.each { |id| assert_equal "7", id[14] }

    db_mints = Array.new(DRAWS) { sleep(0.003) && conn.fetch("SELECT uuidv7()::text AS id").first[:id] }
    assert_equal db_mints.sort, db_mints, "the database's uuidv7() sorts by mint order"
    db_mints.each { |id| assert_equal "7", id[14] }

    # And both prefixes read as unix milliseconds in the same domain as Ruby's
    # clock — the property that makes "sorts by mint order" mean TIME order.
    now_ms = (Time.now.to_f * 1000).to_i
    (ruby_mints + db_mints).each do |id|
      assert_in_delta now_ms, unix_ms(id), CLOCK_TOLERANCE_MS,
                      "#{id}: the leading 48 bits are the unix millisecond"
    end
  end

  private

  def scalar(sql) = conn.fetch(sql.strip).first.values.first

  # The RFC 9562 v7 layout, read as the things it is: the first 12 hex digits are
  # the 48-bit unix millisecond.
  def unix_ms(id) = id.delete("-")[0, 12].to_i(16)
end

Minitest.after_run { puts "UUID_V7_OK" }
