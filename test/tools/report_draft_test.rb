# frozen_string_literal: true

require_relative "../support/tool_rig"

# report_draft — structured sectioned authoring on the session's DRAFT
# version (the version chain per I02 §7).
class ReportDraftTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../design/I05-tool-surface/artifacts/fixtures/report_draft.md", __dir__)

  def setup
    mint
    # report_versions FK: the version's synthesis phase must BE a synthesis
    # phase (the version chain per I02 §7)
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @tool = build_tool("report_draft")
  end

  def test_sections_accumulate_on_the_session_draft_version
    a = execute_tool(@tool, section: "findings/brinson-attribution", body: "the first section body")
    b = execute_tool(@tool, section: "findings/net-of-costs", body: "the second section body")

    version = conn[:report_versions].where(quest_id: @quest_id).first
    refute_nil version
    assert_equal 1, version[:version_seq]
    assert_equal @session[:id], version[:created_session_id]
    refute version[:standing]
    assert_includes a, "findings/brinson-attribution"
    assert_includes b, "findings/net-of-costs"
  end

  def test_section_too_large_refusal_byte_matched
    assert_refusal("report_draft", "section-too-large", slots: {cap: "capped at 20000 chars"},
                   planted: ["20000"]) do
      execute_tool(@tool, section: "findings/too-big", body: "x" * 20_001)
    end
  end

  def test_version_frozen_refusal_byte_matched
    execute_tool(@tool, section: "findings/one", body: "body")
    version = conn[:report_versions].where(quest_id: @quest_id).first
    conn[:report_versions].where(id: version[:id]).update(
      standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
    )

    assert_refusal("report_draft", "version-frozen", slots: {version: "version 1"},
                   planted: ["version 1"]) do
      execute_tool(@tool, version: "1", section: "findings/two", body: "body2")
    end
  end

  # --- I05 DR-14 (the stage-2 live observation on quest 58020251): the
  # synthesis model's first two writes passed version:"v1" — the house label —
  # on a session with no draft yet, and the tool crashed on the nil
  # (NoMethodError ×2 at 19:52:24 and 19:52:49; the doctrine-rich front matter
  # was lost and rewritten smaller). The label now parses, and an explicit
  # version that is neither a bound version nor this session's draft by its
  # sequence number is refused before any write.

  def test_version_not_draft_refusal_byte_matched
    assert_refusal("report_draft", "version-not-draft", slots: {version: "v1"}, planted: ["v1"]) do
      execute_tool(@tool, version: "v1", section: "report/00-front-matter", body: "the front matter")
    end
    assert_empty conn[:report_versions].where(quest_id: @quest_id), "no report_versions row (L5)"
  end

  def test_the_v_label_names_this_sessions_unbound_draft
    execute_tool(@tool, version: "draft", section: "findings/one", body: "body1")
    text = execute_tool(@tool, version: "v1", section: "findings/two", body: "body2")

    assert_includes text, "section findings/two written"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count, "no second version minted"
    assert_includes Kquest::Pipeline::ReadReport.call(report_version_id:
                  conn[:report_versions].where(quest_id: @quest_id).first[:id]), "body2"
  end

  def test_the_v_label_on_a_bound_version_refuses_frozen
    execute_tool(@tool, section: "findings/one", body: "body")
    version = conn[:report_versions].where(quest_id: @quest_id).first
    conn[:report_versions].where(id: version[:id]).update(
      standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
    )

    assert_refusal("report_draft", "version-frozen", slots: {version: "version 1"},
                   planted: ["version 1"]) do
      execute_tool(@tool, version: "v1", section: "findings/two", body: "body2")
    end
  end

  def test_an_explicit_version_must_name_this_sessions_draft_by_its_sequence
    execute_tool(@tool, section: "findings/one", body: "body1")
    before = conn[:report_versions].where(quest_id: @quest_id).first[:body_sha256]

    assert_refusal("report_draft", "version-not-draft", slots: {version: "2"}, planted: ["2"]) do
      execute_tool(@tool, version: "2", section: "findings/two", body: "body2")
    end
    assert_equal before, conn[:report_versions].where(quest_id: @quest_id).first[:body_sha256],
                 "nothing written onto v1 under v2's name"
  end

  def test_body_sha256_pins_the_bytes
    execute_tool(@tool, section: "findings/one", body: "a pinned body")
    version = conn[:report_versions].where(quest_id: @quest_id).first
    require "digest"
    assert_equal Digest::SHA256.hexdigest("\n## findings/one\na pinned body"), version[:body_sha256]
  end

  # The I17 MINOR (I20 Part 6): a session bound to a NON-synthesis phase
  # refuses with the frozen teaching text BEFORE any write; the FK would have
  # been a 500. (The class setup pins synthesis for the happy-path tests —
  # the mint's OWN binding is decompose 1/1, the I17 scenario; restored here.)
  def test_non_synthesis_binding_refuses_phase_not_synthesis
    conn[:phases].where(id: @session[:phase_id]).update(kind: "decompose")
    phase = conn[:phases].where(id: @session[:phase_id]).first
    assert_equal "decompose", phase[:kind]
    # the store is process-shared: snapshot BEFORE, compare after (the store
    # path is report-version-keyed — nothing new means no blob write)
    store_before = Kquest::BlobUploader.storages[:store].store.keys

    assert_refusal("report_draft", "phase-not-synthesis",
                   slots: {phase: "#{phase[:kind]}(#{phase[:round_no]}/#{phase[:attempt_no]})"},
                   planted: ["fk_report_versions_phase"]) do
      execute_tool(@tool, section: "findings/one", body: "the body that must never land")
    end
    assert_empty conn[:report_versions].where(quest_id: @quest_id), "no report_versions row (L5)"
    assert_equal store_before, Kquest::BlobUploader.storages[:store].store.keys,
                 "no report blob write (L5: the refusal precedes ANY write)"
  end
end
