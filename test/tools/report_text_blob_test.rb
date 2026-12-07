# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"
require "stringio"
require "tmpdir"
require "fileutils"
require "digest"
require "shrine/storage/file_system"

# The report text-blob encoding rig (I13, contract item G): every `:report`
# read is UTF-8 at the seam through the ONE canonical reader
# (Kquest::Pipeline::ReadReport), the silent-wipe rescue is narrowed to the
# missing-blob class, and BYTE payloads stay BINARY. The suite's default
# Memory store masks the defect (it hands back the stored string with its
# original encoding), so EVERY case here runs through the REAL
# Shrine::Storage::FileSystem store: Kquest::BlobUploader.storages[:store]
# is swapped for the test's duration and restored in teardown — the
# SUBCLASS's own hash (Shrine.storages is a different object; swapping it
# reaches nothing). Under the file-system store a raw uploader read is
# ASCII-8BIT — the exact bytes the 2026-11-30 shakedown found at the two
# seams. No skip marking: every case runs.
class ReportTextBlobTest < Minitest::Test
  include ToolRig

  SECTION_BODY = "Séction — “quoted” ✓ the non-ASCII body"

  # A non-missing read-failure double: a storage whose open raises a
  # StandardError that is NOT Shrine::FileNotFound (the ONLY class
  # report_draft#read_body swallows). Everything else must be loud.
  class OfflineStorage
    def open(_id, **)
      raise Shrine::Error, "storage offline"
    end
  end

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @tool = build_tool("report_draft")
    @previous_store = Kquest::BlobUploader.storages[:store]
    @store_dir = Dir.mktmpdir("kquest-report-blob-rig")
    Kquest::BlobUploader.storages[:store] = Shrine::Storage::FileSystem.new(@store_dir)
  end

  def teardown
    Kquest::BlobUploader.storages[:store] = @previous_store if @previous_store
    FileUtils.remove_entry(@store_dir) if @store_dir && Dir.exist?(@store_dir)
    super
  end

  # ── (1) draft merge, non-ASCII on both sides ──────────────────────────

  def test_draft_merge_with_non_ascii_on_both_sides_stays_byte_true
    execute_tool(@tool, section: "trouvailles/un", body: SECTION_BODY)
    execute_tool(@tool, section: "trouvailles/deux", body: SECTION_BODY)

    version = conn[:report_versions].where(quest_id: @quest_id).first
    raw = stored_blob(version.fetch(:id))
    expected = "\n## trouvailles/un\n#{SECTION_BODY}\n\n## trouvailles/deux\n#{SECTION_BODY}"

    # The store is REALLY the file-system one: the raw read is BINARY.
    assert_equal Encoding::ASCII_8BIT, raw.encoding,
                 "the raw uploader read is ASCII-8BIT under the FileSystem store"
    assert_equal expected.b, raw,
                 "the stored bytes equal the expected merged UTF-8 bytes"
    assert_equal Digest::SHA256.hexdigest(expected), version[:body_sha256],
                 "body_sha256 pins the merged bytes"

    text = raw.dup.force_encoding(Encoding::UTF_8)
    assert text.valid_encoding?
    assert_includes text, "## trouvailles/un"
    assert_includes text, "## trouvailles/deux", "both sections present"
  end

  # ── (2) the bind footnote merge over a non-ASCII body + title ─────────

  def test_bind_footnote_merge_over_non_ascii_body_and_title
    execute_tool(@tool, section: "findings/one",
                 body: "the bound body cites the staged source[^1] — Séction ✓")
    mint_source(snapshot: "snapshot bytes", title: "La Dépêche — l'Originale ✓")

    bind = build_tool("report_bind")
    answer = execute_tool(bind)

    assert_match(
      /\Areport_bind: version 1 bound — citations=1 ordinals dense footnote block rendered standing=true\z/,
      answer, "the frozen success line"
    )
    version = conn[:report_versions].where(quest_id: @quest_id).first
    assert version[:standing]
    refute_nil version[:bound_at]

    text = stored_blob(version.fetch(:id)).dup.force_encoding(Encoding::UTF_8)
    assert text.valid_encoding?, "the bound blob is valid UTF-8"
    assert_match(/\[\^1\]: kb:src:\S+ — La Dépêche — l'Originale ✓, /, text,
                 "the footnote block renders the non-ASCII title")
    assert_match(/fetched \d{4}-\d{2}-\d{2}\z/, text,
                 "the bound blob ENDS with the footnote block")
  end

  # ── (3) the first write + the missing class propagates ────────────────

  def test_first_write_swallows_only_the_missing_blob_class
    # A version ROW with no blob yet (the pre-first-write state): the
    # draft's read hits the absent blob and the tool proceeds to the FIRST
    # write — Shrine::FileNotFound → "" is the ONLY swallowed class.
    vid = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: vid, user_id: @user_id, quest_id: @quest_id, version_seq: 1,
      synthesis_phase_id: @session[:phase_id], created_session_id: @session[:id],
      model: "test-model", body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id, report_handle: vid, version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest(""), quest_fingerprint: "a" * 64
    )

    answer = execute_tool(@tool, section: "findings/premiere", body: SECTION_BODY)

    assert_includes answer, "findings/premiere", "the first write succeeds"
    version = conn[:report_versions].where(id: vid).first
    assert_equal Digest::SHA256.hexdigest("\n## findings/premiere\n#{SECTION_BODY}"),
                 version[:body_sha256]

    # The reader NEVER swallows the missing blob: a version ROW whose body was
    # never stored raises `Shrine::FileNotFound` straight out (the door's
    # existing missing-blob class — I52's rewrite leaves pre-E3 objects
    # unreachable and this is the class that surfaces them).
    blank = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: blank, user_id: @user_id, quest_id: @quest_id, version_seq: 2,
      synthesis_phase_id: @session[:phase_id], created_session_id: @session[:id],
      model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                                     report_handle: blank, version_seq: 2),
      body_sha256: Digest::SHA256.hexdigest(""), quest_fingerprint: "a" * 64
    )
    assert_raises(Shrine::FileNotFound) do
      Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: blank)
    end
  end

  # ── (4) a non-missing read failure is LOUD and never an empty merge ───

  def test_non_missing_read_failure_is_loud_and_the_record_survives
    execute_tool(@tool, section: "trouvailles/un", body: SECTION_BODY)
    version = conn[:report_versions].where(quest_id: @quest_id).first
    vid = version.fetch(:id)
    snapshot = stored_blob(vid)

    # ONE call over the offline storage: the error surfaces out of execute.
    # The restore puts back the REAL FileSystem store — the rig's store, not
    # the class-default Memory one.
    real_store = Kquest::BlobUploader.storages[:store]
    Kquest::BlobUploader.storages[:store] = OfflineStorage.new
    error = assert_raises Shrine::Error do
      execute_tool(@tool, section: "trouvailles/deux", body: SECTION_BODY)
    end
    assert_includes error.message, "storage offline"
    Kquest::BlobUploader.storages[:store] = real_store

    assert_equal snapshot, stored_blob(vid),
                 "the stored blob is byte-identical after the failed merge"

    # The next merge still carries every earlier section.
    execute_tool(@tool, section: "trouvailles/deux", body: SECTION_BODY)
    text = stored_blob(vid).dup.force_encoding(Encoding::UTF_8)
    assert_includes text, "## trouvailles/un"
    assert_includes text, "## trouvailles/deux"
  end

  # ── (5) invalid bytes are loud, never scrubbed ─────────────────────────

  def test_invalid_bytes_raise_loud_and_the_blob_is_unchanged
    execute_tool(@tool, section: "trouvailles/un", body: SECTION_BODY)
    version = conn[:report_versions].where(quest_id: @quest_id).first
    vid = version.fetch(:id)
    bad = "ab\xFF".b
    Kquest::BlobUploader.store(StringIO.new(bad), kind: :report,
                                                  quest_handle: IdentityFixtures.quest_handle(conn, @quest_id),
                                                  report_handle: vid, version_seq: 1)

    error = assert_raises Kquest::Engine::Error do
      execute_tool(@tool, section: "trouvailles/deux", body: SECTION_BODY)
    end

    assert_includes error.message, "is not valid UTF-8"
    assert_equal bad, stored_blob(vid),
                 "the bytes are the record — the blob is unchanged"
  end

  # ── (6) byte payloads stay BINARY (the snapshot pin) ───────────────────

  def test_snapshot_byte_payload_reads_binary_and_snapshot_render_stays_byte_true
    snapshot = "l'instantané — ✓ the byte payload"
    source = mint_source(snapshot: snapshot)

    location = Kquest::BlobUploader.location_for(:snapshot, user: @user_id,
                                                 source_urn: source[:urn])
    raw = Kquest::BlobUploader.uploaded_file(
      JSON.generate({"id" => location, "storage" => "store"})
    ).read

    assert_equal Encoding::ASCII_8BIT, raw.encoding,
                 "no global normalization happened — the byte payload stays BINARY"

    text = Kquest::Pipeline::ReadSnapshot.call(user_id: @user_id, source_urn: source[:urn])
    assert_equal Encoding::UTF_8, text.encoding
    assert_equal raw.bytesize, text.bytesize
    assert_equal raw.b, text.b,
                 "the citation byte math is preserved (byte-identical render)"
  end

  private

  def stored_blob(version_id)
    Kquest::BlobUploader.uploaded_file(report_blob_data(version_id)).read
  end

  # The address comes from the RESOLVER (I52 §AC3.4) — a test that re-derived it
  # would stop proving the seam.
  def report_blob_data(version_id)
    JSON.generate({"id" => Kquest::Pipeline::ReadReport.location(
      conn: conn, report_version_id: version_id
    ), "storage" => "store"})
  end
end
