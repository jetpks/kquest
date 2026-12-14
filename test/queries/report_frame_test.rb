# frozen_string_literal: true

require "digest"
require "stringio"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/queries/report_frame"
require_relative "../../lib/kquest/queries/honesty_frame"
require_relative "../../lib/kquest/queries/outline_region"

# THE REPORT PAGE'S FRAME, READ FROM THE STANDING VERSION'S OWN ARTIFACT
# (I65-R16 — the frame arrives through a SERVER prop; plan ENTRY 3: "the report
# page's front matter shows the frame as rendered").
#
# The reader slices the frame REGION — the bytes between HonestyFrame's own
# BEGIN/END markers, EXCLUSIVE, the markers never travelling to the page — and
# names the three absences (draft, missing_object, pre_artifact) instead of
# fabricating a frame. The present arm binds through the REAL `report_bind`, so
# the artifact under read is the binder's own composition — frame, outline
# region, sections, frontier — and the proof must not confuse the two regions:
# a bound artifact carries BOTH, and the frame reader reads only its own.
class ReportFrameTest < Minitest::Test
  Frame = Kquest::Queries::ReportFrame
  Honesty = Kquest::Queries::HonestyFrame
  Region = Kquest::Queries::OutlineRegion

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    @user_id = nil
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # ── the present arm: the region, byte-equal, exclusive of the markers ──

  def test_a_bound_artifact_yields_its_frame_region_byte_equal_and_without_the_markers
    mint_world
    draft_and_bind(body: "the section the version was written from")
    version = last_version

    result = Frame.for_version(conn: conn, version: version)
    assert_equal true, result[:present]
    assert_equal version.fetch(:version_seq), result[:version_seq]
    assert_nil result[:reason]
    assert_nil result[:sentence]

    # Byte-equality against the artifact's OWN bytes, computed without the
    # reader (an independent split on the frame module's own constants — a
    # re-render could not prove a slice).
    text = artifact(version)
    assert_includes text, Honesty::BEGIN_MARKER, "the control: the artifact carries the frame"
    _, rest = text.split("#{Honesty::BEGIN_MARKER}\n", 2)
    between, = rest.split("\n#{Honesty::END_MARKER}\n", 2)
    assert_equal between.sub(/\A\n+/, "").sub(/\n+\z/, ""), result[:markdown],
                 "markdown is the artifact's own bytes between the markers, EXCLUSIVE, " \
                 "the surrounding blank lines stripped — never a re-render"

    assert result[:markdown].start_with?("## What this report is"),
           "the region's first heading is the frame's own"
    refute_includes result[:markdown], Honesty::BEGIN_MARKER
    refute_includes result[:markdown], Honesty::END_MARKER,
                    "no marker bytes travel to the page (the one markdown law renders an " \
                    "HTML comment as escaped text)"

    # A bound artifact carries BOTH machine regions; the frame reader reads only
    # its own — never the outline's bytes.
    assert_includes text, Region::BEGIN_MARKER, "the control: the outline region is there too"
    refute_includes result[:markdown], Region::BEGIN_MARKER
    refute_includes result[:markdown], "kq:outline"
  end

  # ── the three absences, each NAMED, never fabricated ───────────────────

  def test_a_draft_version_is_the_named_absence
    mint_world
    version = mint_unbound_row

    result = Frame.for_version(conn: conn, version: version)
    assert_equal false, result[:present]
    assert_equal "draft", result[:reason]
    assert_equal format(Frame::DRAFT, version[:version_seq]), result[:sentence]
    assert_nil result[:markdown]
  end

  def test_a_bound_version_whose_object_is_gone_is_missing_object_at_its_address
    mint_world
    draft_and_bind(body: "prose only")
    version = last_version
    address = Kquest::Pipeline::ReadReport.location(conn: conn, report_version_id: version[:id])
    Kquest::BlobUploader.storages[:store].delete(address)

    result = Frame.for_version(conn: conn, version: version)
    assert_equal false, result[:present]
    assert_equal "missing_object", result[:reason]
    assert_equal format(Frame::MISSING_OBJECT, address, version[:version_seq]),
                 result[:sentence]
    assert_includes result[:sentence], address, "the address is named, never guessed at"
    assert_nil result[:markdown]
  end

  def test_a_bound_version_without_a_frame_is_pre_artifact_not_an_empty_markdown
    mint_world
    draft_and_bind(body: "prose only")
    version = last_version
    # the pre-frame shape: the object reads, the bytes carry no frame markers
    overwrite_artifact(version, "\n## the-question\nthe model wrote prose, no frame.\n")

    result = Frame.for_version(conn: conn, version: version)
    assert_equal false, result[:present]
    assert_equal "pre_artifact", result[:reason]
    assert_equal format(Frame::PRE_ARTIFACT, version[:version_seq]), result[:sentence]
    assert_nil result[:markdown]
  end

  # ── a truncated frame is corruption, never an absence ──────────────────

  def test_a_truncated_frame_raises_rather_than_reading_as_absent
    mint_world
    draft_and_bind(body: "prose only")
    version = last_version
    overwrite_artifact(version, "#{Honesty::BEGIN_MARKER}\n## What this report is\n")

    error = assert_raises(Kquest::Engine::Error) do
      Frame.for_version(conn: conn, version: version)
    end
    assert_includes error.message, "truncated"

    # …and the read wrote nothing
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count
  end

  private

  # ── the world (the frozen-outline proof's own mint — one bind per arm) ──

  def mint_world
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
    session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                  phase_id: @phase_id)
    @session = {id: session, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                model: "test-model", driver: "orchestrator"}
    first = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                           position: 1, title: "the first scope", state: "active")
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                   position: 2, title: "the second scope", state: "active")
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: @phase_id, need: "Which channel carries the claim",
                                    chapter_id: first)
    @quest_id
  end

  def tool(name)
    Kquest::Tools.build(name, conn: conn, session: @session, ledger: nil,
                              config: Kquest::Tools::DEFAULT_CONFIG, runner: nil)
  end

  # The I65 accepted-set shape: the section's own draft is accepted BEFORE the
  # bind — the accepted set is what binds (the frozen-outline proof's helper,
  # byte-for-byte the same law).
  def draft_and_bind(section: "1.1", body:)
    tool("report_draft").execute(section: section, deliverable: body)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    tool("report_bind").execute
  end

  # The draft arm's row: an UNBOUND version (bound_at nil) — no blob is even
  # stored, the reader must answer before any read.
  def mint_unbound_row
    handle = Kquest::Identity.with_minted_handle(conn, relation: :report_versions,
                                                       type: :report) do |h|
      conn[:report_versions].insert(
        id: h, user_id: @user_id, quest_id: @quest_id, version_seq: 1,
        synthesis_phase_id: @phase_id, created_session_id: @session.fetch(:id),
        model: "test-model",
        body_blob_key: Kquest::BlobUploader.location_for(
          :report, quest_handle: conn[:quests].where(id: @quest_id).get(:handle),
          report_handle: h, version_seq: 1
        ),
        body_sha256: Digest::SHA256.hexdigest("prose only"),
        quest_fingerprint: conn[:v_quest_graph_fingerprint].where(quest_id: @quest_id)
                                                          .get(:graph_fingerprint)
      )
      h
    end
    conn[:report_versions].where(id: handle).first
  end

  def last_version
    conn[:report_versions].where(quest_id: @quest_id).order(Sequel.desc(:version_seq)).first
  end

  def artifact(version)
    Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version.fetch(:id))
  end

  def overwrite_artifact(version, text)
    parent = conn[:quests].where(id: @quest_id).get(:handle)
    Kquest::BlobUploader.store(StringIO.new(text), kind: :report, quest_handle: parent,
                                                       report_handle: version.fetch(:id),
                                                       version_seq: version.fetch(:version_seq))
  end
end
