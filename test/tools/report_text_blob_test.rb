# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"
require "stringio"
require "tmpdir"
require "fileutils"
require "digest"
require "shrine/storage/file_system"

# The report text-blob encoding rig (I13, contract item G; re-aimed by I61
# `section-drafts` §G5): the WRITER no longer stores a draft blob — a revise
# writes the section_drafts ROW (byte-true UTF-8 columns), and the blob cases
# moved to the BOUND artifact (the binder composes it at the bind). Every
# `:report` read stays UTF-8 at the seam through the ONE canonical reader
# (Kquest::Pipeline::ReadReport); BYTE payloads stay BINARY. The suite's
# default Memory store masks the defect (it hands back the stored string with
# its original encoding), so the bound-artifact case runs through the REAL
# Shrine::Storage::FileSystem store: Kquest::BlobUploader.storages[:store]
# is swapped for the test's duration and restored in teardown. Under the
# file-system store a raw uploader read is ASCII-8BIT — the exact bytes the
# 2026-11-30 shakedown found at the two seams. No skip marking: every case
# runs. (The base's first-write/offline-read rescue cases died with
# `report_draft#read_body` — no draft blob is read or written any more, R4.)
class ReportTextBlobTest < Minitest::Test
  include ToolRig

  SECTION_BODY = "Séction — “quoted” ✓ the non-ASCII body"

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @tool = build_tool("report_draft")
    # The outline the address resolves against (chapter 1; a filed question
    # → section 1.1).
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                     position: 1, title: "the scope")
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the filed question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
      chapter_set_by: "model"
    )
    @previous_store = Kquest::BlobUploader.storages[:store]
    @store_dir = Dir.mktmpdir("kquest-report-blob-rig")
    Kquest::BlobUploader.storages[:store] = Shrine::Storage::FileSystem.new(@store_dir)
  end

  def teardown
    Kquest::BlobUploader.storages[:store] = @previous_store if @previous_store
    FileUtils.remove_entry(@store_dir) if @store_dir && Dir.exist?(@store_dir)
    super
  end

  # ── (1) the revise writes the ROW byte-true (no draft blob exists) ─────

  def test_a_revise_stores_the_regions_byte_true_on_the_sections_row
    execute_tool(@tool, section: "1.1", deliverable: SECTION_BODY,
                 working: "la relecture — ✓ the container")
    execute_tool(@tool, section: "1.1", deliverable: "la révision — ✓ the revised prose")

    row = conn[:section_drafts].where(quest_id: @quest_id).first
    assert_equal "la révision — ✓ the revised prose", row[:deliverable],
                 "the carried region replaces"
    assert_equal "la relecture — ✓ the container", row[:working],
                 "the omitted region is KEPT byte-identical"
    assert_equal 2, row[:revision]
    assert_equal 1, conn[:section_drafts].where(quest_id: @quest_id).count,
                 "ONE row for the section — never an appended twin"
    assert_empty conn[:report_versions].where(quest_id: @quest_id),
                 "the writer mints no version (R4)"
  end

  # ── (2) the bind composes the artifact over a non-ASCII body + title ──

  def test_bound_artifact_is_valid_utf8_and_ends_with_the_footnote_block
    execute_tool(@tool, section: "1.1",
                 deliverable: "the bound body cites the staged source[^1] — Séction ✓")
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds (a direct
    # accepted_at plant — the section_review accept arm's own write, R6)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    mint_source(snapshot: "snapshot bytes", title: "La Dépêche — l'Originale ✓")

    bind = build_tool("report_bind")
    answer = execute_tool(bind)

    assert_match(
      /\Areport_bind: version 1 bound — citations=1 ordinals dense footnote block rendered standing=true — sections=1 bound of 2 in the outline; unplaced drafts not bound: 0\z/,
      answer, "the frozen success line"
    )
    version = conn[:report_versions].where(quest_id: @quest_id).first
    assert version[:standing]
    refute_nil version[:bound_at]

    raw = stored_blob(version.fetch(:id))
    # The store is REALLY the file-system one: the raw read is BINARY.
    assert_equal Encoding::ASCII_8BIT, raw.encoding,
                 "the raw uploader read is ASCII-8BIT under the FileSystem store"
    text = raw.dup.force_encoding(Encoding::UTF_8)
    assert text.valid_encoding?, "the bound blob is valid UTF-8"
    assert_match(/\[\^1\]: kb:src:\S+ — La Dépêche — l'Originale ✓, /, text,
                 "the footnote block renders the non-ASCII title")
    assert_match(/fetched \d{4}-\d{2}-\d{2}\z/, text,
                 "the bound blob ENDS with the footnote block")
  end

  # ── (3) byte payloads stay BINARY (the snapshot pin) ───────────────────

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
