# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"

# A REPORT VERSION'S NAME IS ITS ID (I52 `report-identity`; §AC1). One
# migration (`20261211100000_report_identity_handles.rb`) makes
# `report_versions.id` the `kq:` handle component instead of a uuid.
#
# THE LAW THIS FILE KEEPS: every fact is read from the CATALOG — the type and
# the COLLATION from `pg_attribute`/`pg_collation`, every CHECK body from
# `pg_get_constraintdef`, the functional index from `pg_indexes` — and then
# exercised with a direct INSERT. Never read back out of the migration's own
# text, which a migration could always agree with itself about.
#
# `information_schema` holds NO `handle` column on `report_versions`, and that
# assertion is the point of the entry, not a detail: a lane that added a
# `handle` BESIDE the id would have two identities again, which is the thing
# this entry kills (§S0).
class ReportIdentitySchemaTest < Minitest::Test
  include ToolRig

  BASE_BODY_KEY = "reports/9f1c0e7a-2b3d-4c5e-8f90-1a2b3c4d5e6f/v1.md".freeze

  def setup
    mint
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
  end

  # ── the catalog ─────────────────────────────────────────────────────────

  def test_the_id_is_text_in_the_c_collation
    assert_equal "text", column_type("report_versions", "id")
    assert_equal "C", column_collation("report_versions", "id"),
                 "§2.9 measured this database's text order as `a A b B c C`, not byte order — " \
                 "every handle column is COLLATE \"C\""
  end

  def test_the_id_check_is_the_handle_grammar
    assert_equal "CHECK ((id ~ '^report-[1-9A-HJ-NP-Za-km-z]{10}$'::text))",
                 constraint_def("ck_report_versions_id")
  end

  def test_the_body_key_check_names_the_quest_layout_and_not_the_uuid_one
    body = constraint_def("ck_report_versions_body_key")
    assert_includes body, "reports/quest-"
    refute_includes body, "0-9a-f-{36}", "the base's uuid-shaped key must not survive the rewrite"
  end

  def test_a_report_version_has_no_second_identity
    assert_equal 0,
                 conn.fetch("SELECT count(*) AS n FROM information_schema.columns " \
                            "WHERE table_name = 'report_versions' AND column_name = 'handle'").first[:n]
  end

  def test_the_case_law_index_exists_by_name
    assert_equal "CREATE UNIQUE INDEX uq_report_versions_id_lower ON public.report_versions " \
                 "USING btree (lower(id))",
                 conn.fetch("SELECT indexdef FROM pg_indexes WHERE indexname = ?",
                            "uq_report_versions_id_lower").first&.fetch(:indexdef)
  end

  def test_the_composite_unique_target_survives_as_an_exact_column_constraint
    # The functional index CANNOT be a foreign-key target, so the composite FK
    # keeps an exact-column unique constraint of its own (§S3's "law, not style").
    assert_equal "UNIQUE (id, quest_id)", constraint_def("uq_report_versions_id_quest")
  end

  def test_the_citation_column_follows_and_the_composite_fk_is_present
    assert_equal "text", column_type("report_citations", "report_version_id")
    assert_equal "C", column_collation("report_citations", "report_version_id")
    assert_equal "FOREIGN KEY (report_version_id, quest_id) REFERENCES report_versions(id, quest_id)",
                 constraint_def("fk_report_citations_report")
  end

  # ── the CHECKs, exercised ───────────────────────────────────────────────

  def test_a_well_formed_handle_is_what_the_column_admits
    handle = IdentityFixtures.handle(:report)
    version(id: handle)
    assert_equal handle, conn[:report_versions].where(id: handle).get(:id)
  end

  def test_a_malformed_handle_is_refused_by_the_check
    # The body key is minted from a GOOD handle on purpose: otherwise the bad id
    # poisons the derived key and the body-key CHECK fires first, measuring the
    # wrong constraint. This arm isolates `ck_report_versions_id`.
    key = IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                         report_handle: IdentityFixtures.handle(:report), version_seq: 1)
    # §AC1's three arms: one character short, a character outside base58 (0, O,
    # I, l), and another TYPE's handle.
    ["report-2NEpo7sxT", "report-2NEpo7sxT0", "report-2NEpo7sxTO",
     "report-2NEpo7sxlq", "report-2NEpo7sxTI", "quest-2NEpo7sxTq"].each do |bad|
      error = assert_raises(Sequel::CheckConstraintViolation, "#{bad.inspect} must be refused") do
        conn.transaction { version(id: bad, body_blob_key: key) }
      end
      assert_match(/ck_report_versions_id/, error.message, "#{bad.inspect} fails the ID check")
    end
  end

  def test_the_base_uuid_body_key_is_refused_and_the_new_shape_is_admitted
    handle = IdentityFixtures.handle(:report)
    error = assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction { version(id: handle, body_blob_key: BASE_BODY_KEY) }
    end
    assert_match(/ck_report_versions_body_key/, error.message)

    version(id: handle, body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                                                      report_handle: handle, version_seq: 1))
  end

  def test_the_sequence_field_widens_past_three_digits
    # §G4 D8: the format is zero-padded to AT LEAST three, so a quest past 999
    # versions is not an insert error nobody scheduled.
    quest_handle = conn[:quests].where(id: @quest_id).get(:handle)
    handle = IdentityFixtures.handle(:report)
    key = Kquest::BlobUploader.location_for(:report, quest_handle: quest_handle,
                                                     report_handle: handle, version_seq: 1000)
    assert_equal "reports/#{quest_handle}/v1000-#{handle}.md", key
    version(id: handle, version_seq: 1000, body_blob_key: key)
  end

  private

  def column_type(table, name)
    conn.fetch("SELECT format_type(a.atttypid, NULL) AS t FROM pg_attribute a " \
               "WHERE a.attrelid = ?::regclass AND a.attname = ?", table, name).first&.fetch(:t)
  end

  def column_collation(table, name)
    conn.fetch("SELECT c.collname AS c FROM pg_attribute a " \
               "JOIN pg_collation c ON c.oid = a.attcollation " \
               "WHERE a.attrelid = ?::regclass AND a.attname = ?", table, name).first&.fetch(:c)
  end

  def constraint_def(name)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
               name).first&.fetch(:def)
  end

  # A report version in the rig's quest — the landed FK shape (a synthesis phase
  # and a session row), with the identity supplied by the fixture helper.
  def version(id: nil, version_seq: 1, body_blob_key: nil)
    handle = id || IdentityFixtures.handle(:report)
    session_id = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                               phase_id: @phase_id)
    conn[:report_versions].insert(
      id: handle, user_id: @user_id, quest_id: @quest_id, version_seq: version_seq,
      synthesis_phase_id: @phase_id, created_session_id: session_id, model: "test-model",
      body_blob_key: body_blob_key ||
                     IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                                     report_handle: handle, version_seq: version_seq),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64
    )
    handle
  end
end

Minitest.after_run { puts "REPORT_IDENTITY_SCHEMA_OK" }
