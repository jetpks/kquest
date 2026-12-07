# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/queries/outline_region"

# THE ADDRESS IS WRITTEN IN ONE PLACE AND RESOLVED IN ONE PLACE (I52
# `report-identity`; §AC3).
#
# A report address needs three facts — the PARENT quest's handle, the object's
# own handle, and the version sequence — and a version row carries the last two
# plus only the quest's uuid. So `BlobUploader.location_for` writes it and
# `Pipeline::ReadReport.location` resolves it, and nothing else in the tree may
# spell `reports/…`. The round trip below is the proof; the grep is the tripwire
# beside it (§AC3.3 says which arm fired).
class ReportAddressTest < Minitest::Test
  BODY = "# the report\n\n[^1] a citation\n"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @quest_handle = IdentityFixtures.quest_handle(conn, @tenancy[:quest_id])
    @phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                     kind: "synthesis")
    @session_id = PipelineFixtures.mint_session(conn, user_id: @tenancy[:user_id],
                                                quest_id: @tenancy[:quest_id], phase_id: @phase_id)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def repo_root = File.expand_path("../..", __dir__)

  # ── 1. the shape ────────────────────────────────────────────────────────

  def test_location_for_is_the_parent_directory_and_the_objects_own_name
    assert_equal "reports/#{@quest_handle}/v007-report-2nepo7sxTQ.md",
                 Kquest::BlobUploader.location_for(:report, quest_handle: @quest_handle,
                                                             report_handle: "report-2nepo7sxTQ",
                                                             version_seq: 7)
    # The handle carries no ordering (§2.9 ruling 3), so the sequence prefix is
    # what makes `ls` read as history — and it widens past 999 rather than
    # truncating (§G4 D8).
    assert_equal "reports/#{@quest_handle}/v1000-report-2nepo7sxTQ.md",
                 Kquest::BlobUploader.location_for(:report, quest_handle: @quest_handle,
                                                             report_handle: "report-2nepo7sxTQ",
                                                             version_seq: 1000)
    # The old single-uuid keyword is GONE: the map is narrow now, and `fetch`
    # names the keyword that is missing rather than inventing an address.
    error = assert_raises(KeyError) do
      Kquest::BlobUploader.location_for(:report, report_version_id: "report-2nepo7sxTQ")
    end
    assert_includes error.message, "quest_handle"
    # I55 `frozen-artifact` §S9.3 (this comment's own promise: the baseline was
    # ENTRY 4's, and ENTRY 4 is this entry): the `:baseline` kind now exists, and
    # the round trip is the proof. `v000` is the promise's place in the quest's
    # history — the baseline is not a report version, so it carries no
    # `version_seq`, and the zero prefix is what makes `ls` read baseline → v001.
    assert_equal "reports/#{@quest_handle}/v000-baseline-2nepo7sxTQ.md",
                 Kquest::BlobUploader.location_for(:baseline, quest_handle: @quest_handle,
                                                               baseline_handle: "baseline-2nepo7sxTQ")
    # The keyword map is just as narrow as `:report`'s: `fetch` names the keyword
    # that is missing rather than inventing an address.
    error = assert_raises(KeyError) do
      Kquest::BlobUploader.location_for(:baseline, quest_handle: @quest_handle,
                                                   report_handle: "report-2nepo7sxTQ")
    end
    assert_includes error.message, "baseline_handle"
    # …and the `else` lists four kinds plus the promise's.
    error = assert_raises(ArgumentError) { Kquest::BlobUploader.location_for(:promise, quest_handle: "x") }
    assert_includes error.message,
                    "(expected :snapshot, :raw, :report, :baseline, or :transcript)"
  end

  # ── 2. the store → read round trip ──────────────────────────────────────

  def test_a_baseline_stored_through_the_address_reads_back_byte_for_byte
    artifact = "#{Kquest::Queries::OutlineRegion::BEGIN_MARKER}\n{\"format\": \"kq:outline:v1\"}\n" \
               "#{Kquest::Queries::OutlineRegion::END_MARKER}\n"
    handle = "baseline-2nepo7sxTQ"
    Kquest::BlobUploader.store(StringIO.new(artifact), kind: :baseline,
                                                       quest_handle: @quest_handle,
                                                       baseline_handle: handle)

    address = Kquest::BlobUploader.location_for(:baseline, quest_handle: @quest_handle,
                                                           baseline_handle: handle)
    stored = Kquest::BlobUploader.uploaded_file(
      JSON.generate({"id" => address, "storage" => "store"})
    ).read
    assert_equal artifact, stored, "the promise's object lands at the one address, byte for byte"
    assert_match(%r{\Areports/quest-[1-9A-HJ-NP-Za-km-z]{10}/v000-baseline-[1-9A-HJ-NP-Za-km-z]{10}\.md\z},
                 address, "the shape `ck_report_baselines_blob_key` CHECKs")
  end

  def test_a_body_stored_through_the_address_reads_back_byte_for_byte_and_utf8_tagged
    id = version(version_seq: 3)
    Kquest::BlobUploader.store(StringIO.new(BODY), kind: :report,
                                                  quest_handle: @quest_handle,
                                                  report_handle: id, version_seq: 3)

    text = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: id)
    assert_equal BODY, text
    assert_equal Encoding::UTF_8, text.encoding, "the shakedown's retag is not lost"
  end

  def test_the_object_lands_in_the_quests_directory_and_nowhere_else
    first = version(version_seq: 1)
    second = version(version_seq: 2)
    [first, second].each do |id|
      Kquest::BlobUploader.store(StringIO.new("# #{id}\n"), kind: :report,
                                                       quest_handle: @quest_handle,
                                                       report_handle: id, version_seq: seq_of(id))
    end

    # The store is process-global (Shrine's Memory storage is not transactional),
    # so the assertion is scoped to THIS quest's directory — unique per test
    # because the quest's handle is minted per test.
    #
    # And it is read through `Kquest::BlobUploader.storages`, NEVER
    # `Shrine.storages`: the subclass owns its own hash (Shrine dups the map at
    # inherit time, and `app/attachment_uploader.rb` re-assigns the parent's
    # later), so reading the parent reads a DIFFERENT Memory instance and the
    # assertion goes green alone and red in the suite — the classic
    # isolation-only-green.
    mine = Kquest::BlobUploader.storages[:store].store.keys
                                          .select { |k| k.start_with?("reports/#{@quest_handle}/") }
    assert_equal ["reports/#{@quest_handle}/v001-#{first}.md",
                  "reports/#{@quest_handle}/v002-#{second}.md"].sort, mine.sort,
                 "two objects, both in the quest's directory, named by their own handles"

    # And nothing anywhere carries the retired `reports/<uuid>` shape — every
    # report key the uploader ever wrote is one object space per quest. Collected
    # into ONE assertion so the count does not depend on test order.
    # I55 §S9.3: the promise lives in the SAME object space (one directory per quest,
    # the filename the object's own) — its `v000-baseline-…` name is the second
    # lawful shape, not a stray.
    shape = %r{\Areports/quest-[1-9A-HJ-NP-Za-km-z]{10}/(v[0-9]{3,}-report|v000-baseline)-[1-9A-HJ-NP-Za-km-z]{10}\.md\z}
    strays = Kquest::BlobUploader.storages[:store].store.keys.grep(/\Areports\//).grep_v(shape)
    assert_empty strays, "ONE object space per quest, and the filename is the object's own name"
  end

  # ── 3. the resolver ────────────────────────────────────────────────────

  def test_location_is_the_one_resolution_and_call_is_built_on_it
    id = version(version_seq: 3)
    location = Kquest::Pipeline::ReadReport.location(conn: conn, report_version_id: id)
    assert_equal "reports/#{@quest_handle}/v003-#{id}.md", location
    assert_equal Kquest::BlobUploader.location_for(:report, quest_handle: @quest_handle,
                                                             report_handle: id, version_seq: 3),
                 location, "the resolver IS the writer's shape"

    error = assert_raises(Kquest::Engine::Error) do
      Kquest::Pipeline::ReadReport.location(conn: conn, report_version_id: "report-#{"2" * 10}")
    end
    assert_includes error.message, "no report version"
  end

  def test_an_invalid_utf8_body_is_loud_and_names_the_address_not_a_rebuilt_path
    id = version(version_seq: 1)
    Kquest::BlobUploader.store(StringIO.new("\xff\xfe not utf-8".b), kind: :report,
                                                                   quest_handle: @quest_handle,
                                                                   report_handle: id, version_seq: 1)
    error = assert_raises(Kquest::Engine::Error) do
      Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: id)
    end
    assert_includes error.message, "is not valid UTF-8"
    assert_includes error.message, "reports/#{@quest_handle}/v001-#{id}.md",
                    "the message interpolates the resolver's location"
  end

  # ── 4. the tripwire ────────────────────────────────────────────────────

  # A string literal that BEGINS `reports/` is an address being built by hand.
  # `app/blob_uploader.rb` IS the seam and is the one file allowed to have one.
  def test_no_production_file_outside_the_uploader_builds_a_report_path
    hits = Dir[File.join(repo_root, "{lib,app,slices}", "**", "*.rb")].flat_map do |path|
      next [] if path.end_with?("app/blob_uploader.rb")

      File.readlines(path).each_with_index.filter_map do |line, index|
        "#{path}:#{index + 1}: #{line.strip}" if line.match?(/["']reports\//)
      end
    end
    assert_empty hits, "the address is written in ONE place (§AC3.3)"
  end

  private

  def seq_of(id) = conn[:report_versions].where(id: id).get(:version_seq)

  def version(version_seq:)
    id = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: id, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
      version_seq: version_seq, synthesis_phase_id: @phase_id,
      created_session_id: @session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id],
                                                     report_handle: id, version_seq: version_seq),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64
    )
    id
  end
end

Minitest.after_run { puts "ADDRESS_SEAM_OK" }
